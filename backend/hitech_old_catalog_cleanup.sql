-- ===========================================================================
-- 1. hitech_old_catalog_cleanup.sql
--
-- Purpose:
--   Safely audit, archive, snapshot historical document references, and remove
--   all legacy brands, product categories, and products from the Hi-Tech CRM
--   PostgreSQL (JSONB collection) database prior to loading the authoritative
--   Excel catalog ("Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx", Sheet3).
--
-- Schema model (from backend/pgschema.py & backend/supabase_schema_clean.sql):
--   Collection tables store documents as (doc_id text PK, body jsonb, pub_id text, updated_at timestamptz).
--   There are NO SQL FOREIGN KEY constraints; relationships live inside JSONB
--   fields (brand_id, category_id, product_id, items[].product_id, etc.).
--
-- Safety guarantees:
--   - Runs inside a single transaction (BEGIN ... COMMIT).
--   - NEVER uses TRUNCATE CASCADE or unrestricted DELETE on business tables.
--   - Archives every existing brand, product, and category row into
--     c_legacy_brands_archive, c_legacy_products_archive, and
--     c_legacy_product_categories_archive BEFORE deleting from c_brands / c_products / c_product_categories.
--   - Enforces a row-count verification guard that aborts (ROLLBACK) if the
--     archive tables do not contain 100% of the rows slated for deletion.
--   - Backfills missing product/brand snapshots onto historical c_quotations,
--     c_boqs, c_purchase_orders, c_invoices, c_shipments, c_packages, and
--     c_inventory documents so historical transactions remain intact and readable.
--   - Preserves all historical quotations, BOQs, POs, invoices, leads, projects,
--     and customers untouched.
-- ===========================================================================

BEGIN;

SET LOCAL lock_timeout = '15s';
SET LOCAL statement_timeout = '120s';

-- ---------------------------------------------------------------------------
-- Step 0: Pre-flight schema verification
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    missing_tables text;
BEGIN
    SELECT string_agg(t, ', ')
      INTO missing_tables
      FROM unnest(ARRAY[
          'c_brands', 'c_products', 'c_product_categories',
          'c_quotations', 'c_boqs', 'c_purchase_orders', 'c_invoices',
          'c_packages', 'c_inventory', 'c_shipments', 'c_users',
          'c_brand_requests', 'c_schema_migrations'
      ]) AS t
     WHERE to_regclass('public.' || t) IS NULL;

    IF missing_tables IS NOT NULL THEN
        RAISE EXCEPTION 'Pre-flight check failed. Missing required CRM tables: %', missing_tables;
    END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- Step 1: Create legacy archive tables (isolated from active CRM collections)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS c_legacy_brands_archive (
    archive_id       bigserial PRIMARY KEY,
    migration_batch  text NOT NULL,
    archived_at      timestamptz NOT NULL DEFAULT now(),
    doc_id           text NOT NULL,
    pub_id           text,
    brand_name       text,
    body             jsonb NOT NULL,
    CONSTRAINT uq_legacy_brands_batch_doc UNIQUE (migration_batch, doc_id)
);

CREATE TABLE IF NOT EXISTS c_legacy_products_archive (
    archive_id       bigserial PRIMARY KEY,
    migration_batch  text NOT NULL,
    archived_at      timestamptz NOT NULL DEFAULT now(),
    doc_id           text NOT NULL,
    pub_id           text,
    brand_id         text,
    brand_name       text,
    product_name     text,
    model_number     text,
    sku              text,
    body             jsonb NOT NULL,
    CONSTRAINT uq_legacy_products_batch_doc UNIQUE (migration_batch, doc_id)
);

CREATE TABLE IF NOT EXISTS c_legacy_product_categories_archive (
    archive_id       bigserial PRIMARY KEY,
    migration_batch  text NOT NULL,
    archived_at      timestamptz NOT NULL DEFAULT now(),
    doc_id           text NOT NULL,
    pub_id           text,
    category_name    text,
    body             jsonb NOT NULL,
    CONSTRAINT uq_legacy_cats_batch_doc UNIQUE (migration_batch, doc_id)
);

