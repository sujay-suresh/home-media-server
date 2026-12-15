<#
.SYNOPSIS
    Shared by install.ps1, start.ps1 and stop.ps1: where each Windows app lives and how to start it.
#>

$WindowsApps = @(
    [pscustomobject]@{ Name = 'Jellyfin'; WingetId = 'Jellyfin.Server'; Exe = "$env:ProgramFiles\Jellyfin\Server\jellyfin.exe"
        Service = 'JellyfinServer'; TrayExe = 'Jellyfin.Windows.Tray.exe'; TrayArgs = ''; Url = 'http://127.0.0.1:8096/health' }
    [pscustomobject]@{ Name = 'Sonarr'; WingetId = 'TeamSonarr.Sonarr'; Exe = "$env:ProgramData\Sonarr\bin\Sonarr.exe"
        Service = 'Sonarr'; TrayExe = ''; TrayArgs = '/icon /nobrowser'; Url = 'http://127.0.0.1:8989/ping' }
    [pscustomobject]@{ Name = 'Radarr'; WingetId = 'TeamRadarr.Radarr'; Exe = "$env:ProgramData\Radarr\bin\Radarr.exe"
        Service = 'Radarr'; TrayExe = ''; TrayArgs = '/icon /nobrowser'; Url = 'http://127.0.0.1:7878/ping' }
    [pscustomobject]@{ Name = 'Prowlarr'; WingetId = 'TeamProwlarr.Prowlarr'; Exe = "$env:ProgramData\Prowlarr\bin\Prowlarr.exe"
        Service = 'Prowlarr'; TrayExe = ''; TrayArgs = '/icon /nobrowser'; Url = 'http://127.0.0.1:9696/ping' }
    [pscustomobject]@{ Name = 'qBittorrent'; WingetId = 'qBittorrent.qBittorrent'; Exe = "$env:ProgramFiles\qBittorrent\qbittorrent.exe"
        Service = ''; TrayExe = ''; TrayArgs = ''; Url = 'http://127.0.0.1:8080' }
)

$DockerDesktopExe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
# Older versions of the kit made this scheduled task to reopen closed apps every 5 minutes.
$OldKeepRunningTask = 'Home Media Server'

function Get-WindowsApp($Name) { $WindowsApps | Where-Object { $_.Name -eq $Name } }

function Find-AppExe($App) {
    <#
    .SYNOPSIS
        Returns the app's program file, wherever it was installed, or $null if it is not installed.
    .DESCRIPTION
        Checks the usual folder first, then the Windows service, then the Installed apps list,
        so apps installed by hand to another folder are found too.
    #>
    if (Test-Path $App.Exe) { return $App.Exe }
    $leaf = Split-Path $App.Exe -Leaf
    if ($App.Service) {
        $svc = Get-CimInstance Win32_Service -Filter "Name='$($App.Service)'" -ErrorAction SilentlyContinue
        if ($svc -and $svc.PathName -match '^"?([^"]+?\.exe)') {
            $candidate = Join-Path (Split-Path $Matches[1]) $leaf
            if (Test-Path $candidate) { return $candidate }
        }
    }
    $uninstall = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $entries = Get-ItemProperty $uninstall -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -like "$($App.Name)*" -and $_.InstallLocation -and (Test-Path $_.InstallLocation) }
    foreach ($entry in $entries) {
        $found = Get-ChildItem $entry.InstallLocation -Filter $leaf -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
    }
    return $null
}

function Add-StartupShortcut($Name, $Target, $Arguments) {
    <# Starts a program at every sign-in, through a shortcut in the user's Startup folder. #>
    $link = Join-Path ([Environment]::GetFolderPath('Startup')) "$Name.lnk"
    if (Test-Path $link) { return }
    $shell = New-Object -ComObject WScript.Shell
    $s = $shell.CreateShortcut($link)
    $s.TargetPath = $Target
    $s.Arguments = $Arguments
    $s.Save()
}

function Get-AppTarget($App, $Exe) {
    <# The program to open when the app has no service: its tray program if it has one. #>
    if ($App.TrayExe) {
        $tray = Join-Path (Split-Path $Exe) $App.TrayExe
        if (Test-Path $tray) { return $tray }
    }
    return $Exe
}

