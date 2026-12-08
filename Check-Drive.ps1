<#
.SYNOPSIS
    Read-only file-system health check for a Windows drive.

.DESCRIPTION
    Runs "chkdsk <letter>:" WITHOUT fix switches, parses the output, writes a
    styled HTML report and a structured JSON result file. The JSON file is
    consumed by Fix-Drive.ps1 so you can review found problems and choose a
    repair action.

.PARAMETER DriveLetter
    Single drive letter to check. Default: D

.PARAMETER OutputDirectory
    Where the HTML report and JSON result are written. Default: .\out

.EXAMPLE
    .\Check-Drive.ps1 -DriveLetter D

.EXAMPLE
    .\Check-Drive.ps1 -DriveLetter D -OutputDirectory .\examples
#>
[CmdletBinding()]
param(
    [string]$DriveLetter = 'D',
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'out')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptVersion = '1.0.0'

function Escape-Html {
    param([AllowNull()][string]$Text)
    if ($null -eq $Text) { return '' }
    [System.Net.WebUtility]::HtmlEncode($Text)
}

function Format-Size {
    param([object]$Bytes)
    if ($null -eq $Bytes) { return 'n/a' }
    $value = [double]$Bytes
    if ($value -ge 1GB) { return '{0:N2} GB' -f ($value / 1GB) }
    if ($value -ge 1MB) { return '{0:N2} MB' -f ($value / 1MB) }
    return '{0:N0} bytes' -f $value
}

# ---------------------------------------------------------------------------
# 1. Resolve the drive and collect storage health information
# ---------------------------------------------------------------------------
$DriveLetter = ($DriveLetter -replace '[^A-Za-z]', '').ToUpperInvariant()
if ($DriveLetter.Length -ne 1) {
    throw "DriveLetter must be a single letter (for example: -DriveLetter D)."
}
$driveSpec = "${DriveLetter}:"

$volume  = Get-Volume  -DriveLetter $DriveLetter -ErrorAction SilentlyContinue
$psDrive = Get-PSDrive -Name $DriveLetter -PSProvider FileSystem -ErrorAction SilentlyContinue
if ($null -eq $volume -and $null -eq $psDrive) {
    throw "Drive ${driveSpec} was not found on this computer."
}

$healthStatus      = if ($volume) { [string]$volume.HealthStatus }      else { 'Unknown' }
$operationalStatus = if ($volume) { [string]$volume.OperationalStatus } else { 'Unknown' }
$fileSystem        = if ($volume) { [string]$volume.FileSystem }        else { 'Unknown' }
$label             = if ($volume) { [string]$volume.FileSystemLabel }   else { '' }
$driveType         = if ($volume) { [string]$volume.DriveType }         else { 'Unknown' }
$sizeBytes         = if ($volume) { [long]$volume.Size }                else { $null }
$freeBytes         = if ($volume) { [long]$volume.SizeRemaining }       else { $null }

# ---------------------------------------------------------------------------
# 2. Run CHKDSK in read-only mode and clean the progress noise
# ---------------------------------------------------------------------------
Write-Host "Checking ${driveSpec} (read-only) ..." -ForegroundColor Cyan
$rawOutput = @(& chkdsk.exe $driveSpec 2>&1 | ForEach-Object { $_.ToString() })
$exitCode  = $LASTEXITCODE

$cleanLines = @(
    ($rawOutput -join "`n") -split "`r|`n" |
        ForEach-Object { $_.TrimEnd() } |
        Where-Object { $_ -and ($_ -notmatch 'percent completed') }
)
$joinedOutput = $cleanLines -join "`n"

