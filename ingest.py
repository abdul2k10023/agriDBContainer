"""Import complete capture records transactionally using the Compose database."""
import csv
import hashlib
import io
import json
import re
import subprocess
import sys
from pathlib import Path


def digest(values):
    return hashlib.sha256(json.dumps(values).encode()).hexdigest()


def batches(path):
    with path.open() as stream:
        for line in stream:
            match = re.match(r'^(?:(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d,\d+) )?DATA (.*)\n$', line)
            if not match:
                continue
            stamp, payload = match.groups()
            data = dict(field.split('=', 1) for field in payload.split())
            node, session, seq = (data.get(key) for key in ('node', 'session', 'seq'))
            identity = digest([node, session, seq] if all((node, session, seq)) else line)
            raw = data.get('us')
            yield (identity, stamp and stamp.replace(',', '.'), node, session, seq,
                   data.get('status'), '{' + raw + '}' if raw else None,
                   data.get('average_us'), data.get('moisture_pct'))


def serial(path):
    with path.open(newline='') as stream:
        for row in csv.DictReader(stream):
            values = [row.get(k) or None for k in
                      ('received_at', 'uptime_ms', 'sample', 'elapsed_us', 'medium')]
            yield (digest(values), *values)


def serial_log(path):
    pattern = re.compile(r'^(\S+) uptime=(\d+) ms sample=(\d+) elapsed_us=(-?\d+)(.*)$')
    with path.open() as stream:
        for line in stream:
            match = pattern.match(line)
            if match:
                stamp, uptime, sample, elapsed, suffix = match.groups()
                medium = re.fullmatch(r' medium=([A-Z_]+)', suffix)
                values = [stamp, uptime, sample, elapsed, medium[1] if medium else None]
                yield (digest(values), *values)


def ingest(path):
    table, rows = ('serial_sample', serial(path)) if path.suffix == '.csv' else ('batch', batches(path))
    if path.name.startswith('sensor-') and path.suffix == '.log':
        table, rows = 'serial_sample', serial_log(path)
    buf = io.StringIO()
    writer = csv.writer(buf, lineterminator='\n')
    writer.writerows(rows)
    staging = f"LIKE {table}"
    insert = f"INSERT INTO {table} SELECT * FROM incoming ON CONFLICT DO NOTHING;"
    if table == 'batch':
        common = 'identity,received_at,node,session,seq,status'
        staging = ('identity text, received_at timestamptz, node text, session bigint, '
                   'seq bigint, status integer, raw_us numeric[], average_us numeric, moisture_pct numeric')
        insert = f"""
INSERT INTO batch ({common},raw_us) SELECT {common},raw_us FROM incoming
 WHERE raw_us IS NOT NULL ON CONFLICT DO NOTHING;
INSERT INTO legacy_batch ({common},average_us,moisture_pct) SELECT {common},average_us,moisture_pct
 FROM incoming WHERE raw_us IS NULL ON CONFLICT DO NOTHING;"""
    sql = f"""BEGIN;
SET LOCAL TIME ZONE 'Europe/Berlin';
CREATE TEMP TABLE incoming ({staging}) ON COMMIT DROP;
COPY incoming FROM STDIN WITH (FORMAT csv);
{buf.getvalue()}\\.
{insert}
COMMIT;
"""
    subprocess.run(['docker-compose', 'exec', '-T', 'postgres', 'psql', '-X',
                    '-v', 'ON_ERROR_STOP=1', '-U', 'agri', '-d', 'moisture'], input=sql,
                   text=True, check=True)


if __name__ == '__main__':
    for argument in sys.argv[1:]:
        ingest(Path(argument))
