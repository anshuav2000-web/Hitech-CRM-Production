-- ===========================================================================
-- FIX: Create unique indexes for ON CONFLICT ON INDEX (PostgreSQL 15+)
-- Run this in Supabase SQL Editor
-- ===========================================================================

-- Ensure tables exist
CREATE TABLE IF NOT EXISTS c_brands (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS c_product_categories (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Drop existing indexes
DROP INDEX IF EXISTS ux_c_brands_name;
DROP INDEX IF EXISTS ux_c_brands_id;
DROP INDEX IF EXISTS ux_c_product_categories_name;
DROP INDEX IF EXISTS ux_c_product_categories_id;

-- Create UNIQUE indexes (expression-based, partial)
CREATE UNIQUE INDEX ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
CREATE UNIQUE INDEX ux_c_brands_id ON c_brands ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
CREATE UNIQUE INDEX ux_c_product_categories_name ON c_product_categories ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
CREATE UNIQUE INDEX ux_c_product_categories_id ON c_product_categories ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);

-- Verify
SELECT indexname, tablename, indexdef
FROM pg_indexes
WHERE indexname IN ('ux_c_brands_name', 'ux_c_brands_id', 'ux_c_product_categories_name', 'ux_c_product_categories_id')
ORDER BY tablename, indexname;