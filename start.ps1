# Starts anything in the media server that is down, checks the apps can reach each other, and opens Jellyfin.
# -Unattended (used by the setup app) skips opening Jellyfin and waiting for Enter.
param([switch]$Unattended)
$ErrorActionPreference = 'Continue'

. (Join-Path $PSScriptRoot 'lib\apps.ps1')

function Test-Url($Url) {
    try {
        $null = Invoke-WebRequest $Url -UseBasicParsing -TimeoutSec 5
        return $true
    } catch { return $false }
}

Write-Host 'Starting the media server...'

# Starting stopped Windows services needs one administrator prompt.
$stopped = @($WindowsApps | Where-Object { $_.Service } | ForEach-Object { Get-Service $_.Service -ErrorAction SilentlyContinue } |
    Where-Object { $_.Status -eq 'Stopped' })
if ($stopped.Count) {
    $names = $stopped.Name -join ','
    try {
        Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList "-NoProfile -Command Start-Service $names"
    } catch { Write-Host "Could not start: $names" -ForegroundColor Red }
}

# Anything without a working service runs as a tray app. A tray app can be running but not answering, so restart it.
foreach ($app in $WindowsApps) {
    $exe = Find-AppExe $app
    if (-not $exe) { Write-Host "  $($app.Name) is not installed. Run Install.cmd." -ForegroundColor Red; continue }
    if (Test-Url $app.Url) { continue }
    $svc = if ($app.Service) { Get-Service $app.Service -ErrorAction SilentlyContinue }
    if ($svc -and $svc.Status -eq 'Running') { continue }
    $process = [IO.Path]::GetFileNameWithoutExtension($exe)
    if (Get-Process $process -ErrorAction SilentlyContinue) {
        if (Wait-Url $app.Url 45) { continue }
        Stop-Process -Name $process -Force
        Start-Sleep 3
    }
    Start-App $app $exe -NoStartupShortcut
}

$docker = Get-DockerExe
if (-not $docker) { $docker = Join-Path $env:ProgramFiles 'Docker\Docker\resources\bin\docker.exe' }
$null = & $docker info --format '{{.ServerVersion}}' 2>$null
if ($LASTEXITCODE -ne 0) {
    Start-Process (Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe')
    $end = (Get-Date).AddMinutes(3)
    do {
        Start-Sleep 3
        $null = & $docker info --format '{{.ServerVersion}}' 2>$null
    } while ($LASTEXITCODE -ne 0 -and (Get-Date) -lt $end)
}
# Docker restarts these itself, so only start ones still down after a short wait.
foreach ($box in @('seerr', 'bazarr', 'flaresolverr')) {
    for ($try = 0; $try -lt 10; $try++) {
        if ((& $docker inspect -f '{{.State.Running}}' $box 2>$null) -eq 'true') { break }
        if ($try -ge 5) { $null = & $docker start $box 2>$null }
        Start-Sleep 3
    }
}

$checks = [ordered]@{}
foreach ($app in $WindowsApps) { $checks[$app.Name] = $app.Url }
$checks.Seerr = 'http://127.0.0.1:5055/api/v1/status'
$checks.Bazarr = 'http://127.0.0.1:6767'
$checks.FlareSolverr = 'http://127.0.0.1:8191'
foreach ($name in $checks.Keys) {
    if (Wait-Url $checks[$name] 60) { Write-Host "  OK    $name" -ForegroundColor Green }
    else { Write-Host "  DOWN  $name" -ForegroundColor Red }
}

function Invoke-App($Name, $Port, $Path, $Method = 'GET', $Body = $null) {
    $key = ([xml](Get-Content "$env:ProgramData\$Name\config.xml" -Raw)).Config.ApiKey
    $request = @{
        Uri = "http://127.0.0.1:$Port/api/$Path"; Method = $Method
        Headers = @{ 'X-Api-Key' = $key }; TimeoutSec = 180; UseBasicParsing = $true
    }
    if ($Body) { $request.Body = $Body; $request.ContentType = 'application/json' }
    try { $text = (Invoke-WebRequest @request).Content }
    catch {
        # Failed connection tests come back as an error response with a JSON body.
        if (-not $_.Exception.Response) { throw }
        $reader = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())
        $text = $reader.ReadToEnd()
    }
    return ($text | ConvertFrom-Json)
}

