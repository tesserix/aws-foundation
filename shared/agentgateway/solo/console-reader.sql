-- Lets the console copy usage metadata. Run once as the RDS admin, after both services have migrated.
-- Column grants only: no payloads, headers or agent environment. Safe to rerun.
\set ON_ERROR_STOP on
\connect agentgateway
GRANT CONNECT ON DATABASE agentgateway TO tesserix_app;
GRANT USAGE ON SCHEMA public TO tesserix_app;
GRANT SELECT (id, trace_id, completed_at, duration_ms, http_status, gen_ai_provider_name, gen_ai_request_model,
  gen_ai_response_model, input_tokens, output_tokens, cache_read_input_tokens, cost, agentgateway_user,
  attributes_json) ON public.request_logs TO tesserix_app;
\connect agentic_registry_db
GRANT CONNECT ON DATABASE agentic_registry_db TO tesserix_app;
GRANT USAGE ON SCHEMA registry TO tesserix_app;
GRANT SELECT (kind, namespace, name, tag, uid, spec, annotations, updated_at, deletion_timestamp)
  ON registry.artifacts TO tesserix_app;
