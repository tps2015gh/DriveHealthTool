<#
.SYNOPSIS
    Clears a volume that CHKDSK reports clean but Windows Storage still marks
    "Warning / Full Repair Needed" (a dirty volume).

.DESCRIPTION
    1. Reads the current volume state (Get-Volume + "fsutil dirty query").
    2. If the volume is dirty/warning, runs an elevated "chkdsk <letter>: /f".
    3. Re-reads the state and writes a before/after HTML report and a log.
    4. Optionally refreshes the Check-Drive.ps1 HTML report.

    Repair requires administrator rights; the script can relaunch itself
    elevated. It never repairs without an explicit YES confirmation.

.PARAMETER DriveLetter
    Single drive letter. Default: D

.PARAMETER ResultPath
    Optional JSON from Check-Drive.ps1, used only to show the earlier verdict.

.PARAMETER Force
    Run the repair even when the volume currently looks healthy.

.PARAMETER ForceDismount
    Add /x to chkdsk to force a dismount first (use only when chkdsk reports
    the volume is in use).

.PARAMETER AutoConfirm / -SkipElevate
    Used internally when relaunching elevated.

.EXAMPLE
    .\Clear-StorageWarning.ps1 -DriveLetter D

.EXAMPLE
    .\Clear-StorageWarning.ps1 -DriveLetter D -ForceDismount
#>
[CmdletBinding()]
param(
    [string]$DriveLetter = 'D',
    [string]$ResultPath = '',
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'out'),
    [switch]$Force,
    [switch]$DryRun,
    [switch]$ForceDismount,
    [switch]$AutoConfirm,
    [switch]$SkipElevate,
    [switch]$NoRecheck
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptPath  = if ($PSCommandPath) { $PSCommandPath } else { [string]$MyInvocation.MyCommand.Path }
$scriptDir   = Split-Path -Path $scriptPath -Parent
$checkScript = Join-Path $scriptDir 'Check-Drive.ps1'

function Escape-Html {
    param([AllowNull()][string]$Text)
    if ($null -eq $Text) { return '' }
    [System.Net.WebUtility]::HtmlEncode($Text)
}

function Get-VolumeState {
    param([string]$Letter)
    $vol = Get-Volume -DriveLetter $Letter -ErrorAction SilentlyContinue
    $dirty = $null
    $dirtyRaw = ''
    try {
        $dirtyRaw = ((& fsutil.exe dirty query "${Letter}:" 2>&1 | Out-String)).Trim()
        if ($dirtyRaw -match 'is\s+Dirty\b')         { $dirty = $true }
        elseif ($dirtyRaw -match 'is\s+Not\s+Dirty') { $dirty = $false }
    } catch {
        $dirtyRaw = 'unavailable: ' + $_.Exception.Message
    }
    [pscustomobject][ordered]@{
        DriveLetter       = $Letter
        Label             = if ($vol) { [string]$vol.FileSystemLabel } else { '' }
        FileSystem        = if ($vol) { [string]$vol.FileSystem } else { 'Unknown' }
        HealthStatus      = if ($vol) { [string]$vol.HealthStatus } else { 'Unknown' }
        OperationalStatus = if ($vol) { [string]$vol.OperationalStatus } else { 'Unknown' }
        Dirty             = $dirty
        DirtyQuery        = $dirtyRaw
    }
}

function Test-NeedsRepair {
    param([object]$State)
    if ($null -ne $State.Dirty -and [bool]$State.Dirty) { return $true }
    if ($State.HealthStatus -ne 'Healthy') { return $true }
    if ($State.OperationalStatus -ne 'OK') { return $true }
    return $false
}

function Format-StateLine {
    param([object]$State, [string]$Prefix)
    $dirtyText = switch ($State.Dirty) { $true { 'Dirty' } $false { 'Not dirty' } default { 'unknown / not supported' } }
    '{0}{1}: label={2}, file system={3}, health={4}, operational={5}, dirty={6}' -f `
        $Prefix, ($State.DriveLetter + ':'), $State.Label, $State.FileSystem, `
        $State.HealthStatus, $State.OperationalStatus, $dirtyText
}

