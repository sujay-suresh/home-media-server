# Using a VPN (optional)

A VPN hides what you download from your internet provider. The media server works the same with or without one.

## 1. Pick a VPN that allows downloads

Use any VPN app that allows **P2P** (torrent) traffic. Proton VPN Plus and Mullvad both do.

Proton VPN's **free** plan does not allow P2P, so downloads will not work through it.

## 2. Install it and turn on two settings

1. Install the VPN's Windows app and sign in.
2. Turn on its **kill switch**. If the VPN drops, this stops your internet instead of carrying on unprotected.
3. Set it to **connect when Windows starts**.

In Proton VPN, pick a server marked with the **P2P** arrows icon.

## 3. Tie qBittorrent to the VPN (recommended)

This stops downloads completely whenever the VPN is off.

1. Open qBittorrent and go to **Tools > Options > Advanced**.
2. Set **Network interface** to your VPN (it has the VPN's name, such as "ProtonVPN").
3. Click **OK** and restart qBittorrent.

Jellyfin, Seerr and watching on your TV keep working on your home network either way.
