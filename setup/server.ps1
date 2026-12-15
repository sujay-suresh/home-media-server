<#
.SYNOPSIS
    Shows the setup page and runs the installer when the page asks.
.DESCRIPTION
    Started by Install.cmd. Serves the page in setup\web on this PC only (localhost), opens it in a
    browser window, and answers the page's requests: save answers, install, check, restart.
    Runs without administrator rights. install.ps1 asks Windows for them when the user clicks Install.
    Every request from the page carries a random key, so other web pages cannot use it.
    Stops by itself shortly after the page is closed, unless setup is still running.
#>
param([switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Kit = Split-Path $PSScriptRoot -Parent
$Web = Join-Path $PSScriptRoot 'web'
. (Join-Path $Kit 'lib\apps.ps1')
$EnvFile = Join-Path $Kit '.env'
$StateFile = Join-Path $Kit 'setup-state.json'
$ProgressFile = Join-Path $Kit 'setup-progress.log'
$ServerFile = Join-Path $Kit 'setup-server.json'
$CheckFile = Join-Path $env:TEMP 'home-media-server-check.log'
$IdleMinutes = 2
$script:BootTime = try { (Get-CimInstance Win32_OperatingSystem).LastBootUpTime } catch { $null }

$AnswerKeys = 'MEDIA_DIR', 'ADMIN_USER', 'ADMIN_PASSWORD', 'SUBTITLE_LANGUAGE', 'OPENSUBTITLES_USER', 'OPENSUBTITLES_PASSWORD', 'KEEP_AWAKE', 'START_AT_SIGNIN', 'SET_PRIVATE'
$SecretKeys = 'ADMIN_PASSWORD', 'OPENSUBTITLES_PASSWORD'
$Types = @{ '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'
    '.png' = 'image/png'; '.ttf' = 'font/ttf'; '.md' = 'text/plain; charset=utf-8'; '.txt' = 'text/plain; charset=utf-8' }

# ---------------------------------------------------------------- browser window

function Open-SetupWindow($Url) {
    <# Opens the page in Edge as a plain app window, or in the default browser if Edge is missing. #>
    if ($NoBrowser) { return }
    $edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    # Fit the window on small laptop screens as well as large ones.
    $height = 860
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $height = [math]::Min(860, [Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height - 20)
    } catch { }
    if ($edge) { Start-Process $edge "--app=$Url", "--window-size=1120,$height" }
    else { Start-Process $Url }
}

# A second double-click on Install.cmd reopens the page that is already running.
if (Test-Path $ServerFile) {
    $old = Get-Content $ServerFile -Raw | ConvertFrom-Json
    try {
        $null = Invoke-WebRequest "http://localhost:$($old.port)/ping" -UseBasicParsing -TimeoutSec 2
        Open-SetupWindow "http://localhost:$($old.port)/#key=$($old.key)"
        exit 0
    } catch { }
}

$Key = [guid]::NewGuid().ToString('N')
$listener = $null
foreach ($port in 17321..17360) {
    $candidate = New-Object Net.HttpListener
    $candidate.Prefixes.Add("http://localhost:$port/")
    try { $candidate.Start(); $listener = $candidate; break } catch { $candidate.Close() }
}
if (-not $listener) { throw 'No free port for the setup page between 17321 and 17360.' }
Set-Content $ServerFile (ConvertTo-Json @{ port = $port; key = $Key }) -Encoding UTF8

# ---------------------------------------------------------------- answers (.env)

function Read-Answers {
    $values = [ordered]@{}
    if (Test-Path $EnvFile) {
        foreach ($line in Get-Content $EnvFile -Encoding UTF8) {
            if ($line -match "^\s*([A-Z0-9_]+)\s*=\s*'?(.*?)'?\s*$") { $values[$Matches[1]] = $Matches[2] }
        }
    }
    return $values
}

function Save-Answers($Answers) {
    <# Checks the details form and merges it into .env. A blank password keeps the saved one. Returns the problems found. #>
    $saved = Read-Answers
    $next = [ordered]@{}
    foreach ($k in $saved.Keys) { $next[$k] = $saved[$k] }
    foreach ($k in $AnswerKeys) {
        $value = "$($Answers.$k)"
        if ($SecretKeys -notcontains $k) { $value = $value.Trim() }
        if ($SecretKeys -contains $k -and -not $value -and $saved[$k]) { continue }
        $next[$k] = $value
    }
    if (-not $next.OPENSUBTITLES_USER) { $next.OPENSUBTITLES_PASSWORD = '' }
    $problems = New-Object Collections.Generic.List[string]
    if (-not $next.MEDIA_DIR) { $problems.Add('Choose a folder for your films and series.') }
    elseif ($next.MEDIA_DIR -notmatch '^([A-Za-z]:\\|\\\\)') { $problems.Add('The folder needs a full path, such as C:\Users\You\Videos.') }
    if (-not $next.ADMIN_USER) { $problems.Add('Choose a username.') }
    if ("$($next.ADMIN_PASSWORD)".Length -lt 8) { $problems.Add('The password needs 8 or more characters.') }
    if ($next.SUBTITLE_LANGUAGE -cnotmatch '^[a-z]{2}$') { $problems.Add('Choose a subtitle language.') }
    if ($next.OPENSUBTITLES_USER -and -not $next.OPENSUBTITLES_PASSWORD) { $problems.Add('Enter your OpenSubtitles.com password, or clear the username.') }
    foreach ($k in $next.Keys) {
        if ("$($next[$k])" -match "['\r\n]") { $problems.Add("Answers cannot contain an apostrophe ('). Remove it from the username, password or folder."); break }
    }
    if ($problems.Count) { return , $problems.ToArray() }
    $lines = @('# Written by the setup page. Holds your answers and passwords: keep it private.')
    foreach ($k in $next.Keys) { $lines += "$k='$($next[$k])'" }
    [IO.File]::WriteAllLines($EnvFile, [string[]]$lines, (New-Object Text.UTF8Encoding $false))
    Protect-PrivateFile $EnvFile
    return , @()
}

function Get-PublicAnswers {
    <# Answers safe to send to the page: passwords become true or false. #>
    $shown = @{}
    $saved = Read-Answers
    foreach ($k in $saved.Keys) { $shown[$k] = if ($SecretKeys -contains $k) { [bool]$saved[$k] } else { $saved[$k] } }
    return $shown
}

# ---------------------------------------------------------------- installer and checks

$script:InstallProcess = $null
$script:CheckProcess = $null

function Test-Running($Process) { return $Process -and -not $Process.HasExited }

function Get-SetupState {
    $state = @{ stage = 'new'; message = '' }
    if (Test-Path $StateFile) {
        try { $state = Get-Content $StateFile -Raw | ConvertFrom-Json } catch { }
    }
    return $state
}

function Get-ProgressLines {
    if (-not (Test-Path $ProgressFile)) { return , @() }
    $lines = foreach ($line in Get-Content $ProgressFile -Encoding UTF8) {
        $tab = $line.IndexOf("`t")
        if ($tab -gt 0) { @{ kind = $line.Substring(0, $tab); text = $line.Substring($tab + 1) } }
    }
    return , @($lines)
}

function Test-RestartedSinceDocker {
    <# True when Windows has restarted since Docker Desktop was installed, which is the restart it needs. #>
    $dockerApp = "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
    if (-not $script:BootTime -or -not (Test-Path $dockerApp)) { return $false }
    return $script:BootTime -gt (Get-Item $dockerApp).CreationTime
}

function Update-SignInShortcut($Stage) {
    <# While a restart is pending, reopen setup at sign-in so it carries on by itself. #>
    $link = Join-Path ([Environment]::GetFolderPath('Startup')) 'Home Media Server setup.lnk'
    if ($Stage -eq 'restart') { Add-StartupShortcut 'Home Media Server setup' (Join-Path $Kit 'Install.cmd') '' }
    elseif (Test-Path $link) { Remove-Item $link -Force }
}

function Start-Installer {
    if (Test-Running $script:InstallProcess) { return @{ started = $true } }
    Remove-Item $ProgressFile -ErrorAction SilentlyContinue
    $installArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $Kit 'install.ps1')`"", '-Unattended')
    try {
        $script:ShortcutChecked = $false
        $script:InstallProcess = Start-Process powershell -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList $installArgs
        return @{ started = $true }
    }
    catch { return @{ started = $false; cancelled = $true } }
}

function Start-Check {
    if (Test-Running $script:CheckProcess) { return }
    Remove-Item $CheckFile -ErrorAction SilentlyContinue
    $checkArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $Kit 'start.ps1')`"", '-Unattended')
    $script:CheckProcess = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList $checkArgs -RedirectStandardOutput $CheckFile
}

