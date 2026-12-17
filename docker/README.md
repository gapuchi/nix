# Arr stack (Windows)

Prowlarr, Sonarr, and Radarr via Docker Desktop.

```powershell
cd docker
copy .env.example .env
# Edit .env — set MEDIA_ROOT (e.g. D:/Media)
mkdir config\prowlarr, config\sonarr, config\radarr
docker compose up -d
```

| App | URL |
|-----|-----|
| Prowlarr | http://localhost:9696 |
| Sonarr | http://localhost:8989 |
| Radarr | http://localhost:7878 |

Put TV/movies/downloads under `MEDIA_ROOT`. In Sonarr/Radarr, use `/data/...` paths (e.g. `/data/tv`, `/data/movies`, `/data/downloads`).
