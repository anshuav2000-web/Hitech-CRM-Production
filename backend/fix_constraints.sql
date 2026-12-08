-- ===========================================================================
-- FIX: Create missing constraints for ON CONFLICT ON CONSTRAINT
-- Run this AFTER SUPABASE_SCHEMA.sql (which creates tables)
-- ===========================================================================

-- This script does NOT swallow errors - if something fails, you'll see it

-- 1. Ensure c_brands table exists
CREATE TABLE IF NOT EXISTS c_brands (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 2. Ensure c_product_categories table exists
CREATE TABLE IF NOT EXISTS c_product_categories (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- ===========================================================================
-- Create unique INDEXES (expression-based, partial)
-- ===========================================================================

-- c_brands: unique index on name
DROP INDEX IF EXISTS ux_c_brands_name;
CREATE UNIQUE INDEX ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);

-- c_brands: unique index on id
DROP INDEX IF EXISTS ux_c_brands_id;
CREATE UNIQUE INDEX ux_c_brands_id ON c_brands ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);

-- c_product_categories: unique index on name
DROP INDEX IF EXISTS ux_c_product_categories_name;
CREATE UNIQUE INDEX ux_c_product_categories_name ON c_product_categories ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);

-- c_product_categories: unique index on id
DROP INDEX IF EXISTS ux_c_product_categories_id;
CREATE UNIQUE INDEX ux_c_product_categories_id ON c_product_categories ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);

-- ===========================================================================
-- Create CONSTRAINTS using those indexes (required for ON CONFLICT ON CONSTRAINT)
-- ===========================================================================

-- Drop any existing constraints with same name
ALTER TABLE c_brands DROP CONSTRAINT IF EXISTS ux_c_brands_name;
ALTER TABLE c_brands DROP CONSTRAINT IF EXISTS ux_c_brands_id;
ALTER TABLE c_product_categories DROP CONSTRAINT IF EXISTS ux_c_product_categories_name;
ALTER TABLE c_product_categories DROP CONSTRAINT IF EXISTS ux_c_product_categories_id;

-- Add constraints USING the indexes
ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;
ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE USING INDEX ux_c_brands_id;
ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_name UNIQUE USING INDEX ux_c_product_categories_name;
ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_id UNIQUE USING INDEX ux_c_product_categories_id;

-- ===========================================================================
-- Verify constraints exist
-- ===========================================================================
SELECT conname, conrelid::regclass, contype
FROM pg_constraint
WHERE conname IN ('ux_c_brands_name', 'ux_c_brands_id', 'ux_c_product_categories_name', 'ux_c_product_categories_id')
ORDER BY conrelid::regclass, conname;

-- Should return 4 rows with contype = 'u' (unique constraint)