function Select-Folder($Current) {
    <# Windows' own folder picker, kept on top of the browser window. #>
    Add-Type -AssemblyName System.Windows.Forms
    $owner = New-Object Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; WindowState = 'Minimized' }
    $dialog = New-Object Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Folder for your films and series'; ShowNewFolderButton = $true }
    if ($Current -and (Test-Path $Current)) { $dialog.SelectedPath = $Current }
    try {
        if ($dialog.ShowDialog($owner) -eq 'OK') { return $dialog.SelectedPath }
        return $null
    } finally { $owner.Dispose() }
}

function Get-FreeGigabytes($Folder) {
    try {
        $drive = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Folder))
        return [math]::Floor($drive.AvailableFreeSpace / 1GB)
    } catch { return $null }
}

# ---------------------------------------------------------------- requests

function Send-Reply($Context, $Body, $Status = 200, $Type = 'application/json; charset=utf-8') {
    $bytes = if ($Body -is [byte[]]) { $Body } else { [Text.Encoding]::UTF8.GetBytes([string]$Body) }
    $Context.Response.StatusCode = $Status
    $Context.Response.ContentType = $Type
    $Context.Response.Headers['Cache-Control'] = 'no-store'
    $Context.Response.ContentLength64 = $bytes.Length
    $Context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Context.Response.Close()
}

