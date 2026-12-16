#Requires -Version 7
<#
.SYNOPSIS
  Raw-write an ISO to one USB disk (like dd), optionally backing the stick up first, then verify by read-back.
.DESCRIPTION
  Run from an ELEVATED PowerShell 7 on the Windows workstation the stick is plugged into. It refuses unless
  the disk number, serial, byte size and BusType USB all match and the disk is neither the boot nor the system
  disk. With -BackupImage it copies the whole stick first and stops before any write if that copy is short.
  It then clears the disk (Clear-Disk drops both GPT copies), writes the ISO in 4 MiB chunks and compares the
  read-back sha256 of the ISO length with -IsoSha256. Get the identifiers first, non-elevated:
    Get-Disk | Format-Table Number, FriendlyName, BusType, Size, SerialNumber, IsBoot, IsSystem
  Used on 2026-12-16 (see USB-STICK.md). Destructive: everything on the stick is erased.
.EXAMPLE
  .\write-usb-windows.ps1 -DiskNumber 1 -Serial 0123abcd -SizeBytes 30765219840 `
    -Iso C:\stage\ubuntu-autoinstall-2604-<sha7>.iso -IsoSha256 <64-hex> -BackupImage C:\stage\old-stick.img
#>
param(
  [Parameter(Mandatory)][int]$DiskNumber,
  [Parameter(Mandatory)][string]$Serial,
  [Parameter(Mandatory)][int64]$SizeBytes,
  [Parameter(Mandatory)][string]$Iso,
  [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$IsoSha256,
  [string]$BackupImage
)
$ErrorActionPreference = 'Stop'
$d = Get-Disk -Number $DiskNumber
if ($d.SerialNumber -ne $Serial -or [int64]$d.Size -ne $SizeBytes -or $d.BusType -ne 'USB' -or $d.IsBoot -or $d.IsSystem) {
  'IDENTITY MISMATCH: nothing read or written'; exit 10 }
$dev = "\\.\PhysicalDrive$DiskNumber"
$buf = New-Object byte[] (4MB)
# [Math]::Min on an Int32 and an Int64 picks the Int32 overload and throws above 2 GiB: keep both Int64.
$B = [int64]$buf.Length
function Read-Full($s, [byte[]]$b, [int]$want) {
  $got = 0; while ($got -lt $want) { $r = $s.Read($b, $got, $want - $got); if ($r -le 0) { break }; $got += $r }; return $got }
$sw = [Diagnostics.Stopwatch]::StartNew()
if ($BackupImage) {
  $in  = [IO.FileStream]::new($dev, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite, 1)
  $out = [IO.FileStream]::new($BackupImage, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 1)
  $total = [int64]0
  try { while ($total -lt $SizeBytes) { $want = [int][Math]::Min($B, $SizeBytes - $total); $r = Read-Full $in $buf $want
          if ($r -le 0) { break }; $out.Write($buf, 0, $r); $total += $r } } finally { $out.Close(); $in.Close() }
  "backup: $total of $SizeBytes bytes in $([int]$sw.Elapsed.TotalSeconds)s"
  if ($total -ne $SizeBytes -or (Get-Item $BackupImage).Length -ne $SizeBytes) { 'BACKUP SHORT: stick NOT touched'; exit 11 }
}
# No Set-Disk -IsOffline: Windows refuses it for removable media, and a cleared disk has no volumes to lock.
Clear-Disk -Number $DiskNumber -RemoveData -RemoveOEM -Confirm:$false
$src = [IO.FileStream]::new($Iso, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read, 1); $isoLen = [int64]$src.Length
$dst = [IO.FileStream]::new($dev, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite, 1)
$w = [int64]0; $sw.Restart()
try { while ($w -lt $isoLen) { $want = [int][Math]::Min($B, $isoLen - $w); $r = Read-Full $src $buf $want
        if ($r -ne $want) { throw "short ISO read at $w" }; $dst.Write($buf, 0, $r); $w += $r }; $dst.Flush() } finally { $dst.Close(); $src.Close() }
"write: $w of $isoLen bytes in $([int]$sw.Elapsed.TotalSeconds)s"
$h = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
$rd = [IO.FileStream]::new($dev, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite, 1)
$left = $isoLen
try { while ($left -gt 0) { $want = [int][Math]::Min($B, $left); $r = Read-Full $rd $buf $want; if ($r -le 0) { break }
        $h.AppendData($buf, 0, $r); $left -= $r } } finally { $rd.Close() }
$got = ([BitConverter]::ToString($h.GetHashAndReset()) -replace '-', '').ToLower()
"readback sha256: $got"
if ($got -ne $IsoSha256) { 'READBACK MISMATCH'; exit 13 }
'OK: stick written and verified (if Windows offers to format the stick now, cancel)'
