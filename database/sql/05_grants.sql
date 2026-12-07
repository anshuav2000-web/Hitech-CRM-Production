-- ---------------------------------------------------------------------
-- Supabase access control
--
-- Supabase's default privileges grant anon/authenticated full access to new
-- tables in `public`. These tables hold bcrypt password hashes, customer PII and
-- revenue, so that grant is removed explicitly -- for the tables that exist now and
-- for anything created later. The backend connects over asyncpg as `postgres` and
-- authenticates with its own JWT, so it is unaffected.
-- ---------------------------------------------------------------------

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated;

-- Row level security stays OFF on purpose. The backend authenticates every
-- request itself (get_current_user in server.py) and connects as `postgres`,
-- which bypasses RLS, so enabling it would add no protection while making every
-- query look as though it were filtered when it is not.

GRANT USAGE ON SCHEMA public TO anon, authenticated;

-- Collected for reference: 908 tables in schema public matching c_*.

-- ===========================================================================
-- Done. Verify with:
--   SELECT count(*) FROM information_schema.tables
--    WHERE table_schema = 'public' AND table_name LIKE 'c\_%';
--   SELECT count(*) FROM information_schema.indexes
--    WHERE table_schema = 'public';
-- ===========================================================================
