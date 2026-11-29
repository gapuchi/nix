# Arr stack — Docker Compose equivalent

Mirrors the **calculus** media pipeline from the Nix modules (`arr`, `qbittorrent`, `tdarr`, `jellyfin`, `plex`) plus the **haddock** Tdarr worker.

| Nix | Docker |
|-----|--------|
| `modules/nixos/arr.nix` | `flaresolverr`, `prowlarr`, `sonarr`, `radarr`, `seerr` |
| `modules/nixos/qbittorrent.nix` + `vpnNamespaces.proton` | `gluetun` + `qbittorrent` (`network_mode: service:gluetun`) |
| `qbittorrent-proton-forward` (natpmpc loop) | Gluetun `VPN_PORT_FORWARDING_*` + WebUI `setPreferences` |
| `modules/nixos/tdarr.nix` (server) | `tdarr` in `compose.yaml` |
| `tdarrNode` on haddock | `compose.tdarr-node.yaml` |
| `jellyfin` / `plex` | same services in `compose.yaml` |
| Caddy → `127.0.0.1:<port>` | Compose publishes those ports on `127.0.0.1` (keep host Caddy) |
| Caddy → `192.168.15.1:8090` (qbit) | `127.0.0.1:8090` via Gluetun port publish |
| `media` group + `UMask=0002` | `PUID` / `PGID` / `UMASK=002` |
| Snowy NFS `${mountPoint}` | host mount → `MEDIA_ROOT` bind (`/data` in containers) |
| Downloads `${snowy}/downloads` | `${MEDIA_ROOT}/downloads` → `/data/downloads` in qBittorrent |

## Quick start (calculus)

```bash
cd docker
cp .env.example .env
# Set MEDIA_ROOT, CONFIG_ROOT, WIREGUARD_PRIVATE_KEY, PUID/PGID
mkdir -p "$CONFIG_ROOT"/{prowlarr,sonarr,radarr,seerr,gluetun,qbittorrent,tdarr/{server,configs,logs,temp},jellyfin,plex/transcode}
mkdir -p "$MEDIA_ROOT/downloads" "$QBIT_INCOMPLETE"
docker compose up -d
```

Point Sonarr/Radarr root folders at `/data/...` (TV/movies under Snowy) and the download client at qBittorrent `http://gluetun:8090` **from other containers** — or from the host use `http://127.0.0.1:8090`. Prowlarr → FlareSolverr at `http://flaresolverr:8191`.

### qBittorrent first boot

1. Open `http://127.0.0.1:8090`, set credentials.
2. Enable **Bypass authentication for clients on localhost** (Gluetun must POST `listen_port` without a cookie).
3. Set save path `/data/downloads`, incomplete `/data/incomplete`.
4. Match Nix prefs if you want parity: queueing on, max 10 active downloads / 50 torrents, share ratio 1, max seeding 1440 minutes, UPnP off.
5. `docker compose restart gluetun qbittorrent` so port-forward hooks apply.

WireGuard key material is the same as `age.secrets.proton-wg` in nix-private — do not commit `.env` or the conf file.

## Tdarr worker (haddock)

```bash
cd docker
# .env: MEDIA_ROOT (same library path layout), TDARR_SERVER_IP=<calculus tailscale IP>
docker compose -f compose.tdarr-node.yaml up -d
```

In the Tdarr UI, configure the node as **mapped** with 1 GPU transcode worker and 1 CPU healthcheck (Nix `transcodeGPU = 1`, `healthcheckCPU = 1`). Transcoding only happens while this host is up and on the home LAN with Snowy mounted — same constraint as Nix.

## What this does not replace

- Caddy / Pi-hole / Homepage / Gatus / lab DNS — leave those on Nix (or re-home separately).
- Exact Proton netns addressing (`192.168.15.0/24`); Gluetun uses its own interface naming but the same kill-switch idea.
- systemd `RequiresMountsFor` on Snowy — ensure NFS is mounted before `docker compose up` (e.g. `RequiresMountsFor` on a unit that runs compose, or a simple mount check).

## Ports (localhost unless noted)

| Service | Port |
|---------|------|
| FlareSolverr | 8191 |
| Seerr | 5055 |
| Prowlarr | 9696 |
| Sonarr | 8989 |
| Radarr | 7878 |
| qBittorrent WebUI | 8090 |
| Tdarr WebUI | 8265 |
| Tdarr server | 8266 (published for the node) |
| Jellyfin | 8096 |
| Plex | 32400 (all interfaces) |
