# Advanced: install the apps yourself

Most people should use **Install.cmd** and the setup page. This page is for people who would rather install the apps their own way, or run setup from PowerShell.

The installer finds apps that are already installed, even in other folders, and skips them. So you can install the apps any way you like, then run the installer only to connect them.

## Install the apps

**With winget**, in PowerShell:

```powershell
winget install -e --id Jellyfin.Server
winget install -e --id TeamSonarr.Sonarr
winget install -e --id TeamRadarr.Radarr
winget install -e --id TeamProwlarr.Prowlarr
winget install -e --id qBittorrent.qBittorrent
winget install -e --id Docker.DockerDesktop
```

No winget? Install **App Installer** from the [Microsoft Store](https://apps.microsoft.com/detail/9NBLGGH4NNS1), or use the links below.

**Or from each app's own site:**

| App | Download |
|---|---|
| Jellyfin Server | [jellyfin.org/downloads/server](https://jellyfin.org/downloads/server) |
| Sonarr | [sonarr.tv](https://sonarr.tv/#downloads-windows) |
| Radarr | [radarr.video](https://radarr.video/#downloads-windows) |
| Prowlarr | [prowlarr.com](https://prowlarr.com/#downloads-windows) |
| qBittorrent | [qbittorrent.org/download](https://www.qbittorrent.org/download) |
| Docker Desktop | [docker.com/products/docker-desktop](https://www.docker.com/products/docker-desktop/) |

Seerr, Bazarr and FlareSolverr run in Docker. The installer fetches them at fixed versions (see `docker-compose.yml`).

## Connect them without the setup page

From the setup folder in PowerShell. The installer asks its questions in the window:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1   # asks the questions, then sets up and links every app
powershell -ExecutionPolicy Bypass -File .\start.ps1     # starts anything stopped and tests every connection
```

## Change an answer

In the setup folder, right-click the file named `.env`, choose **Open with > Notepad**, delete the line you want to change, save, and run **Install.cmd** again. Setup asks for that answer again.

## Network ports

| App | Port | Who can reach it |
|---|---|---|
| Jellyfin | 8096 | Devices on your home network |
| Seerr | 5055 | Devices on your home network |
| Sonarr, Radarr, Prowlarr, qBittorrent | 8989, 7878, 9696, 8080 | This PC, unless Windows was told to allow them (see below). qBittorrent always asks for your login; Sonarr, Radarr and Prowlarr skip it for devices on your home network |
| Bazarr, FlareSolverr | 6767, 8191 | This PC only |

Setup adds firewall rules for Jellyfin and Seerr on Private networks only. It does not open anything on your router.

If you clicked **Allow access** on a Windows Security Alert for Sonarr, Radarr or qBittorrent, Windows lets other devices reach that app too, sometimes on Public networks such as café Wi-Fi. To check, search Windows for **Allow an app through Windows Firewall**, click **Change settings**, and untick **Public** for those apps.
