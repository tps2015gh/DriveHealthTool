<#
.SYNOPSIS
    Interactive repair tool that uses the result produced by Check-Drive.ps1.

.DESCRIPTION
    Reads drive-*-result.json, shows the file-system problems found by the
    read-only check, and lets you choose the repair action:

      1) Quick fix          -> chkdsk <letter>: /f
      2) Full fix + bad sectors -> chkdsk <letter>: /r  (implies /f)
      3) Re-run the read-only check and refresh the HTML report
      4) Exit without changes

    Repairing requires administrator rights. The script can relaunch itself
    elevated for you. It never runs a repair without an explicit confirmation.

.PARAMETER ResultPath
    JSON file created by Check-Drive.ps1. Defaults to the single result file in
    .\out (or .\out\drive-D-result.json).

.PARAMETER DriveLetter
    Optional drive letter; used to find/create the result file.

.PARAMETER FixMode
    'F' or 'R'. Skips the interactive menu (used internally when elevating).

.PARAMETER Choice
    Pre-answers the menu with 1, 2, 3 or 4 (useful for automation/testing).

.PARAMETER AutoConfirm
    Skip the YES confirmation (used internally when elevating).

.PARAMETER NoRecheck
    Do not re-run Check-Drive.ps1 after the repair.

.EXAMPLE
    .\Fix-Drive.ps1

.EXAMPLE
    .\Fix-Drive.ps1 -DriveLetter D -FixMode R
#>
[CmdletBinding()]
param(
    [string]$ResultPath = '',
    [string]$DriveLetter = '',
    [ValidateSet('', 'F', 'R')][string]$FixMode = '',
    [ValidateSet('', '1', '2', '3', '4')][string]$Choice = '',
    [switch]$AutoConfirm,
    [switch]$NoRecheck,
    [switch]$SkipElevate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptPath = if ($PSCommandPath) { $PSCommandPath } else { [string]$MyInvocation.MyCommand.Path }
$scriptDir  = Split-Path -Path $scriptPath -Parent
$checkScript = Join-Path $scriptDir 'Check-Drive.ps1'
$outDir = Join-Path $scriptDir 'out'

if (-not (Test-Path -LiteralPath $checkScript)) {
    throw "Check-Drive.ps1 was not found next to this script ($checkScript)."
}

# ---------------------------------------------------------------------------
# 1. Locate / generate the result file from the first program
# ---------------------------------------------------------------------------
if (-not $ResultPath) {
    if ($DriveLetter) {
        $ResultPath = Join-Path $outDir "drive-$($DriveLetter.ToUpperInvariant())-result.json"
    } else {
        $found = @(Get-ChildItem -Path $outDir -Filter 'drive-*-result.json' -ErrorAction SilentlyContinue)
        if ($found.Count -eq 1)        { $ResultPath = $found[0].FullName }
        elseif ($found.Count -gt 1)    { throw "Several result files exist in $outDir. Use -ResultPath or -DriveLetter." }
        else                           { $ResultPath = Join-Path $outDir 'drive-D-result.json' }
    }
}

function Read-Result {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        $inferred = if ($Path -match 'drive-([A-Za-z])-result\.json') { $Matches[1].ToUpperInvariant() } else { '' }
        $letter = if ($DriveLetter) { $DriveLetter.ToUpperInvariant() } else { $inferred }
        if (-not $letter) {
            throw "No result file at '$Path'. Run .\Check-Drive.ps1 -DriveLetter <letter> first."
        }
        Write-Warning "No result file at '$Path'. Running a fresh read-only check on ${letter}: ..."
        & $checkScript -DriveLetter $letter -OutputDirectory (Split-Path -Path $Path -Parent)
        if (-not (Test-Path -LiteralPath $Path)) { throw "Check did not produce '$Path'." }
    }
    Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json
}

# ---------------------------------------------------------------------------
# 2. Show the detected problems and let the user choose a repair action
# ---------------------------------------------------------------------------
$result = Read-Result -Path $ResultPath

