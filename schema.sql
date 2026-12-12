CREATE TABLE batch (
 identity text PRIMARY KEY, received_at timestamptz, node text, session bigint,
 seq bigint, status integer, raw_us numeric[], average_us numeric, moisture_pct numeric,
 UNIQUE(node,session,seq)
);
CREATE INDEX ON batch(received_at);
CREATE TABLE serial_sample (
 identity text PRIMARY KEY, received_at timestamptz, uptime_ms bigint,
 sample bigint, elapsed_us numeric, medium text
);
CREATE VIEW raw_sample AS SELECT b.identity,b.received_at,b.node,b.session,b.seq,b.status,
 s.position,s.us FROM batch b CROSS JOIN LATERAL unnest(raw_us) WITH ORDINALITY s(us,position);
CREATE VIEW batch_stats AS SELECT b.*,s.* FROM batch b CROSS JOIN LATERAL
 (SELECT avg(NULLIF(us,-1)) AS mean_us,min(NULLIF(us,-1)) AS min_us,max(NULLIF(us,-1)) AS max_us,
 count(*) FILTER(WHERE us=-1) AS failures FROM unnest(raw_us) us) s;
CREATE ROLE moisture_reader LOGIN PASSWORD :'reader';
GRANT SELECT ON ALL TABLES IN SCHEMA public TO moisture_reader;
\ir split-batches.sql
