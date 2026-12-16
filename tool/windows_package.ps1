# §492: Windows "Bad Image" 0xc0e90002 is Smart App Control blocking an
# unsigned/unknown DLL (desktop_webview_window_plugin.dll in the report),
# not a wrong-architecture or corrupt bundle. This script proves the bundle
# is x64 PE before packaging and Authenticode-signs every EXE/DLL plus the
# installer when a code-signing certificate is configured in CI secrets:
#   WINDOWS_CODE_SIGNING_CERTIFICATE_BASE64 (PFX, base64)
#   WINDOWS_CODE_SIGNING_CERTIFICATE_PASSWORD
# Without them it still verifies architecture/integrity and warns loudly:
# unsigned builds can be blocked by Smart App Control (0xc0e90002) and the
# only user-side workaround is turning Smart App Control off.
# §494: Windows app is FluffyHoofs (exe, installer, portable folder/zip).
# §493: -Mode Portable zips the already verified/signed release bundle as
# FluffyHoofs-windows-portable.zip (top folder FluffyHoofs/, like the Linux
# tarball) so Windows also ships a no-install portable build next to the
# InnoSetup installer. Run it after -Mode Bundle so the zip carries the
# signed binaries, never a pre-signing copy.
param(
  [Parameter(Mandatory=$true)][ValidateSet('Bundle','Installer','Portable')][string]$Mode
)
$ErrorActionPreference = 'Stop'

function Get-PeMachine([string]$Path) {
  $bytes = [IO.File]::ReadAllBytes($Path)
  if ($bytes.Length -lt 64 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
    throw "Not a PE file: $Path"
  }
  $pe = [BitConverter]::ToInt32($bytes, 0x3C)
  if ($pe -lt 0 -or $pe + 6 -gt $bytes.Length -or
      $bytes[$pe] -ne 0x50 -or $bytes[$pe+1] -ne 0x45) {
    throw "Missing PE header: $Path"
  }
  return [BitConverter]::ToUInt16($bytes, $pe + 4)
}

function Assert-X64([IO.FileInfo[]]$Files) {
  foreach ($file in $Files) {
    if ($file.Length -eq 0) { throw "Empty binary: $($file.FullName)" }
    $machine = Get-PeMachine $file.FullName
    if ($machine -ne 0x8664) {
      throw ("Wrong architecture 0x{0:X4} (expected x64 0x8664): {1}" -f $machine, $file.FullName)
    }
  }
}

function Find-SignTool {
  $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $roots = @("${env:ProgramFiles(x86)}\Windows Kits\10\bin", "$env:ProgramFiles\Windows Kits\10\bin")
  foreach ($root in $roots) {
    if (Test-Path $root) {
      $found = Get-ChildItem $root -Recurse -Filter signtool.exe -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\signtool\.exe$' } |
        Sort-Object FullName -Descending | Select-Object -First 1
      if ($found) { return $found.FullName }
    }
  }
  throw 'signtool.exe not found (Windows SDK required for code signing)'
}

