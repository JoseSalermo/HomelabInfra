# Homelab Infra

Shared local infrastructure for home applications.

## Services

- `vault`: persistent single-node HashiCorp Vault server for local application secrets.
- `immich/`: Immich photo index (read-only over the QuMagie share) + ImmichFrame TV slideshow. Separate compose project; see [immich/README.md](immich/README.md).

## Quick Start

```bash
cp -n .env.example .env
docker compose up -d vault
```

Vault UI:

```text
http://localhost:8200
```

Setup details are in [docs/vault.md](docs/vault.md).
