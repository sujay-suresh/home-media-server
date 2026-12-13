<#
.SYNOPSIS
    Starts any media server app that has closed.
.DESCRIPTION
    Windows runs this at sign-in and every 5 minutes, through the scheduled task 'Home Media Server'.
    Apps that run as a Windows service are left alone: Windows starts and restarts those itself.
    Writes a line to keep-running.log for each app it starts.
#>
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\apps.ps1')
$LogFile = Join-Path $PSScriptRoot 'keep-running.log'

function Write-Log($Text) {
    <# Adds a dated line and keeps only the newest 500. #>
    $lines = @(if (Test-Path $LogFile) { Get-Content $LogFile -Tail 499 }) + "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Text"
    Set-Content -Path $LogFile -Value $lines -Encoding UTF8
}

function Start-IfClosed($Name, $Exe, $ProcessNames, $Arguments) {
    if (Get-Process $ProcessNames -ErrorAction SilentlyContinue) { return }
    $start = @{ FilePath = $Exe; WorkingDirectory = (Split-Path $Exe); WindowStyle = 'Minimized' }
    if ($Arguments) { $start.ArgumentList = $Arguments }
    try {
        Start-Process @start
        Write-Log "$Name started"
    } catch { Write-Log "$Name did not start: $($_.Exception.Message)" }
}

foreach ($app in $WindowsApps) {
    $service = if ($app.Service) { Get-Service $app.Service -ErrorAction SilentlyContinue }
    if ($service -and $service.StartType -ne 'Disabled') { continue }
    $exe = Find-AppExe $app
    if (-not $exe) { continue }
    $target = Get-AppTarget $app $exe
    $base = [IO.Path]::GetFileNameWithoutExtension($exe)
    # Sonarr, Radarr and Prowlarr close for a moment while they update themselves.
    $names = $base, "$base.Console", "$base.Update", [IO.Path]::GetFileNameWithoutExtension($target)
    Start-IfClosed $app.Name $target $names $app.TrayArgs
}

# A new Docker Desktop does not work until Windows restarts, so leave it closed until then.
if (Test-Path $DockerDesktopExe) {
    $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    if ($boot -gt (Get-Item $DockerDesktopExe).CreationTime) {
        Start-IfClosed 'Docker Desktop' $DockerDesktopExe 'Docker Desktop' ''
    }
}
