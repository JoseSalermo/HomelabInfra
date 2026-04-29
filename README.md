# Homelab Infra

Shared local infrastructure for home applications.

## Services

- `vault`: persistent single-node HashiCorp Vault server for local application secrets.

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
