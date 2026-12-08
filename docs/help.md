# When something goes wrong

Start by double-clicking **Start.cmd**. It starts anything that has stopped and checks each app can reach the others. If that does not help, find your problem below.

## The TV or phone cannot find Jellyfin

- Type the address by hand in the Jellyfin app, such as `http://192.168.1.20:8096`. The installer showed it at the end. To see it again, run Start.cmd or type `ipconfig` in PowerShell and use the **IPv4 Address**.
- The PC's network must be set to **Private**: **Settings > Network & internet > Wi-Fi or Ethernet >** your network **> Private network**.
- The PC must be on and Docker Desktop running.

## I requested something and nothing happened

1. Open **Sonarr** (series, http://localhost:8989) or **Radarr** (films, http://localhost:7878) and click **Activity**.
2. **Empty queue:** no search site had it. Add more sites in Prowlarr (see **Search sites** in the README), then click the title in Sonarr or Radarr and press **Search**.
3. **Stuck in the queue:** open **qBittorrent** (http://localhost:8080). A download with no sources will not finish. Remove it in Sonarr or Radarr with **Blocklist and search** ticked, so another copy is tried.

## Subtitles are missing or out of sync

- Bazarr checks for subtitles every few hours by itself. To hurry it, open **Bazarr** (http://localhost:6767), find the series or film, and click **Search**.
- Out of sync: in Bazarr, open the episode, click the subtitle's menu, and choose **Sync**. New subtitles are synced automatically.
- More subtitles are found with a free OpenSubtitles.com account. To add one later, open `.env`, delete the `OPENSUBTITLES_USER` line, save, and run Install.cmd.

## Foreign-language lines are not translated

Some shows have scenes in made-up or foreign languages. Their translations come in a separate small "forced" subtitle file. Bazarr fetches it, and `forced_guard.py` merges it into the main subtitles. Two things it handles for you:

- A full subtitle wrongly labelled "forced" is rejected and blocked, so it is not downloaded again.
- If the forced file's timing does not match your copy of the episode, it is not merged. It notes this in `forced_review.log` in your `.bazarr` folder.

For some episodes no translated subtitle exists anywhere. Those lines stay untranslated.

## Docker Desktop says it needs WSL or virtualisation

Docker Desktop needs Windows' virtualisation switched on. Follow the link Docker Desktop shows. On most PCs, running `wsl --install` in PowerShell as administrator and restarting is enough.

## OpenSubtitles says the password is wrong

Accounts made on the old opensubtitles.org site need a separate password for opensubtitles.com. Sign in at opensubtitles.com, set a new password, then open `.env`, delete the two `OPENSUBTITLES` lines, save, and run Install.cmd. Free accounts can download 20 subtitles a day.

## Jellyfin will not save watched status or settings

Do not open Jellyfin's database files with other programs, even just to look: it can leave them locked so Jellyfin cannot write. Restart the **Jellyfin Server** service (search Windows for **Services**) to fix it.
