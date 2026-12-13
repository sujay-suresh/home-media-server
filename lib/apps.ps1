<#
.SYNOPSIS
    Shared by install.ps1, start.ps1 and keep-running.ps1: where each Windows app lives and how to start it.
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
$KeepRunningTask = 'Home Media Server'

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

function Start-App($App, $Exe) {
    <#
    .SYNOPSIS
        Starts an app as its Windows service if it has one that works, otherwise as a tray app that also runs at sign-in.
    .DESCRIPTION
        Starting a stopped service needs administrator rights. Without them, or if the service
        will not start, the app runs as a tray app instead.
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
    Add-StartupShortcut $App.Name $target $App.TrayArgs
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

function Register-KeepRunning($Script) {
    <#
    .SYNOPSIS
        Creates the scheduled task that runs keep-running.ps1 at sign-in and every 5 minutes.
    .DESCRIPTION
        The task belongs to whoever is signed in at the screen, even when setup runs as another
        administrator, and runs without administrator rights. Needs administrator rights to create.
    #>
    $account = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).UserName
    if (-not $account) { $account = [Security.Principal.WindowsIdentity]::GetCurrent().Name }
    # conhost --headless stops a window flashing up at each run.
    $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" `
        -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Script`""
    $triggers = (New-ScheduledTaskTrigger -AtLogOn -User $account),
        (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5))
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    $who = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
    $null = Register-ScheduledTask -TaskName $KeepRunningTask -Action $action -Trigger $triggers -Settings $settings `
        -Principal $who -Description 'Starts any media server app that has closed.' -Force -ErrorAction Stop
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
