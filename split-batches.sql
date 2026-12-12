BEGIN;
LOCK TABLE batch IN ACCESS EXCLUSIVE MODE;
CREATE TABLE legacy_batch (
 identity text PRIMARY KEY, received_at timestamptz, node text, session bigint,
 seq bigint, status integer, average_us numeric, moisture_pct numeric,
 UNIQUE(node,session,seq)
);
CREATE INDEX ON legacy_batch(received_at);
DO $$ BEGIN
 IF EXISTS (SELECT FROM batch WHERE raw_us IS NOT NULL AND (average_us IS NOT NULL OR moisture_pct IS NOT NULL)) THEN
   RAISE EXCEPTION 'Mixed-format records require review';
 END IF;
END $$;
WITH moved AS (DELETE FROM batch WHERE raw_us IS NULL RETURNING *)
INSERT INTO legacy_batch SELECT identity,received_at,node,session,seq,status,average_us,moisture_pct FROM moved;
DROP VIEW batch_stats;
ALTER TABLE batch DROP COLUMN average_us, DROP COLUMN moisture_pct, ALTER COLUMN raw_us SET NOT NULL,
 ADD COLUMN mean_us numeric, ADD COLUMN min_us numeric, ADD COLUMN max_us numeric, ADD COLUMN failures bigint;
CREATE FUNCTION set_batch_statistics() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 SELECT avg(NULLIF(us,-1)),min(NULLIF(us,-1)),max(NULLIF(us,-1)),count(*) FILTER (WHERE us=-1)
 INTO NEW.mean_us,NEW.min_us,NEW.max_us,NEW.failures FROM unnest(NEW.raw_us) us;
 RETURN NEW;
END $$;
CREATE TRIGGER batch_statistics BEFORE INSERT OR UPDATE ON batch FOR EACH ROW EXECUTE FUNCTION set_batch_statistics();
UPDATE batch SET raw_us=raw_us;
ALTER TABLE batch ALTER COLUMN failures SET NOT NULL;
GRANT SELECT ON legacy_batch TO moisture_reader;
COMMIT;
