# When something goes wrong

Start by double-clicking **Start.cmd**. It starts anything that has stopped and checks each app can reach the others.

Still stuck? The quick answers:

- **The TV can't find the server:** check the PC is on, Docker Desktop is running, and the TV and PC are on the same home network.
- **A request doesn't download:** open Sonarr (series) or Radarr (films) and click **Activity** to see whether it was found.
- **Subtitles are missing:** open Bazarr, find the film or episode and click **Search**.
- **An app won't start:** open Docker Desktop, wait for **Engine running**, then run Start.cmd again.

The details for each are below.

## Installing

### Windows will not open Install.cmd

- **Windows protected your PC:** click **More info**, then **Run anyway**.
- **Nothing happens, or a message says to extract:** extract the ZIP first (right-click it, **Extract All**, type `C:\`, **Extract**), then open `C:\home-media-server-main` and double-click **Install.cmd** there.
- **A text file opens:** you opened **install.ps1**. Close it and double-click **Install.cmd** (type **Windows Command Script**) instead.
- **Smart App Control blocked it:** Smart App Control on Windows 11 blocks files downloaded from the internet that are not from a registered publisher. Delete the extracted folder, right-click the ZIP, choose **Properties**, tick **Unblock**, click **OK**, then extract it again.

### The setup page keeps asking me to restart

Use **Restart** from the Start menu, not **Shut down**. Windows' fast startup means a shut down and power on does not count as a restart.

If the page says Docker Desktop isn't running yet, you don't need to restart again: open Docker Desktop, wait until it says **Engine running**, then click **Finish setup**.

### Docker Desktop says it needs WSL or virtualisation

Docker Desktop needs a Windows feature called WSL, and virtualisation switched on in the PC's settings.

1. Restart the PC once more and open Docker Desktop again. This fixes it on many PCs.
2. Still there? Click the Start button, type **PowerShell**, right-click **Windows PowerShell** and choose **Run as administrator**. Click **Yes**, type `wsl --install`, press Enter, wait for it to finish, then restart.
3. Still there? Virtualisation is switched off in the PC's startup settings (BIOS or UEFI). The steps differ for each make of PC: search for your PC's make and "enable virtualisation", or ask someone to help with this one step.

### The password is refused

Usernames, passwords and folders cannot contain an apostrophe ('), as it is used to save your answers. Choose ones without it.

## TV and network

### The TV or phone cannot find Jellyfin

- Type the address by hand in the Jellyfin app, such as `192.168.1.20:8096`. To see it again, double-click **Install.cmd**: it is on the last step.
- If you clicked **Cancel** on a Windows Security Alert, Windows now blocks that app. Search Windows for **Allow an app through Windows Firewall**, click **Change settings**, and tick **Private** for Jellyfin, qBittorrent and Docker Desktop Backend.
- The PC's network must be set to **Private**: **Settings > Network & internet > Wi-Fi or Ethernet >** your network **> Private network**.
- The PC must be on and Docker Desktop running.
- Test from your phone's browser at the same address. If it will not load on shared Wi-Fi (a flat, student halls or a landlord's network), the network may stop devices seeing each other. This is called client or AP isolation. Ask whoever runs the Wi-Fi to turn it off, connect the PC to the router with a cable, or use your own router.
- A laptop that went to sleep disappears from the TV. Keep it plugged in. If you unticked the sleep option during setup: in the setup folder, right-click `.env`, choose **Open with > Notepad**, delete the `KEEP_AWAKE` line, save, then double-click **Install.cmd** and click **Repair: run setup again**.

## Automatic start

### An app does not open again after it closes

The scheduled task **Home Media Server** checks the apps every 5 minutes while you are signed in.

1. Wait 5 minutes.
2. If the app is still closed, open `keep-running.log` in the setup folder. It shows each app that the task tried to start.
3. If you moved the setup folder, double-click **Install.cmd** in its new location and click **Repair: run setup again**.

The task opens apps that are closed. It does not restart an app that is open but does not respond. For that, double-click **Start.cmd**.

### Stop the automatic start

To stop it for a short time, open **Task Scheduler**, click **Task Scheduler Library**, right-click **Home Media Server** and click **Disable**. Click **Enable** to start it again.

To stop it permanently, delete the task. Then open `.env` in Notepad, change the `KEEP_RUNNING` line to `KEEP_RUNNING='no'` and save, so that a repair does not add it again.

Apps that run as Windows services, or that have a shortcut in your Startup folder, still start with Windows.

### Docker Desktop opens its window at each start

In Docker Desktop, open **Settings > General** and clear **Open Docker Dashboard when Docker Desktop starts**.

## Requests and downloads

### I requested something and nothing happened

1. Open **Sonarr** (series, http://localhost:8989) or **Radarr** (films, http://localhost:7878) and click **Activity**.
2. **Empty queue:** no search site had it. Add more sites in Prowlarr (see **Search sites** in the README), then click the title in Sonarr or Radarr and press **Search**.
3. **Stuck in the queue:** open **qBittorrent** (http://localhost:8080). A download with no sources will not finish. Remove it in Sonarr or Radarr with **Blocklist and search** ticked, so another copy is tried.

## Subtitles

### Subtitles are missing or out of sync

- Bazarr checks for subtitles every few hours by itself. To hurry it, open **Bazarr** (http://localhost:6767), find the series or film, and click **Search**.
- Out of sync: in Bazarr, open the episode, click the subtitle's menu, and choose **Sync**. New subtitles are synced automatically.
- More subtitles are found with a free OpenSubtitles.com account. To add one later, open `.env`, delete the `OPENSUBTITLES_USER` line, save, and run Install.cmd.

### Foreign-language lines are not translated

Some shows have scenes in made-up or foreign languages. Their translations come in a separate small "forced" subtitle file. Bazarr fetches it, and `forced_guard.py` merges it into the main subtitles. Two things it handles for you:

- A full subtitle wrongly labelled "forced" is rejected and blocked, so it is not downloaded again.
- If the forced file's timing does not match your copy of the episode, it is not merged. It notes this in `forced_review.log` in your `.bazarr` folder.

For some episodes no translated subtitle exists anywhere. Those lines stay untranslated.

### OpenSubtitles says the password is wrong

Accounts made on the old opensubtitles.org site need a separate password for opensubtitles.com. Sign in at opensubtitles.com, set a new password, then open `.env`, delete the two `OPENSUBTITLES` lines, save, and run Install.cmd. Free accounts can download 20 subtitles a day.

## Jellyfin

### Jellyfin will not save watched status or settings

Do not open Jellyfin's database files with other programs, even just to look: it can leave them locked so Jellyfin cannot write. Restart the **Jellyfin Server** service (search Windows for **Services**) to fix it.
