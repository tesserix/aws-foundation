-- Run against a disposable database after the native log migration.
BEGIN;
DO $$ BEGIN
  IF EXISTS (SELECT FROM public.request_logs) THEN RAISE EXCEPTION 'expected empty test database'; END IF;
END $$;
INSERT INTO public.request_logs (id,started_at,completed_at,duration_ms,has_payload,attributes_json)
SELECT n::text,now(),now()-n*interval '1 second',0,false,'{}'
FROM generate_series(1,25002) AS n;
INSERT INTO public.request_logs (id,started_at,completed_at,duration_ms,has_payload,attributes_json)
VALUES ('expired',now()-interval '8 days',now()-interval '8 days',0,false,'{}');
DO $$ BEGIN
  IF (SELECT count(*) FROM public.request_logs) <> 25000
    OR EXISTS (SELECT FROM public.request_logs WHERE id IN ('25001','25002','expired'))
    OR NOT EXISTS (SELECT FROM public.request_logs WHERE id='1')
  THEN RAISE EXCEPTION 'log retention violated'; END IF;
END $$;
ROLLBACK;
