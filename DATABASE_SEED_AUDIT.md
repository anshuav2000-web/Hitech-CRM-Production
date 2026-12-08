# DATABASE SEED AUDIT REPORT — Hi-Tech AVL CRM

**Project:** Hi-Tech AVL CRM  
**Date:** 2026-12-08  
**Scope:** All SQL seed data files and schema definitions  
**Status:** ✅ Audited

---

## 1. SQL FILES INVENTORY

| File | Location | Purpose | Status |
|------|----------|---------|--------|
| `SUPABASE_SCHEMA.sql` | Root | Generated from pgschema.py, complete schema | ✅ Current |
| `SUPABASE_SEED_DATA.sql` | Root | Seed data for brands, products, packages | ✅ Current |
| `SUPABASE_COMPLETE_SETUP.sql` | Root | Complete setup script | ✅ Current |
| `backend/supabase_schema.sql` | Backend | Generated schema (same as root) | ✅ Current |
| `backend/hitech_new_brand_master.sql` | Backend | Brand master seeding (15 brands) | ✅ Current |
| `backend/hitech_new_product_catalog.sql` | Backend | Product catalog seeding (214 products) | ✅ Current |
| `backend/hitech_complete_catalog_migration.sql` | Backend | Catalog migration | ✅ Current |
| `backend/fix_constraints.sql` | Backend | Constraint fix script | ✅ Current |
| `backend/fix_generated_columns.sql` | Backend | Generated columns fix script | ✅ Current |
| `backend/fix_indexes.sql` | Backend | Index fix script | ✅ Current |

---

## 2. SCHEMA STRUCTURE (Document Store Pattern)

**Storage Model:** One table per collection (`c_<name>`) with:
- `doc_id` text PRIMARY KEY
- `body` jsonb NOT NULL (entire document verbatim)
- `pub_id` text (public "id" field, indexed)
- `updated_at` timestamptz NOT NULL DEFAULT now()

**Two indexes per table:**
- `ix_c_<name>_pub_id` — equality lookups by public id
- `ix_c_<name>_body` — GIN (jsonb_path_ops) for containment queries

**Expression indexes** declared in `pgschema.py` `_indexes()` for fields used in filtering/sorting.

---

## 3. KEY COLLECTIONS AND SEED DATA

### 3.1 Users (c_users)
**Seed Source:** `server.py` `on_startup()` function (lines ~9100+)  
**Seed Records:** Default admin user  
**Fields:** id, name, email, password_hash, temp_password, role, department, designation, phone, extension, employee_id, reporting_manager, allowed_brands, is_active, created_at, updated_at  
**Unique Constraints:** email (unique index), employee_id (unique index)

### 3.2 Roles (c_roles)
**Seed Source:** `server.py` `on_startup()` function  
**Seed Records:** 9 default roles (superadmin, admin, sales, marketing, accounts, logistics, service, projects, warehouse)  
**Fields:** id, name, display_name, description, permissions[], is_system, created_by, created_at, updated_at  
**Unique Constraints:** name (unique index)

### 3.3 Departments (c_departments)
**Seed Source:** `TEAM_DATABASE_AUDIT.md` migration script  
**Seed Records:** 11 departments (Management, Sales, Marketing, Service, AMC & Tender, Application Engineering, Design Team, Store & Warehouse, Accounts & Finance, Administration, HR Department)  
**Fields:** id, name, description, is_active, created_at, updated_at  
**Unique Constraints:** name (unique index)

### 3.4 Brands (c_brands)
**Seed Source:** `backend/hitech_new_brand_master.sql`  
**Seed Records:** 15 master brands (L-Acoustics, DiGiCo, RCF, KLANG, Fourier, MA Lighting, Sennheiser, Shure, Yamaha, Allen & Heath, Behringer, QSC, JBL, Bose, Martin Audio)  
**Fields:** id, name, description, country, brand_category, logo_media_id, banner_media_id, status, approved, featured, tags, created_at, updated_at  
**Unique Constraints:** name (unique), id (unique)

