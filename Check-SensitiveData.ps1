<#
.SYNOPSIS
    Scans the repository for sensitive data before committing or uploading.

.DESCRIPTION
    Checks tracked files for real volume labels, serial numbers, volume GUIDs,
    user profile paths, cloud/API tokens and private key headers. Placeholder
    values such as SAMPLE-VOLUME, XXXX-XXXX and YYYY-MM-DD are allowed.

    Exit code 0 = clean, 1 = findings (do not upload).

.EXAMPLE
    .\Check-SensitiveData.ps1
#>
[CmdletBinding()]
param([string]$Path = (Split-Path -Parent $PSCommandPath))

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Patterns are generic on purpose - no real identifier is stored in this repo.
$rules = @(
    @{ Name = 'Real volume serial number'; Regex = '(?i)Volume Serial Number is\s+[0-9A-F]{4}-[0-9A-F]{4}' }
    @{ Name = 'Volume GUID / UniqueId';    Regex = '(?i)Volume\{[0-9a-f-]{36}\}' }
    @{ Name = 'Generic GUID';              Regex = '(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b' }
    @{ Name = 'Windows user profile path'; Regex = '(?i)[A-Z]:\\Users\\[^\\"''\r\n]+' }
    @{ Name = 'Hard-coded workspace path'; Regex = '(?i)[A-Z]:\\temp\\' }
    @{ Name = 'Real drive label in JSON';  Regex = '"Label"\s*:\s*"(?!SAMPLE-VOLUME|\(none\)|")[^"]+' }
    @{ Name = 'Real timestamp in JSON';    Regex = '"GeneratedAt"\s*:\s*"(?!YYYY-MM-DD)[0-9]{2,4}-[0-9]{2}-' }
    @{ Name = 'GitHub token';              Regex = '(ghp_|github_pat_|gho_|ghs_|ghr_)[A-Za-z0-9_]{20,}' }
    @{ Name = 'AWS access key';            Regex = '\bAKIA[0-9A-Z]{16}\b' }
    @{ Name = 'Private key header';        Regex = '-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----' }
)

# These files describe the checks and intentionally contain pattern text.
$selfFiles = @('Check-SensitiveData.ps1', 'SECURITY.md', 'pre-commit')

$files = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Force |
    Where-Object {
        $_.FullName -notmatch '[\\/]\.git[\\/]' -and
        $_.FullName -notmatch '[\\/]out[\\/]' -and
        $_.Extension -notin @('.zip', '.png', '.jpg', '.jpeg', '.gif', '.pdf', '.exe', '.dll')
    })

$findings = @()
foreach ($file in $files) {
    if ($selfFiles -contains $file.Name) { continue }
    foreach ($rule in $rules) {
        $matches = @(Select-String -LiteralPath $file.FullName -Pattern $rule.Regex -AllMatches -ErrorAction SilentlyContinue)
        foreach ($m in $matches) {
            $findings += [pscustomobject]@{
                File   = $file.FullName.Substring($Path.Length + 1)
                Line   = $m.LineNumber
                Rule   = $rule.Name
                Value  = $m.Line.Trim()
            }
        }
    }
}

if ($findings.Count -gt 0) {
    Write-Host 'SENSITIVE DATA FOUND - DO NOT UPLOAD:' -ForegroundColor Red
    $findings | Format-Table -AutoSize -Wrap
    exit 1
}

Write-Host "Clean: $($files.Count) files scanned, no sensitive data found." -ForegroundColor Green
exit 0
