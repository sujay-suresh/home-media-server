<#
.SYNOPSIS
    Installs the media server and connects every app to the others.
.DESCRIPTION
    Asks a few questions the first time and saves the answers in .env next to this file.
    Installs the apps with winget, then sets each one up through its own API.
    Safe to run again: it only adds or fixes what is missing, so it also works as a repair.
.PARAMETER Unattended
    Asks nothing and never waits for Enter. The answers must already be in .env.
    Used by the setup app, which follows progress in setup-progress.log and setup-state.json.
#>
param([switch]$Unattended)
$ProgressPreference = 'SilentlyContinue'
$Root = $PSScriptRoot

# Installing apps and opening firewall ports needs administrator rights.
$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"$(if ($Unattended) { ' -Unattended' })"
    exit
}
Set-Location $Root
# Any error nobody handled stops setup with a clear message, instead of reporting success.
trap { Stop-Install "Setup stopped: $($_.Exception.Message) Run setup again to carry on." }
. (Join-Path $Root 'lib\apps.ps1')
$EnvFile = Join-Path $Root '.env'
# Passwords are typed hidden, so they never appear in this log.
Start-Transcript -Path (Join-Path $Root 'install.log') | Out-Null
$ProgressFile = Join-Path $Root 'setup-progress.log'
$StateFile = Join-Path $Root 'setup-state.json'
Set-Content -Path $ProgressFile -Value @() -Encoding UTF8

# ---------------------------------------------------------------- helpers

function Add-ProgressLine($Kind, $Text) {
    <# One line per event for the setup app to follow: kind, a tab, then the text. #>
    Add-Content -Path $ProgressFile -Value "$Kind`t$($Text -replace '\r?\n', ' ')" -Encoding UTF8
}

function Set-Stage($Stage, $Message = '') {
    <# Records how far setup has got, so the setup app can pick up where it left off. #>
    $state = [ordered]@{ stage = $Stage; message = $Message; updated = (Get-Date).ToString('s') }
    Set-Content -Path $StateFile -Value (ConvertTo-Json $state) -Encoding UTF8
}

function Write-Step($Text) { Write-Host ''; Write-Host "== $Text" -ForegroundColor Cyan; Add-ProgressLine 'STEP' $Text }
function Write-Ok($Text) { Write-Host "   OK  $Text" -ForegroundColor Green; Add-ProgressLine 'OK' $Text }
function Write-Note($Text) { Write-Host "   $Text" -ForegroundColor Yellow; Add-ProgressLine 'NOTE' $Text }

function Wait-Enter {
    if (-not $Unattended) { $null = Read-Host 'Press Enter to close' }
}

function Convert-ForPage($Text) {
    <# On the setup page the way to run setup again is its Try again button. #>
    if (-not $Unattended) { return $Text }
    return $Text -creplace 'Restart the PC and run Install\.cmd again', 'Restart the PC, double-click Install.cmd, then click Try again' -creplace 'run Install\.cmd again', 'click Try again' -creplace 'Run Install\.cmd again', 'Click Try again'
}

function Stop-Install($Text) {
    $Text = Convert-ForPage $Text
    Write-Host ''
    Write-Host $Text -ForegroundColor Red
    Add-ProgressLine 'FAIL' $Text
    Set-Stage 'failed' $Text
    Wait-Enter
    exit 1
}

function Read-EnvFile {
    $values = [ordered]@{}
    if (Test-Path $EnvFile) {
        foreach ($line in Get-Content $EnvFile -Encoding UTF8) {
            if ($line -match "^\s*([A-Z0-9_]+)\s*=\s*'?(.*?)'?\s*$") { $values[$Matches[1]] = $Matches[2] }
        }
    }
    return $values
}

function Save-EnvFile($Values) {
    $lines = @('# Written by install.ps1. Holds your answers and passwords: keep it private.')
    foreach ($key in $Values.Keys) { $lines += "$key='$($Values[$key])'" }
    # UTF-8 without a byte-order mark keeps accented names and passwords intact.
    [IO.File]::WriteAllLines($EnvFile, [string[]]$lines, (New-Object Text.UTF8Encoding $false))
    Protect-PrivateFile $EnvFile
}

function Read-Answer($Question, $Default) {
    if ($Unattended) { return "$Default".Trim() }
    $prompt = $Question
    if ($Default) { $prompt += " [Enter = $Default]" }
    $answer = Read-Host $prompt
    if (-not $answer) { $answer = $Default }
    return "$answer".Trim()
}

function Read-Secret($Question) {
    if ($Unattended) { Stop-Install "Missing answer: $Question. Fill it in on the setup app's details page." }
    $secure = Read-Host $Question -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

function Invoke-Api {
    param($Method = 'Get', $Url, $Body, $Headers = @{}, $Session, [switch]$Form)
    $params = @{ Method = $Method; Uri = $Url; Headers = $Headers; UseBasicParsing = $true; TimeoutSec = 180 }
    if ($Session) { $params.WebSession = $Session }
    if ($null -ne $Body) {
        if ($Form) { $params.Body = $Body; $params.ContentType = 'application/x-www-form-urlencoded' }
        else { $params.Body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Body -Depth 20)); $params.ContentType = 'application/json' }
    }
    # Windows PowerShell hands back a JSON list as one object; storing it first lets the list unroll.
    $result = Invoke-RestMethod @params -ErrorAction Stop
    return $result
}

