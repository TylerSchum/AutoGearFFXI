# Runs the AutoGear test suite with LuaJIT.
# Resolves luajit from PATH; falls back to the winget install location and the
# User PATH registry value (handles shells that inherited a stale env block).
$ErrorActionPreference = 'Stop'

function Resolve-LuaJit {
    $cmd = Get-Command luajit -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = @(
        "$env:LOCALAPPDATA\Programs\LuaJIT\bin\luajit.exe",
        "C:\Program Files\LuaJIT\bin\luajit.exe",
        "C:\Program Files (x86)\LuaJIT\bin\luajit.exe"
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }

    # Last resort: scan the registry User PATH for a luajit bin dir.
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    foreach ($dir in ($userPath -split ';')) {
        if ($dir -and (Test-Path (Join-Path $dir 'luajit.exe'))) {
            return (Join-Path $dir 'luajit.exe')
        }
    }
    return $null
}

$luajit = Resolve-LuaJit
if (-not $luajit) {
    Write-Error "luajit.exe not found. Install with: winget install --id DEVCOM.LuaJIT"
    exit 1
}

# Run from repo root so package.path in tests/run.lua resolves correctly.
$repoRoot = Split-Path $PSScriptRoot -Parent
Push-Location $repoRoot
try {
    & $luajit tests/run.lua
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
