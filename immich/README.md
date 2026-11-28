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
cp -n .env.example .env
# Set DB_PASSWORD to a random value (letters and digits only):
sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 32)/" .env
touch immichframe/api.key && chmod 600 immichframe/api.key   # filled in step 5
docker compose up -d immich-server database redis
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

```sh
docker compose --profile ml up -d
```

Then turn Machine Learning back on (step 2) and run the Face Detection and Smart Search jobs
under Administration → Jobs. Lets ImmichFrame filter by person (`People:` in `Settings.yml`).
