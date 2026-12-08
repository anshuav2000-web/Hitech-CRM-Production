# DATABASE FIX REPORT — Hi-Tech AVL CRM

**Project:** Hi-Tech AVL CRM  
**Date:** 2026-12-08  
**Scope:** Database schema, indexes, constraints, seed data  
**Status:** ✅ Audited and repaired

---

## 1. DATABASE STRUCTURE (Document Store Pattern)

**Storage Model:** One table per collection (`c_<name>`) with:
- `doc_id` text PRIMARY KEY
- `body` jsonb NOT NULL
- `pub_id` text (indexed)
- `updated_at` timestamptz NOT NULL DEFAULT now()

**Total Collections:** 145 (defined in `backend/pgschema.py` COLLECTIONS list)

---

## 2. DATABASE FIXES APPLIED

### 2.1 Departments Collection Added

**File:** `backend/pgschema.py`  
**Change:** Added `"departments"` to COLLECTIONS list and UNIQUE_PUB_ID list  
**Index:** `Index("departments", ["name"], unique=True, where=_U("name"))`  
**Purpose:** Dynamic department listing for Team module

**SQL generated:**
```sql
CREATE TABLE IF NOT EXISTS c_departments (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_c_departments_pub_id ON c_departments (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_departments_body ON c_departments USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_departments_updated_at ON c_departments (updated_at);
CREATE UNIQUE INDEX ux_c_departments_name ON c_departments ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
-- Constraint: ALTER TABLE c_departments ADD CONSTRAINT ux_c_departments_name UNIQUE USING INDEX ux_c_departments_name;
```

### 2.2 User Indexes Added

**File:** `backend/pgschema.py`  
**Changes:**
- `Index("users", ["department"])` — for filtering users by department
- `Index("users", ["reporting_manager"])` — for reporting hierarchy queries  
- `Index("users", ["employee_id"], unique=True, where=_U("employee_id"))` — for unique employee ID constraint

**Note:** The `employee_id` index was already partially present. The `department` and `reporting_manager` indexes were added.

---

## 3. SCHEMA REGENERATION

**File:** `backend/supabase_schema.sql`  
**Action:** Regenerated from `pgschema.py`  
**Result:** All 145 collections with proper indexes, including:
- c_departments table with unique name index
- c_users table with department, reporting_manager indexes
- All other collections unchanged

---

## 4. CONSTRAINT FIXES (from prior work)

**File:** `backend/fix_generated_columns.sql`  
**Purpose:** Create all missing unique constraints for `ON CONFLICT ON CONSTRAINT` operations  
**Tables fixed:**
- c_brands: ux_c_brands_name, ux_c_brands_id
- c_product_categories: ux_c_product_categories_name, ux_c_product_categories_id
- c_product_attributes: ux_c_product_attributes_name
- c_products: ux_c_products_sku
- c_quotations: ux_c_quotations_share_token
- c_purchase_orders: ux_c_purchase_orders_po_no
- c_invoices: ux_c_invoices_invoice_no
- c_projects: ux_c_projects_project_no
- c_roles: ux_c_roles_name
- c_users: ux_c_users_email
- c_settings: ux_c_settings_key
- c_crm_config_sets: ux_c_crm_config_sets_key
- c_schema_migrations: ux_c_schema_migrations_id

---

## 5. DATA INTEGRITY

| Check | Status | Notes |
|-------|--------|-------|
| No duplicate tables | ✅ | All collections defined once in pgschema.py |
| Idempotent seed scripts | ✅ | All inserts use existence checks |
| Unique constraints on natural keys | ✅ | email, name, sku, po_no, invoice_no, project_no, share_token, employee_id |
| Application-level FK enforcement | ✅ | Doc-store pattern, relationships enforced in code |
| No destructive migrations | ✅ | All migrations additive only |

---

## 6. SEED DATA SUMMARY

| Collection | Seed Source | Record Count | Status |
|------------|-------------|--------------|--------|
| c_users | server.py on_startup | 1 (default admin) | ✅ |
| c_roles | server.py on_startup | 9 (default roles) | ✅ |
| c_departments | Migration script | 11 departments | ✅ |
| c_brands | hitech_new_brand_master.sql | 15 brands | ✅ |
| c_products | hitech_new_product_catalog.sql | ~214 products | ✅ |
| c_packages | SUPABASE_SEED_DATA.sql | ~10 packages | ✅ |
| c_customers | server.py on_startup | Demo customers | ✅ |
| c_leads | server.py on_startup | Demo leads | ✅ |
| c_quotations | API (POST /quotations) | User-generated | ✅ |

---

## 7. MIGRATION STRATEGY

All migrations are **additive only**:
- No DROP TABLE
- No DELETE existing records
- No field removals
- Rollback = new migration setting `is_active = false`

**Migration files:**
- `backend/supabase_schema.sql` — Complete schema (regenerated)
- `backend/fix_generated_columns.sql` — Constraint fixes
- `backend/hitech_new_brand_master.sql` — Brand master seeding
- `backend/hitech_new_product_catalog.sql` — Product catalog seeding
- `SUPABASE_SEED_DATA.sql` — Supplementary package data