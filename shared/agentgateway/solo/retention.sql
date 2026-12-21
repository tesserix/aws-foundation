-- Apply once after Solo creates its request log tables. Run as the gateway DB owner.
-- Count only this table's rows. Serializing the counter also coordinates both replicas.
BEGIN;
SET LOCAL lock_timeout = '3s';
LOCK TABLE public.request_logs IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE IF NOT EXISTS public.gateway_log_count (
  singleton boolean PRIMARY KEY CHECK (singleton),
  entries bigint NOT NULL
);
INSERT INTO public.gateway_log_count SELECT true, count(*) FROM public.request_logs
ON CONFLICT (singleton) DO UPDATE SET entries = EXCLUDED.entries;

CREATE OR REPLACE FUNCTION public.bound_gateway_logs() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, public AS $$
DECLARE
  total bigint;
  expired bigint;
  removed bigint;
BEGIN
  SELECT entries INTO total FROM public.gateway_log_count WHERE singleton FOR UPDATE;
  total := total + (SELECT count(*) FROM incoming);
  DELETE FROM public.request_logs WHERE completed_at < now() - interval '7 days';
  GET DIAGNOSTICS expired = ROW_COUNT;
  total := total - expired;
  IF total > 25000 THEN
    DELETE FROM public.request_logs WHERE id IN (
      SELECT id FROM public.request_logs ORDER BY completed_at, id LIMIT (total - 25000)
    );
    GET DIAGNOSTICS removed = ROW_COUNT;
    total := total - removed;
  END IF;
  UPDATE public.gateway_log_count SET entries = total WHERE singleton;
  RETURN NULL;
END;
$$;
CREATE OR REPLACE TRIGGER bound_gateway_logs AFTER INSERT ON public.request_logs
REFERENCING NEW TABLE AS incoming FOR EACH STATEMENT EXECUTE FUNCTION public.bound_gateway_logs();
COMMIT;
