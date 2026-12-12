\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS sensor_api;
SELECT 'CREATE ROLE sensor_writer NOLOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname='sensor_writer') \gexec
SELECT 'CREATE ROLE sensor_gateway LOGIN NOINHERIT' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname='sensor_gateway') \gexec
ALTER ROLE sensor_gateway PASSWORD :'password';
GRANT sensor_writer TO sensor_gateway;
GRANT USAGE ON SCHEMA sensor_api TO sensor_writer;
CREATE OR REPLACE FUNCTION sensor_api.submit_batches(batches jsonb) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE r record; inserted integer := 0;
BEGIN
 IF jsonb_typeof(batches) IS DISTINCT FROM 'array' OR jsonb_array_length(batches) NOT BETWEEN 1 AND 100 THEN
   RAISE EXCEPTION 'expected 1 to 100 batches';
 END IF;
 FOR r IN SELECT * FROM jsonb_to_recordset(batches) AS x(node text,session bigint,seq bigint,status integer,received_at timestamptz,raw_us numeric[]) LOOP
   IF r.node IS NULL OR r.node !~ '^[0-9a-f]{16}$' OR r.session IS NULL OR r.session NOT BETWEEN 1 AND 4294967295
      OR r.seq IS NULL OR r.seq NOT BETWEEN 1 AND 4294967295 OR r.status IS NULL OR r.status>0
      OR r.received_at IS NULL OR NOT isfinite(r.received_at) OR cardinality(r.raw_us) IS DISTINCT FROM 10 OR array_ndims(r.raw_us)<>1
      OR EXISTS(SELECT FROM unnest(r.raw_us) u WHERE u IS NULL OR NOT ((u=-1 AND r.status<0) OR (u BETWEEN 0 AND 10000 AND mod(u*16,1)=0))) THEN
     RAISE EXCEPTION 'invalid sensor batch';
   END IF;
   INSERT INTO public.batch(identity,received_at,node,session,seq,status,raw_us)
   VALUES (concat_ws('/',r.node,r.session,r.seq),r.received_at,r.node,r.session,r.seq,r.status,r.raw_us)
   ON CONFLICT (node,session,seq) DO NOTHING;
   IF FOUND THEN inserted := inserted+1;
   ELSIF NOT EXISTS (SELECT FROM public.batch b WHERE (b.node,b.session,b.seq,b.status,b.raw_us)=(r.node,r.session,r.seq,r.status,r.raw_us)) THEN
     RAISE EXCEPTION 'conflicting payload for batch';
   END IF;
 END LOOP;
 RETURN inserted;
END $$;
REVOKE ALL ON FUNCTION sensor_api.submit_batches(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sensor_api.submit_batches(jsonb) TO sensor_writer;
COMMIT;