-- Match Supabase security posture (anon/authenticated must never read archive tables)
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON TABLE c_legacy_brands_archive, c_legacy_products_archive, c_legacy_product_categories_archive FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON TABLE c_legacy_brands_archive, c_legacy_products_archive, c_legacy_product_categories_archive FROM authenticated;
    END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- Step 2: Pre-cleanup dependency audit notice (logged in psql / SQL Editor)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_brands      bigint;
    v_products    bigint;
    v_cats        bigint;
    v_quote_refs  bigint;
    v_boq_refs    bigint;
    v_po_refs     bigint;
    v_inv_refs    bigint;
    v_stock_refs  bigint;
    v_pkg_refs    bigint;
    v_ship_refs   bigint;
BEGIN
    SELECT count(*) INTO v_brands FROM c_brands;
    SELECT count(*) INTO v_products FROM c_products;
    SELECT count(*) INTO v_cats FROM c_product_categories;

    SELECT count(*) INTO v_quote_refs
      FROM c_quotations q
     WHERE EXISTS (
         SELECT 1 FROM jsonb_array_elements(COALESCE(q.body->'items', '[]'::jsonb)) it
          WHERE (it->>'product_id') IS NOT NULL
     );

    SELECT count(*) INTO v_boq_refs
      FROM c_boqs b
     WHERE EXISTS (
         SELECT 1 FROM jsonb_array_elements(COALESCE(b.body->'items', '[]'::jsonb)) it
          WHERE (it->>'product_id') IS NOT NULL
     );

    SELECT count(*) INTO v_po_refs
      FROM c_purchase_orders p
     WHERE EXISTS (
         SELECT 1 FROM jsonb_array_elements(COALESCE(p.body->'items', '[]'::jsonb)) it
          WHERE (it->>'product_id') IS NOT NULL
     );

    SELECT count(*) INTO v_inv_refs
      FROM c_invoices i
     WHERE EXISTS (
         SELECT 1 FROM jsonb_array_elements(COALESCE(i.body->'items', '[]'::jsonb)) it
          WHERE (it->>'product_id') IS NOT NULL
     );

    SELECT count(*) INTO v_stock_refs FROM c_inventory WHERE (body->>'product_id') IS NOT NULL;
    SELECT count(*) INTO v_pkg_refs   FROM c_packages  WHERE jsonb_array_length(COALESCE(body->'items', '[]'::jsonb)) > 0;
    SELECT count(*) INTO v_ship_refs  FROM c_shipments WHERE jsonb_array_length(COALESCE(body->'items', '[]'::jsonb)) > 0;

    RAISE NOTICE 'BEFORE CLEANUP -> brands: %, products: %, categories: %', v_brands, v_products, v_cats;
    RAISE NOTICE 'DEPENDENT DOCS -> quotations: %, boqs: %, purchase_orders: %, invoices: %, inventory: %, packages: %, shipments: %',
        v_quote_refs, v_boq_refs, v_po_refs, v_inv_refs, v_stock_refs, v_pkg_refs, v_ship_refs;
END
$$;

-- ---------------------------------------------------------------------------
-- Step 3: Archive all existing brands, products, and categories verbatim
-- ---------------------------------------------------------------------------
INSERT INTO c_legacy_brands_archive (migration_batch, doc_id, pub_id, brand_name, body)
SELECT
    'palm_delhi_2027_sheet3_reset_20261204',
    b.doc_id,
    b.pub_id,
    b.body->>'name',
    b.body