# ---------------------------------------------------------------------------
# 1. Resolve drive and show the current state
# ---------------------------------------------------------------------------
$DriveLetter = ($DriveLetter -replace '[^A-Za-z]', '').ToUpperInvariant()
if ($DriveLetter.Length -ne 1) { throw 'DriveLetter must be a single letter, e.g. -DriveLetter D.' }
$driveSpec = "${DriveLetter}:"

if (-not (Get-Volume -DriveLetter $DriveLetter -ErrorAction SilentlyContinue)) {
    throw "Drive ${driveSpec} was not found on this computer."
}

$before = Get-VolumeState -Letter $DriveLetter

Write-Host ''
Write-Host '============================================================' -ForegroundColor DarkCyan
Write-Host ' Clear lingering storage warning (dirty volume)' -ForegroundColor White
Write-Host '------------------------------------------------------------' -ForegroundColor DarkCyan
Write-Host (Format-StateLine -State $before -Prefix 'BEFORE')
if ($ResultPath -and (Test-Path -LiteralPath $ResultPath)) {
    try {
        $prior = Get-Content -LiteralPath $ResultPath -Raw -Encoding utf8 | ConvertFrom-Json
        Write-Host (" Earlier check : foundProblems={0}, storageWarning={1}" -f $prior.Check.FoundProblems, $prior.Check.StorageReportsIssue) -ForegroundColor DarkGray
    } catch { Write-Warning "Could not read '$ResultPath': $($_.Exception.Message)" }
}
Write-Host '============================================================' -ForegroundColor DarkCyan

if ($DryRun) {
    $dryCommand = if ($ForceDismount) { "chkdsk ${driveSpec} /f /x" } else { "chkdsk ${driveSpec} /f" }
    Write-Host ("DRY RUN: needsRepair={0}; would run: {1}" -f (Test-NeedsRepair -State $before), $dryCommand) -ForegroundColor Cyan
    Write-Host 'No changes were made.' -ForegroundColor Green
    exit 0
}

if (-not (Test-NeedsRepair -State $before) -and -not $Force) {
    Write-Host 'This volume is already healthy and not dirty. Nothing to fix (use -Force to repair anyway).' -ForegroundColor Green
    exit 0
}

# ---------------------------------------------------------------------------
# 2. Confirm and self-elevate
# ---------------------------------------------------------------------------
Write-Warning 'A repair can change data on the volume. Back up important files first.'

