# Closes every app in the media server and frees the memory that Docker uses.
# The apps stay closed until you double-click Start.cmd, or until the next sign-in if they start at sign-in.
# -Unattended skips waiting for Enter.
param([switch]$Unattended)
$ErrorActionPreference = 'Continue'

. (Join-Path $PSScriptRoot 'lib\apps.ps1')

Write-Host 'Stopping the media server...'

# Docker Desktop first. Seerr, Bazarr and FlareSolverr stop with it.
$docker = Get-DockerExe
if ($docker -and (Get-Process 'Docker Desktop' -ErrorAction SilentlyContinue)) {
    $null = & $docker desktop stop 2>$null
    if ($LASTEXITCODE -ne 0) { Stop-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build' -Force -ErrorAction SilentlyContinue }
}
# Docker's Linux system keeps its memory until WSL shuts down. Leave WSL running if another Linux system uses it.
$env:WSL_UTF8 = '1'
if (Get-Command wsl -ErrorAction SilentlyContinue) {
    $null = wsl --terminate docker-desktop 2>$null
    $others = @(wsl --list --running --quiet 2>$null | Where-Object { $_.Trim() })
    if (-not $others.Count) { $null = wsl --shutdown 2>$null }
}
Write-Host '  Stopped  Docker Desktop (Seerr, Bazarr, FlareSolverr)'

# qBittorrent saves its downloads list when it is asked to close, so ask it through its web page first.
try { $null = Invoke-WebRequest 'http://127.0.0.1:8080/api/v2/app/shutdown' -Method Post -UseBasicParsing -TimeoutSec 5 } catch { }

# Stopping Windows services needs one administrator prompt.
$running = @($WindowsApps | Where-Object { $_.Service } | ForEach-Object { Get-Service $_.Service -ErrorAction SilentlyContinue } |
    Where-Object { $_.Status -eq 'Running' })
if ($running.Count) {
    $names = $running.Name -join ','
    try {
        Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList "-NoProfile -Command Stop-Service $names -Force"
    } catch { Write-Host "  Could not stop: $names" -ForegroundColor Red }
}

# Apps that run as tray apps instead of services.
foreach ($app in $WindowsApps) {
    $exe = Find-AppExe $app
    if (-not $exe) { continue }
    $base = [IO.Path]::GetFileNameWithoutExtension($exe)
    $names = $base, "$base.Console", [IO.Path]::GetFileNameWithoutExtension((Get-AppTarget $app $exe))
    if ($app.Name -eq 'qBittorrent') {
        $end = (Get-Date).AddSeconds(15)
        while ((Get-Process $names -ErrorAction SilentlyContinue) -and (Get-Date) -lt $end) { Start-Sleep 1 }
    }
    Stop-Process -Name $names -Force -ErrorAction SilentlyContinue
    Write-Host "  Stopped  $($app.Name)"
}

Write-Host "`nEverything is closed. Double-click Start.cmd to start it again."
if (-not $Unattended) { $null = Read-Host "`nPress Enter to close" }