# ---------------------------------------------------------------------------
# 3. Parse detected problems into named issues with a recommended repair mode
# ---------------------------------------------------------------------------
$issueRules = @(
    @{ Key = 'BadSectors';      Pattern = 'bad sector';                                          Description = 'Bad sectors detected on the disk surface.';                   Fix = '/r' }
    @{ Key = 'UnreadableData';  Pattern = 'unreadable';                                           Description = 'Unreadable file or folder records.';                            Fix = '/r' }
    @{ Key = 'Corruption';      Pattern = 'corrupt';                                              Description = 'Corrupt file-system structures.';                               Fix = '/f' }
    @{ Key = 'Allocation';      Pattern = 'marked as allocated|lost file|orphan|errors? in (the )?(file|index|directory|chain)|bad chain|invalid chain|broken chain'; Description = 'Allocation errors (lost files, chains or free-space mismatch).'; Fix = '/f' }
    @{ Key = 'GeneralErrors';   Pattern = '(?i)errors? (were )?found|errors in|could not|unable to|failed|invalid'; Description = 'General CHKDSK errors were reported.';        Fix = '/f' }
)

$issues = @(
    foreach ($rule in $issueRules) {
        if ($joinedOutput -match $rule.Pattern) {
            $matchingLines = @($cleanLines | Where-Object { $_ -match $rule.Pattern })
            [pscustomobject][ordered]@{
                Key            = $rule.Key
                Description    = $rule.Description
                RecommendedFix = $rule.Fix
                Evidence       = $matchingLines
            }
        }
    }
)

$foundNoProblems = ($joinedOutput -match 'found no problems|no problems found|no further action is required')
$accessDenied    = ($joinedOutput -match '(?i)access is denied|access denied')
# An explicit "found no problems" result with exit code 0 wins over loose pattern matches.
if ($foundNoProblems -and $exitCode -eq 0) {
    $foundProblems = $false
} else {
    $foundProblems = (-not $foundNoProblems) -or ($issues.Count -gt 0)
}
$storageWarning  = ($healthStatus -ne 'Healthy') -or ($operationalStatus -ne 'OK')

# ---------------------------------------------------------------------------
# 4. Build the structured result (the "first program" output)
# ---------------------------------------------------------------------------
$result = [pscustomobject][ordered]@{
    SchemaVersion = $scriptVersion
    GeneratedAt   = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Drive = [pscustomobject][ordered]@{
        DriveLetter       = $DriveLetter
        Label             = $label
        FileSystem        = $fileSystem
        DriveType         = $driveType
        SizeBytes         = $sizeBytes
        FreeBytes         = $freeBytes
        HealthStatus      = $healthStatus
        OperationalStatus = $operationalStatus
    }
    Check = [pscustomobject][ordered]@{
        Command       = "chkdsk ${driveSpec}"
        ExitCode      = $exitCode
        FoundProblems = [bool]$foundProblems
        FoundNoProblems = [bool]$foundNoProblems
        AccessDeniedNotice  = [bool]$accessDenied
        StorageReportsIssue = [bool]$storageWarning
        Issues        = $issues
        CleanOutput   = $cleanLines
    }
}

# ---------------------------------------------------------------------------
# 5. Render the HTML report
# ---------------------------------------------------------------------------
if ($foundProblems) {
    $verdictClass = 'bad'
    $verdict = 'FILE SYSTEM PROBLEMS DETECTED'
} elseif ($storageWarning) {
    $verdictClass = 'warn'
    $verdict = 'CHKDSK CLEAN - STORAGE STATUS STILL REPORTS A WARNING'
} else {
    $verdictClass = 'ok'
    $verdict = 'NO FILE SYSTEM PROBLEMS FOUND'
}

