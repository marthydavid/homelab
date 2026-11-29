# Notifications (ntfy)

```
Alertmanager (nas) ─webhook─▶ ntfy-alertmanager ─┐
Sonarr/Radarr/Prowlarr ──────────────────────────┼─▶ ntfy (nas) ─▶ ntfy.sh APNs wake-up ─▶ iPhone
                                                 ┘     (auth: deny-all, token for publishers)
Watchdog ─▶ healthchecks.io (dead-man's switch, not wired yet)
```

| level  | topic            | ntfy priority | produced by                                   |
|--------|------------------|---------------|-----------------------------------------------|
| page   | `homelab-page`   | 5             | Alertmanager `severity=critical`              |
| notify | `homelab-notify` | 3             | Alertmanager `severity=warning`, *arr health  |
| digest | `homelab-digest` | -             | not built yet                                 |

No quiet hours: the iPhone Sleep focus decides what gets through.

## Apps

- `monitoring/ntfy` (ns `ntfy`): server at https://ntfy.pecs.marthy.xyz. `server.yml` (users, token) is rendered by an
  ExternalSecret from Vault.
- `monitoring/ntfy-alertmanager` (ns `cattle-monitoring-system`): bridge, also creates the `ntfy-bridge-webhook`
  secret that Alertmanager mounts.
- `truenas/arr-notifications`: PostSync Job that upserts a connection named `ntfy` in Sonarr, Radarr and
  Prowlarr via their APIs (health issue and manual-interaction events only). Existing Slack connections are left alone.

## Vault `secret/ntfy`

| key               | value                                                          |
|-------------------|----------------------------------------------------------------|
| `publisher_token` | `tk_` + 29 lowercase alphanumerics                             |
| `publisher_hash`  | bcrypt of a random password (the user is only used via token)  |
| `phone_hash`      | bcrypt of the password you log in with on the iPhone           |
| `bridge_password` | random string, Alertmanager -> bridge basic auth               |

Generate the values (bcrypt needs `htpasswd` from apache2-utils, or any bcrypt tool), then write them in one go:

```bash
PHONE_PW=$(openssl rand -base64 18); echo "iPhone password: $PHONE_PW"
vault kv put secret/ntfy \
  publisher_token="tk_$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 29)" \
  publisher_hash="$(htpasswd -nbBC 10 x "$(openssl rand -hex 16)" | cut -d: -f2)" \
  phone_hash="$(htpasswd -nbBC 10 x "$PHONE_PW" | cut -d: -f2)" \
  bridge_password="$(openssl rand -hex 16)"
```

After changing the values, ExternalSecrets refresh within an hour and Reloader restarts ntfy and the bridge.

## iPhone

Install the ntfy app, add the server `https://ntfy.pecs.marthy.xyz` with user `phone`, then subscribe to
`homelab-page` and `homelab-notify`. The phone must reach that URL (LAN/VPN, or expose the ingress): the ntfy.sh relay
only wakes the app, the message itself is fetched from our server.

## Test

```bash
TOKEN=$(kubectl --context sm4 -n cattle-monitoring-system get secret ntfy-alertmanager-config -o jsonpath='{.data.config}' | base64 -d | awk '/access-token/{print $2}')
curl -H "Authorization: Bearer $TOKEN" -H "Priority: 5" -d "test page" https://ntfy.pecs.marthy.xyz/homelab-page
```

## Still open

- Watchdog -> healthchecks.io receiver (needs the ping URL in Vault).
- metal1 Alertmanager -> same bridge.
- Daily digest topic.
- seerr has no API-driven setup here, configure its ntfy agent by hand.