function Invoke-Signing([IO.FileInfo[]]$Files) {
  $certB64 = $env:WINDOWS_CODE_SIGNING_CERTIFICATE_BASE64
  $certPassword = $env:WINDOWS_CODE_SIGNING_CERTIFICATE_PASSWORD
  if ([string]::IsNullOrWhiteSpace($certB64) -and [string]::IsNullOrWhiteSpace($certPassword)) {
    $unsigned = @($Files | Where-Object {
      (Get-AuthenticodeSignature $_.FullName).Status -ne 'Valid'
    })
    Write-Host "::warning title=Windows build unsigned::No WINDOWS_CODE_SIGNING_CERTIFICATE_BASE64/PASSWORD secrets configured; $($unsigned.Count) of $($Files.Count) binaries are unsigned. Smart App Control may block them with Bad Image 0xc0e90002. Configure an Authenticode code-signing certificate to fix this properly."
    $unsigned | ForEach-Object { Write-Host "  unsigned: $($_.Name)" }
    return
  }
  if ([string]::IsNullOrWhiteSpace($certB64) -or [string]::IsNullOrWhiteSpace($certPassword)) {
    throw 'Both WINDOWS_CODE_SIGNING_CERTIFICATE_BASE64 and WINDOWS_CODE_SIGNING_CERTIFICATE_PASSWORD must be set'
  }
  $signtool = Find-SignTool
  $pfx = Join-Path $env:RUNNER_TEMP 'windows-code-signing.pfx'
  try {
    [IO.File]::WriteAllBytes($pfx, [Convert]::FromBase64String($certB64))
    foreach ($file in $Files) {
      & $signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 /f $pfx /p $certPassword $file.FullName
      if ($LASTEXITCODE -ne 0) { throw "signtool sign failed: $($file.FullName)" }
      & $signtool verify /pa /q $file.FullName
      if ($LASTEXITCODE -ne 0) { throw "signtool verify failed: $($file.FullName)" }
    }
    Write-Host "Signed and verified $($Files.Count) binaries."
  } finally {
    Remove-Item $pfx -Force -ErrorAction SilentlyContinue
  }
}

if ($Mode -eq 'Portable') {
  $bundle = 'build/windows/x64/runner/Release'
  if (-not (Test-Path $bundle)) { throw "Windows release bundle not found: $bundle" }
  foreach ($required in 'FluffyHoofs.exe', 'desktop_webview_window_plugin.dll', 'flutter_windows.dll') {
    if (-not (Test-Path (Join-Path $bundle $required))) {
      throw "Required file missing from bundle: $required"
    }
  }
  $zip = Join-Path $PWD 'FluffyHoofs-windows-portable.zip'
  $staging = Join-Path $PWD 'portable-staging'
  try {
    if (Test-Path $staging) { Remove-Item $staging -Recurse -Force }
    New-Item -ItemType Directory -Path (Join-Path $staging 'FluffyHoofs') | Out-Null
    Copy-Item (Join-Path $bundle '*') (Join-Path $staging 'FluffyHoofs') -Recurse -Force
    if (Test-Path $zip) { Remove-Item $zip -Force }
    Compress-Archive -Path (Join-Path $staging 'FluffyHoofs') -DestinationPath $zip -CompressionLevel Optimal
  } finally {
    Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue
  }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $archive = [IO.Compression.ZipFile]::OpenRead($zip)
  try {
    $entries = @($archive.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
  } finally { $archive.Dispose() }
  foreach ($required in 'FluffyHoofs/FluffyHoofs.exe', 'FluffyHoofs/desktop_webview_window_plugin.dll') {
    if ($entries -notcontains $required) { throw "Portable zip missing entry: $required" }
  }
  Write-Host "Portable zip ready: $zip ($($entries.Count) entries, top folder FluffyHoofs/)."
} elseif ($Mode -eq 'Bundle') {
  $bundle = 'build/windows/x64/runner/Release'
  if (-not (Test-Path $bundle)) { throw "Windows release bundle not found: $bundle" }
  $required = Join-Path $bundle 'desktop_webview_window_plugin.dll'
  if (-not (Test-Path $required)) { throw "Required plugin DLL missing from bundle: $required" }
  $files = @(Get-ChildItem $bundle -Recurse -Include *.exe, *.dll -File)
  if ($files.Count -eq 0) { throw "No EXE/DLL files in $bundle" }
  Assert-X64 $files
  Write-Host "Verified $($files.Count) x64 PE binaries in $bundle (including desktop_webview_window_plugin.dll)."
  Invoke-Signing $files
} else {
  $installers = @(Get-ChildItem dist -Recurse -Filter *.exe -File -ErrorAction SilentlyContinue)
  if ($installers.Count -ne 1) { throw "Expected exactly one installer EXE under dist, found $($installers.Count)" }
  Assert-X64 $installers
  Invoke-Signing $installers
}
