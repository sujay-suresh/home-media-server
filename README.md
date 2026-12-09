# Home media server

Request a film or series from your phone or PC. It downloads, gets subtitles that are in sync, and appears in your library. Watch it on your TV, phone or tablet with Jellyfin.

Everything runs on one Windows PC. The installer downloads the apps and connects them for you.

To get started:

1. Check your PC has what it needs (below).
2. Download and extract the ZIP.
3. Open **Install.cmd**.
4. Follow the setup page.

You don't need to open PowerShell, install Docker yourself or edit any settings files.

## What you need

- A Windows 10 or 11 PC that stays switched on and plugged in. A laptop works if it stays plugged in; setup stops it sleeping, even with the lid closed.
- About 30 GB free for the apps (Docker Desktop is the biggest), plus space for your films and series
- A TV, phone or tablet on the same home network as the PC
- About an hour, including one restart

## Install

1. **Download.** On this page, click the green **Code** button, then **Download ZIP**.
2. **Extract.** Open your **Downloads** folder. Right-click the ZIP, choose **Properties**, tick **Unblock** at the bottom and click **OK**. Then right-click the ZIP again and choose **Extract All**. In the box, delete the path shown, type `C:\`, then click **Extract**. This makes the folder `C:\home-media-server-main`. Keep it there: the apps use it after setup. (Avoid **Documents** or **Desktop** if they sync to OneDrive, as your passwords are saved in this folder.)
3. **Open the installer.** Open `C:\home-media-server-main` and double-click **Install.cmd**. With file extensions hidden it shows as **Install**, type **Windows Command Script**. Don't open **install.ps1**: that is the script Install.cmd runs behind the scenes.
4. **Follow the setup page.** It opens in your browser. Enter your details and click **Install**. Click **Yes** when Windows asks for permission, and **Allow access** if a Windows Security Alert asks about Jellyfin, qBittorrent or Docker.
5. **Restart and finish setup.** The first install needs one restart for Docker Desktop. The setup page opens again by itself afterwards. Open Docker Desktop, wait until it says **Engine running**, then click **Finish setup**.

### Why Windows warns you

This kit is a set of scripts, not a signed program, so Windows does not know who made it. Ticking **Unblock** in step 2 stops it warning about every file. If you skipped that, you may see:

- **Windows protected your PC:** click **More info**, then **Run anyway**.
- **Open File - Security Warning:** click **Run**.

Every script is plain text you can read in this repository before running it. The apps themselves come from their official sources.

### What setup changes on your PC

So the TV can reach it, setup:

- installs Jellyfin, Sonarr, Radarr, Prowlarr, qBittorrent and Docker Desktop, which start with Windows
- sets your home network to **Private** if it is not (you can untick this)
- stops the PC sleeping while plugged in, even with a laptop lid closed (you can untick this)
- adds three firewall rules that let devices on your home network reach Jellyfin and Seerr

**Remove** below undoes all of it.

## Watch on your TV

1. On the TV, open its app store and install **Jellyfin**. It is free.
2. Open it. It often finds the PC by itself: pick it from the list. If not, choose **Add Server** and enter the address shown on the setup page's last step, such as `http://192.168.1.20:8096`.
3. Log in with the username and password you chose.