function Send-Json($Context, $Value, $Status = 200) {
    Send-Reply $Context (ConvertTo-Json -InputObject $Value -Depth 6 -Compress) $Status
}

function Read-Body($Context) {
    $reader = New-Object IO.StreamReader($Context.Request.InputStream, [Text.Encoding]::UTF8)
    $text = $reader.ReadToEnd()
    if ($text) { return $text | ConvertFrom-Json }
    return $null
}

function Send-File($Context, $Path) {
    <# Serves a file from the web folder (or one of the guides); anything outside them is refused. #>
    $docs = @{ '/docs/help.md' = 'docs\help.md'; '/docs/vpn.md' = 'docs\vpn.md' }
    if ($docs.ContainsKey($Path)) { $full = Join-Path $Kit $docs[$Path] }
    else {
        if ($Path -eq '/') { $Path = '/index.html' }
        $full = [IO.Path]::GetFullPath((Join-Path $Web $Path.TrimStart('/')))
        if (-not $full.StartsWith($Web, [StringComparison]::OrdinalIgnoreCase)) { return Send-Reply $Context 'Not found' 404 'text/plain' }
    }
    if (-not (Test-Path $full -PathType Leaf)) { return Send-Reply $Context 'Not found' 404 'text/plain' }
    $type = $Types[[IO.Path]::GetExtension($full).ToLower()]
    if (-not $type) { $type = 'application/octet-stream' }
    Send-Reply $Context ([IO.File]::ReadAllBytes($full)) 200 $type
}

