# Builds the Microsoft Store package (build\Heatpaper-store.msix) for upload in Partner Center.
# The three values are on Partner Center → your app → Product management → Product identity.
#
#   powershell -ExecutionPolicy Bypass -File tools\msstore.ps1 -IdentityName "12345Name.Heatpaper" `
#     -Publisher "CN=XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX" -PublisherDisplayName "Your name"
#
# The Store signs the package, so no certificate is needed. The version comes from msix_config in pubspec.yaml.
param(
  [Parameter(Mandatory)] [string] $IdentityName,
  [Parameter(Mandatory)] [string] $Publisher,
  [Parameter(Mandatory)] [string] $PublisherDisplayName
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)

flutter build windows --release --dart-define=STORE=msstore
if ($LASTEXITCODE) { throw 'flutter build failed' }

# msix writes AppxManifest.xml and the logos; its bundled makeappx fails on some PCs, so packing is done below.
dart run msix:create --identity-name $IdentityName --publisher $Publisher --publisher-display-name $PublisherDisplayName
$release = 'build\windows\x64\runner\Release'
if (-not (Test-Path "$release\AppxManifest.xml")) { throw 'msix did not write the manifest' }

$makeappx = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin' -Recurse -Filter makeappx.exe |
  Where-Object FullName -like '*\x64\*' | Sort-Object FullName -Descending | Select-Object -First 1
if (-not $makeappx) { throw 'makeappx.exe not found: install the Windows SDK' }
Remove-Item "$release\*.msix" -ErrorAction SilentlyContinue
& $makeappx.FullName pack /o /d $release /p build\Heatpaper-store.msix
if ($LASTEXITCODE) { throw 'makeappx failed' }
# Leave the normal build folder as it was, so the regular installer doesn't pick these up.
Remove-Item "$release\AppxManifest.xml", "$release\resources*.pri", "$release\Images" -Recurse -ErrorAction SilentlyContinue
Write-Host "Ready: build\Heatpaper-store.msix  (upload it in Partner Center → Packages)"
