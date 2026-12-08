-- ===========================================================================
-- FIX: Generated columns + unique constraints (works on PG 12+)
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

-- ===========================================================================
-- c_brands: generated columns for name and id
-- ===========================================================================

-- Add generated columns (stored, not virtual, for indexability)
ALTER TABLE c_brands 
    ADD COLUMN IF NOT EXISTS brand_name text GENERATED ALWAYS AS ((body #>> '{name}')) STORED;

ALTER TABLE c_brands 
    ADD COLUMN IF NOT EXISTS brand_id text GENERATED ALWAYS AS ((body #>> '{id}')) STORED;

-- Unique constraints on generated columns
ALTER TABLE c_brands DROP CONSTRAINT IF EXISTS ux_c_brands_name;
ALTER TABLE c_brands DROP CONSTRAINT IF EXISTS ux_c_brands_id;

ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE (brand_name);
ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE (brand_id);

-- ===========================================================================
-- c_product_categories: generated columns for name and id
-- ===========================================================================

ALTER TABLE c_product_categories 
    ADD COLUMN IF NOT EXISTS category_name text GENERATED ALWAYS AS ((body #>> '{name}')) STORED;

ALTER TABLE c_product_categories 
    ADD COLUMN IF NOT EXISTS category_id text GENERATED ALWAYS AS ((body #>> '{id}')) STORED;

ALTER TABLE c_product_categories DROP CONSTRAINT IF EXISTS ux_c_product_categories_name;
ALTER TABLE c_product_categories DROP CONSTRAINT IF EXISTS ux_c_product_categories_id;

ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_name UNIQUE (category_name);
ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_id UNIQUE (category_id);

-- ===========================================================================
-- Verify
-- ===========================================================================
SELECT conname, conrelid::regclass, pg_get_constraintdef(oid)
FROM pg_constraint
WHERE conname IN ('ux_c_brands_name', 'ux_c_brands_id', 'ux_c_product_categories_name', 'ux_c_product_categories_id')
ORDER BY conrelid::regclass, conname;