function Set-Field($Item, $Name, $Value) {
    $field = $Item.fields | Where-Object { $_.name -eq $Name }
    if ($field) { $field | Add-Member -NotePropertyName value -NotePropertyValue $Value -Force }
}

function Set-Prop($Item, $Name, $Value) { $Item | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force }

function Get-ArrKey($App) {
    $file = "$env:ProgramData\$App\config.xml"
    for ($i = 0; $i -lt 40 -and -not (Test-Path $file); $i++) { Start-Sleep 3 }
    return ([xml](Get-Content $file -Raw)).Config.ApiKey
}

function Assert-Winget {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Stop-Install ("Windows' app installer (winget) is missing, so the apps cannot be installed for you.`n" +
            "Install 'App Installer' from the Microsoft Store: https://apps.microsoft.com/detail/9NBLGGH4NNS1`n" +
            'Or install the apps yourself from the links in the README. Then run Install.cmd again.')
    }
}

function Set-IniValue($Path, $Section, $Key, $Value) {
    $lines = New-Object Collections.Generic.List[string]
    if (Test-Path $Path) { foreach ($l in Get-Content $Path) { $lines.Add($l) } }
    $start = $lines.IndexOf("[$Section]")
    if ($start -lt 0) { $lines.Add(''); $lines.Add("[$Section]"); $lines.Add("$Key=$Value") }
    else {
        $end = $lines.Count
        for ($i = $start + 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\[') { $end = $i; break } }
        $found = $false
        for ($i = $start + 1; $i -lt $end; $i++) {
            if ($lines[$i].StartsWith("$Key=")) { $lines[$i] = "$Key=$Value"; $found = $true }
        }
        if (-not $found) { $lines.Insert($end, "$Key=$Value") }
    }
    Set-Content -Path $Path -Value $lines -Encoding UTF8
}

function New-QbPasswordHash($Password) {
    # qBittorrent stores PBKDF2-SHA512 with 100,000 rounds as "@ByteArray(salt:hash)".
    $salt = New-Object byte[] 16
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($salt)
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, 100000, [Security.Cryptography.HashAlgorithmName]::SHA512)
    return '"@ByteArray(' + [Convert]::ToBase64String($salt) + ':' + [Convert]::ToBase64String($kdf.GetBytes(64)) + ')"'
}

# ---------------------------------------------------------------- 1. Questions

$cfg = Read-EnvFile
Set-Stage 'installing'
if (-not (Test-Path $EnvFile)) { Write-Step 'A few questions (only asked once)' }

if (-not $cfg.Contains('MEDIA_DIR')) {
    $cfg.MEDIA_DIR = Read-Answer 'Folder to keep films and series in' (Join-Path $env:USERPROFILE 'Videos')
}
if (-not $cfg.Contains('ADMIN_USER')) { $cfg.ADMIN_USER = Read-Answer 'Username for all the apps' 'admin' }
if (-not $cfg.Contains('ADMIN_PASSWORD')) {
    do {
        $p1 = Read-Secret 'Password for all the apps (8 or more characters)'
        $p2 = Read-Secret 'Type it again'
        $ok = $p1.Length -ge 8 -and $p1 -eq $p2 -and $p1 -notmatch "'"
        if (-not $ok) { Write-Note 'The two did not match, were under 8 characters or contained a quote mark. Try again.' }
    } until ($ok)
    $cfg.ADMIN_PASSWORD = $p1
}
if (-not $cfg.Contains('SUBTITLE_LANGUAGE')) {
    $cfg.SUBTITLE_LANGUAGE = (Read-Answer 'Subtitle language as a two-letter code (en, fr, es, de...)' 'en').ToLower()
}
if (-not $cfg.Contains('OPENSUBTITLES_USER')) {
    Write-Host '   Subtitles work best with a free account at opensubtitles.com. Press Enter to skip.'
    Write-Host '   If you signed up on opensubtitles.org, set a password on opensubtitles.com first: the old one will not work.'
    $cfg.OPENSUBTITLES_USER = Read-Answer 'OpenSubtitles.com username' ''
    $cfg.OPENSUBTITLES_PASSWORD = ''
    if ($cfg.OPENSUBTITLES_USER) { $cfg.OPENSUBTITLES_PASSWORD = Read-Secret 'OpenSubtitles.com password' }
}
if (-not $cfg.Contains('TZ')) {
    $iana = @{ 'GMT Standard Time' = 'Europe/London'; 'W. Europe Standard Time' = 'Europe/Berlin'
        'Romance Standard Time' = 'Europe/Paris'; 'Eastern Standard Time' = 'America/New_York'
        'Central Standard Time' = 'America/Chicago'; 'Pacific Standard Time' = 'America/Los_Angeles'
        'India Standard Time' = 'Asia/Kolkata'; 'AUS Eastern Standard Time' = 'Australia/Sydney'
        'New Zealand Standard Time' = 'Pacific/Auckland' }
    $tz = $iana[(Get-TimeZone).Id]
    $cfg.TZ = if ($tz) { $tz } else { 'Etc/UTC' }
}
Save-EnvFile $cfg
Write-Ok "Answers saved in $EnvFile"

$user = $cfg.ADMIN_USER
$pass = $cfg.ADMIN_PASSWORD
$lang = $cfg.SUBTITLE_LANGUAGE
$media = $cfg.MEDIA_DIR.TrimEnd('\')
$tvDir = Join-Path $media 'TV Shows'
$movieDir = Join-Path $media 'Movies'
$downloadDir = Join-Path $media 'Downloads'

# ---------------------------------------------------------------- 2. Apps

Write-Step 'Installing apps (skips any you already have)'
$exe = @{}
foreach ($app in $WindowsApps) {
    $path = Find-AppExe $app
    if ($path) { Write-Ok "$($app.Name) is installed" }
    else {
        Assert-Winget
        Write-Note "Installing $($app.Name)..."
        winget install -e --id $app.WingetId --silent --accept-package-agreements --accept-source-agreements
        $path = Find-AppExe $app
        if (-not $path) { Stop-Install "$($app.Name) did not install. Run Install.cmd again; if it fails twice, install it from the link in the README." }
        Write-Ok "$($app.Name) installed"
    }
    $exe[$app.Name] = $path
}
$dockerReady = $false
if (-not (Get-DockerExe) -and -not (Test-Path "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe")) {
    Assert-Winget
    Write-Note 'Installing Docker Desktop (runs Seerr, Bazarr and FlareSolverr)...'
    winget install -e --id Docker.DockerDesktop --silent --accept-package-agreements --accept-source-agreements
    if (-not (Test-Path "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe")) {
        Stop-Install 'Docker Desktop did not install. Run Install.cmd again; if it fails twice, install it from docker.com/products/docker-desktop.'
    }
    Write-Note 'Docker Desktop needs a restart before it works. Setup carries on with the other apps now.'
}
else {
    $env:Path += ";$env:ProgramFiles\Docker\Docker\resources\bin"
    docker info *> $null
    if ($LASTEXITCODE -ne 0) {
        Start-Process "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
        Write-Note 'Waiting for Docker Desktop to start (up to 3 minutes)...'
        $end = (Get-Date).AddMinutes(3)
        do { Start-Sleep 5; docker info *> $null } while ($LASTEXITCODE -ne 0 -and (Get-Date) -lt $end)
    }
    $dockerReady = $LASTEXITCODE -eq 0
    if ($dockerReady) { Write-Ok 'Docker Desktop is running' }
    else { Write-Note 'Docker Desktop is not running yet. Open it and wait until it says Engine running.' }
}

Write-Step 'Creating folders'
foreach ($dir in $tvDir, $movieDir, $downloadDir, (Join-Path $downloadDir 'incomplete')) {
    $null = New-Item -ItemType Directory -Force -Path $dir
}
Write-Ok "Series go in $tvDir, films in $movieDir"

# ---------------------------------------------------------------- 3. qBittorrent

Write-Step 'Setting up qBittorrent (downloads)'
$qbIni = Join-Path $env:APPDATA 'qBittorrent\qBittorrent.ini'
$qbReady = (Test-Path $qbIni) -and ((Get-Content $qbIni) -contains 'WebUI\Enabled=true')
if (-not $qbReady) {
    # qBittorrent rewrites its settings file when it closes, so close it before editing.
    Get-Process qbittorrent -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep 2
    $null = New-Item -ItemType Directory -Force -Path (Split-Path $qbIni)
    Set-IniValue $qbIni 'LegalNotice' 'Accepted' 'true'
    Set-IniValue $qbIni 'Preferences' 'WebUI\Enabled' 'true'
    Set-IniValue $qbIni 'Preferences' 'WebUI\Port' '8080'
    Set-IniValue $qbIni 'Preferences' 'WebUI\Username' $user
    Set-IniValue $qbIni 'Preferences' 'WebUI\Password_PBKDF2' (New-QbPasswordHash $pass)
    Set-IniValue $qbIni 'Preferences' 'WebUI\LocalHostAuth' 'false'
    Set-IniValue $qbIni 'BitTorrent' 'Session\DefaultSavePath' $downloadDir.Replace('\', '\\')
    Set-IniValue $qbIni 'BitTorrent' 'Session\TempPath' (Join-Path $downloadDir 'incomplete').Replace('\', '\\')
    Set-IniValue $qbIni 'BitTorrent' 'Session\TempPathEnabled' 'true'
}
Start-App (Get-WindowsApp 'qBittorrent') $exe.qBittorrent
if (-not (Wait-Url 'http://127.0.0.1:8080')) { Stop-Install 'qBittorrent did not start its web page. Open qBittorrent once, then run Install.cmd again.' }
Write-Ok 'qBittorrent runs at sign-in and saves to Downloads'

# ---------------------------------------------------------------- 4. Sonarr, Radarr, Prowlarr

Write-Step 'Starting Sonarr, Radarr and Prowlarr'
foreach ($name in 'Sonarr', 'Radarr', 'Prowlarr') {
    $app = Get-WindowsApp $name
    Start-App $app $exe[$name]
    if (-not (Wait-Url $app.Url)) { Stop-Install "$name did not start. Restart the PC and run Install.cmd again." }
}
$keys = @{ Sonarr = Get-ArrKey 'Sonarr'; Radarr = Get-ArrKey 'Radarr'; Prowlarr = Get-ArrKey 'Prowlarr' }
Write-Ok 'All three are running'

$blockFormats = Get-Content (Join-Path $Root 'settings\block-formats.json') -Raw | ConvertFrom-Json

function Set-Arr($Name, $Port, $Version, $RootPath, $CategoryField, $Category) {
    $base = "http://127.0.0.1:$Port/api/$Version"
    $h = @{ 'X-Api-Key' = $keys[$Name] }

    # Log-in page, but no log-in needed from this PC.
    $hostCfg = Invoke-Api -Url "$base/config/host" -Headers $h
    if ($hostCfg.username -ne $user -or $hostCfg.authenticationMethod -ne 'forms') {
        $hostCfg.username = $user
        Set-Prop $hostCfg 'password' $pass
        Set-Prop $hostCfg 'passwordConfirmation' $pass
        $hostCfg.authenticationMethod = 'forms'
        $hostCfg.authenticationRequired = 'disabledForLocalAddresses'
        $null = Invoke-Api -Method Put -Url "$base/config/host/$($hostCfg.id)" -Body $hostCfg -Headers $h
    }
    if (-not $RootPath) { return }

    $roots = @(Invoke-Api -Url "$base/rootfolder" -Headers $h)
    if (-not ($roots | Where-Object { $_.path.TrimEnd('\') -eq $RootPath })) {
        $null = Invoke-Api -Method Post -Url "$base/rootfolder" -Body @{ path = $RootPath } -Headers $h
    }

    # Keep subtitle files that come with a download.
    $mm = Invoke-Api -Url "$base/config/mediamanagement" -Headers $h
    if (-not $mm.importExtraFiles) {
        $mm.importExtraFiles = $true
        $mm.extraFileExtensions = 'srt,ass,ssa,sub,idx'
        $null = Invoke-Api -Method Put -Url "$base/config/mediamanagement/$($mm.id)" -Body $mm -Headers $h
    }

    if (-not (@(Invoke-Api -Url "$base/downloadclient" -Headers $h) | Where-Object { $_.implementation -eq 'QBittorrent' })) {
        $client = @(Invoke-Api -Url "$base/downloadclient/schema" -Headers $h) | Where-Object { $_.implementation -eq 'QBittorrent' } | Select-Object -First 1
        Set-Prop $client 'name' 'qBittorrent'
        Set-Prop $client 'enable' $true
        Set-Field $client 'host' '127.0.0.1'
        Set-Field $client 'port' 8080
        Set-Field $client 'username' $user
        Set-Field $client 'password' $pass
        Set-Field $client $CategoryField $Category
        $null = Invoke-Api -Method Post -Url "$base/downloadclient?forceSave=true" -Body $client -Headers $h
    }

    # Block fake and unwanted releases: cams, screeners, samples, upscales, disc images, 3D.
    $have = @(Invoke-Api -Url "$base/customformat" -Headers $h)
    foreach ($cf in $blockFormats) {
        if (-not ($have | Where-Object { $_.name -eq $cf.name })) {
            $schema = @(Invoke-Api -Url "$base/customformat/schema" -Headers $h) | Where-Object { $_.implementation -eq 'ReleaseTitleSpecification' } | Select-Object -First 1
            $specs = foreach ($s in $cf.specifications) {
                $spec = $schema | ConvertTo-Json -Depth 10 | ConvertFrom-Json
                $spec.name = $s.name; $spec.negate = $s.negate; $spec.required = $s.required
                Set-Field $spec 'value' $s.fields[0].value
                $spec
            }
            $null = Invoke-Api -Method Post -Url "$base/customformat" -Body @{ name = $cf.name; includeCustomFormatWhenRenaming = $false; specifications = @($specs) } -Headers $h
        }
    }

    # HD-1080p: accept 720p, prefer 1080p, upgrade until 1080p, and never take blocked releases.
    $allowed = 'HDTV-720p', 'WEB 720p', 'WEBDL-720p', 'WEBRip-720p', 'Bluray-720p', 'HDTV-1080p', 'WEB 1080p', 'WEBDL-1080p', 'WEBRip-1080p', 'Bluray-1080p'
    $formats = @(Invoke-Api -Url "$base/customformat" -Headers $h)
    $qp = @(Invoke-Api -Url "$base/qualityprofile" -Headers $h) | Where-Object { $_.name -eq 'HD-1080p' } | Select-Object -First 1
    if ($qp) {
        foreach ($item in $qp.items) {
            $itemName = if ($item.quality) { $item.quality.name } else { $item.name }
            if ($allowed -contains $itemName) { $item.allowed = $true }
        }
        $qp.upgradeAllowed = $true
        $qp.cutoff = 9
        foreach ($fi in $qp.formatItems) {
            if ($fi.name -like 'Block:*') { $fi.score = -10000 }
        }
        foreach ($f in $formats | Where-Object { $_.name -like 'Block:*' }) {
            if (-not ($qp.formatItems | Where-Object { $_.format -eq $f.id })) {
                $qp.formatItems += [pscustomobject]@{ format = $f.id; name = $f.name; score = -10000 }
            }
        }
        $null = Invoke-Api -Method Put -Url "$base/qualityprofile/$($qp.id)" -Body $qp -Headers $h
    }
    Write-Ok "$Name is set up"
}

Write-Step 'Setting up Sonarr (series), Radarr (films) and Prowlarr (search sites)'
Set-Arr 'Sonarr' 8989 'v3' $tvDir 'tvCategory' 'tv-sonarr'
Set-Arr 'Radarr' 7878 'v3' $movieDir 'movieCategory' 'radarr'
Set-Arr 'Prowlarr' 9696 'v1' $null $null $null

$pb = 'http://127.0.0.1:9696/api/v1'
$ph = @{ 'X-Api-Key' = $keys.Prowlarr }
$tag = @(Invoke-Api -Url "$pb/tag" -Headers $ph) | Where-Object { $_.label -eq 'flaresolverr' }
if (-not $tag) { $tag = Invoke-Api -Method Post -Url "$pb/tag" -Body @{ label = 'flaresolverr' } -Headers $ph }
if (-not (@(Invoke-Api -Url "$pb/indexerProxy" -Headers $ph) | Where-Object { $_.implementation -eq 'FlareSolverr' })) {
    $proxy = @(Invoke-Api -Url "$pb/indexerProxy/schema" -Headers $ph) | Where-Object { $_.implementation -eq 'FlareSolverr' }
    Set-Prop $proxy 'name' 'FlareSolverr'
    $proxy.tags = @($tag.id)
    Set-Field $proxy 'host' 'http://127.0.0.1:8191/'
    $null = Invoke-Api -Method Post -Url "$pb/indexerProxy?forceSave=true" -Body $proxy -Headers $ph
}
$linked = @(Invoke-Api -Url "$pb/applications" -Headers $ph)
foreach ($app in @(@('Sonarr', 8989), @('Radarr', 7878))) {
    if (-not ($linked | Where-Object { $_.implementation -eq $app[0] })) {
        $a = @(Invoke-Api -Url "$pb/applications/schema" -Headers $ph) | Where-Object { $_.implementation -eq $app[0] }
        Set-Prop $a 'name' $app[0]
        $a.syncLevel = 'fullSync'
        Set-Field $a 'prowlarrUrl' 'http://127.0.0.1:9696'
        Set-Field $a 'baseUrl' "http://127.0.0.1:$($app[1])"
        Set-Field $a 'apiKey' $keys[$app[0]]
        $null = Invoke-Api -Method Post -Url "$pb/applications?forceSave=true" -Body $a -Headers $ph
    }
}
$wanted = @(Get-Content (Join-Path $Root 'settings\indexers.txt') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
$haveIdx = @(Invoke-Api -Url "$pb/indexer" -Headers $ph)
$missing = @($wanted | Where-Object { $w = $_; -not ($haveIdx | Where-Object { $_.definitionName -eq $w }) })
if ($missing.Count) {
    $schemas = @(Invoke-Api -Url "$pb/indexer/schema" -Headers $ph)
    foreach ($w in $missing) {
        $idx = $schemas | Where-Object { $_.definitionName -eq $w } | Select-Object -First 1
        if (-not $idx) { Write-Note "Prowlarr has no search site called '$w'. Check settings\indexers.txt."; continue }
        $idx.enable = $true
        $idx.appProfileId = 1
        $idx.tags = @($tag.id)
        $null = Invoke-Api -Method Post -Url "$pb/indexer?forceSave=true" -Body $idx -Headers $ph
    }
}
Write-Ok "Prowlarr has its search sites and passes them to Sonarr and Radarr"

# ---------------------------------------------------------------- 5. Jellyfin

Write-Step 'Setting up Jellyfin (watching)'
Start-App (Get-WindowsApp 'Jellyfin') $exe.Jellyfin
$jf = 'http://127.0.0.1:8096'
if (-not (Wait-Url "$jf/health")) { Stop-Install 'Jellyfin did not start. Restart the PC and run Install.cmd again.' }
$client = 'MediaBrowser Client="installer", Device="installer", DeviceId="media-server-installer", Version="1.0"'
$info = Invoke-Api -Url "$jf/System/Info/Public"
if (-not $info.StartupWizardCompleted) {
    $region = [Globalization.RegionInfo]::CurrentRegion.TwoLetterISORegionName
    $null = Invoke-Api -Method Post -Url "$jf/Startup/Configuration" -Body @{ UICulture = 'en-US'; MetadataCountryCode = $region; PreferredMetadataLanguage = $lang }
    $null = Invoke-Api -Url "$jf/Startup/User"
    $null = Invoke-Api -Method Post -Url "$jf/Startup/User" -Body @{ Name = $user; Password = $pass }
    $null = Invoke-Api -Method Post -Url "$jf/Startup/RemoteAccess" -Body @{ EnableRemoteAccess = $true; EnableAutomaticPortMapping = $false }
    $null = Invoke-Api -Method Post -Url "$jf/Startup/Complete"
}
try { $auth = Invoke-Api -Method Post -Url "$jf/Users/AuthenticateByName" -Body @{ Username = $user; Pw = $pass } -Headers @{ Authorization = $client } }
catch { $auth = $null }
if (-not $auth) {
    Write-Note "Could not sign in to Jellyfin as '$user'. If your Jellyfin login is different, Jellyfin settings are left as they are."
}
else {
$jh = @{ Authorization = "$client, Token=`"$($auth.AccessToken)`"" }
$folders = @(Invoke-Api -Url "$jf/Library/VirtualFolders" -Headers $jh)
foreach ($lib in @(@('Movies', 'movies', $movieDir), @('TV Shows', 'tvshows', $tvDir))) {
    if (-not ($folders | Where-Object { $_.Locations -contains $lib[2] })) {
        $q = "name=$([uri]::EscapeDataString($lib[0]))&collectionType=$($lib[1])&refreshLibrary=true"
        $body = @{ LibraryOptions = @{ EnableRealtimeMonitor = $true; PathInfos = @(@{ Path = $lib[2] }) } }
        $null = Invoke-Api -Method Post -Url "$jf/Library/VirtualFolders?$q" -Body $body -Headers $jh
    }
}
$me = $auth.User
$me.Configuration.SubtitleMode = 'Smart'
$me.Configuration.SubtitleLanguagePreference = (New-Object Globalization.CultureInfo $lang).ThreeLetterISOLanguageName
$null = Invoke-Api -Method Post -Url "$jf/Users/$($me.Id)/Configuration" -Body $me.Configuration -Headers $jh

# Sonarr and Radarr tell Jellyfin when something new arrives.
$jfKey = (@((Invoke-Api -Url "$jf/Auth/Keys" -Headers $jh).Items) | Where-Object { $_.AppName -eq 'media-server' } | Select-Object -First 1).AccessToken
if (-not $jfKey) {
    $null = Invoke-Api -Method Post -Url "$jf/Auth/Keys?app=media-server" -Headers $jh
    $jfKey = (@((Invoke-Api -Url "$jf/Auth/Keys" -Headers $jh).Items) | Where-Object { $_.AppName -eq 'media-server' } | Select-Object -First 1).AccessToken
}
foreach ($app in @(@('Sonarr', 8989), @('Radarr', 7878))) {
    $base = "http://127.0.0.1:$($app[1])/api/v3"
    $h = @{ 'X-Api-Key' = $keys[$app[0]] }
    if (-not (@(Invoke-Api -Url "$base/notification" -Headers $h) | Where-Object { $_.implementation -eq 'MediaBrowser' })) {
        $n = @(Invoke-Api -Url "$base/notification/schema" -Headers $h) | Where-Object { $_.implementation -eq 'MediaBrowser' } | Select-Object -First 1
        Set-Prop $n 'name' 'Jellyfin'
        foreach ($e in 'onDownload', 'onUpgrade', 'onRename', 'onSeriesDelete', 'onEpisodeFileDelete', 'onMovieDelete', 'onMovieFileDelete') {
            if ($n.PSObject.Properties[$e]) { $n.$e = $true }
        }
        Set-Field $n 'host' '127.0.0.1'
        Set-Field $n 'port' 8096
        Set-Field $n 'apiKey' $jfKey
        Set-Field $n 'updateLibrary' $true
        $null = Invoke-Api -Method Post -Url "$base/notification?forceSave=true" -Body $n -Headers $h
    }
}
}

# Let TVs, phones and tablets on the home network reach Jellyfin and Seerr.
$rules = @(@('Jellyfin Server (LAN)', 'TCP', 8096), @('Jellyfin Discovery (LAN)', 'UDP', 7359), @('Seerr (LAN)', 'TCP', 5055))
foreach ($r in $rules) {
    if (-not (Get-NetFirewallRule -DisplayName $r[0] -ErrorAction SilentlyContinue)) {
        $null = New-NetFirewallRule -DisplayName $r[0] -Direction Inbound -Protocol $r[1] -LocalPort $r[2] -Profile Private -Action Allow
    }
}
Write-Ok 'Jellyfin has Movies and TV Shows'

# Windows only lets other devices in on networks marked Private.
$lan = Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $_.IPv4Connectivity -eq 'Internet' } | Select-Object -First 1
if ($lan -and $lan.NetworkCategory -eq 'Public') {
    Write-Note "Your network '$($lan.Name)' is set to Public, so the TV cannot see this PC."
    $answer = if ($cfg.Contains('SET_PRIVATE')) { $cfg.SET_PRIVATE } else { Read-Answer 'Is this your home network? Set it to Private so the TV can connect (Y/N)' 'Y' }
    if ($answer -match '^[Yy]') {
        Set-NetConnectionProfile -InterfaceIndex $lan.InterfaceIndex -NetworkCategory Private
        Write-Ok 'Network set to Private'
    }
    else { Write-Note 'Left as Public. TVs and phones will not reach this PC until it is Private.' }
}
else { Write-Ok 'Other devices at home can reach Jellyfin and Seerr' }

# A sleeping PC disappears from the TV.
if (-not $cfg.Contains('KEEP_AWAKE')) {
    $cfg.KEEP_AWAKE = if ((Read-Answer 'Stop this PC sleeping while plugged in, even with a laptop lid closed, so the TV can always reach it (Y/N)' 'Y') -match '^[Yy]') { 'yes' } else { 'no' }
    Save-EnvFile $cfg
}
if ($cfg.KEEP_AWAKE -eq 'yes') {
    powercfg /change standby-timeout-ac 0
    # Closing a laptop lid sleeps it too, whatever the timeout says. Desktops ignore this.
    powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION 0
    powercfg /setactive SCHEME_CURRENT
    Write-Ok 'This PC stays awake while plugged in, even with the lid closed (the screen can still turn off)'
}

# The apps start once at sign-in, or only from Start.cmd. An app that you close stays closed.
if (-not $cfg.START_AT_SIGNIN) {
    $cfg.START_AT_SIGNIN = if ((Read-Answer 'Start the apps when you sign in (Y/N)' 'Y') -match '^[Yy]') { 'yes' } else { 'no' }
    Save-EnvFile $cfg
}
$startAtSignIn = $cfg.START_AT_SIGNIN -eq 'yes'
Set-StartAtSignIn $startAtSignIn
foreach ($app in $WindowsApps | Where-Object { $_.Service }) {
    if (Get-Service $app.Service -ErrorAction SilentlyContinue) {
        # After a crash Windows waits 5 seconds and restarts it; from the third crash in a day, 60 seconds.
        # Windows does not count it as a crash when you stop the service yourself.
        $null = sc.exe failure $app.Service reset= 86400 actions= restart/5000/restart/5000/restart/60000
    }
}
if ($startAtSignIn) { Write-Ok 'The apps start when you sign in. Stop.cmd closes them, and they stay closed' }
else { Write-Ok 'The apps start only when you double-click Start.cmd' }

# ---------------------------------------------------------------- 6. Docker apps: Seerr, Bazarr, FlareSolverr

if (-not $dockerReady) {
    # Docker Desktop needs one restart after it is installed. If that has happened, it only needs opening.
    $dockerApp = "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe"
    $restartDone = $false
    try {
        $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
        $restartDone = (Test-Path $dockerApp) -and $boot -gt (Get-Item $dockerApp).CreationTime
    } catch { }
    Write-Host ''
    if ($restartDone) {
        $stage = 'docker'
        $message = (Convert-ForPage 'Docker Desktop is installed but not running yet. Open it, wait until it says Engine running, then run Install.cmd again. No need to restart again.') -creplace 'click Try again', 'click Finish setup'
    }
    else {
        $stage = 'restart'
        $message = 'Almost done. Restart the PC, open Docker Desktop once and accept its terms, then run setup again to finish Seerr and Bazarr.'
    }
    Write-Host $message -ForegroundColor Yellow
    Add-ProgressLine 'NOTE' $message
    Set-Stage $stage $message
    Wait-Enter
    exit 0
}

Write-Step 'Starting Seerr, Bazarr and FlareSolverr in Docker (the first time takes a few minutes)'
$bazarrHome = Join-Path $env:USERPROFILE '.bazarr'
$null = New-Item -ItemType Directory -Force -Path $bazarrHome, (Join-Path $env:USERPROFILE '.jellyseerr')
Copy-Item (Join-Path $Root 'bazarr\forced_guard.py') (Join-Path $bazarrHome 'forced_guard.py') -Force
# Containers made earlier by hand keep running as they are; only missing ones are created.
$toStart = @('seerr', 'bazarr', 'flaresolverr' | Where-Object { -not (docker ps -a --filter "name=^$_$" --format '{{.Names}}') })
if ($toStart.Count) {
    docker compose up -d @toStart
    if ($LASTEXITCODE -ne 0) { Stop-Install 'Docker could not start the apps. Check Docker Desktop is running, then run Install.cmd again.' }
}
foreach ($u in 'http://127.0.0.1:5055/api/v1/status', 'http://127.0.0.1:6767', 'http://127.0.0.1:8191') {
    if (-not (Wait-Url $u 300)) { Stop-Install "Something in Docker did not start ($u). Run Start.cmd to see what is wrong." }
}
Write-Ok 'All three are running'

Write-Step 'Setting up Bazarr (subtitles)'
$yamlPath = Join-Path $bazarrHome 'config\config.yaml'
for ($i = 0; $i -lt 40 -and -not ((Test-Path $yamlPath) -and (Select-String -Path $yamlPath -Pattern 'apikey' -Quiet)); $i++) { Start-Sleep 3 }
$bazarrKey = ((Select-String -Path $yamlPath -Pattern '^\s+apikey:\s*(\S+)' | Select-Object -First 1).Matches[0].Groups[1].Value).Trim("'", '"')
$bh = @{ 'X-API-KEY' = $bazarrKey }
$current = Invoke-Api -Url 'http://127.0.0.1:6767/api/system/settings' -Headers $bh
$langName = (New-Object Globalization.CultureInfo $lang).EnglishName
$providers = @($current.general.enabled_providers) + @('animetosho', 'embeddedsubtitles', 'gestdown', 'subf2m', 'subtitlecat', 'subtitulamostv', 'tvsubtitles', 'yifysubtitles')
if ($cfg.OPENSUBTITLES_USER) { $providers += 'opensubtitlescom' }
$providers = @($providers | Where-Object { $_ } | Sort-Object -Unique)
$pairs = @(
    @('settings-general-use_sonarr', 'true'), @('settings-general-use_radarr', 'true'),
    @('settings-sonarr-ip', 'host.docker.internal'), @('settings-sonarr-port', '8989'), @('settings-sonarr-apikey', $keys.Sonarr),
    @('settings-radarr-ip', 'host.docker.internal'), @('settings-radarr-port', '7878'), @('settings-radarr-apikey', $keys.Radarr),
    @('settings-general-path_mappings', "$media\,/media/"), @('settings-general-path_mappings_movie', "$media\,/media/"),
    @('settings-subsync-use_subsync', 'true'), @('settings-subsync-gss', 'true'),
    @('settings-subsync-max_offset_seconds', '300'), @('settings-subsync-no_fix_framerate', 'false'),
    @('settings-subf2m-user_agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36'),
    @('settings-general-use_postprocessing', 'true'), @('settings-general-use_postprocessing_threshold', 'false'),
    @('settings-general-postprocessing_cmd', '/lsiopy/bin/python3 /config/forced_guard.py {{subtitles}} {{provider}} {{subtitle_id}} {{series_id}} {{episode_id}}'))
if ($cfg.OPENSUBTITLES_USER) {
    $pairs += , @('settings-opensubtitlescom-username', $cfg.OPENSUBTITLES_USER)
    $pairs += , @('settings-opensubtitlescom-password', $cfg.OPENSUBTITLES_PASSWORD)
}
foreach ($p in $providers) { $pairs += , @('settings-general-enabled_providers', $p) }
# Only create a language profile on a new Bazarr, so a repair keeps your own profiles.
$profiles = @(Invoke-Api -Url 'http://127.0.0.1:6767/api/system/languages/profiles' -Headers $bh)
if (-not $profiles.Count) {
    $langProfile = @(@{ profileId = 1; name = "$langName + foreign lines"; cutoff = $null; mustContain = @(); mustNotContain = @(); originalFormat = 0; tag = $null
            items = @(
                @{ id = 1; language = $lang; audio_exclude = 'False'; audio_only_include = 'False'; hi = 'False'; forced = 'False' },
                @{ id = 2; language = $lang; audio_exclude = 'False'; audio_only_include = 'False'; hi = 'False'; forced = 'True' }) })
    $pairs += , @('languages-enabled', $lang)
    $pairs += , @('languages-profiles', (ConvertTo-Json -InputObject $langProfile -Depth 10 -Compress))
    $pairs += , @('settings-general-serie_default_enabled', 'true')
    $pairs += , @('settings-general-serie_default_profile', '1')
    $pairs += , @('settings-general-movie_default_enabled', 'true')
    $pairs += , @('settings-general-movie_default_profile', '1')
}
$body = ($pairs | ForEach-Object { [uri]::EscapeDataString($_[0]) + '=' + [uri]::EscapeDataString([string]$_[1]) }) -join '&'
$null = Invoke-Api -Method Post -Url 'http://127.0.0.1:6767/api/system/settings' -Body $body -Headers $bh -Form
Write-Ok "Bazarr finds $langName subtitles, syncs them and adds translated foreign-language lines"

Write-Step 'Setting up Seerr (requests)'
$sr = 'http://127.0.0.1:5055/api/v1'
$public = Invoke-Api -Url "$sr/settings/public"
if (-not $public.initialized) {
    $ss = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $null = Invoke-Api -Method Post -Url "$sr/auth/jellyfin" -Session $ss -Body @{
        username = $user; password = $pass; hostname = 'host.docker.internal'; port = 8096; useSsl = $false; urlBase = ''
        email = "$(if ($user -replace '[^A-Za-z0-9._-]', '') { $user -replace '[^A-Za-z0-9._-]', '' } else { 'admin' })@media.local"; serverType = 2 }
    $libs = @(Invoke-Api -Url "$sr/settings/jellyfin/library?sync=true" -Session $ss)
    $null = Invoke-Api -Url "$sr/settings/jellyfin/library?enable=$(($libs.id) -join ',')" -Session $ss
    foreach ($app in @(@('sonarr', 'Sonarr', 8989, $keys.Sonarr, $tvDir), @('radarr', 'Radarr', 7878, $keys.Radarr, $movieDir))) {
        $conn = @{ hostname = 'host.docker.internal'; port = $app[2]; apiKey = $app[3]; useSsl = $false; baseUrl = '' }
        $test = Invoke-Api -Method Post -Url "$sr/settings/$($app[0])/test" -Body $conn -Session $ss
        $prof = @($test.profiles | Where-Object { $_.name -eq 'HD-1080p' })[0]
        if (-not $prof) { $prof = @($test.profiles)[0] }
        $body = $conn + @{ name = $app[1]; activeProfileId = $prof.id; activeProfileName = $prof.name; activeDirectory = $app[4]
            is4k = $false; isDefault = $true; enableSeasonFolders = $true; syncEnabled = $true; preventSearch = $false
            tags = @(); animeTags = @(); seriesType = 'standard'; animeSeriesType = 'anime'; minimumAvailability = 'released'
            externalUrl = "http://127.0.0.1:$($app[2])" }
        $null = Invoke-Api -Method Post -Url "$sr/settings/$($app[0])" -Body $body -Session $ss
    }
    $null = Invoke-Api -Method Post -Url "$sr/settings/initialize" -Session $ss -Body @{}
}
Write-Ok 'Seerr sends requests to Sonarr and Radarr'

# ---------------------------------------------------------------- 7. Done

$ip = Get-LanAddress
Write-Host ''
Write-Host 'All done. Log in everywhere with the username and password you chose.' -ForegroundColor Green
Write-Host ''
Write-Host '  Request films and series:  http://127.0.0.1:5055'
Write-Host '  Watch on this PC:          http://127.0.0.1:8096'
if ($ip) { Write-Host "  Watch on a TV or phone:    Jellyfin app, server address http://${ip}:8096" }
Write-Host ''
Write-Host 'From now on, double-click Start.cmd to start everything and check it is working.'
Write-Host 'Double-click Stop.cmd to close everything and free the memory.'
Write-Host ''
Add-ProgressLine 'DONE' "http://${ip}:8096"
Set-Stage 'done' "http://${ip}:8096"
Wait-Enter