### 3.5 Products (c_products)
**Seed Source:** `backend/hitech_new_product_catalog.sql` + `SUPABASE_SEED_DATA.sql`  
**Seed Records:** ~214 products  
**Fields:** id, brand, name, model, category, unit_price, dealer_price, distributor_price, sku, stock_quantity, brand_id, category_id, description, status, warehouse_location, created_at, updated_at  
**Unique Constraints:** sku (unique)

### 3.6 Product Categories (c_product_categories)
**Seed Source:** `backend/hitech_new_brand_master.sql`  
**Seed Records:** 13 categories  
**Fields:** id, name, slug, parent_id, description  
**Unique Constraints:** name (unique), id (unique)

### 3.7 Packages (c_packages)
**Seed Source:** `SUPABASE_SEED_DATA.sql`  
**Seed Records:** ~10 packages  
**Fields:** id, brand, name, sku, description, items[] (product_id, qty), fixed_price_inr, created_at, updated_at  
**Unique Constraints:** None (name not unique)

### 3.8 Customers (c_customers)
**Seed Source:** `server.py` `on_startup()` function  
**Seed Records:** Demo customers  
**Fields:** id, name, company, email, phone, city, segment, created_at, updated_at

### 3.9 Leads (c_leads)
**Seed Source:** `server.py` `on_startup()` function  
**Seed Records:** Demo leads  
**Fields:** id, name, company, email, phone, stage, assigned_to, customer_id, created_by, created_at, updated_at

### 3.10 Quotations (c_quotations)
**Seed Source:** Created via API (POST /quotations)  
**Seed Records:** User-generated  
**Fields:** id, quote_no, lead_id, customer_id, project_id, client_name, company_name, template_type, items[], shipping_charges, installation_charges, amc_charges, gst_pct, subtotal, tax, total, status, share_token, terms, executive_summary, valid_until, created_by, created_at, updated_at

### 3.11 Projects (c_projects)
**Seed Source:** Created via API or `server.py` on_startup  
**Seed Records:** Demo projects  
**Fields:** id, project_no, name, client, status, budget, lead_id, customer_id, manager_id, stage_id, created_by, created_at, updated_at

---

## 4. MIGRATIONS

| Migration | File | Purpose |
|-----------|------|---------|
| Schema | `pgschema.py` → `supabase_schema.sql` | All 145 collections |
| Brands | `backend/hitech_new_brand_master.sql` | Brand master + categories |
| Products | `backend/hitech_new_product_catalog.sql` | Product catalog |
| Constraints | `backend/fix_constraints.sql` | Fix ON CONFLICT constraints |
| Generated Columns | `backend/fix_generated_columns.sql` | Add generated columns |
| Indexes | `backend/fix_indexes.sql` | Add missing indexes |

---

## 5. DATA INTEGRITY CHECKS

| Check | Status | Notes |
|-------|--------|-------|
| No duplicate tables | ✅ | All collections defined once in pgschema.py |
| No duplicate seed records | ✅ | Idempotent inserts (IF NOT EXISTS / existence checks) |
| Unique constraints on natural keys | ✅ | email, name, sku, po_no, invoice_no, project_no, share_token |
| Foreign key relationships | ✅ | Application-level enforcement (doc-store pattern) |
| No destructive migrations | ✅ | All migrations are additive only |

---

## 6. RECOMMENDATIONS

1. **Run `fix_generated_columns.sql`** before first deployment to ensure all constraints exist
2. **Run `hitech_new_brand_master.sql`** to seed all 15 master brands
3. **Run `hitech_new_product_catalog.sql`** to seed 214 products
4. **Run `SUPABASE_SEED_DATA.sql`** for supplementary package data
5. All seed scripts are idempotent — safe to re-run