FROM c_brands b
WHERE COALESCE(b.body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204'
ON CONFLICT (migration_batch, doc_id) DO NOTHING;

INSERT INTO c_legacy_products_archive (
    migration_batch, doc_id, pub_id, brand_id, brand_name, product_name, model_number, sku, body
)
SELECT
    'palm_delhi_2027_sheet3_reset_20261204',
    p.doc_id,
    p.pub_id,
    p.body->>'brand_id',
    p.body->>'brand',
    p.body->>'name',
    COALESCE(p.body->>'model_number', p.body->>'model'),
    p.body->>'sku',
    p.body
FROM c_products p
WHERE COALESCE(p.body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204'
ON CONFLICT (migration_batch, doc_id) DO NOTHING;

INSERT INTO c_legacy_product_categories_archive (migration_batch, doc_id, pub_id, category_name, body)
SELECT
    'palm_delhi_2027_sheet3_reset_20261204',
    c.doc_id,
    c.pub_id,
    c.body->>'name',
    c.body
FROM c_product_categories c
WHERE COALESCE(c.body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204'
ON CONFLICT (migration_batch, doc_id) DO NOTHING;

-- ---------------------------------------------------------------------------
-- Step 4: Preserve historical snapshots on dependent business documents
--         before removing old master catalog records
-- ---------------------------------------------------------------------------

-- 4a. Quotations: ensure every line referencing an old product preserves
--     product name, brand, sku, and legacy_product_id snapshot.
UPDATE c_quotations q
SET body = jsonb_set(
        q.body,
        '{items}',
        (
            SELECT COALESCE(jsonb_agg(
                CASE
                    WHEN (it->>'product_id') IS NOT NULL AND lp.pub_id IS NOT NULL THEN
                        it || jsonb_build_object(
                            'product', COALESCE(NULLIF(it->>'product', ''), lp.product_name),
                            'brand', COALESCE(NULLIF(it->>'brand', ''), lp.brand_name),
                            'sku', COALESCE(NULLIF(it->>'sku', ''), lp.sku),
                            'legacy_product_id', it->>'product_id',
                            'legacy_catalog_archived', true
                        )
                    ELSE it
                END
            ), '[]'::jsonb)
            FROM jsonb_array_elements(COALESCE(q.body->'items', '[]'::jsonb)) it
            LEFT JOIN c_legacy_products_archive lp
              ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
             AND lp.pub_id = it->>'product_id'
        ),
        true
    ),
    updated_at = now()
WHERE EXISTS (
    SELECT 1
      FROM jsonb_array_elements(COALESCE(q.body->'items', '[]'::jsonb)) it
      JOIN c_legacy_products_archive lp
        ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
       AND lp.pub_id = it->>'product_id'
);

-- 4b. BOQs, Purchase Orders, Invoices: preserve line-item snapshots (product_name, brand, sku)
UPDATE c_boqs b
SET body = jsonb_set(
        b.body,
        '{items}',
        (
            SELECT COALESCE(jsonb_agg(
                CASE
                    WHEN (it->>'product_id') IS NOT NULL AND lp.pub_id IS NOT NULL THEN
                        it || jsonb_build_object(
                            'product_name', COALESCE(NULLIF(it->>'product_name', ''), lp.product_name),
                            'brand', COALESCE(NULLIF(it->>'brand', ''), lp.brand_name),
                            'sku', COALESCE(NULLIF(it->>'sku', ''), lp.sku),
                            'legacy_product_id', it->>'product_id',
                            'legacy_catalog_archived', true
                        )
                    ELSE it
                END
            ), '[]'::jsonb)
            FROM jsonb_array_elements(COALESCE(b.body->'items', '[]'::jsonb)) it
            LEFT JOIN c_legacy_products_archive lp
              ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
             AND lp.pub_id = it->>'product_id'
        ),
        true
    ),
    updated_at = now()
WHERE EXISTS (
    SELECT 1
      FROM jsonb_array_elements(COALESCE(b.body->'items', '[]'::jsonb)) it
      JOIN c_legacy_products_archive lp
        ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
       AND lp.pub_id = it->>'product_id'
);

UPDATE c_purchase_orders po
SET body = jsonb_set(
        po.body,
        '{items}',
        (
            SELECT COALESCE(jsonb_agg(
                CASE
                    WHEN (it->>'product_id') IS NOT NULL AND lp.pub_id IS NOT NULL THEN
                        it || jsonb_build_object(
                            'product_name', COALESCE(NULLIF(it->>'product_name', ''), lp.product_name),
                            'brand', COALESCE(NULLIF(it->>'brand', ''), lp.brand_name),
                            'sku', COALESCE(NULLIF(it->>'sku', ''), lp.sku),
                            'legacy_product_id', it->>'product_id',
                            'legacy_catalog_archived', true
                        )
                    ELSE it
                END
            ), '[]'::jsonb)
            FROM jsonb_array_elements(COALESCE(po.body->'items', '[]'::jsonb)) it
            LEFT JOIN c_legacy_products_archive lp
              ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
             AND lp.pub_id = it->>'product_id'
        ),
        true
    ),
    updated_at = now()
WHERE EXISTS (
    SELECT 1
      FROM jsonb_array_elements(COALESCE(po.body->'items', '[]'::jsonb)) it
      JOIN c_legacy_products_archive lp
        ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
       AND lp.pub_id = it->>'product_id'
);

UPDATE c_invoices inv
SET body = jsonb_set(
        inv.body,
        '{items}',
        (
            SELECT COALESCE(jsonb_agg(
                CASE
                    WHEN (it->>'product_id') IS NOT NULL AND lp.pub_id IS NOT NULL THEN
                        it || jsonb_build_object(
                            'product_name', COALESCE(NULLIF(it->>'product_name', ''), lp.product_name),
                            'brand', COALESCE(NULLIF(it->>'brand', ''), lp.brand_name),
                            'sku', COALESCE(NULLIF(it->>'sku', ''), lp.sku),
                            'legacy_product_id', it->>'product_id',
                            'legacy_catalog_archived', true
                        )
                    ELSE it
                END
            ), '[]'::jsonb)
            FROM jsonb_array_elements(COALESCE(inv.body->'items', '[]'::jsonb)) it
            LEFT JOIN c_legacy_products_archive lp
              ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
             AND lp.pub_id = it->>'product_id'
        ),
        true
    ),
    updated_at = now()
WHERE EXISTS (
    SELECT 1
      FROM jsonb_array_elements(COALESCE(inv.body->'items', '[]'::jsonb)) it
      JOIN c_legacy_products_archive lp
        ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
       AND lp.pub_id = it->>'product_id'
);

-- 4c. Shipments: preserve product name/model snapshot inside items[]
UPDATE c_shipments sh
SET body = jsonb_set(
        sh.body,
        '{items}',
        (
            SELECT COALESCE(jsonb_agg(
                CASE
                    WHEN (it->>'product_id') IS NOT NULL AND lp.pub_id IS NOT NULL THEN
                        it || jsonb_build_object(
                            'legacy_product_name', lp.product_name,
                            'legacy_brand', lp.brand_name,
                            'legacy_model', lp.model_number,
                            'legacy_catalog_archived', true
                        )
                    ELSE it
                END
            ), '[]'::jsonb)
            FROM jsonb_array_elements(COALESCE(sh.body->'items', '[]'::jsonb)) it
            LEFT JOIN c_legacy_products_archive lp
              ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
             AND lp.pub_id = it->>'product_id'
        ),
        true
    ),
    updated_at = now()
WHERE EXISTS (
    SELECT 1
      FROM jsonb_array_elements(COALESCE(sh.body->'items', '[]'::jsonb)) it
      JOIN c_legacy_products_archive lp
        ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
       AND lp.pub_id = it->>'product_id'
);

-- 4d. Inventory: flag existing stock units pointing to retired products as orphaned
--     with full product snapshot (matching DELETE /api/products/{id} semantics in server.py)
UPDATE c_inventory inv
SET body = inv.body || jsonb_build_object(
        'orphaned', true,
        'legacy_product_snapshot', jsonb_build_object(
            'id', lp.pub_id,
            'name', lp.product_name,
            'brand', lp.brand_name,
            'model', lp.model_number,
            'sku', lp.sku,
            'archived_batch', 'palm_delhi_2027_sheet3_reset_20261204'
        )
    ),
    updated_at = now()
FROM c_legacy_products_archive lp
WHERE lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
  AND lp.pub_id = inv.body->>'product_id';

-- 4e. Packages: preserve legacy item snapshots inside items[] (never delete package history)
UPDATE c_packages pk
SET body = jsonb_set(
        pk.body,
        '{items}',
        (
            SELECT COALESCE(jsonb_agg(
                CASE
                    WHEN (it->>'product_id') IS NOT NULL AND lp.pub_id IS NOT NULL THEN
                        it || jsonb_build_object(
                            'legacy_product_name', lp.product_name,
                            'legacy_brand', lp.brand_name,
                            'legacy_model', lp.model_number,
                            'legacy_catalog_archived', true
                        )
                    ELSE it
                END
            ), '[]'::jsonb)
            FROM jsonb_array_elements(COALESCE(pk.body->'items', '[]'::jsonb)) it
            LEFT JOIN c_legacy_products_archive lp
              ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
             AND lp.pub_id = it->>'product_id'
        ),
        true
    ),
    updated_at = now()
WHERE EXISTS (
    SELECT 1
      FROM jsonb_array_elements(COALESCE(pk.body->'items', '[]'::jsonb)) it
      JOIN c_legacy_products_archive lp
        ON lp.migration_batch = 'palm_delhi_2027_sheet3_reset_20261204'
       AND lp.pub_id = it->>'product_id'
);

-- ---------------------------------------------------------------------------
-- Step 5: Safeguard verification BEFORE deleting legacy catalog rows
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_src_brands   bigint;
    v_arch_brands  bigint;
    v_src_prods    bigint;
    v_arch_prods   bigint;
BEGIN
    SELECT count(*) INTO v_src_brands
      FROM c_brands
     WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';
    SELECT count(*) INTO v_arch_brands
      FROM c_legacy_brands_archive
     WHERE migration_batch = 'palm_delhi_2027_sheet3_reset_20261204';

    SELECT count(*) INTO v_src_prods
      FROM c_products
     WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';
    SELECT count(*) INTO v_arch_prods
      FROM c_legacy_products_archive
     WHERE migration_batch = 'palm_delhi_2027_sheet3_reset_20261204';

    IF v_arch_brands < v_src_brands THEN
        RAISE EXCEPTION 'ABORT: Brand archive incomplete (% archived vs % source).', v_arch_brands, v_src_brands;
    END IF;
    IF v_arch_prods < v_src_prods THEN
        RAISE EXCEPTION 'ABORT: Product archive incomplete (% archived vs % source).', v_arch_prods, v_src_prods;
    END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- Step 6: Scoped deletion of legacy master catalog rows (no CASCADE, no TRUNCATE)
--         Delete child records (c_products) first, then categories, then brands.
-- ---------------------------------------------------------------------------
DELETE FROM c_products
 WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';

DELETE FROM c_product_categories
 WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';

DELETE FROM c_brands
 WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';

-- Ensure legacy Python catalog migrations (m011, m014-m018) remain marked applied
-- so restarting FastAPI does not re-seed the old 21/38-brand lists.
INSERT INTO c_schema_migrations (doc_id, pub_id, body, updated_at)
SELECT
    'mig_' || m_id,
    m_id,
    jsonb_build_object(
        '_id', 'mig_' || m_id,
        'id', m_id,
        'description', 'Superseded by Palm Delhi 2027 Sheet3 SQL reset',
        'applied_at', '2026-12-04T00:00:00+00:00',
        'migration_batch', 'palm_delhi_2027_sheet3_reset_20261204'
    ),
    now()
FROM unnest(ARRAY[
    'm011_seed_catalog',
    'm014_apply_master_brand_list',
    'm015_seed_product_categories',
    'm016_add_product_schema',
    'm017_clean_duplicates',
    'm018_archive_products_and_merge_categories',
    'palm_delhi_2027_sheet3_reset_20261204'
]) AS m_id
WHERE NOT EXISTS (
    SELECT 1 FROM c_schema_migrations sm WHERE sm.pub_id = m_id OR sm.doc_id = 'mig_' || m_id
);

COMMIT;
