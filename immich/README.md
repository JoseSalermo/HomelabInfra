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

## Albums by place

ImmichFrame always shows photos in random order and cannot filter by place, but it can
filter by album. `location_albums.py` makes one album per country and year (for example
`Place: Spain 2019`) from each photo's GPS location and date, so the slideshow can show one
trip or a few. It only adds photos: it never removes any or deletes an album, and it
leaves albums made by hand alone. Photos without GPS are not put in any album. Years are counted in UTC, so a photo
from late on New Year's Eve can land in the next year.

1. API key: Account settings → API Keys → New API Key, name `location-albums`, with
   `map.read`, `album.read`, `album.create`, `albumAsset.create`. Save it:
   ```sh
   printf '%s' 'PASTE_KEY_HERE' > location-albums.key && chmod 600 location-albums.key
   ```
2. Look at the plan (a dry run, nothing changes):
   ```sh
   python3 location_albums.py                  # one album per country and year, 20+ photos
   python3 location_albums.py --by city        # or per city / state, and year
   python3 location_albums.py --no-per-year    # or all years together
   ```
   QTS has no Python, so on the NAS run it in a container:
   ```sh
   docker run --rm -v "$PWD":/w -w /w python:3-alpine python location_albums.py
   ```
3. Add `--apply` to create the albums. Re-run it after new photos are imported; it only
   adds what is missing.
4. To show only some places, put their album IDs (the script prints them) in
   `immichframe/Settings.yml`, then `docker compose restart immichframe`:
   ```yaml
   Accounts:
     - ...
       Albums:
         - 00000000-0000-0000-0000-000000000000   # Place: Spain 2019
   ```

## Faces and smart search (optional)

The machine-learning container always runs and idles until it is used.
To turn it on, all in the web UI:

1. Administration → Settings → Machine Learning Settings → enable → Save.
2. Administration → Job Queues → **Missing** on Smart Search and Face Detection
   (Facial Recognition follows automatically). Roughly a day or two for ~118k photos.
3. Name the people under People. ImmichFrame can then filter by person (`People:` in `Settings.yml`).

## Updates

`update.sh` runs the shared `../scripts/compose-update.sh` for this stack (pull, `up -d`,
wait until healthy, prune, phone notification through Home Assistant). Schedule and
setup are in the main [README](../README.md#weekly-updates). Log: `../logs/Immich-update.log`.

Only the `v3` tag moves (Immich ships breaking changes in major versions only), plus
ImmichFrame `latest`. Postgres and valkey are pinned by digest and change only when this
compose file is updated to match a new upstream release. Read the release notes before
moving to a new major version.
