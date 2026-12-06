<#
  Backs up the Heatpaper signing key (C:\Users\<you>\.heatpaper) as one password-protected file.

    powershell -ExecutionPolicy Bypass -File tools\backup_key.ps1
        asks for a password (twice) and writes OneDrive\Heatpaper backup\heatpaper-signing-key.hpbackup

    powershell -ExecutionPolicy Bypass -File tools\backup_key.ps1 -Restore
        asks for the password and puts the key folder back (refuses to overwrite an existing one)

  The file is AES-256 encrypted with a key derived from your password (PBKDF2-SHA256, 300,000 rounds)
  and checked with HMAC-SHA256, so a wrong password or a damaged file is reported, never half-restored.
  Without the password the backup is useless, so keep the password somewhere safe too
  (a password manager, or written down at home). Nobody can recover it for you.
#>
param(
  [switch]$Restore,
  [string]$Source = (Join-Path $env:USERPROFILE '.heatpaper'),
  [string]$Backup = (Join-Path $(if ($env:OneDrive) { $env:OneDrive } else { Join-Path $env:USERPROFILE 'Documents' }) 'Heatpaper backup\heatpaper-signing-key.hpbackup'),
  [Security.SecureString]$Password  # for testing; normally you are asked
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Security

$Magic = [Text.Encoding]::ASCII.GetBytes('HPKEY1')
$Rounds = 300000

function Get-Plain([Security.SecureString]$s) {
  $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}

function Get-Keys([string]$pw, [byte[]]$salt) {
  $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($pw, $salt, $Rounds, [Security.Cryptography.HashAlgorithmName]::SHA256)
  $bytes = $kdf.GetBytes(64); $kdf.Dispose()
  @{ Enc = $bytes[0..31]; Mac = $bytes[32..63] }
}

function Test-Equal([byte[]]$a, [byte[]]$b) {
  if ($a.Length -ne $b.Length) { return $false }
  $d = 0; for ($i = 0; $i -lt $a.Length; $i++) { $d = $d -bor ($a[$i] -bxor $b[$i]) }; $d -eq 0
}

if (-not $Restore) {
  if (-not (Test-Path $Source)) { throw "Key folder not found: $Source" }
  if (-not $Password) {
    $Password = Read-Host 'Choose a backup password (12+ characters)' -AsSecureString
    $again = Read-Host 'Type it again' -AsSecureString
    if ((Get-Plain $Password) -cne (Get-Plain $again)) { throw 'The passwords did not match. Nothing was written.' }
  }
  $pw = Get-Plain $Password
  if ($pw.Length -lt 12) { throw 'Please use at least 12 characters. Nothing was written.' }

  # Zip the folder in memory (nothing unencrypted touches the disk or OneDrive).
  $zipMem = New-Object IO.MemoryStream
  $zip = New-Object IO.Compression.ZipArchive($zipMem, [IO.Compression.ZipArchiveMode]::Create, $true)
  foreach ($f in Get-ChildItem $Source -File -Recurse) {
    $rel = $f.FullName.Substring($Source.TrimEnd('\').Length + 1)
    $e = $zip.CreateEntry($rel); $w = $e.Open(); $b = [IO.File]::ReadAllBytes($f.FullName); $w.Write($b, 0, $b.Length); $w.Dispose()
  }
  $zip.Dispose(); $plain = $zipMem.ToArray()

  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  $salt = New-Object byte[] 16; $iv = New-Object byte[] 16; $rng.GetBytes($salt); $rng.GetBytes($iv)
  $k = Get-Keys $pw $salt
  $aes = [Security.Cryptography.Aes]::Create(); $aes.Key = [byte[]]$k.Enc; $aes.IV = $iv
  $cipher = $aes.CreateEncryptor().TransformFinalBlock($plain, 0, $plain.Length); $aes.Dispose()
  $body = $Magic + $salt + $iv + $cipher
  $mac = (New-Object Security.Cryptography.HMACSHA256(,[byte[]]$k.Mac)).ComputeHash($body)

  New-Item -ItemType Directory -Force (Split-Path $Backup) | Out-Null
  [IO.File]::WriteAllBytes($Backup, $body + $mac)
  Write-Host "Backed up $((Get-ChildItem $Source -File -Recurse).Count) files to:"
  Write-Host "  $Backup"
  Write-Host 'Keep your password safe: without it this backup cannot be opened.'
} else {
  if (-not (Test-Path $Backup)) { throw "Backup not found: $Backup" }
  if ((Test-Path $Source) -and (Get-ChildItem $Source -Force | Select-Object -First 1)) { throw "$Source already exists and is not empty. Move it away first; nothing was changed." }
  if (-not $Password) { $Password = Read-Host 'Backup password' -AsSecureString }
  $all = [IO.File]::ReadAllBytes($Backup)
  if ($all.Length -lt 6 + 16 + 16 + 32 -or -not (Test-Equal $all[0..5] $Magic)) { throw 'This is not a Heatpaper key backup.' }
  $body = $all[0..($all.Length - 33)]; $mac = $all[($all.Length - 32)..($all.Length - 1)]
  $salt = $all[6..21]; $iv = $all[22..37]; $cipher = $all[38..($all.Length - 33)]
  $k = Get-Keys (Get-Plain $Password) ([byte[]]$salt)
  $check = (New-Object Security.Cryptography.HMACSHA256(,[byte[]]$k.Mac)).ComputeHash([byte[]]$body)
  if (-not (Test-Equal $check $mac)) { throw 'Wrong password, or the backup file is damaged. Nothing was changed.' }
  $aes = [Security.Cryptography.Aes]::Create(); $aes.Key = [byte[]]$k.Enc; $aes.IV = [byte[]]$iv
  $plain = $aes.CreateDecryptor().TransformFinalBlock([byte[]]$cipher, 0, $cipher.Length); $aes.Dispose()
  $zip = New-Object IO.Compression.ZipArchive((New-Object IO.MemoryStream(,$plain)), [IO.Compression.ZipArchiveMode]::Read)
  New-Item -ItemType Directory -Force $Source | Out-Null
  foreach ($e in $zip.Entries) {
    $dest = Join-Path $Source $e.FullName; New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    $r = $e.Open(); $out = [IO.File]::Create($dest); $r.CopyTo($out); $out.Dispose(); $r.Dispose()
  }
  Write-Host "Restored $($zip.Entries.Count) files to $Source"
}
