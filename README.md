# Moisture sensor database

On the Linux PC, clone the moisture-monitoring branch into ~/workspace/moisture-db.
Use Docker, docker-compose, Python 3, rsync, OpenSSH and systemd user services.
Verify SSH host trust and a working batch-mode identity for abdul@192.168.178.30 first.

    ./setup-env.sh /absolute/path/to/authorized_identity
    docker-compose up -d
    systemctl --user link "$PWD/moisture-sync.service" "$PWD/moisture-sync.timer"
    systemctl --user enable --now moisture-sync.timer
    loginctl enable-linger "$USER"
    systemctl --user start moisture-sync.service

Open http://127.0.0.1:3101/d/moisture-sensor on the PC. Sign in as admin with
GRAFANA_PASSWORD from .env. PostgreSQL uses the internal Compose network.
The Grafana reader has SELECT access. Dashboard JSON and provisioning are versioned.

    docker-compose ps
    systemctl --user list-timers moisture-sync.timer
    journalctl --user -u moisture-sync.service -n 40
    python3 ingest.py ~/workspace/Agri_node/artifacts/*/sensor_collector.log
    python3 ingest.py ~/workspace/Agri_node/logs/serial/*.csv ~/workspace/Agri_node/logs/serial/*.log

Every two minutes rsync copies changed Pi logs, including available rotations.
Each changed file imports in one transaction. Batch identity uses node, session
and sequence; serial captures use the recorded fields. A successful import
records the local file hash. Replaying a file is safe. Recovery after a PC outage
covers logs still present on the Pi or retained as local copies. Archive original
captures separately for recovery beyond the Pi rotation window.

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
The branch provides the schema and dashboard. To pause the stack use
`systemctl --user stop moisture-sync.timer` and `docker-compose stop`.
Resume with `docker-compose up -d` and `systemctl --user start moisture-sync.timer`.