$issueRows = if ($issues.Count -eq 0) {
    '<tr><td colspan="4" class="empty">No specific issue patterns were matched in the CHKDSK output.</td></tr>'
} else {
    ($issues | ForEach-Object {
        $evidence = ($_.Evidence -join '<br>')
        '<tr><td>{0}</td><td>{1}</td><td><code>{2}</code></td><td>{3}</td></tr>' -f `
            (Escape-Html $_.Key), (Escape-Html $_.Description), (Escape-Html $_.RecommendedFix), $evidence
    }) -join "`n"
}

$notices = @()
if ($storageWarning -and -not $foundProblems) {
    $notices += '<div class="notice"><strong>Note:</strong> Windows Storage reports "<em>{0}</em>" / "<em>{1}</em>" while the read-only CHKDSK scan found no errors. This usually means the volume is marked dirty. An elevated <code>chkdsk {2} /f</code> is normally needed to clear that flag.</div>' -f `
        (Escape-Html $healthStatus), (Escape-Html $operationalStatus), (Escape-Html $driveSpec)
} elseif ($storageWarning) {
    $notices += '<div class="notice"><strong>Note:</strong> Windows Storage also reports the volume as "<em>{0}</em>" / "<em>{1}</em>".</div>' -f `
        (Escape-Html $healthStatus), (Escape-Html $operationalStatus)
}
if ($accessDenied) {
    $notices += '<div class="notice"><strong>Note:</strong> CHKDSK printed "Access is denied". This is common in a non-elevated scan; use an elevated <code>/f</code> repair if you want to clear it.</div>'
}
$notice = $notices -join "`n"

$template = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Drive {{DRIVE}} - File System Check Report</title>
<style>
  :root { color-scheme: light; }
  * { box-sizing: border-box; }
  body { margin:0; padding:32px 20px; background:#f4f6f9; color:#1f2933;
         font:15px/1.55 "Segoe UI", Tahoma, Arial, sans-serif; }
  .wrap { max-width:1000px; margin:0 auto; }
  h1 { margin:0 0 4px; font-size:26px; }
  h2 { margin:28px 0 10px; font-size:18px; border-bottom:1px solid #dfe3e8; padding-bottom:6px; }
  .sub { color:#616e7c; margin-bottom:22px; }
  .card { background:#fff; border:1px solid #dfe3e8; border-radius:10px; padding:18px 22px;
          box-shadow:0 1px 3px rgba(0,0,0,.05); }
  .verdict { display:inline-block; padding:8px 14px; border-radius:6px; font-weight:700;
             letter-spacing:.03em; margin-bottom:18px; }
  .ok   { background:#e3f6e9; color:#176534; border:1px solid #a7dcb7; }
  .warn { background:#fff4d6; color:#8a5b00; border:1px solid #f0d38a; }
  .bad  { background:#fde8e8; color:#9b1c1c; border:1px solid #f3b3b3; }
  table { width:100%; border-collapse:collapse; font-size:14px; }
  th, td { text-align:left; padding:9px 10px; border-bottom:1px solid #e8ebef; vertical-align:top; }
  th { width:215px; color:#52606d; font-weight:600; }
  td.empty { color:#7b8794; font-style:italic; }
  .issues th { width:auto; }
  code { background:#eef1f5; padding:2px 5px; border-radius:4px; font-size:13px; }
  pre { background:#111827; color:#e5e7eb; padding:16px; border-radius:8px; overflow:auto;
        font:13px/1.5 Consolas, "Courier New", monospace; max-height:460px; white-space:pre-wrap; }
  .notice { background:#eef5ff; border-left:4px solid #3b82f6; padding:12px 16px;
            border-radius:0 6px 6px 0; margin:14px 0 0; }
  .steps { margin:0; padding-left:20px; }
  .steps li { margin:6px 0; }
  footer { margin-top:28px; color:#7b8794; font-size:12px; text-align:center; }
</style>
</head>
<body>
<div class="wrap">
  <h1>File System Check Report</h1>
  <div class="sub">Drive {{DRIVE}} &middot; generated {{GENERATED}}</div>

  <div class="verdict {{VERDICT_CLASS}}">{{VERDICT}}</div>
  {{NOTICE}}

  <div class="card">
    <h2 style="margin-top:0">Drive information</h2>
    <table>
      <tr><th>Drive letter</th><td>{{DRIVE}}</td></tr>
      <tr><th>Volume label</th><td>{{LABEL}}</td></tr>
      <tr><th>File system</th><td>{{FS}}</td></tr>
      <tr><th>Drive type</th><td>{{DRIVETYPE}}</td></tr>
      <tr><th>Capacity</th><td>{{SIZE}}</td></tr>
      <tr><th>Free space</th><td>{{FREE}}</td></tr>
      <tr><th>Health status</th><td>{{HEALTH}}</td></tr>
      <tr><th>Operational status</th><td>{{OPSTATUS}}</td></tr>
      <tr><th>CHKDSK exit code</th><td><code>{{EXITCODE}}</code></td></tr>
    </table>
  </div>

  <div class="card">
    <h2 style="margin-top:0">Detected issues</h2>
    <table class="issues">
      <tr><th>Issue</th><th>Meaning</th><th>Suggested fix</th><th>Evidence from CHKDSK</th></tr>
      {{ISSUE_ROWS}}
    </table>
  </div>

  <div class="card">
    <h2 style="margin-top:0">What to do next</h2>
    <ol class="steps">
      <li>Back up any important files before repairing.</li>
      <li>Run <code>.\Fix-Drive.ps1</code> - it reads this check's JSON result, shows the issues found and lets you choose a repair action.</li>
      <li>Repairs require an administrator account. For bad sectors choose the full <code>/r</code> option; for logical errors <code>/f</code> is enough.</li>
      <li>Re-run <code>.\Check-Drive.ps1</code> afterwards to verify the file system is clean.</li>
    </ol>
  </div>

  <h2>Raw CHKDSK output (progress lines removed)</h2>
  <div class="card"><pre>{{RAW}}</pre></div>

  <footer>Generated by Check-Drive.ps1 v{{VERSION}} &middot; read-only scan, no changes were made to the drive.</footer>
</div>
</body>
</html>
'@

$replacements = [ordered]@{
    '{{DRIVE}}'         = $driveSpec
    '{{GENERATED}}'     = Escape-Html $result.GeneratedAt
    '{{VERDICT_CLASS}}' = $verdictClass
    '{{VERDICT}}'       = Escape-Html $verdict
    '{{NOTICE}}'        = $notice
    '{{LABEL}}'         = Escape-Html $(if ($label) { $label } else { '(none)' })
    '{{FS}}'            = Escape-Html $fileSystem
    '{{DRIVETYPE}}'     = Escape-Html $driveType
    '{{SIZE}}'          = Escape-Html (Format-Size $sizeBytes)
    '{{FREE}}'          = Escape-Html (Format-Size $freeBytes)
    '{{HEALTH}}'        = Escape-Html $healthStatus
    '{{OPSTATUS}}'      = Escape-Html $operationalStatus
    '{{EXITCODE}}'      = Escape-Html ([string]$exitCode)
    '{{ISSUE_ROWS}}'    = $issueRows
    '{{RAW}}'           = Escape-Html $joinedOutput
    '{{VERSION}}'       = $scriptVersion
}
$html = $template
foreach ($key in $replacements.Keys) { $html = $html.Replace($key, [string]$replacements[$key]) }

# ---------------------------------------------------------------------------
# 6. Save report + JSON result
# ---------------------------------------------------------------------------
if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}
$reportPath = Join-Path $OutputDirectory "drive-${DriveLetter}-report.html"
$jsonPath   = Join-Path $OutputDirectory "drive-${DriveLetter}-result.json"

Set-Content -LiteralPath $reportPath -Value $html -Encoding utf8
$result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $jsonPath -Encoding utf8

Write-Host ''
Write-Host "Result : $(if ($foundProblems) { 'problems found' } elseif ($storageWarning) { 'CHKDSK clean but storage warning present' } else { 'clean' })" -ForegroundColor $(if ($foundProblems) { 'Red' } elseif ($storageWarning) { 'Yellow' } else { 'Green' })
Write-Host "HTML   : $reportPath" -ForegroundColor Green
Write-Host "JSON   : $jsonPath"   -ForegroundColor Green
Write-Host "Next   : .\Fix-Drive.ps1 -ResultPath `"$jsonPath`"" -ForegroundColor Cyan
