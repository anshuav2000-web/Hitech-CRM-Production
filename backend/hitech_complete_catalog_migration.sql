-- ===========================================================================
-- 4. hitech_complete_catalog_migration.sql
--
-- Complete atomic PostgreSQL migration for Hi-Tech AVL CRM:
--   1) Audits & archives legacy brands/products/categories
--   2) Preserves historical document snapshots (quotations/BOQs/POs/invoices/inventory/packages/shipments)
--   3) Deletes legacy master catalog records safely
--   4) Inserts ONLY the 15 Excel-sourced brands & 13 categories
--   5) Inserts ONLY the 214 unique Excel-sourced products linked by brand_id & category_id
--   6) Runs post-migration validation assertions & summary queries
--
-- Authoritative source:
--   Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)
-- ===========================================================================

BEGIN;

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


-- ---------------------------------------------------------------------------
-- Insert 15 Excel-sourced brands into c_brands
-- ---------------------------------------------------------------------------
INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '17ff40e78e1652dab7905bd0',
  $json${"_id":"17ff40e78e1652dab7905bd0","id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"L-ACOUSTICS","slug":"l-acoustics","official_website":"https://www.l-acoustics.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'cd7f58d7-168f-519e-8a7e-6c6459a42f78',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'a2a5cd8241195645bd1a66bb',
  $json${"_id":"a2a5cd8241195645bd1a66bb","id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"DIGICO","slug":"digico","official_website":"https://digico.biz/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Digital Mixers"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '9d83569d-6d33-556f-a7c0-f079161105b2',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '61bdd851803b510eb6a02746',
  $json${"_id":"61bdd851803b510eb6a02746","id":"2ed5b7bc-45d4-51e9-be9a-502eec585a09","name":"FOURIER AUDIO","slug":"fourier-audio","official_website":"https://fourieraudio.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '2ed5b7bc-45d4-51e9-be9a-502eec585a09',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '1bc2c725840b57d6a73cac0c',
  $json${"_id":"1bc2c725840b57d6a73cac0c","id":"7dc80b73-b564-5b2a-b351-2dd11849bf1e","name":"KLANG","slug":"klang","official_website":"https://digico.biz/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '7dc80b73-b564-5b2a-b351-2dd11849bf1e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'ed7d9f98ea0f5441a10da0fa',
  $json${"_id":"ed7d9f98ea0f5441a10da0fa","id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"LUMINEX","slug":"luminex","official_website":"https://www.luminex.be/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":[],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'f4660d38-d1e2-514b-8ca6-e6acfe05d170',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '83805a145ecd5fc686a6600a',
  $json${"_id":"83805a145ecd5fc686a6600a","id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"TT+ Audio","slug":"tt-audio","official_website":"https://www.ttaudio.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Live & Touring"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'd2f8f2eb-0727-5911-bc4c-9de0de3ba550',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'ec5040915c4d55698893b8a9',
  $json${"_id":"ec5040915c4d55698893b8a9","id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"RCF","slug":"rcf","official_website":"https://www.rcf.it/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Live & Portable","BMS","BMS (Subwoofers)","BMS (Amplifiers)"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'bea8e618-1b28-545b-8ef2-262c1ccd8d48',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '655f300cc1f85f2b999aa260',
  $json${"_id":"655f300cc1f85f2b999aa260","id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"RADIAL","slug":"radial","official_website":"https://www.radialeng.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["DI | Pre-Amps| Interfaces & Accessories"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '6f05632d-3705-569f-80e3-643008fecf9a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'f0ad062dd90e595ca072878c',
  $json${"_id":"f0ad062dd90e595ca072878c","id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"SOUND DEVICES","slug":"sound-devices","official_website":"https://www.sounddevices.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Microphones & Headsets"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'b1f00b65-5ce1-5a34-befc-482a5561fd7b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '0c857ff4a2a259499a213a22',
  $json${"_id":"0c857ff4a2a259499a213a22","id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DPA","slug":"dpa","official_website":"https://www.dpamicrophones.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Microphones & Headsets"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '3c92e17f-28f3-500b-98a3-7c9c75728760',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '8aa8fc1982d55dfea9500f7c',
  $json${"_id":"8aa8fc1982d55dfea9500f7c","id":"0fed65f0-4cb0-5846-a3ce-11b095d4b2ed","name":"JH Audio","slug":"jh-audio","official_website":"https://jhaudio.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Headsets & In-Ear Monitoring"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '0fed65f0-4cb0-5846-a3ce-11b095d4b2ed',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  '01b6456b78ac58ba8755d067',
  $json${"_id":"01b6456b78ac58ba8755d067","id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"Wisycom","slug":"wisycom","official_website":"https://wisycom.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Audio","product_categories":["Microphones & In-Ear Monitoring"],"featured":false,"tags":["audio"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '8ba7959a-8b7f-5ee5-ac26-6482c7ecde35',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'da4bf99b0cd554779be9a66e',
  $json${"_id":"da4bf99b0cd554779be9a66e","id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"MA LIGHTING","slug":"ma-lighting","official_website":"https://www.malighting.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Lighting","product_categories":["Lighting & Consoles"],"featured":false,"tags":["lighting"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '10e46de9-77ca-55db-a17d-5d8e6e37ff3b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'a11bf7e062e55a78b4cf1c2a',
  $json${"_id":"a11bf7e062e55a78b4cf1c2a","id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"BEAMZ","slug":"beamz","official_website":"https://www.beamzlighting.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Lighting","product_categories":["Rental Lighting Fixture Range"],"featured":false,"tags":["lighting"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '667c67f1-8bb1-5741-b590-189482ac2729',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_brands (doc_id, body, pub_id, updated_at) VALUES (
  'fbe10c502a2b5d89820655a4',
  $json${"_id":"fbe10c502a2b5d89820655a4","id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"MADRIX","slug":"madrix","official_website":"https://www.madrix.com/","logo_url":null,"logo_media_id":null,"banner_url":null,"banner_media_id":null,"description":null,"country":null,"brand_category":"Lighting","product_categories":["Lighting Control"],"featured":false,"tags":["lighting"],"status":"active","approved":true,"catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '2d5113ee-60d3-5459-a227-6125bbf63c7a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- ---------------------------------------------------------------------------
-- Insert 13 Excel-sourced product categories into c_product_categories
-- ---------------------------------------------------------------------------
INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '8349a37568105bd1b1489960',
  $json${"_id":"8349a37568105bd1b1489960","id":"b493e672-2768-5564-b825-57f5a785d74f","name":"Digital Mixers","slug":"digital-mixers","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'b493e672-2768-5564-b825-57f5a785d74f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '9790eb41fb195ff691cc3258',
  $json${"_id":"9790eb41fb195ff691cc3258","id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","name":"Live & Touring","slug":"live-touring","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '4fa555c3-2e34-5e1b-be56-cfe7eaef83ff',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '0b9f0c518c4d5c42be2bf7b9',
  $json${"_id":"0b9f0c518c4d5c42be2bf7b9","id":"b927efd3-0df2-5ece-89e8-bf936eb624df","name":"Live & Portable","slug":"live-portable","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'b927efd3-0df2-5ece-89e8-bf936eb624df',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '9375066783b852c88abcf138',
  $json${"_id":"9375066783b852c88abcf138","id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","name":"BMS","slug":"bms","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '3ddf5538-9c1a-5f38-9d93-317d73a66245',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '03e4cd7fa5165dae9881b198',
  $json${"_id":"03e4cd7fa5165dae9881b198","id":"17cd06b0-d39e-58e9-9407-8ad80e97c7a0","name":"BMS (Subwoofers)","slug":"bms-subwoofers","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '17cd06b0-d39e-58e9-9407-8ad80e97c7a0',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '21db0c2dd4c05ac990aef4b7',
  $json${"_id":"21db0c2dd4c05ac990aef4b7","id":"9d58755e-c9d1-509e-826b-f4073e4dc352","name":"BMS (Amplifiers)","slug":"bms-amplifiers","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '9d58755e-c9d1-509e-826b-f4073e4dc352',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '835dbbd6d1de5f1eb9ae527e',
  $json${"_id":"835dbbd6d1de5f1eb9ae527e","id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","name":"DI | Pre-Amps| Interfaces & Accessories","slug":"di-pre-amps-interfaces-accessories","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '38f4d566a60254d380abe9e0',
  $json${"_id":"38f4d566a60254d380abe9e0","id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","name":"Microphones & Headsets","slug":"microphones-headsets","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '481fbcb6-e849-5dd6-a632-e28c4ea22dc4',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '5061d91aca4655e8ba0939a1',
  $json${"_id":"5061d91aca4655e8ba0939a1","id":"561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3","name":"Headsets & In-Ear Monitoring","slug":"headsets-in-ear-monitoring","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '0f220061d04e59f38b2dea13',
  $json${"_id":"0f220061d04e59f38b2dea13","id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","name":"Microphones & In-Ear Monitoring","slug":"microphones-in-ear-monitoring","parent_id":null,"key_category":"AUDIO","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '0afadaf3-c45b-517a-a153-7c22b8d888c5',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '9a50fb7f8dc3534bab9e7488',
  $json${"_id":"9a50fb7f8dc3534bab9e7488","id":"67d7318b-f73a-5633-ab40-e1347095385a","name":"Lighting & Consoles","slug":"lighting-consoles","parent_id":null,"key_category":"LIGHTING","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '67d7318b-f73a-5633-ab40-e1347095385a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  '0bb0707acf875431a17dc3ea',
  $json${"_id":"0bb0707acf875431a17dc3ea","id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","name":"Rental Lighting Fixture Range","slug":"rental-lighting-fixture-range","parent_id":null,"key_category":"LIGHTING","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  '88068b7c-735e-5c35-b934-6c7d2bec1ae9',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_product_categories (doc_id, body, pub_id, updated_at) VALUES (
  'c9bd287e95f8506aa4687233',
  $json${"_id":"c9bd287e95f8506aa4687233","id":"d3329791-e198-5e4d-997f-ff5a02add3f0","name":"Lighting Control","slug":"lighting-control","parent_id":null,"key_category":"LIGHTING","status":"active","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb,
  'd3329791-e198-5e4d-997f-ff5a02add3f0',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- Pre-check: verify all 15 required Excel brands exist in c_brands
DO $$
DECLARE
    v_missing text;
BEGIN
    SELECT string_agg(req.name, ', ')
      INTO v_missing
      FROM unnest(ARRAY['BEAMZ', 'DIGICO', 'DPA', 'FOURIER AUDIO', 'JH Audio', 'KLANG', 'L-ACOUSTICS', 'LUMINEX', 'MA LIGHTING', 'MADRIX', 'RADIAL', 'RCF', 'SOUND DEVICES', 'TT+ Audio', 'Wisycom']) AS req(name)
      LEFT JOIN c_brands b ON (b.body->>'name') = req.name AND (b.body->>'status') = 'active'
     WHERE b.doc_id IS NULL;
    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'Cannot import products. Missing active brands in c_brands: %', v_missing;
    END IF;
END
$$;

-- ---------------------------------------------------------------------------
-- Insert 214 Excel-sourced products into c_products
-- ---------------------------------------------------------------------------
INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ea2b6eba28d45498845559e6',
  $json${"_id":"ea2b6eba28d45498845559e6","id":"81c73881-9492-5fa9-9671-48934b5af9bc","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"K2","slug":"l-acoustics-k2","model":"K2","model_number":"K2","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"133.8 cm","breadth_cm":"35.4 cm","height_cm":"40 cm","weight_kg":"56","excel_sheet":"Sheet3","excel_row":2,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"133.8 cm","breadth_cm":"35.4 cm","height_cm":"40 cm","weight_kg":"56","excel_sheet":"Sheet3","excel_row":2,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/k2/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/k2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '81c73881-9492-5fa9-9671-48934b5af9bc',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b56b7af05a00592daef90313',
  $json${"_id":"b56b7af05a00592daef90313","id":"fa723f9c-c369-5210-87f6-d4829b7ca484","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"KARA II","slug":"l-acoustics-kara-ii","model":"KARA II","model_number":"KARA II","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"73.3 cm","breadth_cm":"25.2 cm","height_cm":"50.0 cm","weight_kg":"26","excel_sheet":"Sheet3","excel_row":3,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"73.3 cm","breadth_cm":"25.2 cm","height_cm":"50.0 cm","weight_kg":"26","excel_sheet":"Sheet3","excel_row":3,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/kara-ii/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/kara-ii/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'fa723f9c-c369-5210-87f6-d4829b7ca484',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '02b024d9378f5da9a9139dee',
  $json${"_id":"02b024d9378f5da9a9139dee","id":"961d20ad-b44c-5bc8-8e9d-c9ca3374b52e","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"X12","slug":"l-acoustics-x12","model":"X12","model_number":"X12","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"43.0 cm","breadth_cm":"37.5 cm","height_cm":"49.6 cm","weight_kg":"20","excel_sheet":"Sheet3","excel_row":4,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"43.0 cm","breadth_cm":"37.5 cm","height_cm":"49.6 cm","weight_kg":"20","excel_sheet":"Sheet3","excel_row":4,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/x12/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/x12/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '961d20ad-b44c-5bc8-8e9d-c9ca3374b52e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ceb42b25d64d52d8bc44f62a',
  $json${"_id":"ceb42b25d64d52d8bc44f62a","id":"f605b3c5-7869-5d0a-8ec9-cb6eba861b52","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"X8","slug":"l-acoustics-x8","model":"X8","model_number":"X8","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"26.4 cm","breadth_cm":"25.0 cm","height_cm":"42.4 cm","weight_kg":"12","excel_sheet":"Sheet3","excel_row":5,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"26.4 cm","breadth_cm":"25.0 cm","height_cm":"42.4 cm","weight_kg":"12","excel_sheet":"Sheet3","excel_row":5,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/x8/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/x8/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'f605b3c5-7869-5d0a-8ec9-cb6eba861b52',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c8b255d38a2853b1a82c1078',
  $json${"_id":"c8b255d38a2853b1a82c1078","id":"8cddd8db-b715-52e0-800a-91f6bfc18c0b","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"5XT","slug":"l-acoustics-5xt","model":"5XT","model_number":"5XT","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"16.5 cm","breadth_cm":"16.5 cm","height_cm":"16.5 cm","weight_kg":"3.5","excel_sheet":"Sheet3","excel_row":6,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"16.5 cm","breadth_cm":"16.5 cm","height_cm":"16.5 cm","weight_kg":"3.5","excel_sheet":"Sheet3","excel_row":6,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/5xt/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/5xt/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '8cddd8db-b715-52e0-800a-91f6bfc18c0b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'de67613fd87359be8aae6820',
  $json${"_id":"de67613fd87359be8aae6820","id":"c5548b54-5543-582d-94eb-d121fb06def3","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"KS28","slug":"l-acoustics-ks28","model":"KS28","model_number":"KS28","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"134 cm","breadth_cm":"55 cm","height_cm":"71.9 cm","weight_kg":"79","excel_sheet":"Sheet3","excel_row":7,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"134 cm","breadth_cm":"55 cm","height_cm":"71.9 cm","weight_kg":"79","excel_sheet":"Sheet3","excel_row":7,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/ks28/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/ks28/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'c5548b54-5543-582d-94eb-d121fb06def3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '55e95ba9ee0c5de08fd1c199',
  $json${"_id":"55e95ba9ee0c5de08fd1c199","id":"f3537497-e183-5bb1-8331-1f9663cacc0e","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"A10 FOCUS","slug":"l-acoustics-a10-focus","model":"A10 FOCUS","model_number":"A10 FOCUS","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"58.1 cm","breadth_cm":"35.0 cm","height_cm":"36.7 cm","weight_kg":"21","excel_sheet":"Sheet3","excel_row":8,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"58.1 cm","breadth_cm":"35.0 cm","height_cm":"36.7 cm","weight_kg":"21","excel_sheet":"Sheet3","excel_row":8,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/a10-focus/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/a10-focus/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'f3537497-e183-5bb1-8331-1f9663cacc0e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd367424245f75d1dab00e4ce',
  $json${"_id":"d367424245f75d1dab00e4ce","id":"fe3bf5f3-389c-586f-babd-fe542851a6f6","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"A15 WIDE","slug":"l-acoustics-a15-wide","model":"A15 WIDE","model_number":"A15 WIDE","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"76.4 cm","breadth_cm":"42.4 cm","height_cm":"52.5 cm","weight_kg":"33","excel_sheet":"Sheet3","excel_row":9,"excel_sno":"8"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"76.4 cm","breadth_cm":"42.4 cm","height_cm":"52.5 cm","weight_kg":"33","excel_sheet":"Sheet3","excel_row":9,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/a15-wide/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/a15-wide/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'fe3bf5f3-389c-586f-babd-fe542851a6f6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'f8492e09f1215a9b816417ad',
  $json${"_id":"f8492e09f1215a9b816417ad","id":"96ec6c5c-f132-5ca1-be1c-f013f0c1f9eb","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"A-TILT","slug":"l-acoustics-a-tilt","model":"A-TILT","model_number":"A-TILT","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"41.5 cm","breadth_cm":"36.0 cm","height_cm":"12.7 cm","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":10,"excel_sno":"9"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"41.5 cm","breadth_cm":"36.0 cm","height_cm":"12.7 cm","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":10,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"http://l-acoustics.com/products/a-tilt/","image_url":null,"image_media_id":null,"source_url":"http://l-acoustics.com/products/a-tilt/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '96ec6c5c-f132-5ca1-be1c-f013f0c1f9eb',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7bb2bcb06735522cb7f661d9',
  $json${"_id":"7bb2bcb06735522cb7f661d9","id":"df1c650f-a398-5297-a8f6-3b6f1785d1f3","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"KS 21","slug":"l-acoustics-ks-21","model":"KS 21","model_number":"KS 21","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","proposed_qty":"2","length_cm":"76.4 cm","breadth_cm":"57.1 cm","height_cm":"60.1 cm","weight_kg":"49","excel_sheet":"Sheet3","excel_row":11,"excel_sno":"10"},"specifications":{"key_category":"AUDIO","proposed_qty":"2","length_cm":"76.4 cm","breadth_cm":"57.1 cm","height_cm":"60.1 cm","weight_kg":"49","excel_sheet":"Sheet3","excel_row":11,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/ks21/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/ks21/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'df1c650f-a398-5297-a8f6-3b6f1785d1f3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b622c7741f385057a67a8b76',
  $json${"_id":"b622c7741f385057a67a8b76","id":"001b5772-9fb8-5131-adc9-07c2c2398e5d","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"L2","slug":"l-acoustics-l2","model":"L2","model_number":"L2","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: Hang","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"85 cm","breadth_cm":"119.7 cm","height_cm":"55.9 cm","weight_kg":"158","remarks":"Hang","excel_sheet":"Sheet3","excel_row":12,"excel_sno":"11"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"85 cm","breadth_cm":"119.7 cm","height_cm":"55.9 cm","weight_kg":"158","remarks":"Hang","excel_sheet":"Sheet3","excel_row":12,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/l2/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/l2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '001b5772-9fb8-5131-adc9-07c2c2398e5d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1dbecdf9e3df574db5038d1a',
  $json${"_id":"1dbecdf9e3df574db5038d1a","id":"1a33e620-2abc-58d7-90b1-851e25df9f36","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"L2D","slug":"l-acoustics-l2d","model":"L2D","model_number":"L2D","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: Hang","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"85.0 cm","breadth_cm":"125.2 cm","height_cm":"55.9 cm","weight_kg":"149","remarks":"Hang","excel_sheet":"Sheet3","excel_row":13,"excel_sno":"12"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"85.0 cm","breadth_cm":"125.2 cm","height_cm":"55.9 cm","weight_kg":"149","remarks":"Hang","excel_sheet":"Sheet3","excel_row":13,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/l2d/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/l2d/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '1a33e620-2abc-58d7-90b1-851e25df9f36',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'e5a7dac6ccee5c9299413865',
  $json${"_id":"e5a7dac6ccee5c9299413865","id":"872259bf-7573-58db-afb7-aeac19b7dad7","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"L2 Bump","slug":"l-acoustics-l2-bump","model":"L2 Bump","model_number":"L2 Bump","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: Display","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"84.5 cm","breadth_cm":"53.5 cm","height_cm":"11.1 cm","weight_kg":"Verify","remarks":"Display","excel_sheet":"Sheet3","excel_row":14,"excel_sno":"13"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"84.5 cm","breadth_cm":"53.5 cm","height_cm":"11.1 cm","weight_kg":"Verify","remarks":"Display","excel_sheet":"Sheet3","excel_row":14,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/l2-bump/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/l2-bump/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '872259bf-7573-58db-afb7-aeac19b7dad7',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'aae081c36d8a5faca8b47c23',
  $json${"_id":"aae081c36d8a5faca8b47c23","id":"d80820cb-609e-52dc-b41d-5df30e7ab022","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"L2 Bar","slug":"l-acoustics-l2-bar","model":"L2 Bar","model_number":"L2 Bar","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: Dispay","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"101.4 cm","breadth_cm":"6.5 cm","height_cm":"21.5 cm","weight_kg":"Verify","remarks":"Dispay","excel_sheet":"Sheet3","excel_row":15,"excel_sno":"14"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"101.4 cm","breadth_cm":"6.5 cm","height_cm":"21.5 cm","weight_kg":"Verify","remarks":"Dispay","excel_sheet":"Sheet3","excel_row":15,"excel_sno":"14"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/l2-bar/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/l2-bar/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'd80820cb-609e-52dc-b41d-5df30e7ab022',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0f1d9fa656505a7b98052a4d',
  $json${"_id":"0f1d9fa656505a7b98052a4d","id":"e6726dea-b45e-562a-86be-d59a8e35b214","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"Clamp 1000","slug":"l-acoustics-clamp-1000","model":"Clamp 1000","model_number":"Clamp 1000","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: Hang","long_description":null,"technical_specifications":{"key_category":"AUDIO","proposed_qty":"1","length_cm":"25.7 cm","breadth_cm":"22.9 cm","height_cm":"34.4 cm","weight_kg":"Verify","remarks":"Hang","excel_sheet":"Sheet3","excel_row":16,"excel_sno":"15"},"specifications":{"key_category":"AUDIO","proposed_qty":"1","length_cm":"25.7 cm","breadth_cm":"22.9 cm","height_cm":"34.4 cm","weight_kg":"Verify","remarks":"Hang","excel_sheet":"Sheet3","excel_row":16,"excel_sno":"15"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/clamp1000/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/clamp1000/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'e6726dea-b45e-562a-86be-d59a8e35b214',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '4181312e371b5114b48bea31',
  $json${"_id":"4181312e371b5114b48bea31","id":"b116e500-eff9-5b0c-b1b4-5fd316b02dcb","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"SYVA","slug":"l-acoustics-syva","model":"SYVA","model_number":"SYVA","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"20.9 cm","breadth_cm":"14.4 cm","height_cm":"130.1 cm","weight_kg":"21","excel_sheet":"Sheet3","excel_row":17,"excel_sno":"16"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"20.9 cm","breadth_cm":"14.4 cm","height_cm":"130.1 cm","weight_kg":"21","excel_sheet":"Sheet3","excel_row":17,"excel_sno":"16"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/syva/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/syva/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'b116e500-eff9-5b0c-b1b4-5fd316b02dcb',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ac9341fae62853a89cc11358',
  $json${"_id":"ac9341fae62853a89cc11358","id":"d6a0dab0-1de2-52e6-aecd-44358e00a6a7","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"SYVA LOW","slug":"l-acoustics-syva-low","model":"SYVA LOW","model_number":"SYVA LOW","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"33.4 cm","breadth_cm":"33.4 cm","height_cm":"84.9 cm","weight_kg":"29","excel_sheet":"Sheet3","excel_row":18,"excel_sno":"17"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"33.4 cm","breadth_cm":"33.4 cm","height_cm":"84.9 cm","weight_kg":"29","excel_sheet":"Sheet3","excel_row":18,"excel_sno":"17"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/syva-low/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/syva-low/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'd6a0dab0-1de2-52e6-aecd-44358e00a6a7',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '585af15f34eb5e0bba6abb54',
  $json${"_id":"585af15f34eb5e0bba6abb54","id":"f7f52187-728a-5aa9-9173-69171063e48d","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"SYVA SUB","slug":"l-acoustics-syva-sub","model":"SYVA SUB","model_number":"SYVA SUB","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"2","length_cm":"35.0 cm","breadth_cm":"33.4 cm","height_cm":"84.9 cm","weight_kg":"Not verified – please confirm model","excel_sheet":"Sheet3","excel_row":19,"excel_sno":"18"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"2","length_cm":"35.0 cm","breadth_cm":"33.4 cm","height_cm":"84.9 cm","weight_kg":"Not verified – please confirm model","excel_sheet":"Sheet3","excel_row":19,"excel_sno":"18"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/syva-SUb/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/syva-SUb/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'f7f52187-728a-5aa9-9173-69171063e48d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '979cee1dfbb65a19a2585e5a',
  $json${"_id":"979cee1dfbb65a19a2585e5a","id":"92cbf4f7-26af-5d1d-9c11-abc87009e3e0","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"SYVA BASE","slug":"l-acoustics-syva-base","model":"SYVA BASE","model_number":"SYVA BASE","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","proposed_qty":"1","length_cm":"49.0 cm","breadth_cm":"53.0 cm","height_cm":"1.85 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":20,"excel_sno":"19"},"specifications":{"key_category":"AUDIO","proposed_qty":"1","length_cm":"49.0 cm","breadth_cm":"53.0 cm","height_cm":"1.85 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":20,"excel_sno":"19"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/syva-base/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/syva-base/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '92cbf4f7-26af-5d1d-9c11-abc87009e3e0',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '65d34b4ef4fa5fa3bff47181',
  $json${"_id":"65d34b4ef4fa5fa3bff47181","id":"5a715653-a93e-594f-a4a5-d7c8a39a7478","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"P1","slug":"l-acoustics-p1","model":"P1","model_number":"P1","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"75 cm","breadth_cm":"150 cm","height_cm":"100.5 cm","weight_kg":"3.7","excel_sheet":"Sheet3","excel_row":21,"excel_sno":"20"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"75 cm","breadth_cm":"150 cm","height_cm":"100.5 cm","weight_kg":"3.7","excel_sheet":"Sheet3","excel_row":21,"excel_sno":"20"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/l1-system/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/l1-system/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '5a715653-a93e-594f-a4a5-d7c8a39a7478',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '69c7521f4bcf544fab3c6044',
  $json${"_id":"69c7521f4bcf544fab3c6044","id":"b8d42f01-62ae-5dba-a352-e4f03ef8f3d0","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LA RAK III Empty","slug":"l-acoustics-la-rak-iii-empty","model":"LA RAK III Empty","model_number":"LA RAK III Empty","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","length_cm":"60.9 cm","breadth_cm":"51.3 cm","height_cm":"58.0 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":22,"excel_sno":"21"},"specifications":{"key_category":"AUDIO","length_cm":"60.9 cm","breadth_cm":"51.3 cm","height_cm":"58.0 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":22,"excel_sno":"21"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/la-rak-iii/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/la-rak-iii/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'b8d42f01-62ae-5dba-a352-e4f03ef8f3d0',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '9e4bc84674e259d5a463d0fd',
  $json${"_id":"9e4bc84674e259d5a463d0fd","id":"bed93bf4-fca3-5723-bf46-0350e18a46c3","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LA RAK II Empty","slug":"l-acoustics-la-rak-ii-empty","model":"LA RAK II Empty","model_number":"LA RAK II Empty","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","length_cm":"58 cm","breadth_cm":"60.9 cm","height_cm":"66.2 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":23,"excel_sno":"22"},"specifications":{"key_category":"AUDIO","length_cm":"58 cm","breadth_cm":"60.9 cm","height_cm":"66.2 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":23,"excel_sno":"22"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/la-rak-ii-avb/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/la-rak-ii-avb/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'bed93bf4-fca3-5723-bf46-0350e18a46c3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '8ffc713a840252ccb2766845',
  $json${"_id":"8ffc713a840252ccb2766845","id":"ecdf3fb4-b067-5313-a4e2-1d12fbcf2671","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LA12X","slug":"l-acoustics-la12x","model":"LA12X","model_number":"LA12X","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"41.91 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"14.5","excel_sheet":"Sheet3","excel_row":24,"excel_sno":"23"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"41.91 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"14.5","excel_sheet":"Sheet3","excel_row":24,"excel_sno":"23"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/la12x/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/la12x/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  'ecdf3fb4-b067-5313-a4e2-1d12fbcf2671',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '699cfa590cd757a5a369f0dd',
  $json${"_id":"699cfa590cd757a5a369f0dd","id":"25a518b7-867e-5ffe-bb60-a75f080d54b4","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LA7.16","slug":"l-acoustics-la7-16","model":"LA7.16","model_number":"LA7.16","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"51.0 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"15.8","excel_sheet":"Sheet3","excel_row":25,"excel_sno":"24"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"51.0 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"15.8","excel_sheet":"Sheet3","excel_row":25,"excel_sno":"24"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/la7-16/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/la7-16/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '25a518b7-867e-5ffe-bb60-a75f080d54b4',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd7e7c2cbf679563e98a57375',
  $json${"_id":"d7e7c2cbf679563e98a57375","id":"2ea77e59-0c86-5e13-9df4-dcc298b3f3da","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LA 4X","slug":"l-acoustics-la-4x","model":"LA 4X","model_number":"LA 4X","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","length_cm":"40.6 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"11.3","excel_sheet":"Sheet3","excel_row":26,"excel_sno":"25"},"specifications":{"key_category":"AUDIO","length_cm":"40.6 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"11.3","excel_sheet":"Sheet3","excel_row":26,"excel_sno":"25"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/la4x/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/la4x/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '2ea77e59-0c86-5e13-9df4-dcc298b3f3da',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '249e2099547c55aeb8512576',
  $json${"_id":"249e2099547c55aeb8512576","id":"34982cab-448c-56fa-9069-f00bc9fa0adf","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LC16D","slug":"l-acoustics-lc16d","model":"LC16D","model_number":"LC16D","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"13.59 cm","breadth_cm":"48.3 cm","height_cm":"4.45 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":27,"excel_sno":"26"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"13.59 cm","breadth_cm":"48.3 cm","height_cm":"4.45 cm","weight_kg":"Verify","excel_sheet":"Sheet3","excel_row":27,"excel_sno":"26"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/LC16D/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/LC16D/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '34982cab-448c-56fa-9069-f00bc9fa0adf',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b6e684d5fff9570194820e79',
  $json${"_id":"b6e684d5fff9570194820e79","id":"2aaa71d7-87b1-5066-a443-0980a416e9cb","brand":"L-ACOUSTICS","brand_id":"cd7f58d7-168f-519e-8a7e-6c6459a42f78","name":"LA2Xi","slug":"l-acoustics-la2xi","model":"LA2Xi","model_number":"LA2Xi","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"26.5 cm","breadth_cm":"48.3 cm","height_cm":"4.445 cm","weight_kg":"4.4","excel_sheet":"Sheet3","excel_row":28,"excel_sno":"27"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"26.5 cm","breadth_cm":"48.3 cm","height_cm":"4.445 cm","weight_kg":"4.4","excel_sheet":"Sheet3","excel_row":28,"excel_sno":"27"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.l-acoustics.com/products/la2xi/","image_url":null,"image_media_id":null,"source_url":"https://www.l-acoustics.com/products/la2xi/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'L-ACOUSTICS' LIMIT 1),
    'category_id', NULL::text
  ),
  '2aaa71d7-87b1-5066-a443-0980a416e9cb',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '485b946f757f5f9cbf8598f3',
  $json${"_id":"485b946f757f5f9cbf8598f3","id":"4966199a-1827-5471-8398-885d412ea0cc","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"Q225DS (With Optics with Klang and Dante card)","slug":"digico-q225ds-with-optics-with-klang-and-dante-card","model":"Q225DS (With Optics with Klang and Dante card)","model_number":"Q225DS (With Optics with Klang and Dante card)","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"112.4","breadth_cm":"80.1","height_cm":"43.6","weight_kg":"Approx. 43","excel_sheet":"Sheet3","excel_row":30,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"112.4","breadth_cm":"80.1","height_cm":"43.6","weight_kg":"Approx. 43","excel_sheet":"Sheet3","excel_row":30,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/consoles/quantum-225ds/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/consoles/quantum-225ds/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '4966199a-1827-5471-8398-885d412ea0cc',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '5342d101bd7059429862b483',
  $json${"_id":"5342d101bd7059429862b483","id":"4719bca3-c123-586c-9464-467cca9cc984","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"Flight case for Q225","slug":"digico-flight-case-for-q225","model":"Flight case for Q225","model_number":"Flight case for Q225","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"126 cm","breadth_cm":"60.1 cm","height_cm":"114.1 cm","weight_kg":"95 kg","excel_sheet":"Sheet3","excel_row":31,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"126 cm","breadth_cm":"60.1 cm","height_cm":"114.1 cm","weight_kg":"95 kg","excel_sheet":"Sheet3","excel_row":31,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/consoles/quantum-225ds/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/consoles/quantum-225ds/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '4719bca3-c123-586c-9464-467cca9cc984',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '550a0d2fe4dd54fab21df549',
  $json${"_id":"550a0d2fe4dd54fab21df549","id":"790b6a92-6208-5636-ab60-56960956d780","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"MOD - DMI -DANTE2","slug":"digico-mod-dmi-dante2","model":"MOD - DMI -DANTE2","model_number":"MOD - DMI -DANTE2","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"17.63","breadth_cm":"12.64","height_cm":"5.8","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":32,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"17.63","breadth_cm":"12.64","height_cm":"5.8","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":32,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/dmi_cards/dmi-madi-c/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/dmi_cards/dmi-madi-c/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '790b6a92-6208-5636-ab60-56960956d780',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ebdd044088e954f8bd0457b6',
  $json${"_id":"ebdd044088e954f8bd0457b6","id":"b760e0fe-7571-5b89-8235-84e991dda509","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"MOD-DMI-KLANG+F32:F33","slug":"digico-mod-dmi-klang-f32-f33","model":"MOD-DMI-KLANG+F32:F33","model_number":"MOD-DMI-KLANG+F32:F33","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"17.63","breadth_cm":"12.64","height_cm":"5.8","weight_kg":"0.265","excel_sheet":"Sheet3","excel_row":33,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"17.63","breadth_cm":"12.64","height_cm":"5.8","weight_kg":"0.265","excel_sheet":"Sheet3","excel_row":33,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/dmi_cards/dmi-klang/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/dmi_cards/dmi-klang/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  'b760e0fe-7571-5b89-8235-84e991dda509',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '9c375fce5e2154d091733762',
  $json${"_id":"9c375fce5e2154d091733762","id":"992e6661-e604-555c-9ed7-4f34790b0bef","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"Flight case for Q225 DS","slug":"digico-flight-case-for-q225-ds","model":"Flight case for Q225 DS","model_number":"Flight case for Q225 DS","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"126","breadth_cm":"60.1","height_cm":"114.1","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":34,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"126","breadth_cm":"60.1","height_cm":"114.1","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":34,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://alp-flight-cases.com/products/digico-quantum-225ds-flight-case","image_url":null,"image_media_id":null,"source_url":"https://alp-flight-cases.com/products/digico-quantum-225ds-flight-case","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '992e6661-e604-555c-9ed7-4f34790b0bef',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c49f0f45fa9d53bc90a57132',
  $json${"_id":"c49f0f45fa9d53bc90a57132","id":"dd3d77f2-6fa0-5801-a6ae-f059207e9d0d","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"SD RACK","slug":"digico-sd-rack","model":"SD RACK","model_number":"SD RACK","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"48.27","breadth_cm":"37.1","height_cm":"44.37","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":35,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"48.27","breadth_cm":"37.1","height_cm":"44.37","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":35,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/racks/sd-rack/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/racks/sd-rack/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  'dd3d77f2-6fa0-5801-a6ae-f059207e9d0d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '16c7d62d617a50b581138ee5',
  $json${"_id":"16c7d62d617a50b581138ee5","id":"d90b7653-7087-5394-8a5b-c95650a94628","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"MOD-SDR-DAC32B","slug":"digico-mod-sdr-dac32b","model":"MOD-SDR-DAC32B","model_number":"MOD-SDR-DAC32B","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"7","length_cm":"Not available","breadth_cm":"Not available","height_cm":"Not available","weight_kg":"0.91","excel_sheet":"Sheet3","excel_row":36,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"7","length_cm":"Not available","breadth_cm":"Not available","height_cm":"Not available","weight_kg":"0.91","excel_sheet":"Sheet3","excel_row":36,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/rackmodules/sd-32-bit-dac/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/rackmodules/sd-32-bit-dac/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  'd90b7653-7087-5394-8a5b-c95650a94628',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd1ab9243f6f552a39fd17c28',
  $json${"_id":"d1ab9243f6f552a39fd17c28","id":"3f140eb0-55bf-54c1-9cd8-bd3b41518fb8","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"MOD-SDR-ADC32B","slug":"digico-mod-sdr-adc32b","model":"MOD-SDR-ADC32B","model_number":"MOD-SDR-ADC32B","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"7","length_cm":"Not available","breadth_cm":"Not available","height_cm":"Not available","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":37,"excel_sno":"8"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"7","length_cm":"Not available","breadth_cm":"Not available","height_cm":"Not available","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":37,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '3f140eb0-55bf-54c1-9cd8-bd3b41518fb8',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7377a1e5f1d7566bbd68ccd0',
  $json${"_id":"7377a1e5f1d7566bbd68ccd0","id":"9cbd5fa3-9ac3-5361-b01f-27a3e5ca9115","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"150M OPTIC CABLE","slug":"digico-150m-optic-cable","model":"150M OPTIC CABLE","model_number":"150M OPTIC CABLE","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"2","length_cm":"150 m cable length","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":38,"excel_sno":"9"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"2","length_cm":"150 m cable length","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":38,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '9cbd5fa3-9ac3-5361-b01f-27a3e5ca9115',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'afcc4dda8b115cf5a06b636a',
  $json${"_id":"afcc4dda8b115cf5a06b636a","id":"d93337e8-cbfb-5de5-b160-f6f738374839","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"Q112 with optics","slug":"digico-q112-with-optics","model":"Q112 with optics","model_number":"Q112 with optics","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"2","length_cm":"44","breadth_cm":"57.5","height_cm":"32.4","weight_kg":"Approx. 23 (with Peli case)","excel_sheet":"Sheet3","excel_row":39,"excel_sno":"10"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"2","length_cm":"44","breadth_cm":"57.5","height_cm":"32.4","weight_kg":"Approx. 23 (with Peli case)","excel_sheet":"Sheet3","excel_row":39,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  'd93337e8-cbfb-5de5-b160-f6f738374839',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'fe255b315d6b539b8133d1af',
  $json${"_id":"fe255b315d6b539b8133d1af","id":"ea49de16-bbf5-55e6-bfbd-65d96eeaf0f7","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"Q112 Pelicase","slug":"digico-q112-pelicase","model":"Q112 Pelicase","model_number":"Q112 Pelicase","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"67.6","breadth_cm":"52.5","height_cm":"37.8","weight_kg":"Included in above","excel_sheet":"Sheet3","excel_row":40,"excel_sno":"11"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Nos","proposed_qty":"1","length_cm":"67.6","breadth_cm":"52.5","height_cm":"37.8","weight_kg":"Included in above","excel_sheet":"Sheet3","excel_row":40,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  'ea49de16-bbf5-55e6-bfbd-65d96eeaf0f7',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ba746da015ed56708a7b3dd2',
  $json${"_id":"ba746da015ed56708a7b3dd2","id":"3bafccf6-10f6-5a65-8922-e7441766355b","brand":"DIGICO","brand_id":"9d83569d-6d33-556f-a7c0-f079161105b2","name":"Optic Link","slug":"digico-optic-link","model":"Optic Link","model_number":"Optic Link","sku":null,"category":"Digital Mixers","category_id":"b493e672-2768-5564-b825-57f5a785d74f","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Digital Mixers","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Digital Mixers","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Mtr.","proposed_qty":"5","length_cm":"150 m cable length","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":41,"excel_sno":"12"},"specifications":{"key_category":"AUDIO","product_category":"Digital Mixers","unit":"Mtr.","proposed_qty":"5","length_cm":"150 m cable length","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":41,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DIGICO' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Digital Mixers' LIMIT 1)
  ),
  '3bafccf6-10f6-5a65-8922-e7441766355b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'be60b5a2f25d56b082803d9d',
  $json${"_id":"be60b5a2f25d56b082803d9d","id":"b0b7a8b6-afdc-565e-b176-7948e779724b","brand":"FOURIER AUDIO","brand_id":"2ed5b7bc-45d4-51e9-be9a-502eec585a09","name":"FOURIER Transform Engine","slug":"fourier-audio-fourier-transform-engine","model":"FOURIER Transform Engine","model_number":"FOURIER Transform Engine","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.3 cm","breadth_cm":"48.3 cm","height_cm":"8.9 cm","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":42,"excel_sno":"13"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.3 cm","breadth_cm":"48.3 cm","height_cm":"8.9 cm","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":42,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://fourieraudio.com/transform-engine","image_url":null,"image_media_id":null,"source_url":"https://fourieraudio.com/transform-engine","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'FOURIER AUDIO' LIMIT 1),
    'category_id', NULL::text
  ),
  'b0b7a8b6-afdc-565e-b176-7948e779724b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '3464fbc598ae5ddc9d051764',
  $json${"_id":"3464fbc598ae5ddc9d051764","id":"52b909d4-6827-524d-b1cc-b077279d97ea","brand":"KLANG","brand_id":"7dc80b73-b564-5b2a-b351-2dd11849bf1e","name":"KLANG QUELLE XDM","slug":"klang-klang-quelle-xdm","model":"KLANG QUELLE XDM","model_number":"KLANG QUELLE XDM","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"44","breadth_cm":"27.5","height_cm":"4.5","weight_kg":"3.6","excel_sheet":"Sheet3","excel_row":43,"excel_sno":"14"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"44","breadth_cm":"27.5","height_cm":"4.5","weight_kg":"3.6","excel_sheet":"Sheet3","excel_row":43,"excel_sno":"14"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://digico.biz/klang/klangquelle-xdm/","image_url":null,"image_media_id":null,"source_url":"https://digico.biz/klang/klangquelle-xdm/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'KLANG' LIMIT 1),
    'category_id', NULL::text
  ),
  '52b909d4-6827-524d-b1cc-b077279d97ea',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '637c7cce6d4650ca96700942',
  $json${"_id":"637c7cce6d4650ca96700942","id":"5afbee4e-ae90-50a3-9570-241b1081c5a6","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"GigaCore S30i Network switch","slug":"luminex-gigacore-s30i-network-switch","model":"GigaCore S30i Network switch","model_number":"GigaCore S30i Network switch","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 1","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.2","breadth_cm":"24.96","height_cm":"4.4","weight_kg":"3.3","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":45,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.2","breadth_cm":"24.96","height_cm":"4.4","weight_kg":"3.3","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":45,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/gigacore/gigacore-s30-i/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/gigacore/gigacore-s30-i/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  '5afbee4e-ae90-50a3-9570-241b1081c5a6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '9d91e5fe63a458659a0d3621',
  $json${"_id":"9d91e5fe63a458659a0d3621","id":"562d324d-65f2-5dac-8500-1ace0730a862","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"Lumicore","slug":"luminex-lumicore","model":"Lumicore","model_number":"Lumicore","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 1","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"22","breadth_cm":"17.5","height_cm":"4.4","weight_kg":"2.4","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":46,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"22","breadth_cm":"17.5","height_cm":"4.4","weight_kg":"2.4","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":46,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/lumicore/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/lumicore/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  '562d324d-65f2-5dac-8500-1ace0730a862',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'e349a1c977f75e9d92048d7e',
  $json${"_id":"e349a1c977f75e9d92048d7e","id":"ce7e15b3-477d-5788-8bbd-a3f5101b1357","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"Luminode 4","slug":"luminex-luminode-4","model":"Luminode 4","model_number":"Luminode 4","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 1","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"42","breadth_cm":"23","height_cm":"8","weight_kg":"1.42","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":47,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"42","breadth_cm":"23","height_cm":"8","weight_kg":"1.42","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":47,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/luminode/luminode-4/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/luminode/luminode-4/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  'ce7e15b3-477d-5788-8bbd-a3f5101b1357',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '28139899cf0e5efeb1024f5a',
  $json${"_id":"28139899cf0e5efeb1024f5a","id":"c009004a-1f10-5d16-9df7-8b01cc504e1b","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"Luminode 12","slug":"luminex-luminode-12","model":"Luminode 12","model_number":"Luminode 12","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 1","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"54.5","breadth_cm":"33.5","height_cm":"8","weight_kg":"1.96","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":48,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"54.5","breadth_cm":"33.5","height_cm":"8","weight_kg":"1.96","remarks":"RACK 1","excel_sheet":"Sheet3","excel_row":48,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/luminode/luminode-12/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/luminode/luminode-12/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  'c009004a-1f10-5d16-9df7-8b01cc504e1b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a02b6708e86b5323a3b74baa',
  $json${"_id":"a02b6708e86b5323a3b74baa","id":"a96b32a4-204a-57c8-8950-d7c3ad74bb3f","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"GigaCore 16i","slug":"luminex-gigacore-16i","model":"GigaCore 16i","model_number":"GigaCore 16i","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 2","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"22","breadth_cm":"29.64","height_cm":"4.32","weight_kg":"2.4","remarks":"RACK 2","excel_sheet":"Sheet3","excel_row":49,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"22","breadth_cm":"29.64","height_cm":"4.32","weight_kg":"2.4","remarks":"RACK 2","excel_sheet":"Sheet3","excel_row":49,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/gigacore/gigacore-16i/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/gigacore/gigacore-16i/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  'a96b32a4-204a-57c8-8950-d7c3ad74bb3f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '5e2d1935885e5ea9a3c7aad6',
  $json${"_id":"5e2d1935885e5ea9a3c7aad6","id":"af1182cb-86ca-57d0-98bd-707ff64116c5","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"GigaCore 30i Network switch","slug":"luminex-gigacore-30i-network-switch","model":"GigaCore 30i Network switch","model_number":"GigaCore 30i Network switch","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 2","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.2","breadth_cm":"30.88","height_cm":"4.32","weight_kg":"4.56 – 5.48","remarks":"RACK 2","excel_sheet":"Sheet3","excel_row":50,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.2","breadth_cm":"30.88","height_cm":"4.32","weight_kg":"4.56 – 5.48","remarks":"RACK 2","excel_sheet":"Sheet3","excel_row":50,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/gigacore/gigacore-s30-i/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/gigacore/gigacore-s30-i/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  'af1182cb-86ca-57d0-98bd-707ff64116c5',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '636efb3c17b95bb9a1d79575',
  $json${"_id":"636efb3c17b95bb9a1d79575","id":"d4cf46af-2fca-5333-b2ca-3be231bf30e1","brand":"LUMINEX","brand_id":"f4660d38-d1e2-514b-8ca6-e6acfe05d170","name":"Gigagcore O26- I switch","slug":"luminex-gigagcore-o26-i-switch","model":"Gigagcore O26- I switch","model_number":"Gigagcore O26- I switch","sku":null,"category":null,"category_id":null,"sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":null,"unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Placement/Note: RACK 2","long_description":null,"technical_specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.2","breadth_cm":"24.96","height_cm":"4.4","weight_kg":"4","remarks":"RACK 2","excel_sheet":"Sheet3","excel_row":51,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","unit":"Nos","proposed_qty":"1","length_cm":"48.2","breadth_cm":"24.96","height_cm":"4.4","weight_kg":"4","remarks":"RACK 2","excel_sheet":"Sheet3","excel_row":51,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.luminex.be/products/gigacore/gigacore-o26-i/","image_url":null,"image_media_id":null,"source_url":"https://www.luminex.be/products/gigacore/gigacore-o26-i/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'LUMINEX' LIMIT 1),
    'category_id', NULL::text
  ),
  'd4cf46af-2fca-5333-b2ca-3be231bf30e1',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '29ebfe063a2f5071b7bfa114',
  $json${"_id":"29ebfe063a2f5071b7bfa114","id":"c18a8b61-4f2f-5e3b-97c0-f3ebfee6491d","brand":"TT+ Audio","brand_id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"GTX 12","slug":"tt-audio-gtx-12","model":"GTX 12","model_number":"GTX 12","sku":null,"category":"Live & Touring","category_id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Touring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Touring · Placement/Note: Hang","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"6","length_cm":"117.75","breadth_cm":"54.06","height_cm":"36.6","weight_kg":"64.2","remarks":"Hang","excel_sheet":"Sheet3","excel_row":53,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"6","length_cm":"117.75","breadth_cm":"54.06","height_cm":"36.6","weight_kg":"64.2","remarks":"Hang","excel_sheet":"Sheet3","excel_row":53,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.ttaudio.com/en/products/product-detail/gtx-12","image_url":null,"image_media_id":null,"source_url":"https://www.ttaudio.com/en/products/product-detail/gtx-12","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'TT+ Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Touring' LIMIT 1)
  ),
  'c18a8b61-4f2f-5e3b-97c0-f3ebfee6491d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '5306562e4cc55ce1a75bbcdf',
  $json${"_id":"5306562e4cc55ce1a75bbcdf","id":"238929dc-2417-59d3-9020-081df102252a","brand":"TT+ Audio","brand_id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"GTX 29","slug":"tt-audio-gtx-29","model":"GTX 29","model_number":"GTX 29","sku":null,"category":"Live & Touring","category_id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Touring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Touring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"2","length_cm":"73.5 cm","breadth_cm":"131.0 cm","height_cm":"53.15 cm","weight_kg":"Model confirmation required (possibly GTS 29)","excel_sheet":"Sheet3","excel_row":54,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"2","length_cm":"73.5 cm","breadth_cm":"131.0 cm","height_cm":"53.15 cm","weight_kg":"Model confirmation required (possibly GTS 29)","excel_sheet":"Sheet3","excel_row":54,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.ttaudio.com/en/products/product-detail/gts-29","image_url":null,"image_media_id":null,"source_url":"https://www.ttaudio.com/en/products/product-detail/gts-29","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'TT+ Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Touring' LIMIT 1)
  ),
  '238929dc-2417-59d3-9020-081df102252a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'fdcdacb148b456f3875c2653',
  $json${"_id":"fdcdacb148b456f3875c2653","id":"645ec1fb-155f-5696-b2a9-a76be8dcee05","brand":"TT+ Audio","brand_id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"GTX 10","slug":"tt-audio-gtx-10","model":"GTX 10","model_number":"GTX 10","sku":null,"category":"Live & Touring","category_id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Touring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Touring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"3","length_cm":"48.35 cm","breadth_cm":"75 cm","height_cm":"33.7 cm","weight_kg":"31.5","excel_sheet":"Sheet3","excel_row":55,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"3","length_cm":"48.35 cm","breadth_cm":"75 cm","height_cm":"33.7 cm","weight_kg":"31.5","excel_sheet":"Sheet3","excel_row":55,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.ttaudio.com/en/products/product-detail/gtx-10","image_url":null,"image_media_id":null,"source_url":"https://www.ttaudio.com/en/products/product-detail/gtx-10","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'TT+ Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Touring' LIMIT 1)
  ),
  '645ec1fb-155f-5696-b2a9-a76be8dcee05',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '4916bfc68b8e599a8f457f4e',
  $json${"_id":"4916bfc68b8e599a8f457f4e","id":"e7b50157-bcf3-56bf-a93b-372a4b775a3b","brand":"TT+ Audio","brand_id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"TT RAC","slug":"tt-audio-tt-rac","model":"TT RAC","model_number":"TT RAC","sku":null,"category":"Live & Touring","category_id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Touring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Touring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"1","length_cm":"70 cm","breadth_cm":"60 cm","height_cm":"24 cm/ 75 cm","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":56,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"1","length_cm":"70 cm","breadth_cm":"60 cm","height_cm":"24 cm/ 75 cm","weight_kg":"To verify","excel_sheet":"Sheet3","excel_row":56,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'TT+ Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Touring' LIMIT 1)
  ),
  'e7b50157-bcf3-56bf-a93b-372a4b775a3b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7ae8b420ecf15bf590692d7c',
  $json${"_id":"7ae8b420ecf15bf590692d7c","id":"ca4149bc-dbb9-5197-852c-7ed6ab4dd6d6","brand":"TT+ Audio","brand_id":"d2f8f2eb-0727-5911-bc4c-9de0de3ba550","name":"CBL 002 + CLB 005 + CBL 009","slug":"tt-audio-cbl-002-clb-005-cbl-009","model":"CBL 002 + CLB 005 + CBL 009","model_number":"CBL 002 + CLB 005 + CBL 009","sku":null,"category":"Live & Touring","category_id":"4fa555c3-2e34-5e1b-be56-cfe7eaef83ff","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Touring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Touring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"1","weight_kg":"21.58 kg.","excel_sheet":"Sheet3","excel_row":57,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"Live & Touring","proposed_qty":"1","weight_kg":"21.58 kg.","excel_sheet":"Sheet3","excel_row":57,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.ttaudio.com/en/products/product-detail/cbl-002","image_url":null,"image_media_id":null,"source_url":"https://www.ttaudio.com/en/products/product-detail/cbl-002 https://www.ttaudio.com/en/products/product-detail/cbl-005 https://www.ttaudio.com/en/products/product-detail/cbl-009","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'TT+ Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Touring' LIMIT 1)
  ),
  'ca4149bc-dbb9-5197-852c-7ed6ab4dd6d6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6704788188c75d3485e4061d',
  $json${"_id":"6704788188c75d3485e4061d","id":"6d90be4f-8119-5fb5-87c5-2fbe4b50be14","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"EVOX JMIX 9 White","slug":"rcf-evox-jmix-9-white","model":"EVOX JMIX 9 White","model_number":"EVOX JMIX 9 White","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"35","breadth_cm":"46","height_cm":"208","weight_kg":"28.8 kg","excel_sheet":"Sheet3","excel_row":59,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"35","breadth_cm":"46","height_cm":"208","weight_kg":"28.8 kg","excel_sheet":"Sheet3","excel_row":59,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/evox-jmix9","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/evox-jmix9","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '6d90be4f-8119-5fb5-87c5-2fbe4b50be14',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '53b59e2f967c5c0e9a5a83ea',
  $json${"_id":"53b59e2f967c5c0e9a5a83ea","id":"f73a1d14-cd69-51cb-8e4a-466c78de3246","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"EVOX V 15 White","slug":"rcf-evox-v-15-white","model":"EVOX V 15 White","model_number":"EVOX V 15 White","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"60.5 cm","breadth_cm":"41.0 cm","height_cm":"222.3 cm","weight_kg":"44.4 kg","excel_sheet":"Sheet3","excel_row":60},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"60.5 cm","breadth_cm":"41.0 cm","height_cm":"222.3 cm","weight_kg":"44.4 kg","excel_sheet":"Sheet3","excel_row":60},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/evox-v15","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/evox-v15","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  'f73a1d14-cd69-51cb-8e4a-466c78de3246',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6d43417a784d5540bb5b1b77',
  $json${"_id":"6d43417a784d5540bb5b1b77","id":"48635d39-0c4a-5cb8-aebc-f82097e218ab","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"EVOX J 11 White","slug":"rcf-evox-j-11-white","model":"EVOX J 11 White","model_number":"EVOX J 11 White","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"35","breadth_cm":"46.3","height_cm":"208","weight_kg":"29 kg","excel_sheet":"Sheet3","excel_row":61,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"35","breadth_cm":"46.3","height_cm":"208","weight_kg":"29 kg","excel_sheet":"Sheet3","excel_row":61,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/evox-j11","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/evox-j11","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '48635d39-0c4a-5cb8-aebc-f82097e218ab',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'efc32c21418a50849b8a31f3',
  $json${"_id":"efc32c21418a50849b8a31f3","id":"f184a4e8-fc4c-5215-a42f-e0c7c741f3fd","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"NX 915-SMA","slug":"rcf-nx-915-sma","model":"NX 915-SMA","model_number":"NX 915-SMA","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"70.5","breadth_cm":"45.66","height_cm":"35.73","weight_kg":"17.3 kg","excel_sheet":"Sheet3","excel_row":62,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"70.5","breadth_cm":"45.66","height_cm":"35.73","weight_kg":"17.3 kg","excel_sheet":"Sheet3","excel_row":62,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/NX%20915-SMA","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/NX%20915-SMA","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  'f184a4e8-fc4c-5215-a42f-e0c7c741f3fd',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'f8ac9d2875bb5c1b9166d645',
  $json${"_id":"f8ac9d2875bb5c1b9166d645","id":"b7e2062b-13ca-507b-b462-75a38aaca2f3","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"TT25CXA","slug":"rcf-tt25cxa","model":"TT25CXA","model_number":"TT25CXA","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"58","breadth_cm":"48.6","height_cm":"35.3","weight_kg":"18 kg","excel_sheet":"Sheet3","excel_row":63,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"58","breadth_cm":"48.6","height_cm":"35.3","weight_kg":"18 kg","excel_sheet":"Sheet3","excel_row":63,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/HDL%2030-A","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/HDL%2030-A","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  'b7e2062b-13ca-507b-b462-75a38aaca2f3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '903bd9c7f4d3537eb7013ac9',
  $json${"_id":"903bd9c7f4d3537eb7013ac9","id":"e5848edd-9079-5122-be9f-4c4a9d45923b","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"HDL 30-A","slug":"rcf-hdl-30-a","model":"HDL 30-A","model_number":"HDL 30-A","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable · Placement/Note: Hang","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"6","length_cm":"70.5","breadth_cm":"50.2","height_cm":"29.3","weight_kg":"25","remarks":"Hang","excel_sheet":"Sheet3","excel_row":64,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"6","length_cm":"70.5","breadth_cm":"50.2","height_cm":"29.3","weight_kg":"25","remarks":"Hang","excel_sheet":"Sheet3","excel_row":64,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/tt-25-cxa","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/tt-25-cxa","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  'e5848edd-9079-5122-be9f-4c4a9d45923b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'f3e154a1415951b2b56ff925',
  $json${"_id":"f3e154a1415951b2b56ff925","id":"444dcef3-40d2-561b-9870-eb14df476f34","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"HDL 30 Fly Bar","slug":"rcf-hdl-30-fly-bar","model":"HDL 30 Fly Bar","model_number":"HDL 30 Fly Bar","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"49.5 cm","breadth_cm":"67.6","height_cm":"12.5 cm","weight_kg":"21.2","excel_sheet":"Sheet3","excel_row":65,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"49.5 cm","breadth_cm":"67.6","height_cm":"12.5 cm","weight_kg":"21.2","excel_sheet":"Sheet3","excel_row":65,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/fl-b-hdl-30","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/fl-b-hdl-30","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '444dcef3-40d2-561b-9870-eb14df476f34',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1692a0e533d759d2a9b8cce4',
  $json${"_id":"1692a0e533d759d2a9b8cce4","id":"9deacbef-0cf4-5570-a76c-056b1bd40020","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"HDL 20 A","slug":"rcf-hdl-20-a","model":"HDL 20 A","model_number":"HDL 20 A","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"70.5","breadth_cm":"44.5","height_cm":"29.4","weight_kg":"30.2","excel_sheet":"Sheet3","excel_row":66,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"70.5","breadth_cm":"44.5","height_cm":"29.4","weight_kg":"30.2","excel_sheet":"Sheet3","excel_row":66,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/HDL%2020%20A","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/HDL%2020%20A","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '9deacbef-0cf4-5570-a76c-056b1bd40020',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'bd46e6eff7d25e959980f7c6',
  $json${"_id":"bd46e6eff7d25e959980f7c6","id":"8bf90159-c2a9-5315-8eee-3102c84217d1","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"HDL 50-A 4k","slug":"rcf-hdl-50-a-4k","model":"HDL 50-A 4k","model_number":"HDL 50-A 4k","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"117.1","breadth_cm":"50.2","height_cm":"36.6","weight_kg":"58.4","excel_sheet":"Sheet3","excel_row":67,"excel_sno":"8"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"117.1","breadth_cm":"50.2","height_cm":"36.6","weight_kg":"58.4","excel_sheet":"Sheet3","excel_row":67,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/hdl-50-a-4k","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/hdl-50-a-4k","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '8bf90159-c2a9-5315-8eee-3102c84217d1',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '38848dee1d1155c58853a186',
  $json${"_id":"38848dee1d1155c58853a186","id":"6b43b57b-3013-5b00-9574-711ebc9abb37","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"SUB 9029-AS","slug":"rcf-sub-9029-as","model":"SUB 9029-AS","model_number":"SUB 9029-AS","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"131","breadth_cm":"78.5","height_cm":"53.3","weight_kg":"93","excel_sheet":"Sheet3","excel_row":68,"excel_sno":"9"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"131","breadth_cm":"78.5","height_cm":"53.3","weight_kg":"93","excel_sheet":"Sheet3","excel_row":68,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/sub-9029-as","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/sub-9029-as","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '6b43b57b-3013-5b00-9574-711ebc9abb37',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a6819ebc05725d6fb39dbb67',
  $json${"_id":"a6819ebc05725d6fb39dbb67","id":"5d5a0b41-244c-53bd-a9b8-2f0be5b5c91f","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Sub 8006AS","slug":"rcf-sub-8006as","model":"Sub 8006AS","model_number":"Sub 8006AS","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"110.9","breadth_cm":"70","height_cm":"70.9","weight_kg":"96.4","excel_sheet":"Sheet3","excel_row":69,"excel_sno":"10"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"110.9","breadth_cm":"70","height_cm":"70.9","weight_kg":"96.4","excel_sheet":"Sheet3","excel_row":69,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/sub-8006-as","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/sub-8006-as","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '5d5a0b41-244c-53bd-a9b8-2f0be5b5c91f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'e869f632c0b8549f910dafd1',
  $json${"_id":"e869f632c0b8549f910dafd1","id":"84ccb631-c1b6-5540-8162-7b2f0fe4258c","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"RDNET CONTROL 2","slug":"rcf-rdnet-control-2","model":"RDNET CONTROL 2","model_number":"RDNET CONTROL 2","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"11.1 cm","breadth_cm":"9 cm","height_cm":"4.1 cm","weight_kg":"0.17","excel_sheet":"Sheet3","excel_row":70,"excel_sno":"11"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"11.1 cm","breadth_cm":"9 cm","height_cm":"4.1 cm","weight_kg":"0.17","excel_sheet":"Sheet3","excel_row":70,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/rdnet-control-2","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/rdnet-control-2","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '84ccb631-c1b6-5540-8162-7b2f0fe4258c',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '8155e0a7e6815ddebdc0063b',
  $json${"_id":"8155e0a7e6815ddebdc0063b","id":"3fd9da9f-7c24-5a2e-b6af-4d48b323d2ee","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"RDNET CONTROL 8","slug":"rcf-rdnet-control-8","model":"RDNET CONTROL 8","model_number":"RDNET CONTROL 8","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"48.2 cm","breadth_cm":"18.2 cm","height_cm":"4.4 cm","weight_kg":"2.71","excel_sheet":"Sheet3","excel_row":71,"excel_sno":"12"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"48.2 cm","breadth_cm":"18.2 cm","height_cm":"4.4 cm","weight_kg":"2.71","excel_sheet":"Sheet3","excel_row":71,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/rdnet-control-8","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/rdnet-control-8","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '3fd9da9f-7c24-5a2e-b6af-4d48b323d2ee',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6e2ca10036f15a76ae6e82c6',
  $json${"_id":"6e2ca10036f15a76ae6e82c6","id":"41c57f81-49cd-5b22-a435-9827526b7daf","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"KXL 4A","slug":"rcf-kxl-4a","model":"KXL 4A","model_number":"KXL 4A","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"31","breadth_cm":"36.9","height_cm":"82.5","weight_kg":"30.4","excel_sheet":"Sheet3","excel_row":72,"excel_sno":"13"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"31","breadth_cm":"36.9","height_cm":"82.5","weight_kg":"30.4","excel_sheet":"Sheet3","excel_row":72,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/kxl-4-a","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/kxl-4-a","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '41c57f81-49cd-5b22-a435-9827526b7daf',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7ea41c7714a45815924338a9',
  $json${"_id":"7ea41c7714a45815924338a9","id":"aa292f23-5121-58c5-a7ae-1e44644f30c1","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Sub 9019 AS","slug":"rcf-sub-9019-as","model":"Sub 9019 AS","model_number":"Sub 9019 AS","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"75.5","breadth_cm":"71.3","height_cm":"53.3","weight_kg":"53.4","excel_sheet":"Sheet3","excel_row":73,"excel_sno":"14","also_listed_in":[{"excel_row":86,"model_variant":"SUB 9019-AS","category":"BMS (Subwoofers)","qty":"2","official_url":"https://www.rcf.it/en/products/product-detail/SUB%209019-AS","primary_category_kept":"Live & Portable"}]},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"75.5","breadth_cm":"71.3","height_cm":"53.3","weight_kg":"53.4","excel_sheet":"Sheet3","excel_row":73,"excel_sno":"14","also_listed_in":[{"excel_row":86,"model_variant":"SUB 9019-AS","category":"BMS (Subwoofers)","qty":"2","official_url":"https://www.rcf.it/en/products/product-detail/SUB%209019-AS","primary_category_kept":"Live & Portable"}]},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/sub-9019-as","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/sub-9019-as","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  'aa292f23-5121-58c5-a7ae-1e44644f30c1',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '06011a9671f65f9b930840ef',
  $json${"_id":"06011a9671f65f9b930840ef","id":"7808d122-6629-5651-8472-ae4341735111","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Stacking Bar for the above sub 9019 and KXL 4","slug":"rcf-stacking-bar-for-the-above-sub-9019-and-kxl-4","model":"Stacking Bar for the above sub 9019 and KXL 4","model_number":"Stacking Bar for the above sub 9019 and KXL 4","sku":null,"category":"Live & Portable","category_id":"b927efd3-0df2-5ece-89e8-bf936eb624df","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Live & Portable","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Live & Portable","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"1.7","excel_sheet":"Sheet3","excel_row":74,"excel_sno":"15"},"specifications":{"key_category":"AUDIO","product_category":"Live & Portable","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"1.7","excel_sheet":"Sheet3","excel_row":74,"excel_sno":"15"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/stk60750","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/stk60750","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Live & Portable' LIMIT 1)
  ),
  '7808d122-6629-5651-8472-ae4341735111',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7ab6136144f258db864b2f76',
  $json${"_id":"7ab6136144f258db864b2f76","id":"9168b912-6745-51ab-9059-df040d2bef88","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Compact M 04","slug":"rcf-compact-m-04","model":"Compact M 04","model_number":"Compact M 04","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"13.2","breadth_cm":"14.5","height_cm":"14.8","weight_kg":"2.3","excel_sheet":"Sheet3","excel_row":75,"excel_sno":"16"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"13.2","breadth_cm":"14.5","height_cm":"14.8","weight_kg":"2.3","excel_sheet":"Sheet3","excel_row":75,"excel_sno":"16"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/compact-m-04","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/compact-m-04","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '9168b912-6745-51ab-9059-df040d2bef88',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '364244b6d8ca5109b427ed1c',
  $json${"_id":"364244b6d8ca5109b427ed1c","id":"58d6da86-488b-585e-9bc6-2d7dbe883d5f","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Compact M 05","slug":"rcf-compact-m-05","model":"Compact M 05","model_number":"Compact M 05","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"17.2","breadth_cm":"19.1","height_cm":"30.3","weight_kg":"4.2","excel_sheet":"Sheet3","excel_row":76,"excel_sno":"17"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"17.2","breadth_cm":"19.1","height_cm":"30.3","weight_kg":"4.2","excel_sheet":"Sheet3","excel_row":76,"excel_sno":"17"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/compact-m-05","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/compact-m-05","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '58d6da86-488b-585e-9bc6-2d7dbe883d5f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '78be9678efe454ac903b33dc',
  $json${"_id":"78be9678efe454ac903b33dc","id":"52a0f4c2-008f-5036-ab41-c10ed8debef7","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Compact M 06","slug":"rcf-compact-m-06","model":"Compact M 06","model_number":"Compact M 06","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"21.1","breadth_cm":"23.2","height_cm":"36.5","weight_kg":"5.5","excel_sheet":"Sheet3","excel_row":77,"excel_sno":"18"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"21.1","breadth_cm":"23.2","height_cm":"36.5","weight_kg":"5.5","excel_sheet":"Sheet3","excel_row":77,"excel_sno":"18"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/compact-m-06","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/compact-m-06","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '52a0f4c2-008f-5036-ab41-c10ed8debef7',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0f666ce47b78538fa653664a',
  $json${"_id":"0f666ce47b78538fa653664a","id":"234e7533-0fe1-5675-8b53-b8c7e80c19de","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"Compact M 08","slug":"rcf-compact-m-08","model":"Compact M 08","model_number":"Compact M 08","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"25.7","breadth_cm":"28.4","height_cm":"44.2","weight_kg":"10.5","excel_sheet":"Sheet3","excel_row":78,"excel_sno":"19"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"25.7","breadth_cm":"28.4","height_cm":"44.2","weight_kg":"10.5","excel_sheet":"Sheet3","excel_row":78,"excel_sno":"19"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/compact-m-08","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/compact-m-08","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '234e7533-0fe1-5675-8b53-b8c7e80c19de',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '22a84daa48d55b6f8debf60d',
  $json${"_id":"22a84daa48d55b6f8debf60d","id":"f7f4ec0e-ece9-5c76-ad5e-aec2c04b00e8","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"MF 33EN","slug":"rcf-mf-33en","model":"MF 33EN","model_number":"MF 33EN","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"51.6 cm","breadth_cm":"9.4 cm","height_cm":"18.1 cm","weight_kg":"3.4","excel_sheet":"Sheet3","excel_row":79,"excel_sno":"20"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"51.6 cm","breadth_cm":"9.4 cm","height_cm":"18.1 cm","weight_kg":"3.4","excel_sheet":"Sheet3","excel_row":79,"excel_sno":"20"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/mf-33en","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/mf-33en","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  'f7f4ec0e-ece9-5c76-ad5e-aec2c04b00e8',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '410117278dc956abb0d1e8b5',
  $json${"_id":"410117278dc956abb0d1e8b5","id":"57891b18-bd2c-538b-b513-0899bdff20eb","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"KXW 4A","slug":"rcf-kxw-4a","model":"KXW 4A","model_number":"KXW 4A","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"36.9 cm","breadth_cm":"31.0 cm","height_cm":"82.5 cm","weight_kg":"30.4 kg","excel_sheet":"Sheet3","excel_row":80,"excel_sno":"21"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"36.9 cm","breadth_cm":"31.0 cm","height_cm":"82.5 cm","weight_kg":"30.4 kg","excel_sheet":"Sheet3","excel_row":80,"excel_sno":"21"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/kxw-4-a","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/kxw-4-a","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '57891b18-bd2c-538b-b513-0899bdff20eb',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c0ff8731246250feba4452bb',
  $json${"_id":"c0ff8731246250feba4452bb","id":"004a9ce2-d698-50aa-abf4-a8553a79f992","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"CMR 50T","slug":"rcf-cmr-50t","model":"CMR 50T","model_number":"CMR 50T","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"36.2 cm","breadth_cm":"36.2 cm","height_cm":"22.9 cm","weight_kg":"4","excel_sheet":"Sheet3","excel_row":81,"excel_sno":"22"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"36.2 cm","breadth_cm":"36.2 cm","height_cm":"22.9 cm","weight_kg":"4","excel_sheet":"Sheet3","excel_row":81,"excel_sno":"22"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/cmr-50t","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/cmr-50t","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '004a9ce2-d698-50aa-abf4-a8553a79f992',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c1fc4540bf4e5e4d92a4da9c',
  $json${"_id":"c1fc4540bf4e5e4d92a4da9c","id":"dabe32e5-4f4f-55b5-bddd-b0b63aa23d33","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"GS 60","slug":"rcf-gs-60","model":"GS 60","model_number":"GS 60","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"36.5 cm Diameter","breadth_cm":"36.5 cm Diameter","height_cm":"40.9 cm","weight_kg":"5.74 kg","excel_sheet":"Sheet3","excel_row":82,"excel_sno":"23"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"36.5 cm Diameter","breadth_cm":"36.5 cm Diameter","height_cm":"40.9 cm","weight_kg":"5.74 kg","excel_sheet":"Sheet3","excel_row":82,"excel_sno":"23"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/GS-60","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/GS-60","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  'dabe32e5-4f4f-55b5-bddd-b0b63aa23d33',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0c5db6fe82885db1908ebb7c',
  $json${"_id":"0c5db6fe82885db1908ebb7c","id":"537bbdc1-4664-526e-9497-765555fb5ca2","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"PMR 60T","slug":"rcf-pmr-60t","model":"PMR 60T","model_number":"PMR 60T","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"30 cm Diameter","breadth_cm":"30 cm Diameter","height_cm":"23.6 cm","weight_kg":"5.1","excel_sheet":"Sheet3","excel_row":83,"excel_sno":"24"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"30 cm Diameter","breadth_cm":"30 cm Diameter","height_cm":"23.6 cm","weight_kg":"5.1","excel_sheet":"Sheet3","excel_row":83,"excel_sno":"24"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/pmr-60t","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/pmr-60t","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '537bbdc1-4664-526e-9497-765555fb5ca2',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b8d9d104c96b59d2ba8dd0a5',
  $json${"_id":"b8d9d104c96b59d2ba8dd0a5","id":"90a1567f-f9a4-5e48-bc5c-b443289ba156","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"ART 708 MK5","slug":"rcf-art-708-mk5","model":"ART 708 MK5","model_number":"ART 708 MK5","sku":null,"category":"BMS","category_id":"3ddf5538-9c1a-5f38-9d93-317d73a66245","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"27.6 cm","breadth_cm":"29.1 cm","height_cm":"48.0 cm","weight_kg":"10.4 kg","excel_sheet":"Sheet3","excel_row":84,"excel_sno":"25"},"specifications":{"key_category":"AUDIO","product_category":"BMS","unit":"Nos","proposed_qty":"1","length_cm":"27.6 cm","breadth_cm":"29.1 cm","height_cm":"48.0 cm","weight_kg":"10.4 kg","excel_sheet":"Sheet3","excel_row":84,"excel_sno":"25"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/art-708-a-mk5","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/art-708-a-mk5","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS' LIMIT 1)
  ),
  '90a1567f-f9a4-5e48-bc5c-b443289ba156',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '678f1bc09f6156d5b4dd6d5a',
  $json${"_id":"678f1bc09f6156d5b4dd6d5a","id":"71d78d00-82bb-51e2-84c9-b4410fa3704b","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"S 08-A","slug":"rcf-s-08-a","model":"S 08-A","model_number":"S 08-A","sku":null,"category":"BMS (Subwoofers)","category_id":"17cd06b0-d39e-58e9-9407-8ad80e97c7a0","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS (Subwoofers)","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS (Subwoofers)","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS (Subwoofers)","unit":"Nos","proposed_qty":"1","length_cm":"33.7 cm","breadth_cm":"37.0 cm","height_cm":"31.9 cm","weight_kg":"10.2","excel_sheet":"Sheet3","excel_row":85,"excel_sno":"26"},"specifications":{"key_category":"AUDIO","product_category":"BMS (Subwoofers)","unit":"Nos","proposed_qty":"1","length_cm":"33.7 cm","breadth_cm":"37.0 cm","height_cm":"31.9 cm","weight_kg":"10.2","excel_sheet":"Sheet3","excel_row":85,"excel_sno":"26"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/s-08-a","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/s-08-a","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS (Subwoofers)' LIMIT 1)
  ),
  '71d78d00-82bb-51e2-84c9-b4410fa3704b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '14c254d306565eef88d01b77',
  $json${"_id":"14c254d306565eef88d01b77","id":"9a03eda4-bdb6-5973-83c6-92a3f317b487","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"KPS 804","slug":"rcf-kps-804","model":"KPS 804","model_number":"KPS 804","sku":null,"category":"BMS (Amplifiers)","category_id":"9d58755e-c9d1-509e-826b-f4073e4dc352","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS (Amplifiers)","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS (Amplifiers)","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"32.0 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"7.4","excel_sheet":"Sheet3","excel_row":87,"excel_sno":"28"},"specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"32.0 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"7.4","excel_sheet":"Sheet3","excel_row":87,"excel_sno":"28"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/kps-804","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/kps-804","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS (Amplifiers)' LIMIT 1)
  ),
  '9a03eda4-bdb6-5973-83c6-92a3f317b487',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'db220cd6ee1e55b7b13ffe21',
  $json${"_id":"db220cd6ee1e55b7b13ffe21","id":"042ddf9e-3b01-5146-a284-f6ebc6635eda","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"KPS 808","slug":"rcf-kps-808","model":"KPS 808","model_number":"KPS 808","sku":null,"category":"BMS (Amplifiers)","category_id":"9d58755e-c9d1-509e-826b-f4073e4dc352","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS (Amplifiers)","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS (Amplifiers)","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"41.4 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"11.6","excel_sheet":"Sheet3","excel_row":88,"excel_sno":"29"},"specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"41.4 cm","breadth_cm":"48.3 cm","height_cm":"8.8 cm","weight_kg":"11.6","excel_sheet":"Sheet3","excel_row":88,"excel_sno":"29"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/KPS-808","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/KPS-808","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS (Amplifiers)' LIMIT 1)
  ),
  '042ddf9e-3b01-5146-a284-f6ebc6635eda',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c8d2a22691d3561ca0767e8c',
  $json${"_id":"c8d2a22691d3561ca0767e8c","id":"7ad8c8ea-5856-5a1e-bac2-5bb560203e7a","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"DMA 504","slug":"rcf-dma-504","model":"DMA 504","model_number":"DMA 504","sku":null,"category":"BMS (Amplifiers)","category_id":"9d58755e-c9d1-509e-826b-f4073e4dc352","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS (Amplifiers)","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS (Amplifiers)","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"43","breadth_cm":"36","height_cm":"9.6","weight_kg":"6.2","excel_sheet":"Sheet3","excel_row":89,"excel_sno":"30"},"specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"43","breadth_cm":"36","height_cm":"9.6","weight_kg":"6.2","excel_sheet":"Sheet3","excel_row":89,"excel_sno":"30"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/dma-504","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/dma-504","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS (Amplifiers)' LIMIT 1)
  ),
  '7ad8c8ea-5856-5a1e-bac2-5bb560203e7a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'f64e3afe1cc358dd93ca9e52',
  $json${"_id":"f64e3afe1cc358dd93ca9e52","id":"d4efefbc-96ae-5ada-8cd3-7ef6f4ca6ba1","brand":"RCF","brand_id":"bea8e618-1b28-545b-8ef2-262c1ccd8d48","name":"DMA 162","slug":"rcf-dma-162","model":"DMA 162","model_number":"DMA 162","sku":null,"category":"BMS (Amplifiers)","category_id":"9d58755e-c9d1-509e-826b-f4073e4dc352","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"BMS (Amplifiers)","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · BMS (Amplifiers)","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"21.3","breadth_cm":"31.4","height_cm":"4.4","weight_kg":"1.7","excel_sheet":"Sheet3","excel_row":90,"excel_sno":"31"},"specifications":{"key_category":"AUDIO","product_category":"BMS (Amplifiers)","unit":"Nos","proposed_qty":"1","length_cm":"21.3","breadth_cm":"31.4","height_cm":"4.4","weight_kg":"1.7","excel_sheet":"Sheet3","excel_row":90,"excel_sno":"31"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.rcf.it/en/products/product-detail/dma-162","image_url":null,"image_media_id":null,"source_url":"https://www.rcf.it/en/products/product-detail/dma-162","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RCF' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'BMS (Amplifiers)' LIMIT 1)
  ),
  'd4efefbc-96ae-5ada-8cd3-7ef6f4ca6ba1',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'e3e3cca78c9f5bc3b55f713d',
  $json${"_id":"e3e3cca78c9f5bc3b55f713d","id":"acdacc8d-c55f-5deb-87a1-dfd796882e4b","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"CATAPULT MINI RX","slug":"radial-catapult-mini-rx","model":"CATAPULT MINI RX","model_number":"CATAPULT MINI RX","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"10.7","breadth_cm":"3.4","height_cm":"4.1","weight_kg":"0.4","excel_sheet":"Sheet3","excel_row":92,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"10.7","breadth_cm":"3.4","height_cm":"4.1","weight_kg":"0.4","excel_sheet":"Sheet3","excel_row":92,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/catapult-mini","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/catapult-mini","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  'acdacc8d-c55f-5deb-87a1-dfd796882e4b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1fe91c092c03585e8c680c8e',
  $json${"_id":"1fe91c092c03585e8c680c8e","id":"76d81be6-9aa3-5293-83cb-9fe40dab0b2e","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"CATAPULT TX4","slug":"radial-catapult-tx4","model":"CATAPULT TX4","model_number":"CATAPULT TX4","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"20.32","breadth_cm":"11.43","height_cm":"5.08","weight_kg":"1.18","excel_sheet":"Sheet3","excel_row":93,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"20.32","breadth_cm":"11.43","height_cm":"5.08","weight_kg":"1.18","excel_sheet":"Sheet3","excel_row":93,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/catapult","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/catapult","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '76d81be6-9aa3-5293-83cb-9fe40dab0b2e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'fe3cfcce39075565a900cca5',
  $json${"_id":"fe3cfcce39075565a900cca5","id":"035aca24-b1b6-5e39-9414-d804688be955","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"CATAPULT RACK RX","slug":"radial-catapult-rack-rx","model":"CATAPULT RACK RX","model_number":"CATAPULT RACK RX","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"48.26","breadth_cm":"8.26","height_cm":"4.45","weight_kg":"1.39","excel_sheet":"Sheet3","excel_row":94,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"48.26","breadth_cm":"8.26","height_cm":"4.45","weight_kg":"1.39","excel_sheet":"Sheet3","excel_row":94,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/catapult-rack","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/catapult-rack","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '035aca24-b1b6-5e39-9414-d804688be955',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'db490ffd1f5657e9b5d49d38',
  $json${"_id":"db490ffd1f5657e9b5d49d38","id":"892031d0-1ae3-54b4-92a5-5b552fe20b7f","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"HOTSHOT DM1","slug":"radial-hotshot-dm1","model":"HOTSHOT DM1","model_number":"HOTSHOT DM1","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"9.9 cm","breadth_cm":"9.2 cm","height_cm":"5.1 cm","weight_kg":"0.56 kg","excel_sheet":"Sheet3","excel_row":95,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"9.9 cm","breadth_cm":"9.2 cm","height_cm":"5.1 cm","weight_kg":"0.56 kg","excel_sheet":"Sheet3","excel_row":95,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/hotshot-dm1","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/hotshot-dm1","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '892031d0-1ae3-54b4-92a5-5b552fe20b7f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '5775fb62db5f527b99c9a6f4',
  $json${"_id":"5775fb62db5f527b99c9a6f4","id":"4ce9c879-5725-5415-bb0f-005cccf99994","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"J48","slug":"radial-j48","model":"J48","model_number":"J48","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"8.4","breadth_cm":"12.7","height_cm":"4.8","weight_kg":"0.72","excel_sheet":"Sheet3","excel_row":96,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"8.4","breadth_cm":"12.7","height_cm":"4.8","weight_kg":"0.72","excel_sheet":"Sheet3","excel_row":96,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/j48","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/j48","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '4ce9c879-5725-5415-bb0f-005cccf99994',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '73e29b1129525459bf8b71b5',
  $json${"_id":"73e29b1129525459bf8b71b5","id":"71c2fcd4-1967-5012-90f2-af6b366e0756","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"JDI STEREO","slug":"radial-jdi-stereo","model":"JDI STEREO","model_number":"JDI STEREO","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7","breadth_cm":"8.41","height_cm":"4.55","weight_kg":"0.703","excel_sheet":"Sheet3","excel_row":97,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7","breadth_cm":"8.41","height_cm":"4.55","weight_kg":"0.703","excel_sheet":"Sheet3","excel_row":97,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/jdi-stereo","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/jdi-stereo","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '71c2fcd4-1967-5012-90f2-af6b366e0756',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '25f1695b8a0d538a8f663c9d',
  $json${"_id":"25f1695b8a0d538a8f663c9d","id":"1339a0b9-be8c-5f8b-881c-67182f290d40","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"PROD2","slug":"radial-prod2","model":"PROD2","model_number":"PROD2","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7","breadth_cm":"8.41","height_cm":"4.55","weight_kg":"0.54","excel_sheet":"Sheet3","excel_row":98,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7","breadth_cm":"8.41","height_cm":"4.55","weight_kg":"0.54","excel_sheet":"Sheet3","excel_row":98,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/prod2","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/prod2","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '1339a0b9-be8c-5f8b-881c-67182f290d40',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '2db69f3f37e35e7e968d439d',
  $json${"_id":"2db69f3f37e35e7e968d439d","id":"ee5eea55-3c20-56b7-bc88-1c0cd5f43c33","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"SB5","slug":"radial-sb5","model":"SB5","model_number":"SB5","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"11.4 cm","breadth_cm":"4.7 cm","height_cm":"3.4 cm","weight_kg":"0.25","excel_sheet":"Sheet3","excel_row":99,"excel_sno":"8"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"11.4 cm","breadth_cm":"4.7 cm","height_cm":"3.4 cm","weight_kg":"0.25","excel_sheet":"Sheet3","excel_row":99,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/stagebug-sb5","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/stagebug-sb5","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  'ee5eea55-3c20-56b7-bc88-1c0cd5f43c33',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c720bcc74aef511f89fec9a1',
  $json${"_id":"c720bcc74aef511f89fec9a1","id":"5bd43dff-c3b0-5daa-99d8-7730b295045b","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"SW8","slug":"radial-sw8","model":"SW8","model_number":"SW8","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"44.5","breadth_cm":"15.25","height_cm":"4.5","weight_kg":"4.2","excel_sheet":"Sheet3","excel_row":100,"excel_sno":"9"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"44.5","breadth_cm":"15.25","height_cm":"4.5","weight_kg":"4.2","excel_sheet":"Sheet3","excel_row":100,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/sw8","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/sw8","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '5bd43dff-c3b0-5daa-99d8-7730b295045b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '4b739639213e5dd28ad6c4e2',
  $json${"_id":"4b739639213e5dd28ad6c4e2","id":"a944701f-741a-516c-822c-b69164392aa6","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"TRIM-TWO","slug":"radial-trim-two","model":"TRIM-TWO","model_number":"TRIM-TWO","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"8.4","breadth_cm":"12.7","height_cm":"4.8","weight_kg":"0.7","excel_sheet":"Sheet3","excel_row":101,"excel_sno":"10"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"8.4","breadth_cm":"12.7","height_cm":"4.8","weight_kg":"0.7","excel_sheet":"Sheet3","excel_row":101,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/trim-two","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/trim-two","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  'a944701f-741a-516c-822c-b69164392aa6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '664fa42b0c5a5aa1b089584a',
  $json${"_id":"664fa42b0c5a5aa1b089584a","id":"2efbe6aa-868a-56b0-903a-615639068233","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"USB-PRO","slug":"radial-usb-pro","model":"USB-PRO","model_number":"USB-PRO","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7 cm","breadth_cm":"8.4 cm","height_cm":"4.8 cm","weight_kg":"0.68","excel_sheet":"Sheet3","excel_row":102,"excel_sno":"11"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7 cm","breadth_cm":"8.4 cm","height_cm":"4.8 cm","weight_kg":"0.68","excel_sheet":"Sheet3","excel_row":102,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/usb-pro","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/usb-pro","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '2efbe6aa-868a-56b0-903a-615639068233',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '01635ce0cc5359a2b40fa669',
  $json${"_id":"01635ce0cc5359a2b40fa669","id":"712975e9-a3de-5d0b-b191-dabf7c42e60a","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"Pro D8","slug":"radial-pro-d8","model":"Pro D8","model_number":"Pro D8","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"48.3","breadth_cm":"15.88","height_cm":"4.45","weight_kg":"3.2","excel_sheet":"Sheet3","excel_row":103,"excel_sno":"12"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"48.3","breadth_cm":"15.88","height_cm":"4.45","weight_kg":"3.2","excel_sheet":"Sheet3","excel_row":103,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/prod8","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/prod8","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '712975e9-a3de-5d0b-b191-dabf7c42e60a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '77180cd92c3c5a80b1869197',
  $json${"_id":"77180cd92c3c5a80b1869197","id":"276d0e8d-2ad9-5c1c-94d5-d7fa32ea389f","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"ICE - CUBE","slug":"radial-ice-cube","model":"ICE - CUBE","model_number":"ICE - CUBE","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"10.7 cm","breadth_cm":"3.4 cm","height_cm":"4.1 cm","weight_kg":"0.18 kg","excel_sheet":"Sheet3","excel_row":104,"excel_sno":"13"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"10.7 cm","breadth_cm":"3.4 cm","height_cm":"4.1 cm","weight_kg":"0.18 kg","excel_sheet":"Sheet3","excel_row":104,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/icecube","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/icecube","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '276d0e8d-2ad9-5c1c-94d5-d7fa32ea389f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '51ed75f6556d51fd991550c6',
  $json${"_id":"51ed75f6556d51fd991550c6","id":"72ad5849-5a9c-5aea-8852-02e8b4869d11","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"Hotshot MD","slug":"radial-hotshot-md","model":"Hotshot MD","model_number":"Hotshot MD","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"9.39 cm","breadth_cm":"11.75 cm","height_cm":"5.08 cm","weight_kg":"0.72 kg","excel_sheet":"Sheet3","excel_row":105,"excel_sno":"14"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"9.39 cm","breadth_cm":"11.75 cm","height_cm":"5.08 cm","weight_kg":"0.72 kg","excel_sheet":"Sheet3","excel_row":105,"excel_sno":"14"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/hotshot-md","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/hotshot-md","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '72ad5849-5a9c-5aea-8852-02e8b4869d11',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ba21d8d3cc4e552da173effa',
  $json${"_id":"ba21d8d3cc4e552da173effa","id":"a1f90957-b4c6-54d6-b2a1-785567a34831","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"Pro - Rmp","slug":"radial-pro-rmp","model":"Pro - Rmp","model_number":"Pro - Rmp","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"8.4 cm","breadth_cm":"12.7 cm","height_cm":"4.8 cm","weight_kg":"0.72","excel_sheet":"Sheet3","excel_row":106,"excel_sno":"15"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"8.4 cm","breadth_cm":"12.7 cm","height_cm":"4.8 cm","weight_kg":"0.72","excel_sheet":"Sheet3","excel_row":106,"excel_sno":"15"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/prormp","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/prormp","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  'a1f90957-b4c6-54d6-b2a1-785567a34831',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd4dc300da6d057cab43d7d38',
  $json${"_id":"d4dc300da6d057cab43d7d38","id":"234b456e-23e0-5fd2-9240-7617b210181d","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"HIGHLINE STEREO","slug":"radial-highline-stereo","model":"HIGHLINE STEREO","model_number":"HIGHLINE STEREO","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7","breadth_cm":"8.41","height_cm":"4.55","weight_kg":"0.72","excel_sheet":"Sheet3","excel_row":107,"excel_sno":"16"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"12.7","breadth_cm":"8.41","height_cm":"4.55","weight_kg":"0.72","excel_sheet":"Sheet3","excel_row":107,"excel_sno":"16"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/highline-stereo","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/highline-stereo","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '234b456e-23e0-5fd2-9240-7617b210181d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a039f84490cf5e34803fedb5',
  $json${"_id":"a039f84490cf5e34803fedb5","id":"81175beb-5153-50b0-b0b3-122e97dcb247","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"DiNet DAN-TX2","slug":"radial-dinet-dan-tx2","model":"DiNet DAN-TX2","model_number":"DiNet DAN-TX2","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"14.7","breadth_cm":"12.1","height_cm":"6","weight_kg":"0.66 kg","excel_sheet":"Sheet3","excel_row":108,"excel_sno":"17"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"14.7","breadth_cm":"12.1","height_cm":"6","weight_kg":"0.66 kg","excel_sheet":"Sheet3","excel_row":108,"excel_sno":"17"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/dinet-dan-tx2","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/dinet-dan-tx2","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '81175beb-5153-50b0-b0b3-122e97dcb247',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6f8863f78eda51da8c455f82',
  $json${"_id":"6f8863f78eda51da8c455f82","id":"48cb8e9d-b15d-5f36-a543-ca579de97049","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"Pro 48","slug":"radial-pro-48","model":"Pro 48","model_number":"Pro 48","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"10.8","breadth_cm":"7","height_cm":"4.4","weight_kg":"0.54 kg","excel_sheet":"Sheet3","excel_row":109,"excel_sno":"18"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"10.8","breadth_cm":"7","height_cm":"4.4","weight_kg":"0.54 kg","excel_sheet":"Sheet3","excel_row":109,"excel_sno":"18"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/pro48","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/pro48","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '48cb8e9d-b15d-5f36-a543-ca579de97049',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a234eeae121558fba82b03aa',
  $json${"_id":"a234eeae121558fba82b03aa","id":"da65b412-f5e2-53aa-9606-6b4d47795e19","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"ASTRAL ARX16 (A20 NEXUS)","slug":"radial-astral-arx16-a20-nexus","model":"ASTRAL ARX16 (A20 NEXUS)","model_number":"ASTRAL ARX16 (A20 NEXUS)","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"14.83 cm","breadth_cm":"12.21 cm","height_cm":"5.02 cm","weight_kg":"1","excel_sheet":"Sheet3","excel_row":110,"excel_sno":"19"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"14.83 cm","breadth_cm":"12.21 cm","height_cm":"5.02 cm","weight_kg":"1","excel_sheet":"Sheet3","excel_row":110,"excel_sno":"19"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/extc-sa","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/extc-sa","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  'da65b412-f5e2-53aa-9606-6b4d47795e19',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ba5600c0bce551309d7e6d57',
  $json${"_id":"ba5600c0bce551309d7e6d57","id":"0794be60-318d-5c8a-b866-252198282da6","brand":"RADIAL","brand_id":"6f05632d-3705-569f-80e3-643008fecf9a","name":"EXTC Stereo","slug":"radial-extc-stereo","model":"EXTC Stereo","model_number":"EXTC Stereo","sku":null,"category":"DI | Pre-Amps| Interfaces & Accessories","category_id":"3ef3d5c3-b971-51c2-9dc1-4c582ec4c2cd","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"DI | Pre-Amps| Interfaces & Accessories","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · DI | Pre-Amps| Interfaces & Accessories","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"15.9 cm","breadth_cm":"12.1 cm","height_cm":"4.4 cm","weight_kg":"1.23 kg","excel_sheet":"Sheet3","excel_row":111,"excel_sno":"20"},"specifications":{"key_category":"AUDIO","product_category":"DI | Pre-Amps| Interfaces & Accessories","unit":"Nos","proposed_qty":"1","length_cm":"15.9 cm","breadth_cm":"12.1 cm","height_cm":"4.4 cm","weight_kg":"1.23 kg","excel_sheet":"Sheet3","excel_row":111,"excel_sno":"20"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.radialeng.com/product/extc-stereo","image_url":null,"image_media_id":null,"source_url":"https://www.radialeng.com/product/extc-stereo","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'RADIAL' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'DI | Pre-Amps| Interfaces & Accessories' LIMIT 1)
  ),
  '0794be60-318d-5c8a-b866-252198282da6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '74afc4614505501d84965659',
  $json${"_id":"74afc4614505501d84965659","id":"934d8be3-ba9d-52d2-8f9b-7dea61fb6e45","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL ARX32 (A20 SUPER NEXUS)","slug":"sound-devices-astral-arx32-a20-super-nexus","model":"ASTRAL ARX32 (A20 SUPER NEXUS)","model_number":"ASTRAL ARX32 (A20 SUPER NEXUS)","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"44.5","breadth_cm":"31.1","height_cm":"4.2","excel_sheet":"Sheet3","excel_row":113,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"44.5","breadth_cm":"31.1","height_cm":"4.2","excel_sheet":"Sheet3","excel_row":113,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/sounddevices-astral-arx32/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/sounddevices-astral-arx32/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '934d8be3-ba9d-52d2-8f9b-7dea61fb6e45',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '4ec87a8a4d015fcd8304949c',
  $json${"_id":"4ec87a8a4d015fcd8304949c","id":"14b4f3a0-7cb1-5ee6-a42b-e797fd909f1e","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL ARX16 (A20 NEXUS)","slug":"sound-devices-astral-arx16-a20-nexus","model":"ASTRAL ARX16 (A20 NEXUS)","model_number":"ASTRAL ARX16 (A20 NEXUS)","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"20.3","breadth_cm":"16.7","height_cm":"4","excel_sheet":"Sheet3","excel_row":114,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"20.3","breadth_cm":"16.7","height_cm":"4","excel_sheet":"Sheet3","excel_row":114,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/sounddevices-astral-arx16/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/sounddevices-astral-arx16/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '14b4f3a0-7cb1-5ee6-a42b-e797fd909f1e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '54b0e9ad4deb51078bb003d2',
  $json${"_id":"54b0e9ad4deb51078bb003d2","id":"e89993d9-d7f6-5b9f-82f0-1af1a41b1543","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL ARX2 ( A20 RX)","slug":"sound-devices-astral-arx2-a20-rx","model":"ASTRAL ARX2 ( A20 RX)","model_number":"ASTRAL ARX2 ( A20 RX)","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"11.37","breadth_cm":"7.85","height_cm":"2.66","excel_sheet":"Sheet3","excel_row":115,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"11.37","breadth_cm":"7.85","height_cm":"2.66","excel_sheet":"Sheet3","excel_row":115,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/astral-arx2/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/astral-arx2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'e89993d9-d7f6-5b9f-82f0-1af1a41b1543',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '55e9286d3a3055ddb72ff017',
  $json${"_id":"55e9286d3a3055ddb72ff017","id":"199a196b-826c-5fe4-8369-6ffe1b6df3aa","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL TX (A20 TX)","slug":"sound-devices-astral-tx-a20-tx","model":"ASTRAL TX (A20 TX)","model_number":"ASTRAL TX (A20 TX)","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"8.5","breadth_cm":"6.4","height_cm":"1.81","excel_sheet":"Sheet3","excel_row":116,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"8.5","breadth_cm":"6.4","height_cm":"1.81","excel_sheet":"Sheet3","excel_row":116,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/astral-tx/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/astral-tx/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '199a196b-826c-5fe4-8369-6ffe1b6df3aa',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a9c6ab5bf4f65558b4df08fb',
  $json${"_id":"a9c6ab5bf4f65558b4df08fb","id":"7faaa3b6-e488-5bc1-891d-0d8463e1671b","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL MINI PLUS","slug":"sound-devices-astral-mini-plus","model":"ASTRAL MINI PLUS","model_number":"ASTRAL MINI PLUS","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"8.55","breadth_cm":"5.08","height_cm":"2.03","excel_sheet":"Sheet3","excel_row":117,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"8.55","breadth_cm":"5.08","height_cm":"2.03","excel_sheet":"Sheet3","excel_row":117,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/astral-mini-plus/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/astral-mini-plus/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '7faaa3b6-e488-5bc1-891d-0d8463e1671b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '27be6e70623b50e1b25ea1c5',
  $json${"_id":"27be6e70623b50e1b25ea1c5","id":"2dadf745-8e33-5555-9076-03425040db81","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL HH (A20 HH)","slug":"sound-devices-astral-hh-a20-hh","model":"ASTRAL HH (A20 HH)","model_number":"ASTRAL HH (A20 HH)","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"24.5","breadth_cm":"5.1","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":118,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"24.5","breadth_cm":"5.1","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":118,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/astral-hh/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/astral-hh/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '2dadf745-8e33-5555-9076-03425040db81',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1513a36fc7a85abdb8c46dcd',
  $json${"_id":"1513a36fc7a85abdb8c46dcd","id":"6a720129-55a7-54d5-ba6e-45df1a8cf0fa","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL HH CONTROL RING KIT, 0,1,3,Switch.","slug":"sound-devices-astral-hh-control-ring-kit-0-1-3-switch","model":"ASTRAL HH CONTROL RING KIT, 0,1,3,Switch.","model_number":"ASTRAL HH CONTROL RING KIT, 0,1,3,Switch.","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"2","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":119,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"2","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":119,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/astral-hh-control-ring/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/astral-hh-control-ring/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '6a720129-55a7-54d5-ba6e-45df1a8cf0fa',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'dafe8cf27ccb53a49b12cbd5',
  $json${"_id":"dafe8cf27ccb53a49b12cbd5","id":"74fa5d83-866a-51c6-b2b9-14db0c6eaf2f","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL HH CUSTOM KIT","slug":"sound-devices-astral-hh-custom-kit","model":"ASTRAL HH CUSTOM KIT","model_number":"ASTRAL HH CUSTOM KIT","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"2","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":120,"excel_sno":"8"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"2","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":120,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a20-hh-custom-kit/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a20-hh-custom-kit/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '74fa5d83-866a-51c6-b2b9-14db0c6eaf2f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '578741125f3f547fb604ba8c',
  $json${"_id":"578741125f3f547fb604ba8c","id":"adfa9979-e989-5674-bd9d-57bc17ecfe00","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"ASTRAL HH CAPSULE COLLAR","slug":"sound-devices-astral-hh-capsule-collar","model":"ASTRAL HH CAPSULE COLLAR","model_number":"ASTRAL HH CAPSULE COLLAR","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":121,"excel_sno":"9"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":121,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a20-hh-capsule-collar/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a20-hh-capsule-collar/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'adfa9979-e989-5674-bd9d-57bc17ecfe00',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd57680ab390c5b47a72eb053',
  $json${"_id":"d57680ab390c5b47a72eb053","id":"1b4fe966-9a88-54fe-a843-3421cb91ad9f","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"Astral Power Station CELL","slug":"sound-devices-astral-power-station-cell","model":"Astral Power Station CELL","model_number":"Astral Power Station CELL","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":122,"excel_sno":"10"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":122,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/astral-powerstation-cell/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/astral-powerstation-cell/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '1b4fe966-9a88-54fe-a843-3421cb91ad9f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ddd88dfc97115f78b54fae74',
  $json${"_id":"ddd88dfc97115f78b54fae74","id":"8e93776a-477f-56e4-b34b-fbeb5255c4c3","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"AC-BALXLR-4","slug":"sound-devices-ac-balxlr-4","model":"AC-BALXLR-4","model_number":"AC-BALXLR-4","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":123,"excel_sno":"11"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":123,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/ac-balxlr-4/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/ac-balxlr-4/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '8e93776a-477f-56e4-b34b-fbeb5255c4c3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '681d09d851995266861a4071',
  $json${"_id":"681d09d851995266861a4071","id":"a2166c64-946b-5475-9523-78e5461856b1","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"A20-QUICKDOCK","slug":"sound-devices-a20-quickdock","model":"A20-QUICKDOCK","model_number":"A20-QUICKDOCK","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"20.6","breadth_cm":"15.1","height_cm":"2.1","excel_sheet":"Sheet3","excel_row":124,"excel_sno":"12"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"20.6","breadth_cm":"15.1","height_cm":"2.1","excel_sheet":"Sheet3","excel_row":124,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a20-quickdock/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a20-quickdock/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'a2166c64-946b-5475-9523-78e5461856b1',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '71210271161c56db865014e9',
  $json${"_id":"71210271161c56db865014e9","id":"df092604-6685-53f8-a9d0-0c4ad4a88d57","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"A-BOOM2","slug":"sound-devices-a-boom2","model":"A-BOOM2","model_number":"A-BOOM2","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":125,"excel_sno":"13"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":125,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a-boom-2/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a-boom-2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'df092604-6685-53f8-a9d0-0c4ad4a88d57',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '81a53d98e9635ca3b1932980',
  $json${"_id":"81a53d98e9635ca3b1932980","id":"e93f5341-7ab6-5949-8d88-6774cccc9472","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"A20-TX SWITCH","slug":"sound-devices-a20-tx-switch","model":"A20-TX SWITCH","model_number":"A20-TX SWITCH","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":126,"excel_sno":"14"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":126,"excel_sno":"14"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a20-tx-switch/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a20-tx-switch/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'e93f5341-7ab6-5949-8d88-6774cccc9472',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '15a1e83f9bfe5f36a7171edf',
  $json${"_id":"15a1e83f9bfe5f36a7171edf","id":"2020444f-77aa-52ec-8c1c-d7616431c162","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"SL-2","slug":"sound-devices-sl-2","model":"SL-2","model_number":"SL-2","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"21.3","breadth_cm":"13.1","height_cm":"4.5","excel_sheet":"Sheet3","excel_row":127,"excel_sno":"15"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"21.3","breadth_cm":"13.1","height_cm":"4.5","excel_sheet":"Sheet3","excel_row":127,"excel_sno":"15"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/sl-2/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/sl-2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '2020444f-77aa-52ec-8c1c-d7616431c162',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '3222f90f1d275ccba9e4d9b7',
  $json${"_id":"3222f90f1d275ccba9e4d9b7","id":"7dff20ca-58d3-52fa-b072-60c73bdfb0be","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"A-SL","slug":"sound-devices-a-sl","model":"A-SL","model_number":"A-SL","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":128,"excel_sno":"16"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":128,"excel_sno":"16"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a-sl/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a-sl/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '7dff20ca-58d3-52fa-b072-60c73bdfb0be',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '305dec6a01315f7ba9135f6a',
  $json${"_id":"305dec6a01315f7ba9135f6a","id":"a1eb36b2-f948-5a49-9bfc-242e3a4e2fe0","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"MX-HIROSE","slug":"sound-devices-mx-hirose","model":"MX-HIROSE","model_number":"MX-HIROSE","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":129,"excel_sno":"17"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":129,"excel_sno":"17"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/mx-hirose/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/mx-hirose/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'a1eb36b2-f948-5a49-9bfc-242e3a4e2fe0',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1c30cddb05615b6e9e6d1e1f',
  $json${"_id":"1c30cddb05615b6e9e6d1e1f","id":"e1fcec43-e974-5e84-bc4a-889ddd7f3a8d","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"XL-WP4","slug":"sound-devices-xl-wp4","model":"XL-WP4","model_number":"XL-WP4","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":130,"excel_sno":"18"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":130,"excel_sno":"18"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/xl-wp4/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/xl-wp4/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'e1fcec43-e974-5e84-bc4a-889ddd7f3a8d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '45652b5fb23a5f4595534f74',
  $json${"_id":"45652b5fb23a5f4595534f74","id":"4789caf9-ade4-52e3-9bda-a9413eeb224e","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"XL-WPTA4","slug":"sound-devices-xl-wpta4","model":"XL-WPTA4","model_number":"XL-WPTA4","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":131,"excel_sno":"19"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":131,"excel_sno":"19"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/xl-wpta4-nex/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/xl-wpta4-nex/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '4789caf9-ade4-52e3-9bda-a9413eeb224e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'c5b5d377a3125b0a916e166c',
  $json${"_id":"c5b5d377a3125b0a916e166c","id":"bae3942a-5eda-5385-a16b-2aa02258ebde","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"SCORPIO","slug":"sound-devices-scorpio","model":"SCORPIO","model_number":"SCORPIO","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"32","breadth_cm":"20.5","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":132,"excel_sno":"20"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"32","breadth_cm":"20.5","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":132,"excel_sno":"20"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/scorpio/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/scorpio/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'bae3942a-5eda-5385-a16b-2aa02258ebde',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'fdf44946e4d35a37802eed96',
  $json${"_id":"fdf44946e4d35a37802eed96","id":"1671a430-5538-5781-9f16-0628def757eb","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"888","slug":"sound-devices-888","model":"888","model_number":"888","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"24.5","breadth_cm":"18.5","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":133,"excel_sno":"21"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"24.5","breadth_cm":"18.5","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":133,"excel_sno":"21"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/888/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/888/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '1671a430-5538-5781-9f16-0628def757eb',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '816fe35ef7aa596286a4ea1c',
  $json${"_id":"816fe35ef7aa596286a4ea1c","id":"f75754d5-2ea7-5f7a-9ee0-a0c5517054e8","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"833","slug":"sound-devices-833","model":"833","model_number":"833","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"22","breadth_cm":"17","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":134,"excel_sno":"22"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"22","breadth_cm":"17","height_cm":"5.1","excel_sheet":"Sheet3","excel_row":134,"excel_sno":"22"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/833/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/833/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'f75754d5-2ea7-5f7a-9ee0-a0c5517054e8',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b33d356ace7559019568ea0b',
  $json${"_id":"b33d356ace7559019568ea0b","id":"ab7ad4fa-2905-5f32-8521-73cd3de2e6d5","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"CL-16","slug":"sound-devices-cl-16","model":"CL-16","model_number":"CL-16","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"43.52","breadth_cm":"32.91","height_cm":"8.01","excel_sheet":"Sheet3","excel_row":135,"excel_sno":"23"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"43.52","breadth_cm":"32.91","height_cm":"8.01","excel_sheet":"Sheet3","excel_row":135,"excel_sno":"23"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/cl-16/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/cl-16/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'ab7ad4fa-2905-5f32-8521-73cd3de2e6d5',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '862ba6a18f275f9db1eaa359',
  $json${"_id":"862ba6a18f275f9db1eaa359","id":"95b03596-4512-5a9b-ad8a-554ae8dd537b","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"MixPre 10","slug":"sound-devices-mixpre-10","model":"MixPre 10","model_number":"MixPre 10","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"20.6","breadth_cm":"17.5","height_cm":"3.6","excel_sheet":"Sheet3","excel_row":136,"excel_sno":"24"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"20.6","breadth_cm":"17.5","height_cm":"3.6","excel_sheet":"Sheet3","excel_row":136,"excel_sno":"24"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/mixpre-10-ii/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/mixpre-10-ii/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '95b03596-4512-5a9b-ad8a-554ae8dd537b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'aad967e91cb2522b8842cbb0',
  $json${"_id":"aad967e91cb2522b8842cbb0","id":"8c590af0-b9ca-581d-b8b2-27295e8117e7","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"MixPre 6","slug":"sound-devices-mixpre-6","model":"MixPre 6","model_number":"MixPre 6","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"16.6","breadth_cm":"11.8","height_cm":"3.6","excel_sheet":"Sheet3","excel_row":137,"excel_sno":"25"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"16.6","breadth_cm":"11.8","height_cm":"3.6","excel_sheet":"Sheet3","excel_row":137,"excel_sno":"25"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/mixpre-6/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/mixpre-6/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '8c590af0-b9ca-581d-b8b2-27295e8117e7',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '75443464ce9455eb80edea85',
  $json${"_id":"75443464ce9455eb80edea85","id":"e2943903-148a-5bdc-8e00-98bd9f490514","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"MixPre 3","slug":"sound-devices-mixpre-3","model":"MixPre 3","model_number":"MixPre 3","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"14.4","breadth_cm":"11","height_cm":"3.6","excel_sheet":"Sheet3","excel_row":138,"excel_sno":"26"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"14.4","breadth_cm":"11","height_cm":"3.6","excel_sheet":"Sheet3","excel_row":138,"excel_sno":"26"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/mixpre-3/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/mixpre-3/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'e2943903-148a-5bdc-8e00-98bd9f490514',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7050b115b95458618b4594d6',
  $json${"_id":"7050b115b95458618b4594d6","id":"1dfaa248-afb0-5a44-a02f-823ab95c8ff3","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"SMART GUITAR CABLE","slug":"sound-devices-smart-guitar-cable","model":"SMART GUITAR CABLE","model_number":"SMART GUITAR CABLE","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":139,"excel_sno":"27"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":139,"excel_sno":"27"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a20-tx-smart-guitar-cable-smart-guitar-cable/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a20-tx-smart-guitar-cable-smart-guitar-cable/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '1dfaa248-afb0-5a44-a02f-823ab95c8ff3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'cc075765cfd5535ea36fcbac',
  $json${"_id":"cc075765cfd5535ea36fcbac","id":"529a21e5-b1c3-5df4-9a6d-a496ef265962","brand":"SOUND DEVICES","brand_id":"b1f00b65-5ce1-5a34-befc-482a5561fd7b","name":"SMART GUITAR CABLE RIGHT ANGLE","slug":"sound-devices-smart-guitar-cable-right-angle","model":"SMART GUITAR CABLE RIGHT ANGLE","model_number":"SMART GUITAR CABLE RIGHT ANGLE","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":140,"excel_sno":"28"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":140,"excel_sno":"28"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.sounddevices.com/product/a20-tx-smart-guitar-cable-smart-guitar-cable/","image_url":null,"image_media_id":null,"source_url":"https://www.sounddevices.com/product/a20-tx-smart-guitar-cable-smart-guitar-cable/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'SOUND DEVICES' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '529a21e5-b1c3-5df4-9a6d-a496ef265962',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b27fad1841eb53e1b45d92fc',
  $json${"_id":"b27fad1841eb53e1b45d92fc","id":"3aa76a9b-b394-5fd7-b24e-9118ed1b5c93","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DAD9001","slug":"dpa-dad9001","model":"DAD9001","model_number":"DAD9001","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: adapter","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":142,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":142,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/adapters/dad9001/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/adapters/dad9001/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '3aa76a9b-b394-5fd7-b24e-9118ed1b5c93',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b1a8bf473b745c6bbc81b9cb',
  $json${"_id":"b1a8bf473b745c6bbc81b9cb","id":"6609bc4c-9bfb-5ad4-b6d9-1b0c20979669","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DAD9003","slug":"dpa-dad9003","model":"DAD9003","model_number":"DAD9003","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: adapter","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":143,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":143,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/adapters/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/adapters/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '6609bc4c-9bfb-5ad4-b6d9-1b0c20979669',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6a4491f973935c74ba388311',
  $json${"_id":"6a4491f973935c74ba388311","id":"f03f8d45-e459-5a4c-87f1-3138eb86bc01","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DAD9010","slug":"dpa-dad9010","model":"DAD9010","model_number":"DAD9010","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: adapter","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":144,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":144,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/adapters/dad9010/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/adapters/dad9010/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'f03f8d45-e459-5a4c-87f1-3138eb86bc01',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0e3dce7b5a1956969c7ed2da',
  $json${"_id":"0e3dce7b5a1956969c7ed2da","id":"6e7585ab-325a-5608-8371-d02ec6b20a17","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DAD9034","slug":"dpa-dad9034","model":"DAD9034","model_number":"DAD9034","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: adapter","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":145,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":145,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/adapters/dad9034/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/adapters/dad9034/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '6e7585ab-325a-5608-8371-d02ec6b20a17',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '62886aa322ca54e68ff25649',
  $json${"_id":"62886aa322ca54e68ff25649","id":"f4c2e535-3082-5760-a3ca-aff1699f188b","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DAD9056","slug":"dpa-dad9056","model":"DAD9056","model_number":"DAD9056","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: adapter","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":146,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":146,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/adapters/dad9056/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/adapters/dad9056/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'f4c2e535-3082-5760-a3ca-aff1699f188b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '04f3fe8acb995a07905aa35b',
  $json${"_id":"04f3fe8acb995a07905aa35b","id":"2ac140af-5300-5e2c-bb79-94c9c409823a","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"DAD9099","slug":"dpa-dad9099","model":"DAD9099","model_number":"DAD9099","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: adapter","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":147,"excel_sno":"6"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"adapter","excel_sheet":"Sheet3","excel_row":147,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/adapters/dad9099/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/adapters/dad9099/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '2ac140af-5300-5e2c-bb79-94c9c409823a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0c04242d097253808ffe249b',
  $json${"_id":"0c04242d097253808ffe249b","id":"11a8b31b-72b3-5773-ba32-1a2ea339d830","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"C-CLIP","slug":"dpa-c-clip","model":"C-CLIP","model_number":"C-CLIP","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":148,"excel_sno":"7"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":148,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/c-clip/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/c-clip/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '11a8b31b-72b3-5773-ba32-1a2ea339d830',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '259f6c765bb75b0eb466d8d0',
  $json${"_id":"259f6c765bb75b0eb466d8d0","id":"b4c8b2bb-c5d3-585a-8496-88e7bdadbea5","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"CM-CLIP","slug":"dpa-cm-clip","model":"CM-CLIP","model_number":"CM-CLIP","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":149,"excel_sno":"8"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":149,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/cm-clip/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/cm-clip/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'b4c8b2bb-c5d3-585a-8496-88e7bdadbea5',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '96b8e9e7e78d5e41a48c3428',
  $json${"_id":"96b8e9e7e78d5e41a48c3428","id":"ede32b08-f8e9-5240-96bb-a20aff7f85fa","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"D-CLIP","slug":"dpa-d-clip","model":"D-CLIP","model_number":"D-CLIP","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":150,"excel_sno":"9"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":150,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/d-clip/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/d-clip/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'ede32b08-f8e9-5240-96bb-a20aff7f85fa',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '401c759c333259198bf0f0fd',
  $json${"_id":"401c759c333259198bf0f0fd","id":"4c3eedcf-3095-5b03-b1ce-14db235bca18","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"GC4099","slug":"dpa-gc4099","model":"GC4099","model_number":"GC4099","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":151,"excel_sno":"10"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":151,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/gc4099/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/gc4099/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '4c3eedcf-3095-5b03-b1ce-14db235bca18',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7b84fb510b8054b1912ca457',
  $json${"_id":"7b84fb510b8054b1912ca457","id":"817199ef-ab98-5f33-8838-235883c1f93d","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"P-CLIP","slug":"dpa-p-clip","model":"P-CLIP","model_number":"P-CLIP","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":152,"excel_sno":"11"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":152,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/p-clip/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/p-clip/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '817199ef-ab98-5f33-8838-235883c1f93d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a410714285185b57ad6792ab',
  $json${"_id":"a410714285185b57ad6792ab","id":"420e34c0-98b0-5e02-92c4-7038a844cca8","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"STC4099","slug":"dpa-stc4099","model":"STC4099","model_number":"STC4099","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":153,"excel_sno":"12"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":153,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/campaign/4099-core-plus/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/campaign/4099-core-plus/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '420e34c0-98b0-5e02-92c4-7038a844cca8',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '43d3f6edd7ba51dbbddf8ac7',
  $json${"_id":"43d3f6edd7ba51dbbddf8ac7","id":"0fb52b8b-1b3f-57d9-babf-7f6338e22fa4","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"U-CLIP","slug":"dpa-u-clip","model":"U-CLIP","model_number":"U-CLIP","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":154,"excel_sno":"13"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":154,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/u-clip/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/u-clip/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '0fb52b8b-1b3f-57d9-babf-7f6338e22fa4',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd813301a84d65f80aa1eafd5',
  $json${"_id":"d813301a84d65f80aa1eafd5","id":"a3678208-ab22-577c-9e48-bf2eb8bffe6f","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"VC4099","slug":"dpa-vc4099","model":"VC4099","model_number":"VC4099","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: clip","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":155,"excel_sno":"14"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"clip","excel_sheet":"Sheet3","excel_row":155,"excel_sno":"14"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/accessories/instrument-clips/vc4099/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/accessories/instrument-clips/vc4099/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'a3678208-ab22-577c-9e48-bf2eb8bffe6f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '19d8eddb1e995625b725e06a',
  $json${"_id":"19d8eddb1e995625b725e06a","id":"8355be10-a1ae-5cd8-821d-3e3a74a928f6","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4097-DP-F-B01-120","slug":"dpa-4097-dp-f-b01-120","model":"4097-DP-F-B01-120","model_number":"4097-DP-F-B01-120","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Stand gooseneck 48in star of the show","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Stand gooseneck 48in star of the show","excel_sheet":"Sheet3","excel_row":156,"excel_sno":"15"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Stand gooseneck 48in star of the show","excel_sheet":"Sheet3","excel_row":156,"excel_sno":"15"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/gooseneck/4097/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/gooseneck/4097/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '8355be10-a1ae-5cd8-821d-3e3a74a928f6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'bda8bdd7d7b851aa85f78bf8',
  $json${"_id":"bda8bdd7d7b851aa85f78bf8","id":"d647756d-10e6-50d1-8af9-6e834c7f62e3","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"2028-B-B01","slug":"dpa-2028-b-b01","model":"2028-B-B01","model_number":"2028-B-B01","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Wired handheld","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Wired handheld","excel_sheet":"Sheet3","excel_row":157,"excel_sno":"16"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Wired handheld","excel_sheet":"Sheet3","excel_row":157,"excel_sno":"16"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/handheld/2028/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/handheld/2028/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'd647756d-10e6-50d1-8af9-6e834c7f62e3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '34491a8dd55358b38ddbdf55',
  $json${"_id":"34491a8dd55358b38ddbdf55","id":"16e72e74-13c9-5519-bd48-e3ecd2b29eeb","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"2028-B-SL1","slug":"dpa-2028-b-sl1","model":"2028-B-SL1","model_number":"2028-B-SL1","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Capsule only","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Capsule only","excel_sheet":"Sheet3","excel_row":158,"excel_sno":"17"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Capsule only","excel_sheet":"Sheet3","excel_row":158,"excel_sno":"17"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/handheld/2028/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/handheld/2028/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '16e72e74-13c9-5519-bd48-e3ecd2b29eeb',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'ecc9bd77bc61520f84b7ac6f',
  $json${"_id":"ecc9bd77bc61520f84b7ac6f","id":"ecb26c89-5df5-5607-b8c7-4992cf98c6ea","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4018V-B-B01","slug":"dpa-4018v-b-b01","model":"4018V-B-B01","model_number":"4018V-B-B01","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Wired handheld","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Wired handheld","excel_sheet":"Sheet3","excel_row":159,"excel_sno":"18"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Wired handheld","excel_sheet":"Sheet3","excel_row":159,"excel_sno":"18"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/handheld/4018v?variant=14","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/handheld/4018v?variant=14","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'ecb26c89-5df5-5607-b8c7-4992cf98c6ea',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '21383277ffee5f67a12cb5f4',
  $json${"_id":"21383277ffee5f67a12cb5f4","id":"7f6ca4c3-1908-5efc-a43f-93b5a6dfad11","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4166-OP-F-F90-LH","slug":"dpa-4166-op-f-f90-lh","model":"4166-OP-F-F90-LH","model_number":"4166-OP-F-F90-LH","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: headset","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"headset","excel_sheet":"Sheet3","excel_row":160,"excel_sno":"19"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"headset","excel_sheet":"Sheet3","excel_row":160,"excel_sno":"19"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/headset-and-earset/4166/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/headset-and-earset/4166/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '7f6ca4c3-1908-5efc-a43f-93b5a6dfad11',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0d1ecae23eac5bd680ceab89',
  $json${"_id":"0d1ecae23eac5bd680ceab89","id":"50c8bd59-fd29-5922-8c79-1baf6ffe6012","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4288-DP-F-C90-LH","slug":"dpa-4288-dp-f-c90-lh","model":"4288-DP-F-C90-LH","model_number":"4288-DP-F-C90-LH","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: headset","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"headset","excel_sheet":"Sheet3","excel_row":161,"excel_sno":"20"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"headset","excel_sheet":"Sheet3","excel_row":161,"excel_sno":"20"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/headset-and-earset/4288/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/headset-and-earset/4288/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '50c8bd59-fd29-5922-8c79-1baf6ffe6012',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd89cfffea26b55759d1566de',
  $json${"_id":"d89cfffea26b55759d1566de","id":"2bd87b43-a1b0-5b3d-81d0-2288188d4ed9","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4488-DP-R-B90","slug":"dpa-4488-dp-r-b90","model":"4488-DP-R-B90","model_number":"4488-DP-R-B90","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: headset","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"headset","excel_sheet":"Sheet3","excel_row":162,"excel_sno":"21"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"headset","excel_sheet":"Sheet3","excel_row":162,"excel_sno":"21"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/headset-and-earset/4488/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/headset-and-earset/4488/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '2bd87b43-a1b0-5b3d-81d0-2288188d4ed9',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6653f1ac3b7e5d7f92ed09fb',
  $json${"_id":"6653f1ac3b7e5d7f92ed09fb","id":"c6a6efe0-35c9-5b7b-9380-02996e9da3cf","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4099-DP-1","slug":"dpa-4099-dp-1","model":"4099-DP-1","model_number":"4099-DP-1","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Instrument mic","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Instrument mic","excel_sheet":"Sheet3","excel_row":163,"excel_sno":"22"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Instrument mic","excel_sheet":"Sheet3","excel_row":163,"excel_sno":"22"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/instrument/4099?variant=29","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/instrument/4099?variant=29","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'c6a6efe0-35c9-5b7b-9380-02996e9da3cf',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0ca689826b9351b2a29c6f72',
  $json${"_id":"0ca689826b9351b2a29c6f72","id":"a033f155-3134-5914-af7b-f716eaf6108e","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4099-DP-2","slug":"dpa-4099-dp-2","model":"4099-DP-2","model_number":"4099-DP-2","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Instrument mic","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Instrument mic","excel_sheet":"Sheet3","excel_row":164,"excel_sno":"23"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Instrument mic","excel_sheet":"Sheet3","excel_row":164,"excel_sno":"23"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/instrument/4099?variant=29","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/instrument/4099?variant=29","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'a033f155-3134-5914-af7b-f716eaf6108e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a5214825ff23506588db898a',
  $json${"_id":"a5214825ff23506588db898a","id":"ef6edd7d-d3d3-5fde-a295-e2f8e532d1c6","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"2061-OL-C-B03-Acc","slug":"dpa-2061-ol-c-b03-acc","model":"2061-OL-C-B03-Acc","model_number":"2061-OL-C-B03-Acc","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: lavalier","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":165,"excel_sno":"24"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":165,"excel_sno":"24"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/lavalier/2061?variant=216","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/lavalier/2061?variant=216","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'ef6edd7d-d3d3-5fde-a295-e2f8e532d1c6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7114ae391075512384384d63',
  $json${"_id":"7114ae391075512384384d63","id":"deaa711b-d4a7-5e23-a607-605c5d2bb36f","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4060-OP-C-F90","slug":"dpa-4060-op-c-f90","model":"4060-OP-C-F90","model_number":"4060-OP-C-F90","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: lavalier","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":166,"excel_sno":"25"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":166,"excel_sno":"25"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/lavalier/4060?variant=32","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/lavalier/4060?variant=32","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'deaa711b-d4a7-5e23-a607-605c5d2bb36f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '884bbcc8b0865b399c1b2b40',
  $json${"_id":"884bbcc8b0865b399c1b2b40","id":"9723aa92-d34e-5072-a129-d5f4740923a4","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4011-DF-G-B01-045","slug":"dpa-4011-df-g-b01-045","model":"4011-DF-G-B01-045","model_number":"4011-DF-G-B01-045","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: 4011-DF-G-B01-045 its a gooseneck and add TSM4001 table shockmount for gooseneck we will drill the platform and display this mic with it","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"4011-DF-G-B01-045 its a gooseneck and add TSM4001 table shockmount for gooseneck we will drill the platform and display this mic with it","excel_sheet":"Sheet3","excel_row":167,"excel_sno":"26"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"4011-DF-G-B01-045 its a gooseneck and add TSM4001 table shockmount for gooseneck we will drill the platform and display this mic with it","excel_sheet":"Sheet3","excel_row":167,"excel_sno":"26"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/gooseneck/4011g/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/gooseneck/4011g/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '9723aa92-d34e-5072-a129-d5f4740923a4',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0f112e64afe95e7ab60c28ec',
  $json${"_id":"0f112e64afe95e7ab60c28ec","id":"95d6a963-2de1-5526-b9d7-7b33e5f6ca6e","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4661-OP-H-B90","slug":"dpa-4661-op-h-b90","model":"4661-OP-H-B90","model_number":"4661-OP-H-B90","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: lavalier","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":168,"excel_sno":"27"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":168,"excel_sno":"27"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/lavalier/4660/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/lavalier/4660/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '95d6a963-2de1-5526-b9d7-7b33e5f6ca6e',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '344fbd7879b6581baf29b069',
  $json${"_id":"344fbd7879b6581baf29b069","id":"a76fa02d-55e1-530b-af11-b7979fe0e9a3","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"6060-OC-U-B90","slug":"dpa-6060-oc-u-b90","model":"6060-OC-U-B90","model_number":"6060-OC-U-B90","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: lavalier","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":169,"excel_sno":"28"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"lavalier","excel_sheet":"Sheet3","excel_row":169,"excel_sno":"28"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/lavalier/6060?variant=35","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/lavalier/6060?variant=35","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  'a76fa02d-55e1-530b-af11-b7979fe0e9a3',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '9927d984476e5ced9b5aa881',
  $json${"_id":"9927d984476e5ced9b5aa881","id":"8287687b-9c3a-5dd7-9a38-d60371965cff","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"ST2012","slug":"dpa-st2012","model":"ST2012","model_number":"ST2012","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: pencil","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"pencil","excel_sheet":"Sheet3","excel_row":170,"excel_sno":"29"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"pencil","excel_sheet":"Sheet3","excel_row":170,"excel_sno":"29"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/pencil/2012/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/pencil/2012/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '8287687b-9c3a-5dd7-9a38-d60371965cff',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '741fb99376be5022955771c7',
  $json${"_id":"741fb99376be5022955771c7","id":"932d3d10-86c6-5652-98d1-9e2a865ec461","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"2015","slug":"dpa-2015","model":"2015","model_number":"2015","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: pencil","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"pencil","excel_sheet":"Sheet3","excel_row":171,"excel_sno":"30"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"pencil","excel_sheet":"Sheet3","excel_row":171,"excel_sno":"30"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/pencil/2015/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/pencil/2015/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '932d3d10-86c6-5652-98d1-9e2a865ec461',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '346806007ad151269bf69578',
  $json${"_id":"346806007ad151269bf69578","id":"768c10e1-5ad5-5111-be5a-394cffdfaf02","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"3506A","slug":"dpa-3506a","model":"3506A","model_number":"3506A","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: Pencil kit","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Pencil kit","excel_sheet":"Sheet3","excel_row":172,"excel_sno":"31"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"Pencil kit","excel_sheet":"Sheet3","excel_row":172,"excel_sno":"31"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/kits/3506a/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/kits/3506a/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '768c10e1-5ad5-5111-be5a-394cffdfaf02',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '2ea52ff5cf0d59e3b00d138b',
  $json${"_id":"2ea52ff5cf0d59e3b00d138b","id":"86593f8c-a89c-5299-874b-d20d5a2ee1a7","brand":"DPA","brand_id":"3c92e17f-28f3-500b-98a3-7c9c75728760","name":"4015A","slug":"dpa-4015a","model":"4015A","model_number":"4015A","sku":null,"category":"Microphones & Headsets","category_id":"481fbcb6-e849-5dd6-a632-e28c4ea22dc4","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & Headsets","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & Headsets · Placement/Note: pencil","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"pencil","excel_sheet":"Sheet3","excel_row":173,"excel_sno":"32"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & Headsets","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","remarks":"pencil","excel_sheet":"Sheet3","excel_row":173,"excel_sno":"32"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.dpamicrophones.com/microphones/pencil/4015/","image_url":null,"image_media_id":null,"source_url":"https://www.dpamicrophones.com/microphones/pencil/4015/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'DPA' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & Headsets' LIMIT 1)
  ),
  '86593f8c-a89c-5299-874b-d20d5a2ee1a7',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '91b70b90d644545385d79a19',
  $json${"_id":"91b70b90d644545385d79a19","id":"07db848a-fa4c-5619-87bc-18392ebb586f","brand":"JH Audio","brand_id":"0fed65f0-4cb0-5846-a3ce-11b095d4b2ed","name":"JH11","slug":"jh-audio-jh11","model":"JH11","model_number":"JH11","sku":null,"category":"Headsets & In-Ear Monitoring","category_id":"561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Headsets & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Headsets & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","weight_kg":"10 grams","excel_sheet":"Sheet3","excel_row":175,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","weight_kg":"10 grams","excel_sheet":"Sheet3","excel_row":175,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://jhaudio.com/iem/JHA-CIEM-11V1","image_url":null,"image_media_id":null,"source_url":"https://jhaudio.com/iem/JHA-CIEM-11V1","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'JH Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Headsets & In-Ear Monitoring' LIMIT 1)
  ),
  '07db848a-fa4c-5619-87bc-18392ebb586f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '4ea2e1939fa55a089aee0cf1',
  $json${"_id":"4ea2e1939fa55a089aee0cf1","id":"6ac83fff-b1f8-5d51-abb5-a5a056fb81a2","brand":"JH Audio","brand_id":"0fed65f0-4cb0-5846-a3ce-11b095d4b2ed","name":"16V2","slug":"jh-audio-16v2","model":"16V2","model_number":"16V2","sku":null,"category":"Headsets & In-Ear Monitoring","category_id":"561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Headsets & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Headsets & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","weight_kg":"13 grams","excel_sheet":"Sheet3","excel_row":176,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","weight_kg":"13 grams","excel_sheet":"Sheet3","excel_row":176,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://jhaudio.com/iem/JHA-CIEM-16V2","image_url":null,"image_media_id":null,"source_url":"https://jhaudio.com/iem/JHA-CIEM-16V2","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'JH Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Headsets & In-Ear Monitoring' LIMIT 1)
  ),
  '6ac83fff-b1f8-5d51-abb5-a5a056fb81a2',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '426051e994dd5a82afed8384',
  $json${"_id":"426051e994dd5a82afed8384","id":"b1ab5a5e-78b2-5713-960f-2c5bca1fc57d","brand":"JH Audio","brand_id":"0fed65f0-4cb0-5846-a3ce-11b095d4b2ed","name":"Roxanne","slug":"jh-audio-roxanne","model":"Roxanne","model_number":"Roxanne","sku":null,"category":"Headsets & In-Ear Monitoring","category_id":"561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Headsets & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Headsets & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","weight_kg":"12 grams","excel_sheet":"Sheet3","excel_row":177,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","weight_kg":"12 grams","excel_sheet":"Sheet3","excel_row":177,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://jhaudio.com/iem/JHA-CIEM-ROX1","image_url":null,"image_media_id":null,"source_url":"https://jhaudio.com/iem/JHA-CIEM-ROX1","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'JH Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Headsets & In-Ear Monitoring' LIMIT 1)
  ),
  'b1ab5a5e-78b2-5713-960f-2c5bca1fc57d',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd5929c2ab42f595da21da39e',
  $json${"_id":"d5929c2ab42f595da21da39e","id":"2d7393d2-a9c6-5ef5-a83c-49a904fece28","brand":"JH Audio","brand_id":"0fed65f0-4cb0-5846-a3ce-11b095d4b2ed","name":"Ruby with pearl","slug":"jh-audio-ruby-with-pearl","model":"Ruby with pearl","model_number":"Ruby with pearl","sku":null,"category":"Headsets & In-Ear Monitoring","category_id":"561f2ed1-7a9d-5d9d-a69c-2fa15cfb92c3","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Headsets & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Headsets & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","excel_sheet":"Sheet3","excel_row":178,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Headsets & In-Ear Monitoring","proposed_qty":"1","length_cm":"NA","breadth_cm":"NA","height_cm":"NA","excel_sheet":"Sheet3","excel_row":178,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://jhaudio.com/iem/JHA-CIEM-RV2","image_url":null,"image_media_id":null,"source_url":"https://jhaudio.com/iem/JHA-CIEM-RV2","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'JH Audio' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Headsets & In-Ear Monitoring' LIMIT 1)
  ),
  '2d7393d2-a9c6-5ef5-a83c-49a904fece28',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '2818c4107dee50de8c9528de',
  $json${"_id":"2818c4107dee50de8c9528de","id":"3575387e-dc19-5e21-a329-8632789f1805","brand":"Wisycom","brand_id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"LFA-B-F1","slug":"wisycom-lfa-b-f1","model":"LFA-B-F1","model_number":"LFA-B-F1","sku":null,"category":"Microphones & In-Ear Monitoring","category_id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"33.5","breadth_cm":"27.6","height_cm":"6.1","weight_kg":"0.55","excel_sheet":"Sheet3","excel_row":180,"excel_sno":"1"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"33.5","breadth_cm":"27.6","height_cm":"6.1","weight_kg":"0.55","excel_sheet":"Sheet3","excel_row":180,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://wisycom.com/product/lfa/","image_url":null,"image_media_id":null,"source_url":"https://wisycom.com/product/lfa/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'Wisycom' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & In-Ear Monitoring' LIMIT 1)
  ),
  '3575387e-dc19-5e21-a329-8632789f1805',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '30c817f27c7f5eb982652dc8',
  $json${"_id":"30c817f27c7f5eb982652dc8","id":"2876b6b8-18ae-5445-9540-439cff0c4311","brand":"Wisycom","brand_id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"ADFA-B-F2","slug":"wisycom-adfa-b-f2","model":"ADFA-B-F2","model_number":"ADFA-B-F2","sku":null,"category":"Microphones & In-Ear Monitoring","category_id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"30.5","breadth_cm":"11.1","height_cm":"2.8","weight_kg":"0.315","excel_sheet":"Sheet3","excel_row":181,"excel_sno":"2"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"30.5","breadth_cm":"11.1","height_cm":"2.8","weight_kg":"0.315","excel_sheet":"Sheet3","excel_row":181,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://wisycom.com/product/adfa/","image_url":null,"image_media_id":null,"source_url":"https://wisycom.com/product/adfa/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'Wisycom' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & In-Ear Monitoring' LIMIT 1)
  ),
  '2876b6b8-18ae-5445-9540-439cff0c4311',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0edb6b5bc80f5a7a8364f0e1',
  $json${"_id":"0edb6b5bc80f5a7a8364f0e1","id":"58a2091f-5a60-5e8a-8a36-2a4b047b5500","brand":"Wisycom","brand_id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"BFL-T2 F1-M2-D1","slug":"wisycom-bfl-t2-f1-m2-d1","model":"BFL-T2 F1-M2-D1","model_number":"BFL-T2 F1-M2-D1","sku":null,"category":"Microphones & In-Ear Monitoring","category_id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"17.8","breadth_cm":"10.5","height_cm":"4.2","weight_kg":"0.8","excel_sheet":"Sheet3","excel_row":182,"excel_sno":"3"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"17.8","breadth_cm":"10.5","height_cm":"4.2","weight_kg":"0.8","excel_sheet":"Sheet3","excel_row":182,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://wisycom.com/bfl2/","image_url":null,"image_media_id":null,"source_url":"https://wisycom.com/bfl2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'Wisycom' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & In-Ear Monitoring' LIMIT 1)
  ),
  '58a2091f-5a60-5e8a-8a36-2a4b047b5500',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'fe58c27fec195cebae54bd39',
  $json${"_id":"fe58c27fec195cebae54bd39","id":"c183212e-704b-5fbb-9a8d-b13f873a5a5f","brand":"Wisycom","brand_id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"BFL-R2 M2-D1","slug":"wisycom-bfl-r2-m2-d1","model":"BFL-R2 M2-D1","model_number":"BFL-R2 M2-D1","sku":null,"category":"Microphones & In-Ear Monitoring","category_id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"17.8","breadth_cm":"10.5","height_cm":"4.2","weight_kg":"0.8","excel_sheet":"Sheet3","excel_row":183,"excel_sno":"4"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"17.8","breadth_cm":"10.5","height_cm":"4.2","weight_kg":"0.8","excel_sheet":"Sheet3","excel_row":183,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://wisycom.com/bfl2/","image_url":null,"image_media_id":null,"source_url":"https://wisycom.com/bfl2/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'Wisycom' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & In-Ear Monitoring' LIMIT 1)
  ),
  'c183212e-704b-5fbb-9a8d-b13f873a5a5f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '21405c977d865a08929f17cb',
  $json${"_id":"21405c977d865a08929f17cb","id":"fbf6d4e7-1271-50ed-b149-1ae364ec248b","brand":"Wisycom","brand_id":"8ba7959a-8b7f-5ee5-ac26-6482c7ecde35","name":"MAT 288 X1-DC","slug":"wisycom-mat-288-x1-dc","model":"MAT 288 X1-DC","model_number":"MAT 288 X1-DC","sku":null,"category":"Microphones & In-Ear Monitoring","category_id":"0afadaf3-c45b-517a-a153-7c22b8d888c5","sub_category":"AUDIO","product_family":"AUDIO","product_series":null,"series":"Microphones & In-Ear Monitoring","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Audio · Microphones & In-Ear Monitoring","long_description":null,"technical_specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"39.8","breadth_cm":"48.3","height_cm":"4.4","weight_kg":"4.4 kg","excel_sheet":"Sheet3","excel_row":184,"excel_sno":"5"},"specifications":{"key_category":"AUDIO","product_category":"Microphones & In-Ear Monitoring","proposed_qty":"1","length_cm":"39.8","breadth_cm":"48.3","height_cm":"4.4","weight_kg":"4.4 kg","excel_sheet":"Sheet3","excel_row":184,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://wisycom.com/mat288-diversity-wideband-programmable-matrix-combiner/","image_url":null,"image_media_id":null,"source_url":"https://wisycom.com/mat288-diversity-wideband-programmable-matrix-combiner/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'Wisycom' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Microphones & In-Ear Monitoring' LIMIT 1)
  ),
  'fbf6d4e7-1271-50ed-b149-1ae364ec248b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '24617982b75055e5ae78a4b5',
  $json${"_id":"24617982b75055e5ae78a4b5","id":"1e93dfaa-02b0-5048-bd75-bc7a448cf9de","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"FULL-SIZE FLITE CASE","slug":"ma-lighting-full-size-flite-case","model":"FULL-SIZE FLITE CASE","model_number":"FULL-SIZE FLITE CASE","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"135","breadth_cm":"84.5","height_cm":"33","weight_kg":"48","excel_sheet":"Sheet3","excel_row":186,"excel_sno":"1"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"135","breadth_cm":"84.5","height_cm":"33","weight_kg":"48","excel_sheet":"Sheet3","excel_row":186,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.malighting.com/product-archive/product/grandma2-full-size-sv-silent-version-120161/","image_url":null,"image_media_id":null,"source_url":"https://www.malighting.com/product-archive/product/grandma2-full-size-sv-silent-version-120161/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '1e93dfaa-02b0-5048-bd75-bc7a448cf9de',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'f36308fee63456b4819e10b1',
  $json${"_id":"f36308fee63456b4819e10b1","id":"a4b88e80-4818-5fb1-afa7-94423096b1ff","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"LIGHT FLITE CASE","slug":"ma-lighting-light-flite-case","model":"LIGHT FLITE CASE","model_number":"LIGHT FLITE CASE","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"40","excel_sheet":"Sheet3","excel_row":187,"excel_sno":"2"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"40","excel_sheet":"Sheet3","excel_row":187,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  'a4b88e80-4818-5fb1-afa7-94423096b1ff',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1308cc062b24514d9fbbfe51',
  $json${"_id":"1308cc062b24514d9fbbfe51","id":"abbb78f3-48e5-5549-a1bd-44d39640edb6","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"COMPACT XT FLITE CASE","slug":"ma-lighting-compact-xt-flite-case","model":"COMPACT XT FLITE CASE","model_number":"COMPACT XT FLITE CASE","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"92","breadth_cm":"51.5","height_cm":"27","weight_kg":"18","excel_sheet":"Sheet3","excel_row":188,"excel_sno":"3"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"92","breadth_cm":"51.5","height_cm":"27","weight_kg":"18","excel_sheet":"Sheet3","excel_row":188,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.malighting.com/product/grandma3-compact-xt-4010505/","image_url":null,"image_media_id":null,"source_url":"https://www.malighting.com/product/grandma3-compact-xt-4010505/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  'abbb78f3-48e5-5549-a1bd-44d39640edb6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6a9c599c51bb51c4928bb53d',
  $json${"_id":"6a9c599c51bb51c4928bb53d","id":"f87377dd-3c3e-5710-87a0-298200afc915","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"C.W + F.W KIT","slug":"ma-lighting-c-w-f-w-kit","model":"C.W + F.W KIT","model_number":"C.W + F.W KIT","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"10.5","excel_sheet":"Sheet3","excel_row":189,"excel_sno":"4"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"10.5","excel_sheet":"Sheet3","excel_row":189,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  'f87377dd-3c3e-5710-87a0-298200afc915',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7805ea2be80f5c06931f0b60',
  $json${"_id":"7805ea2be80f5c06931f0b60","id":"009c5784-81b3-5efa-ae9c-460a0e714f29","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"C.W KIT WITH SINGLE SCREEN","slug":"ma-lighting-c-w-kit-with-single-screen","model":"C.W KIT WITH SINGLE SCREEN","model_number":"C.W KIT WITH SINGLE SCREEN","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":190,"excel_sno":"5"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":190,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '009c5784-81b3-5efa-ae9c-460a0e714f29',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '48cbf4c83c4f5202b1ab6494',
  $json${"_id":"48cbf4c83c4f5202b1ab6494","id":"9e522bc5-fef8-5f85-a2cb-01a9315f200a","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"PU - M","slug":"ma-lighting-pu-m","model":"PU - M","model_number":"PU - M","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":191,"excel_sno":"6"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":191,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.malighting.com/product/grandma3-processing-unit-m-4010510/","image_url":null,"image_media_id":null,"source_url":"https://www.malighting.com/product/grandma3-processing-unit-m-4010510/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '9e522bc5-fef8-5f85-a2cb-01a9315f200a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '7e25f448aa70547691bf5935',
  $json${"_id":"7e25f448aa70547691bf5935","id":"440b131e-75db-5411-9634-291edacbd111","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"PUL","slug":"ma-lighting-pul","model":"PUL","model_number":"PUL","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"5","excel_sheet":"Sheet3","excel_row":192,"excel_sno":"7"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"5","excel_sheet":"Sheet3","excel_row":192,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.malighting.com/product-archive/product/ma-npu-network-processing-unit-130032/","image_url":null,"image_media_id":null,"source_url":"https://www.malighting.com/product-archive/product/ma-npu-network-processing-unit-130032/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '440b131e-75db-5411-9634-291edacbd111',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '6181803af80a55a488a80dfc',
  $json${"_id":"6181803af80a55a488a80dfc","id":"9617b926-8a45-59ea-80f8-60c419e78a82","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"DMX KEY STARTER RED BOX","slug":"ma-lighting-dmx-key-starter-red-box","model":"DMX KEY STARTER RED BOX","model_number":"DMX KEY STARTER RED BOX","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"9","breadth_cm":"8.8","height_cm":"3.8","weight_kg":"0.24","excel_sheet":"Sheet3","excel_row":193,"excel_sno":"8"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"9","breadth_cm":"8.8","height_cm":"3.8","weight_kg":"0.24","excel_sheet":"Sheet3","excel_row":193,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.malighting.com/product/grandma3-onpc-dmx-key-starter-4035534/","image_url":null,"image_media_id":null,"source_url":"https://www.malighting.com/product/grandma3-onpc-dmx-key-starter-4035534/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '9617b926-8a45-59ea-80f8-60c419e78a82',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '8ee989248f355717ab453c13',
  $json${"_id":"8ee989248f355717ab453c13","id":"43edcdd5-e92d-57d8-8539-56853b7aa11c","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"DMX KEY ONPC BLACK BOX","slug":"ma-lighting-dmx-key-onpc-black-box","model":"DMX KEY ONPC BLACK BOX","model_number":"DMX KEY ONPC BLACK BOX","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"9","breadth_cm":"8.8","height_cm":"3.8","weight_kg":"0.24","excel_sheet":"Sheet3","excel_row":194,"excel_sno":"9"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"9","breadth_cm":"8.8","height_cm":"3.8","weight_kg":"0.24","excel_sheet":"Sheet3","excel_row":194,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.malighting.com/product/grandma3-onpc-dmx-key-4035535/","image_url":null,"image_media_id":null,"source_url":"https://www.malighting.com/product/grandma3-onpc-dmx-key-4035535/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '43edcdd5-e92d-57d8-8539-56853b7aa11c',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'a06d7d136e525cbe99872bf0',
  $json${"_id":"a06d7d136e525cbe99872bf0","id":"09558f90-93ba-541f-acd4-817f6d61f422","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"PLASMA 4K 60 INCH WITH FULL-SIZE","slug":"ma-lighting-plasma-4k-60-inch-with-full-size","model":"PLASMA 4K 60 INCH WITH FULL-SIZE","model_number":"PLASMA 4K 60 INCH WITH FULL-SIZE","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"23","excel_sheet":"Sheet3","excel_row":195,"excel_sno":"10"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","weight_kg":"23","excel_sheet":"Sheet3","excel_row":195,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '09558f90-93ba-541f-acd4-817f6d61f422',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '35e4b11febfb5567a48703d5',
  $json${"_id":"35e4b11febfb5567a48703d5","id":"59efa072-098e-5111-b991-38c70b05d306","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"VIEWSONIC TOUCH SCREEN DP PORT WITH , light # 2 Nos and compact # 1 Nos and compact XT # 1","slug":"ma-lighting-viewsonic-touch-screen-dp-port-with-light-2-nos-and-compact-1-nos-and-compact-xt-1","model":"VIEWSONIC TOUCH SCREEN DP PORT WITH , light # 2 Nos and compact # 1 Nos and compact XT # 1","model_number":"VIEWSONIC TOUCH SCREEN DP PORT WITH , light # 2 Nos and compact # 1 Nos and compact XT # 1","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"4","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":196,"excel_sno":"11"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"4","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":196,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '59efa072-098e-5111-b991-38c70b05d306',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '758069e288185097aea7d7d2',
  $json${"_id":"758069e288185097aea7d7d2","id":"d9e6114a-e7dd-5767-aac2-12e0264e099b","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"DP TO DP CABLE 2 MTR","slug":"ma-lighting-dp-to-dp-cable-2-mtr","model":"DP TO DP CABLE 2 MTR","model_number":"DP TO DP CABLE 2 MTR","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"14","length_cm":"200 (cable length)","excel_sheet":"Sheet3","excel_row":197,"excel_sno":"12"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"14","length_cm":"200 (cable length)","excel_sheet":"Sheet3","excel_row":197,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  'd9e6114a-e7dd-5767-aac2-12e0264e099b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'e86ec4420f325782b9fd4370',
  $json${"_id":"e86ec4420f325782b9fd4370","id":"641345ee-ebe5-5f0d-b483-21ca8f624d03","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"WIRELESS KEY BOARD","slug":"ma-lighting-wireless-key-board","model":"WIRELESS KEY BOARD","model_number":"WIRELESS KEY BOARD","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"4","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":198,"excel_sno":"13"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"4","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":198,"excel_sno":"13"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '641345ee-ebe5-5f0d-b483-21ca8f624d03',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '2a5ef41887005ea2af9414ca',
  $json${"_id":"2a5ef41887005ea2af9414ca","id":"72f517bc-d214-57b5-96a0-d509c27cf938","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"1 KVA UPS","slug":"ma-lighting-1-kva-ups","model":"1 KVA UPS","model_number":"1 KVA UPS","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"4","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":199,"excel_sno":"14"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"4","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":199,"excel_sno":"14"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '72f517bc-d214-57b5-96a0-d509c27cf938',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd3762744b3fd5870b83d4699',
  $json${"_id":"d3762744b3fd5870b83d4699","id":"09a96a4d-ad3f-584d-a738-fb00e7f3e2d2","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"I-PAD + STAND","slug":"ma-lighting-i-pad-stand","model":"I-PAD + STAND","model_number":"I-PAD + STAND","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":200,"excel_sno":"15"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":200,"excel_sno":"15"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '09a96a4d-ad3f-584d-a738-fb00e7f3e2d2',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1b375ea10bd452e6a4822326',
  $json${"_id":"1b375ea10bd452e6a4822326","id":"3e85d95c-9709-5de7-8e73-1041c1eac0f4","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"WIFI -ROUTER","slug":"ma-lighting-wifi-router","model":"WIFI -ROUTER","model_number":"WIFI -ROUTER","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":201,"excel_sno":"16"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":201,"excel_sno":"16"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  '3e85d95c-9709-5de7-8e73-1041c1eac0f4',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '8e714d4d5bab56c6829e7278',
  $json${"_id":"8e714d4d5bab56c6829e7278","id":"e11163fc-cef2-5700-8dff-dc4f8cbd3155","brand":"MA LIGHTING","brand_id":"10e46de9-77ca-55db-a17d-5d8e6e37ff3b","name":"PLASMA 4K 60 INCH","slug":"ma-lighting-plasma-4k-60-inch","model":"PLASMA 4K 60 INCH","model_number":"PLASMA 4K 60 INCH","sku":null,"category":"Lighting & Consoles","category_id":"67d7318b-f73a-5633-ab40-e1347095385a","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting & Consoles","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting & Consoles","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":202,"excel_sno":"17"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting & Consoles","unit":"Nos","proposed_qty":"1","length_cm":"Model dependent","breadth_cm":"Model dependent","height_cm":"Model dependent","excel_sheet":"Sheet3","excel_row":202,"excel_sno":"17"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MA LIGHTING' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting & Consoles' LIMIT 1)
  ),
  'e11163fc-cef2-5700-8dff-dc4f8cbd3155',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '702fc1a9f4b05c38bc5649b3',
  $json${"_id":"702fc1a9f4b05c38bc5649b3","id":"b17d9d40-7c04-5206-b218-636e8f218128","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Nereid1940 Ip65 Washzm. 19X40W","slug":"beamz-nereid1940-ip65-washzm-19x40w","model":"Nereid1940 Ip65 Washzm. 19X40W","model_number":"Nereid1940 Ip65 Washzm. 19X40W","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"40.8","breadth_cm":"30.2","height_cm":"49","weight_kg":"22.15","excel_sheet":"Sheet3","excel_row":204,"excel_sno":"1"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"40.8","breadth_cm":"30.2","height_cm":"49","weight_kg":"22.15","excel_sheet":"Sheet3","excel_row":204,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/nereid1940-outdoor-led-bee-eye-moving-head-with-zoom/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/nereid1940-outdoor-led-bee-eye-moving-head-with-zoom/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  'b17d9d40-7c04-5206-b218-636e8f218128',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0cb60b70259154d5bd19e2c7',
  $json${"_id":"0cb60b70259154d5bd19e2c7","id":"91ef42ac-4b48-5adc-8bff-06af7f13e0a6","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Nereid500 Ip65 Movhead","slug":"beamz-nereid500-ip65-movhead","model":"Nereid500 Ip65 Movhead","model_number":"Nereid500 Ip65 Movhead","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"39","breadth_cm":"31","height_cm":"70.8","weight_kg":"29.8","excel_sheet":"Sheet3","excel_row":205,"excel_sno":"2"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"39","breadth_cm":"31","height_cm":"70.8","weight_kg":"29.8","excel_sheet":"Sheet3","excel_row":205,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/nereid500-hybrid-outdoor-moving-head/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/nereid500-hybrid-outdoor-moving-head/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '91ef42ac-4b48-5adc-8bff-06af7f13e0a6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '412eb004d7f45228b6d5e1a8',
  $json${"_id":"412eb004d7f45228b6d5e1a8","id":"92c434a2-f6cd-5715-a3db-2494c156e7f6","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Nereid 380B Ip","slug":"beamz-nereid-380b-ip","model":"Nereid 380B Ip","model_number":"Nereid 380B Ip","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","proposed_qty":"1","length_cm":"39 cm","breadth_cm":"30 cm","height_cm":"60 cm","weight_kg":"22.1","excel_sheet":"Sheet3","excel_row":206,"excel_sno":"3"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","proposed_qty":"1","length_cm":"39 cm","breadth_cm":"30 cm","height_cm":"60 cm","weight_kg":"22.1","excel_sheet":"Sheet3","excel_row":206,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/nereid380b-outdoor-moving-head-beam/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/nereid380b-outdoor-moving-head-beam/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '92c434a2-f6cd-5715-a3db-2494c156e7f6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '1f70753446a55acab1a168b6',
  $json${"_id":"1f70753446a55acab1a168b6","id":"6d82d29a-2733-56fb-9e62-32fd019f57ff","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Nereid 760 IP","slug":"beamz-nereid-760-ip","model":"Nereid 760 IP","model_number":"Nereid 760 IP","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","proposed_qty":"1","length_cm":"34.5 cm","breadth_cm":"23.5 cm","height_cm":"49 cm","weight_kg":"17.2","excel_sheet":"Sheet3","excel_row":207,"excel_sno":"4"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","proposed_qty":"1","length_cm":"34.5 cm","breadth_cm":"23.5 cm","height_cm":"49 cm","weight_kg":"17.2","excel_sheet":"Sheet3","excel_row":207,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/nereid760-outdoor-led-bee-eye-moving-head-with-zoom/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/nereid760-outdoor-led-bee-eye-moving-head-with-zoom/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '6d82d29a-2733-56fb-9e62-32fd019f57ff',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'f12cc751fe125a69a8458684',
  $json${"_id":"f12cc751fe125a69a8458684","id":"bad256fb-288c-5d6b-b45a-54ae8aff37aa","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Nuke 2 MH Strobe","slug":"beamz-nuke-2-mh-strobe","model":"Nuke 2 MH Strobe","model_number":"Nuke 2 MH Strobe","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"42 cm","breadth_cm":"17.3 cm","height_cm":"39.3 cm","weight_kg":"22.3","excel_sheet":"Sheet3","excel_row":208,"excel_sno":"5"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"42 cm","breadth_cm":"17.3 cm","height_cm":"39.3 cm","weight_kg":"22.3","excel_sheet":"Sheet3","excel_row":208,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/nuke2-motorized-strobe-wash-outdoor/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/nuke2-motorized-strobe-wash-outdoor/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  'bad256fb-288c-5d6b-b45a-54ae8aff37aa',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'cfe141b0cd2f54e2aabecf92',
  $json${"_id":"cfe141b0cd2f54e2aabecf92","id":"9696302f-f481-504b-b41d-f5b9cecb1dc2","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Ignite 300 LED 300 BSW","slug":"beamz-ignite-300-led-300-bsw","model":"Ignite 300 LED 300 BSW","model_number":"Ignite 300 LED 300 BSW","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"36.5 cm","breadth_cm":"22.5 cm","height_cm":"53.0 cm","weight_kg":"15.6","excel_sheet":"Sheet3","excel_row":209,"excel_sno":"6"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"36.5 cm","breadth_cm":"22.5 cm","height_cm":"53.0 cm","weight_kg":"15.6","excel_sheet":"Sheet3","excel_row":209,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/ignite300-led-bsw-moving-head/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/ignite300-led-bsw-moving-head/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '9696302f-f481-504b-b41d-f5b9cecb1dc2',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b089230d29f95ba983991d84',
  $json${"_id":"b089230d29f95ba983991d84","id":"681cf5e3-f6ac-5f91-b5e2-946129b7ed45","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Ignite 740Wash","slug":"beamz-ignite-740wash","model":"Ignite 740Wash","model_number":"Ignite 740Wash","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"21.5 cm","breadth_cm":"17.0 cm","height_cm":"33.5 cm","weight_kg":"6.15","excel_sheet":"Sheet3","excel_row":210,"excel_sno":"7"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"21.5 cm","breadth_cm":"17.0 cm","height_cm":"33.5 cm","weight_kg":"6.15","excel_sheet":"Sheet3","excel_row":210,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/ignite740wh-led-wash-moving-head-with-zoom/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/ignite740wh-led-wash-moving-head-with-zoom/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '681cf5e3-f6ac-5f91-b5e2-946129b7ed45',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'fb5afcc107dd53afa4a68259',
  $json${"_id":"fb5afcc107dd53afa4a68259","id":"92624f13-eff8-52ff-910c-58511366b39a","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"Bs1100Ip Stroboscope Rgb+Cw","slug":"beamz-bs1100ip-stroboscope-rgb-cw","model":"Bs1100Ip Stroboscope Rgb+Cw","model_number":"Bs1100Ip Stroboscope Rgb+Cw","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"46 cm","breadth_cm":"18.5 cm","height_cm":"26 cm","weight_kg":"7.05","excel_sheet":"Sheet3","excel_row":211,"excel_sno":"8"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"46 cm","breadth_cm":"18.5 cm","height_cm":"26 cm","weight_kg":"7.05","excel_sheet":"Sheet3","excel_row":211,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.beamzlighting.com/product/bs1100ip-outdoor-stroboscope-led-rgb-cw/","image_url":null,"image_media_id":null,"source_url":"https://www.beamzlighting.com/product/bs1100ip-outdoor-stroboscope-led-rgb-cw/","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '92624f13-eff8-52ff-910c-58511366b39a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '8d59597edbb250fc9cb407e2',
  $json${"_id":"8d59597edbb250fc9cb407e2","id":"6cf9287d-2b1f-5a63-a085-f06aad33205c","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"POWER CABLES LOT","slug":"beamz-power-cables-lot","model":"POWER CABLES LOT","model_number":"POWER CABLES LOT","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Lot","proposed_qty":"1","length_cm":"Cable length varies","excel_sheet":"Sheet3","excel_row":212,"excel_sno":"9"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Lot","proposed_qty":"1","length_cm":"Cable length varies","excel_sheet":"Sheet3","excel_row":212,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '6cf9287d-2b1f-5a63-a085-f06aad33205c',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '50429aaeb1e15302a3fba15f',
  $json${"_id":"50429aaeb1e15302a3fba15f","id":"03ebef25-1be3-5263-bc5c-932c2f074572","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"DMX CABLE LOT","slug":"beamz-dmx-cable-lot","model":"DMX CABLE LOT","model_number":"DMX CABLE LOT","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Lot","proposed_qty":"1","length_cm":"Cable length varies","excel_sheet":"Sheet3","excel_row":213,"excel_sno":"10"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Lot","proposed_qty":"1","length_cm":"Cable length varies","excel_sheet":"Sheet3","excel_row":213,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '03ebef25-1be3-5263-bc5c-932c2f074572',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '4a0eb04330c55f85b4210697',
  $json${"_id":"4a0eb04330c55f85b4210697","id":"25fec2ff-6f74-516e-ae22-0b16d2e5a5f8","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"POWER BOARDS","slug":"beamz-power-boards","model":"POWER BOARDS","model_number":"POWER BOARDS","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Lot","proposed_qty":"1","length_cm":"Depends on model","excel_sheet":"Sheet3","excel_row":214,"excel_sno":"11"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Lot","proposed_qty":"1","length_cm":"Depends on model","excel_sheet":"Sheet3","excel_row":214,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  '25fec2ff-6f74-516e-ae22-0b16d2e5a5f8',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'e15c1408f70550bbaf25db33',
  $json${"_id":"e15c1408f70550bbaf25db33","id":"a6fea703-9ad9-58ca-85ff-71f11c3e414b","brand":"BEAMZ","brand_id":"667c67f1-8bb1-5741-b590-189482ac2729","name":"PODIUM'S SHOULD BE INTEGRATED WITH POWER SLOT + SWITCH 3 POINT 16AMP","slug":"beamz-podium-s-should-be-integrated-with-power-slot-switch-3-point-16amp","model":"PODIUM'S SHOULD BE INTEGRATED WITH POWER SLOT + SWITCH 3 POINT 16AMP","model_number":"PODIUM'S SHOULD BE INTEGRATED WITH POWER SLOT + SWITCH 3 POINT 16AMP","sku":null,"category":"Rental Lighting Fixture Range","category_id":"88068b7c-735e-5c35-b934-6c7d2bec1ae9","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Rental Lighting Fixture Range","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Rental Lighting Fixture Range","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"Custom fabrication","breadth_cm":"Custom fabrication","height_cm":"Custom fabrication","excel_sheet":"Sheet3","excel_row":215,"excel_sno":"12"},"specifications":{"key_category":"LIGHTING","product_category":"Rental Lighting Fixture Range","unit":"Nos","proposed_qty":"1","length_cm":"Custom fabrication","breadth_cm":"Custom fabrication","height_cm":"Custom fabrication","excel_sheet":"Sheet3","excel_row":215,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'BEAMZ' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Rental Lighting Fixture Range' LIMIT 1)
  ),
  'a6fea703-9ad9-58ca-85ff-71f11c3e414b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '311b07eba66c514c835ed10e',
  $json${"_id":"311b07eba66c514c835ed10e","id":"edcdc8e7-62dd-5eb1-986e-da14ca65145a","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"STELLA 8","slug":"madrix-stella-8","model":"STELLA 8","model_number":"STELLA 8","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"8.6","breadth_cm":"15.63","height_cm":"3.18","weight_kg":"206 g (0.45 lb)","excel_sheet":"Sheet3","excel_row":217,"excel_sno":"1"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"8.6","breadth_cm":"15.63","height_cm":"3.18","weight_kg":"206 g (0.45 lb)","excel_sheet":"Sheet3","excel_row":217,"excel_sno":"1"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/stella8","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/stella8","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  'edcdc8e7-62dd-5eb1-986e-da14ca65145a',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'aaa3efef223c5d7daabcd9a8',
  $json${"_id":"aaa3efef223c5d7daabcd9a8","id":"94e4bf12-7bf3-5d0e-a535-f2ec779885f2","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"ARCEDIA","slug":"madrix-arcedia","model":"ARCEDIA","model_number":"ARCEDIA","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"21.8 cm","breadth_cm":"21.8 cm","height_cm":"7.3 cm","weight_kg":"2.1 kg","excel_sheet":"Sheet3","excel_row":218,"excel_sno":"2"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"21.8 cm","breadth_cm":"21.8 cm","height_cm":"7.3 cm","weight_kg":"2.1 kg","excel_sheet":"Sheet3","excel_row":218,"excel_sno":"2"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/arcedia","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/arcedia","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '94e4bf12-7bf3-5d0e-a535-f2ec779885f2',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '39619f5502e2573fa20de267',
  $json${"_id":"39619f5502e2573fa20de267","id":"c11b2a29-a14e-5fa8-9ae1-b3e87e60cbbe","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"LUNA 12","slug":"madrix-luna-12","model":"LUNA 12","model_number":"LUNA 12","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"48.26","breadth_cm":"7.6","height_cm":"8.8","excel_sheet":"Sheet3","excel_row":219,"excel_sno":"3"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"48.26","breadth_cm":"7.6","height_cm":"8.8","excel_sheet":"Sheet3","excel_row":219,"excel_sno":"3"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/luna","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/luna","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  'c11b2a29-a14e-5fa8-9ae1-b3e87e60cbbe',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '3a62c1f364705c9b90babda1',
  $json${"_id":"3a62c1f364705c9b90babda1","id":"b6104e07-8536-5f79-b14d-2102dd49a67f","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"NEBULA","slug":"madrix-nebula","model":"NEBULA","model_number":"NEBULA","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"9","breadth_cm":"7","height_cm":"4.6","weight_kg":"132 grams","excel_sheet":"Sheet3","excel_row":220,"excel_sno":"4"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"9","breadth_cm":"7","height_cm":"4.6","weight_kg":"132 grams","excel_sheet":"Sheet3","excel_row":220,"excel_sno":"4"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/nebula","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/nebula","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  'b6104e07-8536-5f79-b14d-2102dd49a67f',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '2d4f34cec79f5d0da03cc71c',
  $json${"_id":"2d4f34cec79f5d0da03cc71c","id":"28233127-c6da-5499-a339-a980564c72af","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"LUNA 16","slug":"madrix-luna-16","model":"LUNA 16","model_number":"LUNA 16","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"48.26","breadth_cm":"7.6","height_cm":"8.8","weight_kg":"2 kg (4.41 lbs)","excel_sheet":"Sheet3","excel_row":221,"excel_sno":"5"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"48.26","breadth_cm":"7.6","height_cm":"8.8","weight_kg":"2 kg (4.41 lbs)","excel_sheet":"Sheet3","excel_row":221,"excel_sno":"5"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/luna","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/luna","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '28233127-c6da-5499-a339-a980564c72af',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '218abaf4604d5786a83a132c',
  $json${"_id":"218abaf4604d5786a83a132c","id":"669fe533-873a-5781-9f5c-a7dc01726cfd","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"USB ONE","slug":"madrix-usb-one","model":"USB ONE","model_number":"USB ONE","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"16.67","breadth_cm":"7.62","height_cm":"1.92","weight_kg":"105 gm","excel_sheet":"Sheet3","excel_row":222,"excel_sno":"6"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"16.67","breadth_cm":"7.62","height_cm":"1.92","weight_kg":"105 gm","excel_sheet":"Sheet3","excel_row":222,"excel_sno":"6"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '669fe533-873a-5781-9f5c-a7dc01726cfd',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'cf096f180e7d5f4bb9856f5d',
  $json${"_id":"cf096f180e7d5f4bb9856f5d","id":"1b328d3f-3972-5e92-b528-b42640b46126","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"POWER CORDS","slug":"madrix-power-cords","model":"POWER CORDS","model_number":"POWER CORDS","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Lot","proposed_qty":"1","length_cm":"Cable length varies","weight_kg":"27 gm","excel_sheet":"Sheet3","excel_row":223,"excel_sno":"7"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Lot","proposed_qty":"1","length_cm":"Cable length varies","weight_kg":"27 gm","excel_sheet":"Sheet3","excel_row":223,"excel_sno":"7"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '1b328d3f-3972-5e92-b528-b42640b46126',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'b13260b795895b88b89433b4',
  $json${"_id":"b13260b795895b88b89433b4","id":"568d18cd-f013-5a67-9436-2c715968d71b","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"CAT 5 CABLE 2MTR","slug":"madrix-cat-5-cable-2mtr","model":"CAT 5 CABLE 2MTR","model_number":"CAT 5 CABLE 2MTR","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"10","length_cm":"200 (cable length)","excel_sheet":"Sheet3","excel_row":224,"excel_sno":"8"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"10","length_cm":"200 (cable length)","excel_sheet":"Sheet3","excel_row":224,"excel_sno":"8"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '568d18cd-f013-5a67-9436-2c715968d71b',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '5e0a8f749bff5414b6571fc5',
  $json${"_id":"5e0a8f749bff5414b6571fc5","id":"7c52a5d5-abe9-5b32-a60d-cc8d246598d6","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"DMX CABLE 5 MTR","slug":"madrix-dmx-cable-5-mtr","model":"DMX CABLE 5 MTR","model_number":"DMX CABLE 5 MTR","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"10","length_cm":"500 (cable length)","excel_sheet":"Sheet3","excel_row":225,"excel_sno":"9"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"10","length_cm":"500 (cable length)","excel_sheet":"Sheet3","excel_row":225,"excel_sno":"9"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '7c52a5d5-abe9-5b32-a60d-cc8d246598d6',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '83ed6f9389e55df397a57835',
  $json${"_id":"83ed6f9389e55df397a57835","id":"f26d0d85-2365-5bbb-af6d-8138e6d162ab","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"AURA","slug":"madrix-aura","model":"AURA","model_number":"AURA","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"113.3","breadth_cm":"156.8","height_cm":"150.6","weight_kg":"148 g","excel_sheet":"Sheet3","excel_row":226,"excel_sno":"10"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"113.3","breadth_cm":"156.8","height_cm":"150.6","weight_kg":"148 g","excel_sheet":"Sheet3","excel_row":226,"excel_sno":"10"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/aura","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/aura","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  'f26d0d85-2365-5bbb-af6d-8138e6d162ab',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  '0f07c068fbcc5eefa8c47210',
  $json${"_id":"0f07c068fbcc5eefa8c47210","id":"71817898-c8c4-5a47-9eab-cd9d14df93ff","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"AURION","slug":"madrix-aurion","model":"AURION","model_number":"AURION","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"9 cm","breadth_cm":"7 cm","height_cm":"4.6 cm","excel_sheet":"Sheet3","excel_row":227,"excel_sno":"11"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"9 cm","breadth_cm":"7 cm","height_cm":"4.6 cm","excel_sheet":"Sheet3","excel_row":227,"excel_sno":"11"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":"https://www.madrix.com/products/orion","image_url":null,"image_media_id":null,"source_url":"https://www.madrix.com/products/orion","last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  '71817898-c8c4-5a47-9eab-cd9d14df93ff',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

INSERT INTO c_products (doc_id, body, pub_id, updated_at) VALUES (
  'd535e58b093654c4b6cd2ef8',
  $json${"_id":"d535e58b093654c4b6cd2ef8","id":"fdeb2bac-6a55-56d4-b55b-522443521e99","brand":"MADRIX","brand_id":"2d5113ee-60d3-5459-a227-6125bbf63c7a","name":"MADRIX ACCESSORIES","slug":"madrix-madrix-accessories","model":"MADRIX ACCESSORIES","model_number":"MADRIX ACCESSORIES","sku":null,"category":"Lighting Control","category_id":"d3329791-e198-5e4d-997f-ff5a02add3f0","sub_category":"LIGHTING","product_family":"LIGHTING","product_series":null,"series":"Lighting Control","unit_price":null,"msrp":null,"dealer_price":null,"distributor_price":null,"price_status":"pending","price_required":true,"short_description":"Lighting · Lighting Control","long_description":null,"technical_specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":228,"excel_sno":"12"},"specifications":{"key_category":"LIGHTING","product_category":"Lighting Control","unit":"Nos","proposed_qty":"1","length_cm":"Not verified","breadth_cm":"Not verified","height_cm":"Not verified","excel_sheet":"Sheet3","excel_row":228,"excel_sno":"12"},"features":[],"product_images":[],"gallery":[],"downloads":[],"accessories":[],"compatible_products":[],"related_products":[],"warranty":null,"country_of_origin":null,"official_url":null,"image_url":null,"image_media_id":null,"source_url":null,"last_verified_at":null,"stock_quantity":0,"warehouse_location":null,"status":"active","catalog_source":"Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx (Sheet3)","migration_batch":"palm_delhi_2027_sheet3_reset_20261204","created_at":"2026-12-04T00:00:00+00:00","updated_at":"2026-12-04T00:00:00+00:00"}$json$::jsonb || jsonb_build_object(
    'brand_id', (SELECT body->>'id' FROM c_brands WHERE body->>'name' = 'MADRIX' LIMIT 1),
    'category_id', (SELECT body->>'id' FROM c_product_categories WHERE body->>'name' = 'Lighting Control' LIMIT 1)
  ),
  'fdeb2bac-6a55-56d4-b55b-522443521e99',
  now()
)
ON CONFLICT (doc_id) DO UPDATE SET
  body = EXCLUDED.body,
  pub_id = EXCLUDED.pub_id,
  updated_at = now();

-- Ensure pgschema.py catalog indexes + constraints exist (for ON CONFLICT ON CONSTRAINT)
DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_id ON c_brands ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_brands_id not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_brands_id' AND conrelid = 'c_brands'::regclass
    ) THEN
        ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE USING INDEX ux_c_brands_id;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_brands_id not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_brands_name not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_brands_name' AND conrelid = 'c_brands'::regclass
    ) THEN
        ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_brands_name not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_categories_id ON c_product_categories ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_categories_id not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_product_categories_id' AND conrelid = 'c_product_categories'::regclass
    ) THEN
        ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_id UNIQUE USING INDEX ux_c_product_categories_id;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_product_categories_id not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_product_categories_name ON c_product_categories ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_product_categories_name not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_product_categories_name' AND conrelid = 'c_product_categories'::regclass
    ) THEN
        ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_name UNIQUE USING INDEX ux_c_product_categories_name;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_product_categories_name not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    CREATE UNIQUE INDEX IF NOT EXISTS ux_c_products_id ON c_products ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
EXCEPTION WHEN others THEN
    RAISE WARNING 'index ux_c_products_id not created: %', SQLERRM;
END
$crm$;

DO $crm$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'ux_c_products_id' AND conrelid = 'c_products'::regclass
    ) THEN
        ALTER TABLE c_products ADD CONSTRAINT ux_c_products_id UNIQUE USING INDEX ux_c_products_id;
    END IF;
EXCEPTION WHEN others THEN
    RAISE WARNING 'constraint ux_c_products_id not created: %', SQLERRM;
END
$crm$;

CREATE INDEX IF NOT EXISTS ix_c_products_brand_id ON c_products ((body #>> '{brand_id}'));
CREATE INDEX IF NOT EXISTS ix_c_products_category_id ON c_products ((body #>> '{category_id}'));
CREATE INDEX IF NOT EXISTS ix_c_products_status ON c_products ((body #>> '{status}'));
CREATE INDEX IF NOT EXISTS ix_c_products_name ON c_products ((body #>> '{name}'));

-- Final in-transaction assertion: exact counts & zero orphans
DO $$
DECLARE
    v_brands int;
    v_products int;
    v_orphans int;
BEGIN
    SELECT count(*) INTO v_brands FROM c_brands WHERE body->>'status' = 'active' AND (body->>'approved')::boolean = true;
    SELECT count(*) INTO v_products FROM c_products WHERE body->>'status' = 'active';
    SELECT count(*) INTO v_orphans FROM c_products p WHERE NOT EXISTS (SELECT 1 FROM c_brands b WHERE b.body->>'id' = p.body->>'brand_id');
    IF v_brands <> 15 THEN
        RAISE EXCEPTION 'VALIDATION FAILED: expected 15 active brands, found %', v_brands;
    END IF;
    IF v_products <> 214 THEN
        RAISE EXCEPTION 'VALIDATION FAILED: expected 214 active products, found %', v_products;
    END IF;
    IF v_orphans <> 0 THEN
        RAISE EXCEPTION 'VALIDATION FAILED: found % orphaned products without brand_id match', v_orphans;
    END IF;
    RAISE NOTICE 'VALIDATION PASSED: % active brands, % active products, 0 orphaned brand refs.', v_brands, v_products;
END
$$;

COMMIT;

-- ===========================================================================
-- Post-Migration Validation Queries (Section 7 checks)
-- ===========================================================================

-- 1. Active brand count & exact list (must be 15 Excel brands, 0 non-Excel)
SELECT count(*) AS active_brand_count
  FROM c_brands
 WHERE body->>'status' = 'active'
   AND (body->>'approved')::boolean = true;

SELECT body->>'name' AS brand_name,
       body->>'brand_category' AS brand_category,
       body->>'official_website' AS official_website,
       body->>'id' AS brand_id
  FROM c_brands
 ORDER BY body->>'name';

-- 2. Verify zero non-Excel brands remain in c_brands
SELECT count(*) AS non_excel_brands_remaining
  FROM c_brands
 WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';

-- 3. Active product count & brand-wise breakdown (must be 214 unique products)
SELECT count(*) AS active_product_count
  FROM c_products
 WHERE body->>'status' = 'active';

SELECT b.body->>'name' AS brand_name,
       count(p.doc_id) AS product_count
  FROM c_brands b
  LEFT JOIN c_products p
    ON p.body->>'brand_id' = b.body->>'id'
 GROUP BY b.body->>'name'
 ORDER BY b.body->>'name';

-- 4. Verify zero non-Excel products and zero orphaned brand_id references
SELECT count(*) AS non_excel_products_remaining
  FROM c_products
 WHERE COALESCE(body->>'migration_batch', '') <> 'palm_delhi_2027_sheet3_reset_20261204';

SELECT count(*) AS orphaned_product_brand_refs
  FROM c_products p
 WHERE NOT EXISTS (
     SELECT 1 FROM c_brands b WHERE b.body->>'id' = p.body->>'brand_id'
 );

SELECT count(*) AS orphaned_product_category_refs
  FROM c_products p
 WHERE (p.body->>'category_id') IS NOT NULL
   AND NOT EXISTS (
       SELECT 1 FROM c_product_categories c WHERE c.body->>'id' = p.body->>'category_id'
   );

-- 5. Historical transaction integrity check (archived legacy catalog vs intact docs)
SELECT
    (SELECT count(*) FROM c_legacy_brands_archive WHERE migration_batch = 'palm_delhi_2027_sheet3_reset_20261204') AS archived_legacy_brands,
    (SELECT count(*) FROM c_legacy_products_archive WHERE migration_batch = 'palm_delhi_2027_sheet3_reset_20261204') AS archived_legacy_products,
    (SELECT count(*) FROM c_quotations) AS quotations_intact,
    (SELECT count(*) FROM c_boqs) AS boqs_intact,
    (SELECT count(*) FROM c_purchase_orders) AS purchase_orders_intact,
    (SELECT count(*) FROM c_invoices) AS invoices_intact;

-- 6. Verify brand-wise product search & quotation selection query paths
SELECT p.body->>'id' AS product_id,
       p.body->>'brand' AS brand,
       p.body->>'model_number' AS model,
       p.body->>'category' AS category,
       p.body->>'price_status' AS price_status
  FROM c_products p
 WHERE p.body->>'status' <> 'archived'
   AND p.body->>'brand' = 'L-ACOUSTICS'
 ORDER BY p.body->>'name'
 LIMIT 10;

-- 7. Audit users whose allowed_brands restrict them to old brand names
SELECT body->>'name' AS user_name,
       body->>'email' AS email,
       body->'allowed_brands' AS allowed_brands
  FROM c_users
 WHERE jsonb_array_length(COALESCE(body->'allowed_brands', '[]'::jsonb)) > 0;