Jellyfin is free on Samsung (2021 or newer), LG, Android TV and Google TV, Amazon Fire TV and Roku. Find your TV at [jellyfin.org/downloads/clients](https://jellyfin.org/downloads/clients). If your TV is older or has no Jellyfin app, plug in a streaming stick that does, such as a Fire TV Stick or Chromecast with Google TV.

Phones and tablets: install **Jellyfin** from the App Store or Google Play and use the same address.

## Everyday use

You only need two apps day to day: **Seerr** to request, and **Jellyfin** to watch.

| To | Do this |
|---|---|
| Request a film or series | Open **Seerr**: http://localhost:5055, or on your phone the address shown on the setup page's last step, such as `http://192.168.1.20:5055` |
| Watch on this PC | Open **Jellyfin**: http://localhost:8096 |
| Watch on a TV, phone or tablet | Open the **Jellyfin** app |
| Start the server and check it works | Double-click **Start.cmd** |

Log in everywhere with the username and password you chose during install. Keep the PC on and connected to your home network while you watch.

Subtitles come in your chosen language. When characters speak a different language for a scene, their lines are translated in the same subtitles.

## Optional settings

### Search sites

Prowlarr keeps the list of search sites used to find films and series. It comes with 14 public search sites built in, so requests work straight away. They cover films and series from most countries, plus anime and Asian titles and Russian titles. Some internet providers block these sites.

To change them:

- **Before installing:** edit `settings\indexers.txt`.
- **Any time after:** open **Prowlarr** (http://localhost:9696), click **Indexers**, and add or delete sites. If a new site fails its test with a Cloudflare error, type `flaresolverr` under **Tags** and save.

### VPN

You don't need a VPN to install or use the media server. If you want one, see [docs/vpn.md](docs/vpn.md).

### More subtitles

A free OpenSubtitles.com account finds more subtitles. If you skipped it during setup, see **Subtitles are missing** in [docs/help.md](docs/help.md).

## Something wrong?

Double-click **Start.cmd**. It starts anything that has stopped and checks every connection. Then see [docs/help.md](docs/help.md).

## Update or repair

Double-click **Install.cmd** again and click **Repair: run setup again** on the last step. It fixes anything missing and keeps your settings and files.

## Remove

1. In Docker Desktop, open **Containers** and delete **media-server**. Then open **Images** and delete the three images.
2. Uninstall Jellyfin, Sonarr, Radarr, Prowlarr, qBittorrent and Docker Desktop from **Settings > Apps**.
3. Delete any of their shortcuts from your Startup folder (press **Win + R**, type `shell:startup`, press Enter).
4. Turn sleep back on: open **Settings > System > Power** (**Power & battery** on a laptop), then **Screen, sleep & hibernate timeouts**, and set **When plugged in, put my device to sleep after** back to 30 minutes. On a laptop, also search Windows for **Change what closing the lid does** and set **Plugged in** back to **Sleep**.
5. Optional:
   - set your network back to **Public** in **Settings > Network & internet**
   - delete the firewall rules named **Jellyfin Server (LAN)**, **Jellyfin Discovery (LAN)** and **Seerr (LAN)**
   - delete the `.bazarr` and `.jellyseerr` folders in your user folder, and the `Sonarr`, `Radarr` and `Prowlarr` folders in `C:\ProgramData`
   - delete the setup folder itself

Your films and series stay in your media folder.

## How it works

| App | Job | Runs as |
|---|---|---|
| [Jellyfin](https://jellyfin.org) | Plays your films and series on any screen | Windows app |
| [Seerr](https://github.com/seerr-team/seerr) | Where you request things | Docker |
| [Sonarr](https://sonarr.tv) / [Radarr](https://radarr.video) | Find and organise series / films | Windows app |
| [Prowlarr](https://prowlarr.com) | Keeps the list of search sites | Windows app |
| [qBittorrent](https://www.qbittorrent.org) | Downloads | Windows app |
| [Bazarr](https://www.bazarr.media) | Finds subtitles, syncs them and adds foreign-language lines | Docker |
| [FlareSolverr](https://github.com/FlareSolverr/FlareSolverr) | Gets past "checking your browser" pages on some sites | Docker |
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) | Runs the three Docker apps. Free for home use | Windows app |

All apps come from their official releases. This repository holds no programs, only the scripts and settings that connect them.

| File | What it is |
|---|---|
| `Install.cmd` | Start here. Opens the setup page |
| `Start.cmd` | Starts the server and checks it |
| `setup/` | The setup page and the small PowerShell helper that serves it on this PC only (`server.ps1`) |
| `install.ps1` | The installer the setup page runs. You don't need to open it |
| `start.ps1` | The script behind Start.cmd |
| `lib/apps.ps1` | Where each app lives and how to start it, shared by both scripts |
| `docker-compose.yml` | The three Docker apps. The installer manages it |
| `settings/` | Search sites and the rules that block fake or poor releases |
| `bazarr/forced_guard.py` | Merges foreign-language lines into subtitles, in any language |
| `.env` | Created by the installer: your answers and passwords. Only your Windows account and administrators can read it. Stays on your PC, never uploaded |
| `docs/` | Help, the VPN guide, and [advanced setup](docs/advanced.md) for installing the apps yourself |

## Licence and logos

The scripts and setup page are under the MIT licence (see `LICENSE`). The app logos shown in the setup page belong to their owners and are used only to show which app is which; this project is not made by or affiliated with any of them. The Pixelify Sans font is under the SIL Open Font License (`setup/web/fonts/OFL.txt`).
