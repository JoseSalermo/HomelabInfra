# Shared Vault Setup

This repo runs a shared HashiCorp Vault service for home/lab applications.

This is intentionally simple:

- One persistent Vault container.
- File storage in the Docker volume `homelab-vault-data`.
- Manual init and unseal.
- A shared Docker network named `homelab`.
- Per-application policies and tokens.

It is not production Vault. It is appropriate for a home lab where the goal is learning and keeping app secrets out of Git.

## Start Vault

```bash
cp -n .env.example .env
docker compose up -d vault
docker compose logs -f vault
```

Vault UI:

```text
http://localhost:8200
```

## Initialize Vault Once

Only run this for a new empty Vault data volume.

```bash
mkdir -p vault/keys vault/tokens
docker compose exec -T vault vault operator init -key-shares=1 -key-threshold=1 > vault/keys/vault-init.txt
chmod 600 vault/keys/vault-init.txt
```

`vault/keys/vault-init.txt` contains the unseal key and initial root token. It is ignored by Git. Back it up somewhere private enough for home use.

The persistent Vault storage is the Docker volume named `homelab-vault-data`.

## Unseal Vault

Vault starts sealed after container or host restarts. On the QNAP, `scripts/vault-unseal.sh --cron`
runs every 15 minutes and unseals it automatically (see the README's "Weekly updates"). To do it
by hand:

```bash
VAULT_UNSEAL_KEY="$(awk -F': ' '/Unseal Key 1:/ {print $2}' vault/keys/vault-init.txt)"
docker compose exec -T vault vault operator unseal "$VAULT_UNSEAL_KEY"
```

Check status:

```bash
docker compose exec -T vault vault status
```

## Enable KV v2

Use the root token only for setup:

```bash
VAULT_ROOT_TOKEN="$(awk -F': ' '/Initial Root Token:/ {print $2}' vault/keys/vault-init.txt)"
docker compose exec -T -e VAULT_TOKEN="$VAULT_ROOT_TOKEN" vault vault secrets enable -path=secret -version=2 kv
```

If Vault says `path is already in use`, that is fine.

## Financial Market Report App

Create the read-only policy and app token:

```bash
VAULT_ROOT_TOKEN="$(awk -F': ' '/Initial Root Token:/ {print $2}' vault/keys/vault-init.txt)"
docker compose exec -T -e VAULT_TOKEN="$VAULT_ROOT_TOKEN" vault vault policy write financial-market-report /vault/policies/financial-market-report.hcl
docker compose exec -T -e VAULT_TOKEN="$VAULT_ROOT_TOKEN" vault vault token create -policy=financial-market-report -period=720h -field=token > vault/tokens/financial-market-report-token.txt
chmod 600 vault/tokens/financial-market-report-token.txt
```

`-period=720h` makes the token renewable forever, as long as it is renewed at least every
30 days. `scripts/vault-renew.sh` does that weekly (see the README's "Weekly updates").
After changing a token, recreate the app (`docker compose up -d --force-recreate`), because
`docker restart` keeps the old environment.

Write the app secrets:

```bash
VAULT_ROOT_TOKEN="$(awk -F': ' '/Initial Root Token:/ {print $2}' vault/keys/vault-init.txt)"
docker compose exec -T -e VAULT_TOKEN="$VAULT_ROOT_TOKEN" vault vault kv put secret/financial-market-report \
  FMP_API_KEY="..." \
  NEWS_API_KEY="..." \
  GMAIL_APP_PASSWORD="..."
```

Email sender and target addresses are normal FinancialMarketReport settings, not Vault secrets. Configure them on that app's Settings page.

The corresponding app `.env` should use:

```env
VAULT_ADDR=http://vault:8200
VAULT_TOKEN=<contents of vault/tokens/financial-market-report-token.txt>
VAULT_SECRET_PATH=secret/data/financial-market-report
```

## Daily Operation

After a host reboot:

```bash
docker compose up -d vault
VAULT_UNSEAL_KEY="$(awk -F': ' '/Unseal Key 1:/ {print $2}' vault/keys/vault-init.txt)"
docker compose exec -T vault vault operator unseal "$VAULT_UNSEAL_KEY"
```

Then restart any app containers that depend on Vault if they started while Vault was sealed.

## Adding More Apps

For each app:

1. Add a policy file under `vault/policies/<app>.hcl`.
2. Write app secrets under a dedicated KV path, such as `secret/<app>`.
3. Create a token with only that app policy.
4. Put that token in the app's local `.env`, not in Git.
5. Attach the app container to the `homelab` Docker network.
