# Arr stack — Docker Compose

Prowlarr, Sonarr, Radarr, Seerr, qBittorrent behind Proton VPN (Gluetun), Jellyfin, and Plex.

Containers run as UID/GID `1000` (linuxserver default). Change the hardcoded `PUID`/`PGID` in `compose.yaml` if your media files are owned by someone else.

## Quick start

```bash
cd docker
cp .env.example .env   # set MEDIA_ROOT + WIREGUARD_PRIVATE_KEY
mkdir -p config/{prowlarr,sonarr,radarr,seerr,gluetun,qbittorrent,jellyfin,plex/transcode} incomplete
mkdir -p "$MEDIA_ROOT/downloads"
docker compose up -d
```

- Sonarr/Radarr library roots → `/data/...`
- Download client → `http://gluetun:8090` from other containers, or `http://127.0.0.1:8090` from the host

### qBittorrent first boot

1. Open `http://127.0.0.1:8090` and set credentials.
2. Enable **Bypass authentication for clients on localhost** (Gluetun updates `listen_port` via the API).
3. Save path `/data/downloads`, incomplete `/data/incomplete`.
4. `docker compose restart gluetun qbittorrent`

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