function Show-Link($Label, $Ok) {
    if ($Ok) { Write-Host "  OK    $Label" -ForegroundColor Green }
    else { Write-Host "  FAIL  $Label" -ForegroundColor Red }
}

Write-Host "`nChecking that the apps talk to each other (about a minute)..."
$tests = @(
    @('Prowlarr', 9696, 'v1', 'applications', 'Sonarr and Radarr'), @('Prowlarr', 9696, 'v1', 'indexer', 'search sites'),
    @('Sonarr', 8989, 'v3', 'downloadclient', 'qBittorrent'), @('Sonarr', 8989, 'v3', 'indexer', 'Prowlarr search'), @('Sonarr', 8989, 'v3', 'notification', 'Jellyfin'),
    @('Radarr', 7878, 'v3', 'downloadclient', 'qBittorrent'), @('Radarr', 7878, 'v3', 'indexer', 'Prowlarr search'), @('Radarr', 7878, 'v3', 'notification', 'Jellyfin')
)
foreach ($t in $tests) {
    try {
        $result = @(Invoke-App $t[0] $t[1] "$($t[2])/$($t[3])/testall" 'POST' | ForEach-Object { $_ })
        $good = @($result | Where-Object { $_.isValid }).Count
        $ok = ($good -gt 0) -and (($t[3] -eq 'indexer') -or ($good -eq $result.Count))
        Show-Link "$($t[0]) > $($t[4]) ($good of $($result.Count))" $ok
    } catch { Show-Link "$($t[0]) > $($t[4])" $false }
}
foreach ($link in @(@('Sonarr', '8989/ping'), @('Radarr', '7878/ping'), @('Jellyfin', '8096/health'))) {
    $null = & $docker exec seerr wget -q -T 8 -O /dev/null "http://host.docker.internal:$($link[1])" 2>$null
    Show-Link "Seerr > $($link[0])" ($LASTEXITCODE -eq 0)
}
foreach ($link in @(@('Sonarr', '8989/ping'), @('Radarr', '7878/ping'))) {
    $null = & $docker exec bazarr curl -sf -m 8 -o /dev/null "http://host.docker.internal:$($link[1])" 2>$null
    Show-Link "Bazarr > $($link[0])" ($LASTEXITCODE -eq 0)
}

Write-Host "`nSearching for requested items that are still missing..."
foreach ($search in @(@('Sonarr', 8989, 'MissingEpisodeSearch'), @('Radarr', 7878, 'MissingMoviesSearch'))) {
    try {
        $job = Invoke-App $search[0] $search[1] 'v3/command' 'POST' "{`"name`":`"$($search[2])`"}"
        Show-Link "$($search[0]) search started" ([bool]$job.id)
    } catch { Show-Link "$($search[0]) search" $false }
}
try {
    $stalled = @(Invoke-RestMethod 'http://127.0.0.1:8080/api/v2/torrents/info?filter=stalled_downloading' -TimeoutSec 10 | ForEach-Object { $_ })
    foreach ($item in $stalled) {
        Write-Host "  STALLED  $($item.name) ($([math]::Round($item.progress * 100))%, $($item.num_seeds) seeds)" -ForegroundColor Yellow
    }
} catch { Write-Host '  Could not read the download list' -ForegroundColor Red }

$ip = Get-LanAddress
Write-Host "`nOn the TV, open the Jellyfin app and use: http://${ip}:8096"
Write-Host "Request films and series at: http://${ip}:5055"
Write-Host 'Keep this PC awake while watching.'
if (-not $Unattended) {
    Start-Process 'http://127.0.0.1:8096'
    $null = Read-Host "`nPress Enter to close"
}