while (-not $FixMode) {
    $letter    = ([string]$result.Drive.DriveLetter).ToUpperInvariant()
    $fileSys   = [string]$result.Drive.FileSystem
    $label     = [string]$result.Drive.Label
    $health    = [string]$result.Drive.HealthStatus
    $opStatus  = [string]$result.Drive.OperationalStatus
    $check     = $result.Check
    $issues    = @($check.Issues)

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host " Drive ${letter}:  $label  [$fileSys]" -ForegroundColor White
    Write-Host " Storage health : $health / $opStatus" -ForegroundColor $(if ($health -eq 'Healthy') { 'Green' } else { 'Yellow' })
    Write-Host '------------------------------------------------------------' -ForegroundColor DarkCyan
    if ($check.FoundProblems) {
        Write-Host " Problems reported by the read-only check: $($issues.Count)" -ForegroundColor Red
        $i = 1
        foreach ($issue in $issues) {
            Write-Host ("  {0}. [{1}] {2}  (suggested: {3})" -f $i, $issue.Key, $issue.Description, $issue.RecommendedFix) -ForegroundColor Yellow
            $i++
        }
    } else {
        Write-Host ' Read-only CHKDSK found no file-system errors.' -ForegroundColor Green
    }
    if ($check.StorageReportsIssue) {
        Write-Host ' Windows Storage still marks this volume as needing attention.' -ForegroundColor Yellow
    }
    if ($check.AccessDeniedNotice) {
        Write-Host ' Note: CHKDSK printed "Access is denied" (common without elevation).' -ForegroundColor Yellow
    }
    Write-Host '============================================================' -ForegroundColor DarkCyan
    Write-Host '  1) Quick fix          - chkdsk /f  (logical file-system errors)'
    Write-Host '  2) Full fix + sectors - chkdsk /r  (also scans for/recovers bad sectors; slower)'
    Write-Host '  3) Re-run the read-only check and refresh the HTML report'
    Write-Host '  4) Exit without changing anything'
    Write-Host ''

    $selected = if ($Choice) { $Choice } else { Read-Host 'Choose an option [1-4]' }
    $Choice = ''   # only pre-answer the first menu pass
    switch ($selected.Trim()) {
        '1' { $FixMode = 'F' }
        '2' { $FixMode = 'R' }
        '3' {
            & $checkScript -DriveLetter $letter -OutputDirectory (Split-Path -Path $ResultPath -Parent)
            $result = Read-Result -Path $ResultPath
            continue
        }
        '4' { Write-Host 'No changes made.'; exit 0 }
        default { Write-Warning 'Please enter 1, 2, 3 or 4.'; continue }
    }
}

# ---------------------------------------------------------------------------
# 3. Confirm, then elevate if required
# ---------------------------------------------------------------------------
$letter = ([string]$result.Drive.DriveLetter).ToUpperInvariant()
if (-not $letter) { $letter = 'D' }
$driveSpec = "${letter}:"
$switch    = if ($FixMode -eq 'R') { '/r' } else { '/f' }
$isAdmin   = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
                 [Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Host ''
Write-Warning 'Back up important files before repairing. A repair may dismount the volume or move data.'
if ($FixMode -eq 'R') { Write-Warning '/r scans every sector and can take a long time on a large drive.' }

if (-not $AutoConfirm) {
    $answer = Read-Host "Type YES to run: chkdsk ${driveSpec} ${switch}"
    if ($answer -ne 'YES') { Write-Host 'Cancelled. No changes made.'; exit 0 }
}

if (-not $isAdmin) {
    if ($SkipElevate) { throw "Administrator rights are required to repair ${driveSpec}. Run PowerShell as Administrator." }
    Write-Host 'Restarting with administrator rights (UAC prompt may appear) ...' -ForegroundColor Cyan
    $argList = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$scriptPath`"",
        '-ResultPath', "`"$ResultPath`"", '-FixMode', $FixMode,
        '-AutoConfirm', '-SkipElevate'
    )
    if ($NoRecheck) { $argList += '-NoRecheck' }
    Start-Process -FilePath (Get-Command powershell.exe -ErrorAction Stop).Source -ArgumentList $argList -Verb RunAs -Wait
    Write-Host 'Elevated repair process finished. Run Check-Drive.ps1 again to refresh the HTML report.' -ForegroundColor Cyan
    exit 0
}

# ---------------------------------------------------------------------------
# 4. Run the chosen repair
# ---------------------------------------------------------------------------
Write-Host "Running chkdsk ${driveSpec} ${switch} ..." -ForegroundColor Cyan
$repairLines = @(& chkdsk.exe $driveSpec $switch 2>&1 | ForEach-Object { $_.ToString() })
$exitCode = $LASTEXITCODE

$cleanRepair = @(
    ($repairLines -join "`n") -split "`r|`n" |
        ForEach-Object { $_.TrimEnd() } |
        Where-Object { $_ -and ($_ -notmatch 'percent completed') }
)

$interpretation = switch ($exitCode) {
    0 { 'No errors were found.' }
    1 { 'Errors were found and corrected.' }
    2 { 'Errors were found but could not all be corrected; the volume may need to be dismounted or restarted.' }
    3 { 'CHKDSK could not complete the check. Run PowerShell as Administrator and try again.' }
    default { "Unexpected CHKDSK exit code: $exitCode." }
}

$logDir = Split-Path -Path $ResultPath -Parent
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logPath = Join-Path $logDir "drive-${letter}-fix-$(Get-Date -Format 'yyyyMMdd-HHmmss').txt"
$logLines = @(
    "Repair log - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    "Command       : chkdsk ${driveSpec} ${switch}"
    "Exit code     : $exitCode"
    "Interpretation: $interpretation"
    ''
    '--- CHKDSK output ---'
) + $cleanRepair
Set-Content -LiteralPath $logPath -Value $logLines -Encoding utf8

Write-Host ''
Write-Host "Exit code: $exitCode - $interpretation" -ForegroundColor $(if ($exitCode -le 1) { 'Green' } else { 'Yellow' })
Write-Host "Repair log: $logPath" -ForegroundColor Green

if (-not $NoRecheck) {
    Write-Host 'Verifying with a fresh read-only check ...' -ForegroundColor Cyan
    try {
        & $checkScript -DriveLetter $letter -OutputDirectory $logDir
    } catch {
        Write-Warning "Verification check failed: $($_.Exception.Message)"
    }
}

Write-Host 'Done.' -ForegroundColor Cyan
