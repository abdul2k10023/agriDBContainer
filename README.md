# Moisture sensor database

## Log in to PostgreSQL

Run these two commands on the Linux PC:

```bash
cd ~/workspace/moisture-db
docker-compose exec postgres psql -U agri -d moisture
```

At the `moisture=#` prompt, type `\dt public.*` to list tables, `\d public.batch` to inspect the batch columns, or `\q` to exit.

## First-time setup

On the Linux PC, install Docker, docker-compose, Python 3, nginx and OpenSSL.
From the `moisture-monitoring` checkout at `~/workspace/moisture-db`, run:

    ./setup-env.sh
    docker-compose up -d
    ./setup-endpoint.sh 192.168.178.23
    loginctl enable-linger "$USER"

Allow the Pi to reach the PC at its stable LAN address:

    sudo ufw allow in on wlp4s0 from 192.168.178.30 to 192.168.178.23 port 8443 proto tcp

Install the moisture-push branch from pi_sensor_collector on the Pi following
its README. Transfer .endpoint/server.crt and .endpoint/token privately.
Keep server.key on the PC. The pinned certificate expires after two years.
Provision a replacement certificate on both hosts before expiry.
The Pi sends batches to `https://192.168.178.23:8443/rpc/submit_batches`.

## Open Grafana

Open http://127.0.0.1:3101/d/moisture-sensor on the PC. Sign in as admin with
GRAFANA_PASSWORD from .env. PostgreSQL uses the internal Compose network.
The Grafana reader has SELECT access. Dashboard JSON and provisioning are versioned.
Editors can save dashboard changes in Grafana. UI saves persist in the Grafana volume.
Export the edited JSON to dashboards/moisture.json to version it; a later change
to the provisioned JSON can overwrite local edits.

## Check services and import captures

    docker-compose ps
    systemctl --user status moisture-endpoint
    journalctl --user -u moisture-endpoint -n 40
    python3 ingest.py ~/workspace/Agri_node/artifacts/*/sensor_collector.log
    python3 ingest.py ~/workspace/Agri_node/logs/serial/*.csv ~/workspace/Agri_node/logs/serial/*.log

Pi-originated delivery uses its persistent SQLite outbox. Local archived files
can still be imported manually. Both paths deduplicate on node/session/sequence.

## Backup and startup

    umask 077
    docker-compose exec -T postgres pg_dump -U agri -d moisture -Fc > moisture.dump
    docker-compose stop grafana
    docker cp "$(docker-compose ps -q grafana)":/var/lib/grafana/. ./grafana-backup
    docker-compose start grafana

Keep the dump, Grafana backup and protected .env together in secure backup storage.
The branch provides the schema and dashboard. To pause the endpoint use
`systemctl --user stop moisture-endpoint`. Use `docker-compose -f docker-compose.yml
-f endpoint-compose.yml stop` to stop all three containers. Resume with the same
Compose files and `up -d`, then `systemctl --user start moisture-endpoint`.
Back up .endpoint/server.key, server.crt and token securely along with .env.

## Thread record formats

The batch table holds raw arrays and the mean_us, min_us, max_us and failures
columns. A trigger computes them on insert and update. The legacy_batch table
holds the originally reported average_us and moisture_pct. The raw_sample view
expands arrays for Grafana. Serial captures remain in serial_sample.

For an existing mixed-format database, run the migration once:

    docker-compose exec -T postgres psql -X -v ON_ERROR_STOP=1 -U agri moisture < split-batches.sql

Fresh installations apply the same migration during initialization.

## Grafana on the local network

Open https://192.168.178.23:3101 from the 192.168.178.0/24 LAN. The HTTPS
listener uses the certificate in .endpoint/server.crt. Clients can trust that
public certificate. Allow the local subnet through the Wi-Fi firewall:

    sudo ufw allow in on wlp4s0 from 192.168.178.0/24 to 192.168.178.23 port 3101 proto tcp