function Invoke-Request($Context) {
    $request = $Context.Request
    $path = $request.Url.AbsolutePath
    if ($path -eq '/ping') { return Send-Reply $Context 'ok' 200 'text/plain' }
    if (-not $path.StartsWith('/api/')) { return Send-File $Context $path }
    if ($request.Headers['X-Setup-Key'] -ne $Key) { return Send-Json $Context @{ error = 'Wrong key' } 403 }

    switch ("$($request.HttpMethod) $path") {
        'GET /api/state' {
            $state = Get-SetupState
            Update-SignInShortcut $state.stage
            return Send-Json $Context @{
                state = $state; answers = Get-PublicAnswers; progress = Get-ProgressLines
                installing = Test-Running $script:InstallProcess
                restarted = ('restart', 'docker' -contains $state.stage) -and (Test-RestartedSinceDocker)
                systemFreeGb = Get-FreeGigabytes $env:SystemDrive
                defaultMediaDir = Join-Path $env:USERPROFILE 'Videos'
                lanAddress = $(try { Get-LanAddress } catch { $null })
            }
        }
        'POST /api/answers' { return Send-Json $Context @{ problems = Save-Answers (Read-Body $Context) } }
        'POST /api/install' { return Send-Json $Context (Start-Installer) }
        'POST /api/check' { Start-Check; return Send-Json $Context @{ started = $true } }
        'GET /api/check' {
            $lines = @(if (Test-Path $CheckFile) { Get-Content $CheckFile | Where-Object { $_.Trim() } | ForEach-Object { [string]$_ } })
            return Send-Json $Context @{ running = Test-Running $script:CheckProcess; lines = [string[]]$lines }
        }
        'POST /api/folder' { return Send-Json $Context @{ folder = Select-Folder (Read-Body $Context).current } }
        'GET /api/free' { return Send-Json $Context @{ gb = Get-FreeGigabytes $request.QueryString['path'] } }
        'POST /api/docker' {
            $exe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
            if (Test-Path $exe) { Start-Process $exe; return Send-Json $Context @{ opened = $true } }
            return Send-Json $Context @{ opened = $false }
        }
        'POST /api/restart' {
            & shutdown.exe /r /t 10 /c 'Restarting to finish the media server setup.'
            return Send-Json $Context @{ restarting = $LASTEXITCODE -eq 0 }
        }
        default { return Send-Json $Context @{ error = 'Unknown request' } 404 }
    }
}

# ---------------------------------------------------------------- run

Open-SetupWindow "http://localhost:$port/#key=$Key"
$lastSeen = Get-Date
try {
    while ($listener.IsListening) {
        $pending = $listener.GetContextAsync()
        while (-not $pending.AsyncWaitHandle.WaitOne(1000)) {
            $idle = ((Get-Date) - $lastSeen).TotalMinutes -gt $IdleMinutes
            if ($script:InstallProcess -and $script:InstallProcess.HasExited -and -not $script:ShortcutChecked) {
                Update-SignInShortcut (Get-SetupState).stage
                $script:ShortcutChecked = $true
            }
            if ($idle -and -not (Test-Running $script:InstallProcess)) { return }
        }
        $context = $pending.Result
        $lastSeen = Get-Date
        # Keep the after-restart shortcut right even if the page was closed during install.
        if ($script:InstallProcess -and $script:InstallProcess.HasExited -and -not $script:ShortcutChecked) {
            Update-SignInShortcut (Get-SetupState).stage
            $script:ShortcutChecked = $true
        }
        try { Invoke-Request $context }
        catch {
            # A generic message: the error text could repeat what was sent, passwords included.
            try { Send-Json $context @{ error = 'The setup helper could not do that. Try again, or close and reopen setup.' } 500 } catch { }
        }
    }
}
finally {
    $listener.Stop()
    Remove-Item $ServerFile -ErrorAction SilentlyContinue
}
