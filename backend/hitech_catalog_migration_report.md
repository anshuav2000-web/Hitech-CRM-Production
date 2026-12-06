# Hi-Tech AVL CRM — Catalog Reset & Brand Replacement Report

**Migration Batch:** `palm_delhi_2027_sheet3_reset_20261204`  
**Authoritative Source:** `Palm Delhi 2027 - updated list of proposed products-2 image 2 2 (1).xlsx` (active visible tab `Sheet3`)

---

## 1. Executive Summary

This migration replaces the legacy Brand Master, Product Categories, and Product Catalog in the Hi-Tech AVL CRM PostgreSQL database (`c_brands`, `c_product_categories`, `c_products`) exclusively with the brands and products from the uploaded Excel workbook, while preserving all historical quotations, BOQs, purchase orders, invoices, shipments, packages, and inventory records.

### Generated SQL Deliverables (`backend/`)
1. [hitech_old_catalog_cleanup.sql](hitech_old_catalog_cleanup.sql) — Archives all existing brands, categories, and products into `c_legacy_*_archive`, backfills line-item snapshots on dependent documents, flags retired inventory rows as `orphaned = true`, verifies archive completeness, and removes legacy rows from `c_products`, `c_product_categories`, and `c_brands` without `TRUNCATE` or `CASCADE`.
2. [hitech_new_brand_master.sql](hitech_new_brand_master.sql) — Upserts the **15 Excel-sourced brands** (`status='active'`, `approved=true`) and **13 Excel product categories** into `c_brands` and `c_product_categories`.
3. [hitech_new_product_catalog.sql](hitech_new_product_catalog.sql) — Upserts all **214 unique Excel-sourced products** into `c_products`, dynamically linked to `c_brands` (`brand_id`) and `c_product_categories` (`category_id`).
4. [hitech_complete_catalog_migration.sql](hitech_complete_catalog_migration.sql) — Single atomic transaction combining cleanup, brand master, product catalog, index creation, count assertions, and post-migration validation queries.

---

## 2. Excel Workbook Audit (All 13 Sheets)

| Sheet Name | Visibility | Role in Workbook |
|---|---|---|
| `Sheet3` | **Visible (`activeTab=4`)** | **Authoritative active product catalog** (15 brands, 215 rows -> 214 unique products, with `Key Category`, `Product Category`, dimensions, weight, remarks, and manufacturer URLs) |
| `Last Discussion 21st Nov ` | Visible | Earlier working draft (220 rows; includes `LENOVO` tablet, 4 unbranded rows, and older rough notes superseded by `Sheet3`) |
| `Final list 6th May` | Hidden | Earlier May draft (19 brands; included `AUDIO PRESS BOX`, `K&M`, `ZACTRACK`, `LENOVO`) |
| `08-04-2026 Nirdosh sir` | Hidden | Earlier April draft |
| `PALM EXPO 2026` | Hidden | Earlier Palm Expo 2026 draft |
| `SUMMARY`, `Sheet2`, `DIGICO SETUP`, `Sheet1`, `Hi-Tech Team`, `FLIGHT TICKETS`, `HOTEL`, `Sahara Star` | Hidden | Event logistics, setup notes, team/travel/hotel sheets |

---

## 3. New Brand Master (`Sheet3` — 15 Brands)

| # | Exact Brand Name | Key Category | Product Categories | Products |
|---|---|---|---|---:|
| 1 | `L-ACOUSTICS` | Audio | — | 27 |
| 2 | `DIGICO` | Audio | Digital Mixers | 12 |
| 3 | `FOURIER AUDIO` | Audio | — | 1 |
| 4 | `KLANG` | Audio | — | 1 |
| 5 | `LUMINEX` | Audio | — | 7 |
| 6 | `TT+ Audio` | Audio | Live & Touring | 5 |
| 7 | `RCF` | Audio | Live & Portable, BMS, BMS (Subwoofers), BMS (Amplifiers) | 31 |
| 8 | `RADIAL` | Audio | DI \| Pre-Amps\| Interfaces & Accessories | 20 |
| 9 | `SOUND DEVICES` | Audio | Microphones & Headsets | 28 |
| 10 | `DPA` | Audio | Microphones & Headsets | 32 |
| 11 | `JH Audio` | Audio | Headsets & In-Ear Monitoring | 4 |
| 12 | `Wisycom` | Audio | Microphones & In-Ear Monitoring | 5 |
| 13 | `MA LIGHTING` | Lighting | Lighting & Consoles | 17 |
| 14 | `BEAMZ` | Lighting | Rental Lighting Fixture Range | 12 |
| 15 | `MADRIX` | Lighting | Lighting Control | 12 |
| **Total** | **15 Brands** | | **13 Categories** | **214** |

---

## 4. Dependency & Relationship Safety

Based on `backend/pgschema.py` and `backend/server.py`:
- **Storage Model:** PostgreSQL JSONB collection tables (`c_<collection>` with `doc_id`, `pub_id`, `body`). No SQL `FOREIGN KEY` constraints exist; relationships are stored in JSONB (`brand_id`, `category_id`, `product_id`, `items[].product_id`).
- **Preserved Transaction Tables:** `c_quotations`, `c_boqs`, `c_purchase_orders`, `c_invoices`, `c_shipments`, `c_packages`, `c_inventory` are never deleted. Missing line-item product/brand snapshots are backfilled before deleting legacy `c_products` / `c_brands` rows.
- **Startup Seed Guard:** `c_schema_migrations` marks `m011_seed_catalog` and `m014`–`m018` as applied so `backend/migrations.py` does not re-seed the legacy 21/38-brand lists on restart. Note that `backend/server.py` (around line 8631) also checks for `"L-Acoustics"` and `"DiGiCo"` by mixed-case name at startup; disable or update that legacy startup loop if restarting against the uppercase Excel brand names (`L-ACOUSTICS`, `DIGICO`).

---

## 5. Data Hygiene Notes Flagged for Review

1. **Deduplicated RCF Row:** `RCF` `Sub 9019 AS` (row 73) and `SUB 9019-AS` (row 86) in `Sheet3` were merged into one product record (`215` rows -> `214` unique products), preserving both placements in `technical_specifications.also_listed_in`.
2. **Excel Source Typos Preserved Verbatim:**
   - `DIGICO` row 33: `MOD-DMI-KLANG+F32:F33` (contains spreadsheet cell reference `+F32:F33`).
   - `RADIAL` row 110: `ASTRAL ARX16 (A20 NEXUS)` paired with `https://www.radialeng.com/product/extc-sa` (likely `EXTC-SA` overwritten in Excel).
3. **Pricing & SKUs:** `Sheet3` provides `Model ` without `SKU` or `Unit Price`; `sku` is `NULL` and `unit_price` is `NULL` with `price_status = 'pending'`.
4. **Embedded Product Images:** `Sheet3` contains embedded images inside `xl/media/*`; SQL cannot extract binary images, so `image_media_id` / `image_url` remain `NULL` until uploaded via `/api/products/{id}/image`.
