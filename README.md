# Moisture sensor database

On the Linux PC, clone the moisture-monitoring branch into ~/workspace/moisture-db.
Use Docker, docker-compose, Python 3 and systemd user services.

    ./setup-env.sh
    docker-compose up -d
    ./setup-endpoint.sh 192.168.178.23
    loginctl enable-linger "$USER"

The PC needs nginx, OpenSSL and a stable LAN address. Allow inbound TCP 8443
only from the Pi on the LAN interface. For this installation:

    sudo ufw allow in on wlp4s0 from 192.168.178.30 to 192.168.178.23 port 8443 proto tcp

Install the moisture-push branch from pi_sensor_collector on the Pi following
its README. Transfer .endpoint/server.crt and .endpoint/token privately.
Keep server.key on the PC. The pinned certificate expires after two years.
Provision a replacement certificate on both hosts before expiry.
The HTTPS endpoint is https://192.168.178.23:8443/rpc/submit_batches.
It accepts authenticated JSON POST requests with a batches array and returns
the number of new batches committed. nginx forwards to PostgREST over a private
Unix socket. The gateway database role can invoke the ingestion function.
The collector queues accepted packets directly and pushes them to this endpoint.

Open http://127.0.0.1:3101/d/moisture-sensor on the PC. Sign in as admin with
GRAFANA_PASSWORD from .env. PostgreSQL uses the internal Compose network.
The Grafana reader has SELECT access. Dashboard JSON and provisioning are versioned.
Editors can save dashboard changes in Grafana. UI saves persist in the Grafana volume.
Export the edited JSON to dashboards/moisture.json to version it; a later change
to the provisioned JSON can overwrite local edits.

    docker-compose ps
    systemctl --user status moisture-endpoint
    journalctl --user -u moisture-endpoint -n 40
    python3 ingest.py ~/workspace/Agri_node/artifacts/*/sensor_collector.log
    python3 ingest.py ~/workspace/Agri_node/logs/serial/*.csv ~/workspace/Agri_node/logs/serial/*.log

Pi-originated delivery uses its persistent SQLite outbox. Local archived files
can still be imported manually. Both paths deduplicate on node/session/sequence.

Raw arrays retain packet order and exact decimal microseconds. The raw_sample
view exposes one-based positions. Legacy reported means stay separate. Timestamps
without offsets use the collector's Europe/Berlin timezone. Missing fields are NULL.
Serial panels follow the time range; serial captures have no node or session.
Each node currently produces about 26,300 batches per year. Both named volumes
persist through normal restarts. Keep the full measurement history at this rate.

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
