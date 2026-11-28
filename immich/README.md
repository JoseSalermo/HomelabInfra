# Immich + ImmichFrame

Random-photo slideshow on the living room TV (via the ImmichFrame Apple TV app),
built on the QuMagie photo backups in `/share/Shared/Photos`.

- **Immich** indexes the photos **in place, read-only** (an "external library"):
  it reads date and GPS from each photo and turns GPS into City, State, Country.
  It never copies, moves or deletes originals. QuMagie keeps doing the backups.
- **ImmichFrame** shows random photos from Immich with the date and place.

| Service | URL |
|---|---|
| Immich web UI | http://10.5.251.8:2283 |
| ImmichFrame | http://10.5.251.8:8084 |

## First-time setup (on the QNAP)

```sh
cd /share/CACHEDEV1_DATA/Jose/Projects/HomelabInfra/immich
[ -f .env ] || cp .env.example .env   # BusyBox cp has no -n
# Set DB_PASSWORD to a random value (letters and digits only):
sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 32)/" .env
touch immichframe/api.key && chmod 600 immichframe/api.key   # filled in step 5
docker compose up -d immich-server immich-machine-learning database redis   # ImmichFrame comes after the API key
```

(`docker` may need the full path `/share/CACHEDEV1_DATA/.qpkg/container-station/bin/docker`.
The shared `homelab` network must already exist; the HomelabInfra Vault stack creates it.)

1. Open http://10.5.251.8:2283 and create the admin account.
2. **Turn machine learning off** (it is not running): Administration → Settings →
   Machine Learning Settings → disable. Otherwise face and smart-search jobs queue up and fail.
3. **Add the photos:** Administration → External Libraries → Create library (owner: you) →
   Add import path `/mnt/photos`, then add these exclusion patterns (QNAP thumbnails and recycle bin):
   - `**/@__thumb/**`
   - `**/.@__thumb/**`
   - `**/@Recycle/**`

   Then **Scan**. About 118k photos; the first pass runs for several hours.
   Progress: Administration → Jobs.
4. Optional: Administration → Settings → Reverse Geocoding stays **on** (it supplies the place names).
5. **API key for ImmichFrame:** Account settings → API Keys → New API Key, name `immichframe`,
   with only these permissions: `album.read`, `album.statistics`, `asset.view`, `asset.read`,
   `asset.statistics`, `face.read`, `memory.read`, `person.read`, `person.statistics`, `tag.read`.
   Paste the key (only the key, no newline) into `immichframe/api.key`:
   ```sh
   printf '%s' 'PASTE_KEY_HERE' > immichframe/api.key
   ```
6. Start ImmichFrame and check http://10.5.251.8:8084 in a browser:
   ```sh
   docker compose up -d immichframe
   ```
7. On the Apple TV, install **ImmichFrame** from the App Store and point it at `http://10.5.251.8:8084`.

Slideshow settings (interval, date format, what is shown) are in `immichframe/Settings.yml`.
After editing: `docker compose restart immichframe`.

## Faces and smart search (optional)

The machine-learning container always runs and idles until it is used.
To turn it on, all in the web UI:

1. Administration → Settings → Machine Learning Settings → enable → Save.
2. Administration → Job Queues → **Missing** on Smart Search and Face Detection
   (Facial Recognition follows automatically). Roughly a day or two for ~118k photos.
3. Name the people under People. ImmichFrame can then filter by person (`People:` in `Settings.yml`).

## Updates

`update.sh` runs `docker compose pull`, `up -d` and `image prune`, waits for Immich to
answer, logs to `data/update.log`, and reports the result to Home Assistant
(`HA_WEBHOOK_URL` in `.env`), which sends a phone notification.

Only the `v3` tag moves (Immich ships breaking changes in major versions only), plus
ImmichFrame `latest`. Postgres and valkey are pinned by digest and change only when this
compose file is updated to match a new upstream release. Read the release notes before
moving to a new major version.

Weekly schedule (Mondays 01:00, NAS local time), installed on the QNAP. QNAP rebuilds
the crontab from `/etc/config/crontab`, so add it there:

```sh
echo '0 1 * * 1 /share/CACHEDEV1_DATA/Jose/Projects/HomelabInfra/immich/update.sh >/dev/null 2>&1' >> /etc/config/crontab
crontab /etc/config/crontab && /etc/init.d/crond.sh restart
crontab -l | grep immich
```

Run it by hand any time: `./update.sh && tail data/update.log`.