function Start-App($App, $Exe, [switch]$NoStartupShortcut) {
    <#
    .SYNOPSIS
        Starts an app as its Windows service if it has one that works, otherwise as a tray app that also runs at sign-in.
    .DESCRIPTION
        Starting a stopped service needs administrator rights. Without them, or if the service
        will not start, the app runs as a tray app instead.
        -NoStartupShortcut starts the tray app for now only, without adding it to the Startup folder.
    #>
    $svc = if ($App.Service) { Get-Service $App.Service -ErrorAction SilentlyContinue }
    if ($svc -and $svc.Status -eq 'Running') { return }
    if ($svc) {
        try { Start-Service $App.Service -ErrorAction Stop; return } catch { }
    }
    $target = Get-AppTarget $App $Exe
    $running = Get-Process ([IO.Path]::GetFileNameWithoutExtension($Exe)), ([IO.Path]::GetFileNameWithoutExtension($target)) -ErrorAction SilentlyContinue
    if (-not $running) {
        # Through Explorer the app runs as the signed-in user, not as administrator.
        if ($App.TrayArgs) { Start-Process $target $App.TrayArgs } else { Start-Process explorer.exe "`"$target`"" }
    }
    if (-not $NoStartupShortcut) { Add-StartupShortcut $App.Name $target $App.TrayArgs }
}

function Wait-Url($Url, $Seconds = 180) {
    <# True once the address answers at all (any HTTP reply counts), false after $Seconds. #>
    $end = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $end) {
        try { $null = Invoke-WebRequest $Url -UseBasicParsing -TimeoutSec 5; return $true }
        catch { if ($_.Exception.Response) { return $true } }
        Start-Sleep 3
    }
    return $false
}

function Get-DockerExe {
    <# Path to docker.exe, or $null when Docker Desktop is not installed. #>
    $cmd = Get-Command docker -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $default = Join-Path $env:ProgramFiles 'Docker\Docker\resources\bin\docker.exe'
    if (Test-Path $default) { return $default }
    return $null
}

function Get-LanAddress {
    <# This PC's address on the home network, such as 192.168.1.20. #>
    (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
        Select-Object -First 1).IPv4Address.IPAddress
}

function Set-StartAtSignIn([bool]$On) {
    <#
    .SYNOPSIS
        Makes the apps start once when you sign in, or only when you run Start.cmd.
    .DESCRIPTION
        Windows services are set to Automatic or Manual. Apps without a working service get or lose
        a shortcut in the Startup folder. Docker Desktop's own sign-in setting follows the same choice,
        and the containers start with Docker Desktop. Nothing reopens an app that you close.
        Also deletes the scheduled task that older versions used. Needs administrator rights.
    #>
    Unregister-ScheduledTask -TaskName $OldKeepRunningTask -Confirm:$false -ErrorAction SilentlyContinue
    $startup = [Environment]::GetFolderPath('Startup')
    foreach ($app in $WindowsApps) {
        if (-not $On) { Remove-Item (Join-Path $startup "$($app.Name).lnk") -ErrorAction SilentlyContinue }
        $svc = if ($app.Service) { Get-Service $app.Service -ErrorAction SilentlyContinue }
        if ($svc -and $svc.StartType -ne 'Disabled') {
            Set-Service $app.Service -StartupType $(if ($On) { 'Automatic' } else { 'Manual' })
            continue
        }
        $exe = Find-AppExe $app
        if ($On -and $exe) { Add-StartupShortcut $app.Name (Get-AppTarget $app $exe) $app.TrayArgs }
    }
    Set-DockerStartAtSignIn $On
}

function Set-DockerStartAtSignIn([bool]$On) {
    <# Turns Docker Desktop's "Start Docker Desktop when you sign in" setting on or off. #>
    $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if ($On -and (Test-Path $DockerDesktopExe)) { Set-ItemProperty $run -Name 'Docker Desktop' -Value $DockerDesktopExe }
    if (-not $On) { Remove-ItemProperty $run -Name 'Docker Desktop' -ErrorAction SilentlyContinue }
    $settingsFile = Join-Path $env:APPDATA 'Docker\settings-store.json'
    if (-not (Test-Path $settingsFile)) { return }
    $settings = Get-Content $settingsFile -Raw | ConvertFrom-Json
    $settings | Add-Member -NotePropertyName AutoStart -NotePropertyValue $On -Force
    # Docker Desktop cannot read the file if it starts with a byte order mark.
    [IO.File]::WriteAllText($settingsFile, ($settings | ConvertTo-Json -Depth 20), (New-Object Text.UTF8Encoding $false))
}

function Protect-PrivateFile($Path) {
    <# Lets only the person signed in to this PC, administrators and Windows itself read a file of passwords. #>
    $accounts = @('*S-1-5-18', '*S-1-5-32-544', "*$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)")
    # When setup runs as a different administrator, keep access for whoever is signed in at the screen.
    $console = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).UserName
    if ($console) {
        try { $accounts += '*' + (New-Object Security.Principal.NTAccount $console).Translate([Security.Principal.SecurityIdentifier]).Value } catch { }
    }
    $grants = foreach ($a in ($accounts | Select-Object -Unique)) { '/grant:r'; "${a}:(F)" }
    $null = & icacls $Path /inheritance:r @grants 2>&1
}
