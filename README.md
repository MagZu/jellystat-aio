# Jellystat AIO (all-in-one)

[Jellystat](https://github.com/CyferShepard/Jellystat) with **PostgreSQL bundled
inside the same container** — no separate database container needed. Built for
Unraid, works anywhere Docker runs.

Image: `ghcr.io/magzu/jellystat-aio:latest` (rebuilt weekly on top of
`cyfershepard/jellystat:latest`)

## How it works

The image is the official Jellystat image plus PostgreSQL 15 from the Debian
repos. An entrypoint script:

1. Initializes a Postgres data directory under `/var/lib/postgresql` on first
   start (and auto-generates `POSTGRES_PASSWORD` / `JWT_SECRET` if you didn't
   set them, persisting them to `.jellystat-secrets` in that folder).
2. Starts Postgres listening on `127.0.0.1` only (never exposed outside the
   container).
3. Hands off to Jellystat's stock entrypoint.
4. On `docker stop`, shuts down Jellystat first, then Postgres cleanly.

If you set `POSTGRES_IP` to anything other than localhost, the bundled
Postgres is not started and Jellystat connects to your external database
instead — so the same image also works as a plain Jellystat container.

## Unraid installation

1. In Unraid, go to **Docker → Add Container**, click **Template** dropdown —
   or easier: add this repo's template URL.
   - Docker tab → scroll down → **Template Repositories** → add
     `https://github.com/MagZu/jellystat-aio` → Save. The template
     **Jellystat-AIO** then shows up under "User templates" when adding a
     container.
2. Defaults are fine: WebUI on port `3000`, data in
   `/mnt/user/appdata/jellystat-aio/postgresql`. You can leave
   `POSTGRES_PASSWORD` and `JWT_SECRET` empty — they're generated on first
   start.
3. Start the container, open the WebUI, create your Jellystat admin account
   and point it at your Jellyfin server.

## Volumes

| Container path | Purpose |
|---|---|
| `/var/lib/postgresql` | Postgres data + generated secrets. **Back this up.** |
| `/app/backend/backup-data` | Jellystat's own backup exports |

## Environment variables

| Variable | Default | Notes |
|---|---|---|
| `POSTGRES_PASSWORD` | auto-generated | Persisted to the data volume on first start |
| `JWT_SECRET` | auto-generated | Signs Jellystat login tokens |
| `POSTGRES_USER` | `postgres` | |
| `POSTGRES_DB` | `jfstat` | |
| `POSTGRES_IP` | `127.0.0.1` | Set to an external host to skip the bundled Postgres |
| `POSTGRES_PORT` | `5432` | |
| `TZ` | — | Timezone |

## Plain Docker

```bash
docker run -d --name jellystat-aio \
  -p 3000:3000 \
  -v ./jellystat-data:/var/lib/postgresql \
  ghcr.io/magzu/jellystat-aio:latest
```

## Notes

- Postgres major version is pinned to 15 (Debian bookworm). A future major
  bump would require a `pg_upgrade`/dump-restore step; the image intentionally
  won't silently jump majors on existing data.
- The GitHub Actions workflow rebuilds and pushes weekly so upstream Jellystat
  updates flow through automatically. Update the container in Unraid as usual
  (force update / check for updates).
