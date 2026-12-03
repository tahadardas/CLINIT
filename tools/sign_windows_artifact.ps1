param(
  [Parameter(Mandatory = $true, Position = 0)]
  [string] $ArtifactPath,
  [Parameter(Mandatory = $true, Position = 1)]
  [string] $Description
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($env:CLINIT_WINDOWS_PFX_PATH) -or
    [string]::IsNullOrWhiteSpace($env:CLINIT_WINDOWS_PFX_PASSWORD)) {
  throw 'External Windows signing credentials are required.'
}

$resolvedArtifact = (Resolve-Path -LiteralPath $ArtifactPath).Path
$resolvedCertificate = (Resolve-Path -LiteralPath $env:CLINIT_WINDOWS_PFX_PATH).Path
$signTool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin" -Recurse -Filter signtool.exe |
  Where-Object FullName -Match '\\x64\\signtool\.exe$' |
  Sort-Object FullName -Descending |
  Select-Object -First 1

if ($null -eq $signTool) { throw 'signtool.exe was not found.' }

& $signTool.FullName sign `
  /fd SHA256 `
  /td SHA256 `
  /tr http://timestamp.digicert.com `
  /d $Description `
  /f $resolvedCertificate `
  /p $env:CLINIT_WINDOWS_PFX_PASSWORD `
  $resolvedArtifact
if ($LASTEXITCODE -ne 0) { throw "Authenticode signing failed for $resolvedArtifact" }

$signature = Get-AuthenticodeSignature -LiteralPath $resolvedArtifact
if ($signature.Status -ne 'Valid') {
  throw "Invalid Authenticode signature for ${resolvedArtifact}: $($signature.Status)"
}

Write-Host "PASS: Authenticode signature is valid for $resolvedArtifact"

