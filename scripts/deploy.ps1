param(
  [string]$WindowerRoot = 'C:\Windower',
  [switch]$Watch
)

$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '..\addon\AutoGear'
$src = (Resolve-Path $src).Path
$dst = Join-Path $WindowerRoot 'addons\AutoGear'

function Sync-Once {
  if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Force $dst | Out-Null }
  Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
  Write-Output "deployed $src -> $dst"
}

Sync-Once

if ($Watch) {
  $fsw = New-Object System.IO.FileSystemWatcher $src, '*.*'
  $fsw.IncludeSubdirectories = $true
  $fsw.EnableRaisingEvents = $true
  Write-Output "watching $src ... ctrl+c to stop"
  Register-ObjectEvent $fsw 'Changed' -Action { Sync-Once } | Out-Null
  Register-ObjectEvent $fsw 'Created' -Action { Sync-Once } | Out-Null
  Register-ObjectEvent $fsw 'Renamed' -Action { Sync-Once } | Out-Null
  while ($true) { Start-Sleep -Seconds 60 }
}
