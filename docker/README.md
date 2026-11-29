# Arr stack — Docker Compose

Portable *arr media stack: Prowlarr, Sonarr, Radarr, Seerr, qBittorrent behind Proton VPN (Gluetun), Jellyfin, and Plex.

## Quick start

```bash
cd docker
cp .env.example .env
# Set MEDIA_ROOT, WIREGUARD_PRIVATE_KEY, PUID/PGID
mkdir -p "$CONFIG_ROOT"/{prowlarr,sonarr,radarr,seerr,gluetun,qbittorrent,jellyfin,plex/transcode}
mkdir -p "$MEDIA_ROOT/downloads" "$QBIT_INCOMPLETE"
docker compose up -d
```

In the apps:

- Sonarr/Radarr library roots → `/data/...`
- Download client → qBittorrent at `http://gluetun:8090` (from other containers) or `http://127.0.0.1:8090` (from the host)

### qBittorrent first boot

1. Open `http://127.0.0.1:8090` and set credentials.
2. Enable **Bypass authentication for clients on localhost** (Gluetun updates `listen_port` via the API).
3. Save path `/data/downloads`, incomplete `/data/incomplete`.
4. Suggested prefs: queueing on, max 10 active downloads / 50 torrents, share ratio 1, max seeding 1440 minutes, UPnP off.
5. `docker compose restart gluetun qbittorrent` so port-forward hooks apply.

Do not commit `.env` or WireGuard keys.

## Ports (localhost unless noted)

| Service | Port |
|---------|------|
| Seerr | 5055 |
| Prowlarr | 9696 |
| Sonarr | 8989 |
| Radarr | 7878 |
| qBittorrent WebUI | 8090 |
| Jellyfin | 8096 |
| Plex | 32400 (all interfaces) |
