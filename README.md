# Home Media Server

Home Media Server is a setup kit for [Jellyfin](https://jellyfin.org) on Windows. It installs Jellyfin and the apps that find, download and subtitle your films and series. Then it connects the apps to each other.

You request a film or series from your phone or PC. The apps download it, get the subtitles and add it to your library. You watch it in Jellyfin on your TV, phone or tablet.

**[Download the ZIP](https://github.com/sujay-suresh/home-media-server/archive/refs/heads/main.zip)**, then follow the [installation steps](#installation). You do not need a GitHub account.

## Features

- Installs and connects all the apps from one setup page.
- Requests from any phone or PC on your home network.
- Automatically downloads, sorts and renames films and series.
- Automatically downloads subtitles in your language and syncs them.
- Adds translated subtitles for scenes in other languages, when they are available.
- Starts the apps when you sign in, or only when you want them. One double-click closes them all and frees the memory.
- Can be run again at any time to repair the setup.

## Prerequisites

- A PC with Windows 10 or 11. The PC must stay on and plugged in.
- 30 GB of free space for the apps, and more space for your films and series.
- A TV, phone or tablet on the same home network as the PC.
- About one hour, which includes one restart.

## Installation

### 1. Download the kit

1. Click [Download the ZIP](https://github.com/sujay-suresh/home-media-server/archive/refs/heads/main.zip). Your browser saves the file `home-media-server-main.zip`.
2. Open your **Downloads** folder.
3. Right-click the ZIP file and click **Properties**.
4. Select **Unblock**, then click **OK**.
5. Right-click the ZIP file and click **Extract All**.
6. Replace the path with `C:\`, then click **Extract**.

The kit is now in `C:\home-media-server-main`.

> **Note:** Do not move or delete this folder after the installation. The apps use it. Do not put it in a folder that syncs to OneDrive, because it contains your passwords.

### 2. Run the installer

1. Open `C:\home-media-server-main`.
2. Double-click **Install.cmd**. The setup page opens.
3. Enter your details, then click **Save**.
4. Click **Install**.
5. When Windows asks for permission, click **Yes**.
6. If a Windows Security Alert opens, click **Allow access**.

### 3. Restart and finish

1. When the setup page tells you to, restart the PC. The setup page opens again after you sign in.
2. Open Docker Desktop and accept the agreement.
3. Wait until Docker Desktop shows **Engine running**.
4. On the setup page, click **Finish setup**.

### Install with Git

If you use Git, clone the repository instead of downloading the ZIP:

```powershell
git clone https://github.com/sujay-suresh/home-media-server.git C:\home-media-server-main
```

Then continue from [Run the installer](#2-run-the-installer).

To install the apps yourself or use PowerShell, see [Advanced setup](docs/advanced.md).

### Windows warnings

Windows shows a warning because the scripts in this kit are not signed. You can read each script in this repository before you run it.

- **Windows protected your PC:** click **More info**, then click **Run anyway**.
- **Open File - Security Warning:** click **Run**.

### Changes to your PC

The installer makes these changes:

- It installs Jellyfin, Sonarr, Radarr, Prowlarr, qBittorrent and Docker Desktop.
- It adds three firewall rules, so that devices on your home network can connect to Jellyfin and Seerr.
- It makes the apps start when you sign in. This is optional.
- It sets your home network to **Private**. This is optional.
- It stops the PC from sleeping while it is plugged in. This is optional.

To reverse these changes, see [Uninstall](#uninstall).

## Usage

| Task | App | Address |
| --- | --- | --- |
| Request a film or series | Seerr | `http://localhost:5055` |
| Watch on this PC | Jellyfin | `http://localhost:8096` |
| Watch on a TV, phone or tablet | Jellyfin app | `http://<PC address>:8096` |

The last step of the setup page shows the address of your PC, for example `192.168.1.20`. Use the username and password that you chose during the installation.

### Watch on a TV

1. Install the **Jellyfin** app from the app store on your TV.
2. Open the app and select your server.
3. If the app does not find the server, select **Add Server** and enter the address.
4. Sign in.

For the list of supported devices, see [Jellyfin clients](https://jellyfin.org/downloads/clients). If your TV does not have the app, use a streaming device that does.

### Start and stop

| Task | Do this |
| --- | --- |
| Start all the apps and test them | Double-click **Start.cmd** |
| Close all the apps and free the memory | Double-click **Stop.cmd** |

If you chose **Start the apps when I sign in** during setup, Windows starts the apps once when you sign in. Apps that run as Windows services, usually Jellyfin and Prowlarr, start before you sign in. An app that you close stays closed until the next sign-in or until you run **Start.cmd**. To change this choice, see [Start the apps only when I want them](docs/help.md#start-the-apps-only-when-i-want-them).

## Configuration

| Setting | How to change it |
| --- | --- |
| Search sites | Open Prowlarr at `http://localhost:9696`, then click **Indexers**. To change the list before the installation, edit `settings\indexers.txt`. |
| Subtitles | See [Subtitles are missing](docs/help.md#subtitles-are-missing-or-out-of-sync). |
| VPN | Optional. See [Using a VPN](docs/vpn.md). |
| Your answers from the setup page | See [Change an answer](docs/advanced.md#change-an-answer). |

## Update or repair

### Repair the setup

1. Double-click **Install.cmd**.
2. On the last step, click **Repair: run setup again**.

The repair adds what is missing. It does not delete your settings or files.

### Get a newer version of the kit

1. If you changed `settings\indexers.txt`, make a copy of it. The new version replaces this file.
2. [Download the ZIP](https://github.com/sujay-suresh/home-media-server/archive/refs/heads/main.zip) again.
3. Unblock the ZIP file and extract it to `C:\`, as in [Download the kit](#1-download-the-kit).
4. When Windows asks, click **Replace the files in the destination**.
5. Repair the setup, as shown above.

Your answers and passwords stay in the folder, because the ZIP file does not contain `.env`. If you use Git, run `git pull` instead of steps 2 to 4.

This updates the kit only. It does not update the apps.

## Support

- Double-click **Start.cmd** first. It starts the apps and tests each connection.
- Read the [help page](docs/help.md). It gives the solutions to common problems.
- To report a bug or request a feature, open a [GitHub issue](https://github.com/sujay-suresh/home-media-server/issues).

## Uninstall

1. Double-click **Stop.cmd**.
2. In Docker Desktop, open **Containers** and delete **media-server**. Then open **Images** and delete the three images.
3. In **Settings > Apps**, uninstall Jellyfin, Sonarr, Radarr, Prowlarr, qBittorrent and Docker Desktop.
4. Press **Win + R**, type `shell:startup` and press Enter. Delete the shortcuts to these apps.
5. In **Settings > System > Power**, set the time after which the PC sleeps. On a laptop, also search Windows for **Change what closing the lid does** and set **Plugged in** to **Sleep**.

These steps are optional:

- In **Settings > Network & internet**, set your network to **Public**.
- In Windows Firewall, delete the rules **Jellyfin Server (LAN)**, **Jellyfin Discovery (LAN)** and **Seerr (LAN)**.
- In your user folder, delete `.bazarr` and `.jellyseerr`.
- In `%ProgramData%`, delete `Sonarr`, `Radarr` and `Prowlarr`.
- Delete the kit folder.

The uninstall does not delete your films and series.

## How it works

| App | Function | Runs as |
| --- | --- | --- |
| [Jellyfin](https://jellyfin.org) | Plays your films and series | Windows app |
| [Seerr](https://github.com/seerr-team/seerr) | Manages requests | Docker container |
| [Sonarr](https://sonarr.tv) | Finds, sorts and renames series | Windows app |
| [Radarr](https://radarr.video) | Finds, sorts and renames films | Windows app |
| [Prowlarr](https://prowlarr.com) | Manages the search sites | Windows app |
| [qBittorrent](https://www.qbittorrent.org) | Downloads the files | Windows app |
| [Bazarr](https://www.bazarr.media) | Manages and downloads subtitles | Docker container |
| [FlareSolverr](https://github.com/FlareSolverr/FlareSolverr) | Opens search sites that Cloudflare protects | Docker container |
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) | Runs the containers | Windows app |

The installer downloads each app from its official source. This repository contains only scripts and settings.

| File | Function |
| --- | --- |
| `Install.cmd` | Opens the setup page |
| `Start.cmd` | Starts and tests the apps |
| `install.ps1` | Installs and connects the apps |
| `Stop.cmd` | Closes the apps and frees the memory |
| `start.ps1` | The script that `Start.cmd` runs |
| `stop.ps1` | The script that `Stop.cmd` runs |
| `lib/apps.ps1` | Functions that the scripts share |
| `setup/` | The setup page and its local web server |
| `docker-compose.yml` | The three Docker containers |
| `settings/` | Search sites and download rules |
| `bazarr/forced_guard.py` | Adds translated lines to the subtitles |
| `docs/` | Help, VPN and advanced setup |

The installer saves your answers and passwords in a file named `.env` in the kit folder. Only your Windows account and administrators can read it. Git ignores this file.

## Licence

- [MIT](LICENSE)
- The Pixelify Sans font uses the [SIL Open Font License](setup/web/fonts/OFL.txt).
- The app logos belong to their owners. This project is not affiliated with them.