if (-not $AutoConfirm) {
    $answer = Read-Host "Type YES to run chkdsk ${driveSpec} /f"
    if ($answer -ne 'YES') { Write-Host 'Cancelled. No changes made.'; exit 0 }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
               [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($SkipElevate) { throw "Administrator rights are required. Run PowerShell as Administrator and try again." }
    Write-Host 'Restarting with administrator rights (UAC prompt may appear) ...' -ForegroundColor Cyan
    $argList = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scriptPath`"",
        '-DriveLetter', $DriveLetter, '-OutputDirectory', "`"$OutputDirectory`"",
        '-AutoConfirm', '-SkipElevate'
    )
    if ($Force)         { $argList += '-Force' }
    if ($ForceDismount) { $argList += '-ForceDismount' }
    if ($NoRecheck)     { $argList += '-NoRecheck' }
    if ($ResultPath)    { $argList += @('-ResultPath', "`"$ResultPath`"") }
    Start-Process -FilePath (Get-Command powershell.exe -ErrorAction Stop).Source -ArgumentList $argList -Verb RunAs -Wait
    Write-Host 'Elevated repair finished. Check the report in the output directory.' -ForegroundColor Cyan
    exit 0
}

# ---------------------------------------------------------------------------
# 3. Run the elevated repair
# ---------------------------------------------------------------------------
$chkdskArgs = @($driveSpec, '/f')
if ($ForceDismount) { $chkdskArgs += '/x' }
$commandText = 'chkdsk ' + ($chkdskArgs -join ' ')

Write-Host "Running ${commandText} ..." -ForegroundColor Cyan
$repairLines = @(& chkdsk.exe @chkdskArgs 2>&1 | ForEach-Object { $_.ToString() })
$exitCode = $LASTEXITCODE
$cleanLines = @(
    ($repairLines -join "`n") -split "`r|`n" |
        ForEach-Object { $_.TrimEnd() } |
        Where-Object { $_ -and ($_ -notmatch 'percent completed') }
)
$joined = $cleanLines -join "`n"

$interpretation = switch ($exitCode) {
    0 { 'No errors were found.' }
    1 { 'Errors were found and corrected.' }
    2 { 'Errors were found but not all corrected; the volume may need to be dismounted or the PC restarted.' }
    3 { 'CHKDSK could not complete. Try -ForceDismount or run from an elevated prompt.' }
    default { "Unexpected CHKDSK exit code: $exitCode." }
}

if ($joined -match '(?i)cannot lock|in use by another process|schedule') {
    $interpretation += ' The volume was in use; try -ForceDismount or restart the computer.'
}

# ---------------------------------------------------------------------------
# 4. Re-read state and write report + log
# ---------------------------------------------------------------------------
$after = Get-VolumeState -Letter $DriveLetter
$success = -not (Test-NeedsRepair -State $after)

if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$logPath = Join-Path $OutputDirectory "drive-${DriveLetter}-dirty-fix-${stamp}.txt"
$reportPath = Join-Path $OutputDirectory "drive-${DriveLetter}-dirty-fix-report.html"

$logContent = @(
    "Dirty-volume repair - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    (Format-StateLine -State $before -Prefix 'BEFORE')
    (Format-StateLine -State $after  -Prefix 'AFTER ')
    "Command       : $commandText"
    "Exit code     : $exitCode"
    "Interpretation: $interpretation"
    "Result        : $(if ($success) { 'resolved' } else { 'still needs attention' })"
    ''
    '--- CHKDSK output ---'
) + $cleanLines
Set-Content -LiteralPath $logPath -Value $logContent -Encoding utf8

$verdictClass = if ($success) { 'ok' } else { 'warn' }
$verdictText  = if ($success) { 'VOLUME CLEAN - WARNING CLEARED' } else { 'VOLUME STILL REPORTS A WARNING' }
$nextSteps = if ($success) {
    '<li>Re-run <code>Check-Drive.ps1</code> to confirm the HTML report now shows a healthy volume.</li>'
} else {
    '<li>Eject and reinsert the removable drive, or restart the computer, then run <code>Check-Drive.ps1</code> again.</li><li>If it is still dirty, run <code>Clear-StorageWarning.ps1 -DriveLetter D -ForceDismount</code> from an elevated prompt.</li>'
}

$template = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Drive {{DRIVE}} - Storage Warning Repair</title>
<style>
  body { margin:0; padding:32px 20px; background:#f4f6f9; color:#1f2933;
         font:15px/1.55 "Segoe UI", Tahoma, Arial, sans-serif; }
  .wrap { max-width:940px; margin:0 auto; }
  h1 { margin:0 0 4px; font-size:24px; }
  h2 { margin:26px 0 10px; font-size:17px; border-bottom:1px solid #dfe3e8; padding-bottom:6px; }
  .sub { color:#616e7c; margin-bottom:20px; }
  .card { background:#fff; border:1px solid #dfe3e8; border-radius:10px; padding:18px 22px; }
  .verdict { display:inline-block; padding:8px 14px; border-radius:6px; font-weight:700; margin-bottom:18px; }
  .ok { background:#e3f6e9; color:#176534; border:1px solid #a7dcb7; }
  .warn { background:#fff4d6; color:#8a5b00; border:1px solid #f0d38a; }
  table { width:100%; border-collapse:collapse; font-size:14px; }
  th, td { text-align:left; padding:9px 10px; border-bottom:1px solid #e8ebef; }
  th { width:190px; color:#52606d; }
  code { background:#eef1f5; padding:2px 5px; border-radius:4px; font-size:13px; }
  pre { background:#111827; color:#e5e7eb; padding:16px; border-radius:8px; overflow:auto;
        font:13px/1.5 Consolas, "Courier New", monospace; max-height:420px; white-space:pre-wrap; }
  ol { padding-left:20px; }
  footer { margin-top:24px; color:#7b8794; font-size:12px; text-align:center; }
</style>
</head>
<body>
<div class="wrap">
  <h1>Storage Warning Repair - Drive {{DRIVE}}</h1>
  <div class="sub">{{GENERATED}}</div>
  <div class="verdict {{VERDICT_CLASS}}">{{VERDICT}}</div>

  <div class="card">
    <h2 style="margin-top:0">Before / after</h2>
    <table>
      <tr><th>Volume label</th><td>{{LABEL}}</td></tr>
      <tr><th>File system</th><td>{{FS}}</td></tr>
      <tr><th>Before</th><td>{{BEFORE}}</td></tr>
      <tr><th>After</th><td>{{AFTER}}</td></tr>
      <tr><th>Command</th><td><code>{{COMMAND}}</code></td></tr>
      <tr><th>Exit code</th><td><code>{{EXITCODE}}</code> - {{INTERP}}</td></tr>
    </table>
  </div>

  <div class="card">
    <h2 style="margin-top:0">Next steps</h2>
    <ol>{{NEXT}}</ol>
  </div>

  <h2>CHKDSK output</h2>
  <div class="card"><pre>{{RAW}}</pre></div>
  <footer>Generated by Clear-StorageWarning.ps1 &middot; log: {{LOG}}</footer>
</div>
</body>
</html>
'@

$replace = [ordered]@{
    '{{DRIVE}}'      = $driveSpec
    '{{GENERATED}}'  = Escape-Html (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    '{{VERDICT_CLASS}}' = $verdictClass
    '{{VERDICT}}'    = Escape-Html $verdictText
    '{{LABEL}}'      = Escape-Html $(if ($before.Label) { $before.Label } else { '(none)' })
    '{{FS}}'         = Escape-Html $before.FileSystem
    '{{BEFORE}}'     = Escape-Html (Format-StateLine -State $before -Prefix '')
    '{{AFTER}}'      = Escape-Html (Format-StateLine -State $after -Prefix '')
    '{{COMMAND}}'    = Escape-Html $commandText
    '{{EXITCODE}}'   = Escape-Html ([string]$exitCode)
    '{{INTERP}}'     = Escape-Html $interpretation
    '{{NEXT}}'       = $nextSteps
    '{{RAW}}'        = Escape-Html $joined
    '{{LOG}}'        = Escape-Html $logPath
}
$html = $template
foreach ($key in $replace.Keys) { $html = $html.Replace($key, [string]$replace[$key]) }
Set-Content -LiteralPath $reportPath -Value $html -Encoding utf8

Write-Host ''
Write-Host (Format-StateLine -State $after -Prefix 'AFTER')
Write-Host "Result: $(if ($success) { 'warning cleared' } else { 'still needs attention' })" -ForegroundColor $(if ($success) { 'Green' } else { 'Yellow' })
Write-Host "Report: $reportPath" -ForegroundColor Green
Write-Host "Log   : $logPath" -ForegroundColor Green

if (-not $NoRecheck -and (Test-Path -LiteralPath $checkScript)) {
    Write-Host 'Refreshing the main check report ...' -ForegroundColor Cyan
    try {
        & $checkScript -DriveLetter $DriveLetter -OutputDirectory $OutputDirectory
    } catch {
        Write-Warning "Refresh failed: $($_.Exception.Message)"
    }
}
