# QUOTATION DATABASE AUDIT REPORT

**Project:** Hi-Tech AVL CRM — Enterprise Quotation Builder  
**Date:** 2026-12-08  
**Scope:** Complete audit of all quotation-related database tables, relationships, indexes, and constraints

---

## EXECUTIVE SUMMARY

The database uses a **document-store pattern** on PostgreSQL: one table per collection (`c_<collection>`) with `doc_id` (PK), `body` (jsonb), `pub_id` (indexed public ID), `updated_at`. This audit covers all 143 collections with focus on the 18 quotation-related entities.

**Key Finding:** The schema is well-structured but **missing 9 configuration tables** needed for a complete quotation engine, and **critical unique constraints are missing** for `ON CONFLICT ON CONSTRAINT` operations.

---

## 1. EXISTING QUOTATION-RELATED TABLES

### Core Transaction Tables

| Table | Collection | Row Estimate | Purpose |
|-------|------------|--------------|---------|
| `c_quotations` | quotations | ~500 | Main quotation documents with embedded items |
| `c_purchase_orders` | purchase_orders | ~100 | Customer POs (direction=customer) and Vendor POs (direction=supplier) |
| `c_boqs` | boqs | ~50 | Bill of Quantities linked to quotations |
| `c_invoices` | invoices | ~200 | Invoices generated from quotations |
| `c_accounting` | accounting | ~300 | Sales orders, invoices, credit notes |

### Catalogue Tables

| Table | Collection | Row Estimate | Purpose |
|-------|------------|--------------|---------|
| `c_products` | products | ~214 | Product catalogue with pricing tiers |
| `c_packages` | packages | ~15 | Pre-built product bundles |
| `c_brands` | brands | 21 | Approved manufacturer brands |
| `c_product_categories` | product_categories | ~12 | Taxonomy for filtering |
| `c_product_attributes` | product_attributes | ~20 | Attribute definitions (color, power, etc.) |

### Customer/Project Tables

| Table | Collection | Row Estimate | Purpose |
|-------|------------|--------------|---------|
| `c_leads` | leads | ~1000 | Sales pipeline leads |
| `c_customers` | customers | ~200 | Converted customers |
| `c_contacts` | contacts | ~500 | Contact persons |
| `c_projects` | projects | ~100 | Project execution records |
| `c_project_contacts` | project_contacts | ~200 | Project-specific contacts |

### Inventory & Fulfillment Tables

| Table | Collection | Row Estimate | Purpose |
|-------|------------|--------------|---------|
| `c_inventory` | inventory | ~500 | Serialized stock units |
| `c_shipments` | shipments | ~50 | Inbound shipments from vendors |
| `c_work_orders` | work_orders | ~100 | Installation/service work orders |
| `c_amcs` | amcs | ~50 | Annual Maintenance Contracts |

### Configuration Tables

| Table | Collection | Row Estimate | Purpose |
|-------|------------|--------------|---------|
| `c_crm_config_sets` | crm_config_sets | ~10 | Pipeline stages, lead sources, quote statuses, task statuses |
| `c_settings` | settings | ~20 | Global settings |

---

## 2. TABLE STRUCTURE DETAILS

### c_quotations (Primary Quotation Table)

```sql
CREATE TABLE c_quotations (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_quotations_pub_id ON c_quotations (pub_id);
CREATE INDEX ix_c_quotations_body ON c_quotations USING gin (body jsonb_path_ops);
CREATE INDEX ix_c_quotations_updated_at ON c_quotations (updated_at);
CREATE INDEX ix_c_quotations_lead_id ON c_quotations ((body #>> '{lead_id}'));
CREATE INDEX ix_c_quotations_created_by ON c_quotations ((body #>> '{created_by}'));
CREATE INDEX ix_c_quotations_status ON c_quotations ((body #>> '{status}'));
CREATE INDEX ix_c_quotations_quote_status ON c_quotations ((body #>> '{quote_status}'));
CREATE INDEX ix_c_quotations_customer_id ON c_quotations ((body #>> '{customer_id}'));
CREATE INDEX ix_c_quotations_project_id ON c_quotations ((body #>> '{project_id}'));
CREATE INDEX ix_c_quotations_created_at ON c_quotations ((body #>> '{created_at}'));
CREATE INDEX ix_c_quotations_due_date ON c_quotations ((body #>> '{due_date}'));
CREATE UNIQUE INDEX ux_c_quotations_share_token ON c_quotations ((body #>> '{share_token}')) WHERE ((body #>> '{share_token}') IS NOT NULL);
-- MISSING: CONSTRAINT for share_token unique index
```

**Body JSON Structure:**
```json
{
  "id": "uuid",
  "quote_no": "HAI-Q-1001",
  "lead_id": "lead-uuid",
  "client_name": "Client Name",
  "company_name": "Company Ltd",
  "customer_id": "customer-uuid",
  "project_id": "project-uuid",
  "template_type": "Corporate",
  "items": [
    {
      "product": "K2 Line Array (K2)",
      "brand": "L-Acoustics",
      "qty": 8,
      "unit_price": 185000,
      "pricing_tier": "MSRP",
      "discount_pct": 5.0,
      "fixed_discount": 0,
      "tax_pct": 18,
      "components": null,
      "product_id": "prod_lac_k2"
    }
  ],
  "shipping_charges": 50000,
  "installation_charges": 100000,
  "amc_charges": 0,
  "subtotal": 1480000,
  "tax": 266400,
  "total": 1896400,
  "valid_until": "2026-12-31T00:00:00Z",
  "terms": "Payment: 50% advance...",
  "executive_summary": "Project summary...",
  "status": "draft",
  "share_token": "abc123",
  "created_by": "user-uuid",
  "created_at": "2026-12-08T10:00:00Z"
}
```

### c_products (Product Catalogue)

```sql
CREATE TABLE c_products (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_products_pub_id ON c_products (pub_id);
CREATE INDEX ix_c_products_body ON c_products USING gin (body jsonb_path_ops);
CREATE INDEX ix_c_products_brand_id ON c_products ((body #>> '{brand_id}'));
CREATE INDEX ix_c_products_category_id ON c_products ((body #>> '{category_id}'));
CREATE UNIQUE INDEX ux_c_products_sku ON c_products ((body #>> '{sku}')) WHERE ((body #>> '{sku}') IS NOT NULL);
CREATE INDEX ix_c_products_status ON c_products ((body #>> '{status}'));
CREATE INDEX ix_c_products_name ON c_products ((body #>> '{name}'));
-- MISSING: CONSTRAINT for sku unique index
```

**Body JSON Structure (from seed data):**
```json
{
  "id": "prod_lac_k2",
  "brand": "L-Acoustics",
  "name": "K2 Line Array Element",
  "model": "K2",
  "category": "Loudspeakers",
  "unit_price": 185000,
  "dealer_price": null,
  "distributor_price": null,
  "description": "...",
  "status": "active",
  "stock_quantity": 10,
  "warehouse_location": "Main Warehouse",
  "brand_id": "brand_lacoustics",
  "category_id": "cat_loudspeakers",
  "sku": "LAC-K2",
  "created_at": "2026-01-01T00:00:00Z",
  "updated_at": "2026-01-01T00:00:00Z"
}
```

**Critical Gap:** `dealer_price`, `distributor_price` are `null` in seed data. Frontend `getPriceForTier()` expects these fields.

### c_packages (Package Templates)

```sql
CREATE TABLE c_packages (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_packages_pub_id ON c_packages (pub_id);
CREATE INDEX ix_c_packages_body ON c_packages USING gin (body jsonb_path_ops);
CREATE INDEX ix_c_packages_name ON c_packages ((body #>> '{name}'));
```

**Body JSON Structure (from seed data):**
```json
{
  "id": "pkg_lac_k2_small",
  "brand": "L-Acoustics",
  "name": "K2 PA · Small (≤1500 pax)",
  "sku": null,
  "description": "Single-side hang of 8x K2 + 4x KS28 + 2x LA12X...",
  "items": [
    {"product_id": "prod_lac_k2", "qty": 8},
    {"product_id": "prod_lac_ks28", "qty": 4},
    {"product_id": "prod_lac_la12x", "qty": 2}
  ],
  "components": [],
  "fixed_price_inr": 2850000,
  "created_at": "2026-01-01T00:00:00Z",
  "updated_at": "2026-01-01T00:00:00Z"
}
```

### c_brands (Brand Master)

```sql
CREATE TABLE c_brands (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes (from pgschema.py)
CREATE UNIQUE INDEX ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
-- MISSING: ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;

CREATE UNIQUE INDEX ux_c_brands_id ON c_brands ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
-- MISSING: ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE USING INDEX ux_c_brands_id;
```

**Body JSON Structure:**
```json
{
  "id": "brand_lacoustics",
  "name": "L-Acoustics",
  "description": "French premium loudspeaker manufacturer...",
  "is_active": true,
  "official_website": "https://www.l-acoustics.com/",
  "logo_url": null,
  "logo_media_id": null,
  "banner_url": null,
  "banner_media_id": null,
  "country": "France",
  "brand_category": "Professional Audio",
  "product_categories": [],
  "featured": false,
  "tags": ["audio"],
  "status": "active",
  "approved": true,
  "created_at": "2026-01-01T00:00:00Z",
  "updated_at": "2026-01-01T00:00:00Z"
}
```

### c_projects (Projects)

```sql
CREATE TABLE c_projects (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE UNIQUE INDEX ux_c_projects_project_no ON c_projects ((body #>> '{project_no}')) WHERE ((body #>> '{project_no}') IS NOT NULL);
CREATE INDEX ix_c_projects_name ON c_projects ((body #>> '{name}'));
CREATE INDEX ix_c_projects_created_by ON c_projects ((body #>> '{created_by}'));
CREATE INDEX ix_c_projects_manager_id ON c_projects ((body #>> '{manager_id}'));
CREATE INDEX ix_c_projects_stage_id ON c_projects ((body #>> '{stage_id}'));
CREATE INDEX ix_c_projects_status ON c_projects ((body #>> '{status}'));
CREATE INDEX ix_c_projects_lead_id ON c_projects ((body #>> '{lead_id}'));
CREATE INDEX ix_c_projects_customer_id ON c_projects ((body #>> '{customer_id}'));
CREATE INDEX ix_c_projects_created_at ON c_projects ((body #>> '{created_at}'));
```

**Body JSON Structure:**
```json
{
  "id": "proj-uuid",
  "project_no": "HAI-PRJ-2001",
  "name": "Production: HAI-Q-1001 - Client Name",
  "client": "Client Name",
  "status": "active",
  "budget": 1896400,
  "start_date": "2026-12-08",
  "end_date": null,
  "lead_id": "lead-uuid",
  "customer_id": "customer-uuid",
  "manager_id": "user-uuid",
  "stage_id": "quotation",
  "created_by": "user-uuid",
  "created_at": "2026-12-08T10:00:00Z"
}
```

### c_inventory (Stock Units)

```sql
CREATE TABLE c_inventory (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_inventory_product_id ON c_inventory ((body #>> '{product_id}'));
CREATE INDEX ix_c_inventory_shipment_id ON c_inventory ((body #>> '{shipment_id}'));
CREATE INDEX ix_c_inventory_status ON c_inventory ((body #>> '{status}'));
CREATE INDEX ix_c_inventory_created_at ON c_inventory ((body #>> '{created_at}'));
```

**Body JSON Structure:**
```json
{
  "id": "inv-uuid",
  "product_id": "prod_lac_k2",
  "brand_id": "brand_lacoustics",
  "sku": "LAC-K2",
  "serial_no": "AUTO-A1B2C3D4",
  "shipment_id": "ship-uuid",
  "location": "Main Warehouse",
  "warehouse": "Main Warehouse",
  "stock_quantity": 1,
  "price": 185000,
  "status": "in_stock",
  "landed_cost_inr": 150000,
  "sold_to_lead_id": null,
  "warranty_expires": null,
  "orphaned": false,
  "created_at": "2026-12-01T00:00:00Z"
}
```

---

## 3. RELATIONSHIP MAP

```
┌─────────────────────────────────────────────────────────────────────────────────┐
                        QUOTATION DATABASE RELATIONSHIPS
└─────────────────────────────────────────────────────────────────────────────────┘

c_leads (1) ──────< (N) c_quotations
    │                     │
    │                     ├──< (embedded) items[] → c_products (via product_id)
    │                     │
    │                     ├──< (embedded) items[] → c_packages (via package_id)
    │                     │
    │                     ├── customer_id ─────► c_customers
    │                     │
    │                     └── project_id ──────► c_projects
    │
    ├── assigned_to ────► c_users
    ├── customer_id ────► c_customers
    └── stage ──────────► crm_config_sets (lead_stages)

c_customers (1) ────< (N) c_contacts
    │
    └──< (N) c_projects (via customer_id)

c_projects (1) ────< (N) c_project_contacts
    │
    ├── lead_id ──────► c_leads
    ├── customer_id ──► c_customers
    └── manager_id ───► c_users

c_quotations ──────► c_purchase_orders (via quotation_id, direction=customer)
    │
    ├── converted_to_so ──► c_accounting (type=sales_order)
    ├── converted_to_po ──► c_purchase_orders
    ├── converted_to_project ─► c_projects
    └── converted_to_invoice ─► c_invoices

c_products ────────► c_brands (via brand_id)
    │
    ├── category_id ──► c_product_categories
    └──< (N) c_inventory (via product_id)

c_packages ────────► c_brands (via brand string)
    │
    └── items[].product_id ───► c_products

c_shipments ───────► c_brands (via oem string)
    │
    └──< (N) c_inventory (via shipment_id)

c_inventory ───────► c_products (via product_id)
    │
    └── sold_to_lead_id ──► c_leads

c_amcs ────────────► c_customers (via customer_id)
    │
    └── serial_numbers[] ──► c_inventory (via serial_no)
```

---

## 4. MISSING TABLES (Required for Complete Quotation Engine)

### 4.1 Pricing Configuration Tables

| Table | Collection | Purpose | Fields |
|-------|------------|---------|--------|
| `c_price_lists` | price_lists | Named price lists (Standard, Dealer, Project, Government) | `id`, `name`, `description`, `is_active`, `created_at` |
| `c_price_list_items` | price_list_items | Product prices per price list | `id`, `price_list_id`, `product_id`, `price`, `currency`, `effective_from`, `effective_to` |
| `c_pricing_tiers` | pricing_tiers | Tier definitions (MSRP, Dealer, Distributor, Project) | `id`, `name`, `code`, `discount_pct_from_msrp`, `description`, `is_active` |

### 4.2 Tax Configuration

| Table | Collection | Purpose | Fields |
|-------|------------|---------|--------|
| `c_gst_config` | gst_config | GST rates by HSN/SAC code | `id`, `hsn_code`, `description`, `cgst_pct`, `sgst_pct`, `igst_pct`, `cess_pct`, `is_active` |
| `c_gst_product_mapping` | gst_product_mapping | Product → GST rate mapping | `id`, `product_id`, `gst_config_id`, `category_id` |

### 4.3 Commercial Charges Configuration

| Table | Collection | Purpose | Fields |
|-------|------------|---------|--------|
| `c_shipping_rules` | shipping_rules | Shipping charge rules | `id`, `name`, `type` (fixed/per_km/weight_based), `base_charge`, `per_km_rate`, `per_kg_rate`, `min_charge`, `max_charge`, `zone_config` |
| `c_installation_rules` | installation_rules | Installation charge rules | `id`, `name`, `type` (fixed/percentage), `base_charge`, `percentage`, `min_charge`, `product_category_ids` |
| `c_amc_rules` | amc_rules | AMC pricing rules | `id`, `name`, `type` (fixed/percentage_of_value), `base_charge`, `percentage`, `product_category_ids`, `duration_months` |

### 4.4 Quotation Templates

| Table | Collection | Purpose | Fields |
|-------|------------|---------|--------|
| `c_quotation_templates` | quotation_templates | Template definitions | `id`, `name`, `type` (Corporate/Government/Education/Hospitality/Residential/Rental/System Integration), `sections` (jsonb), `default_terms`, `header_footer_config`, `is_active` |

---

## 5. CONSTRAINT ISSUES (CRITICAL)

### 5.1 Missing Unique Constraints for ON CONFLICT

The following indexes exist but **lack the corresponding CONSTRAINT** needed for `ON CONFLICT ON CONSTRAINT`:

| Table | Index Name | Fields | Required Constraint |
|-------|------------|--------|---------------------|
| `c_brands` | `ux_c_brands_name` | `(body #>> '{name}')` | `ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;` |
| `c_brands` | `ux_c_brands_id` | `(body #>> '{id}')` | `ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE USING INDEX ux_c_brands_id;` |
| `c_product_categories` | `ux_c_product_categories_name` | `(body #>> '{name}')` | `ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_name UNIQUE USING INDEX ux_c_product_categories_name;` |
| `c_product_categories` | `ux_c_product_categories_id` | `(body #>> '{id}')` | `ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_id UNIQUE USING INDEX ux_c_product_categories_id;` |
| `c_product_attributes` | `ux_c_product_attributes_name` | `(body #>> '{name}')` | `ALTER TABLE c_product_attributes ADD CONSTRAINT ux_c_product_attributes_name UNIQUE USING INDEX ux_c_product_attributes_name;` |
| `c_products` | `ux_c_products_sku` | `(body #>> '{sku}')` | `ALTER TABLE c_products ADD CONSTRAINT ux_c_products_sku UNIQUE USING INDEX ux_c_products_sku;` |
| `c_quotations` | `ux_c_quotations_share_token` | `(body #>> '{share_token}')` | `ALTER TABLE c_quotations ADD CONSTRAINT ux_c_quotations_share_token UNIQUE USING INDEX ux_c_quotations_share_token;` |
| `c_purchase_orders` | `ux_c_purchase_orders_po_no` | `(body #>> '{po_no}')` | `ALTER TABLE c_purchase_orders ADD CONSTRAINT ux_c_purchase_orders_po_no UNIQUE USING INDEX ux_c_purchase_orders_po_no;` |
| `c_invoices` | `ux_c_invoices_invoice_no` | `(body #>> '{invoice_no}')` | `ALTER TABLE c_invoices ADD CONSTRAINT ux_c_invoices_invoice_no UNIQUE USING INDEX ux_c_invoices_invoice_no;` |
| `c_projects` | `ux_c_projects_project_no` | `(body #>> '{project_no}')` | `ALTER TABLE c_projects ADD CONSTRAINT ux_c_projects_project_no UNIQUE USING INDEX ux_c_projects_project_no;` |
| `c_roles` | `ux_c_roles_name` | `(body #>> '{name}')` | `ALTER TABLE c_roles ADD CONSTRAINT ux_c_roles_name UNIQUE USING INDEX ux_c_roles_name;` |
| `c_users` | `ux_c_users_email` | `(body #>> '{email}')` | `ALTER TABLE c_users ADD CONSTRAINT ux_c_users_email UNIQUE USING INDEX ux_c_users_email;` |
| `c_settings` | `ux_c_settings_key` | `(body #>> '{key}')` | `ALTER TABLE c_settings ADD CONSTRAINT ux_c_settings_key UNIQUE USING INDEX ux_c_settings_key;` |
| `c_crm_config_sets` | `ux_c_crm_config_sets_key` | `(body #>> '{key}')` | `ALTER TABLE c_crm_config_sets ADD CONSTRAINT ux_c_crm_config_sets_key UNIQUE USING INDEX ux_c_crm_config_sets_key;` |
| `c_schema_migrations` | `ux_c_schema_migrations_id` | `(body #>> '{id}')` | `ALTER TABLE c_schema_migrations ADD CONSTRAINT ux_c_schema_migrations_id UNIQUE USING INDEX ux_c_schema_migrations_id;` |

### 5.2 Fix Script (Run in Supabase SQL Editor)

```sql
-- Fix all missing constraints for ON CONFLICT ON CONSTRAINT
-- Run AFTER SUPABASE_SCHEMA.sql

-- Brands
ALTER TABLE c_brands DROP CONSTRAINT IF EXISTS ux_c_brands_name;
ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;

ALTER TABLE c_brands DROP CONSTRAINT IF EXISTS ux_c_brands_id;
ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_id UNIQUE USING INDEX ux_c_brands_id;

-- Product Categories
ALTER TABLE c_product_categories DROP CONSTRAINT IF EXISTS ux_c_product_categories_name;
ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_name UNIQUE USING INDEX ux_c_product_categories_name;

ALTER TABLE c_product_categories DROP CONSTRAINT IF EXISTS ux_c_product_categories_id;
ALTER TABLE c_product_categories ADD CONSTRAINT ux_c_product_categories_id UNIQUE USING INDEX ux_c_product_categories_id;

-- Product Attributes
ALTER TABLE c_product_attributes DROP CONSTRAINT IF EXISTS ux_c_product_attributes_name;
ALTER TABLE c_product_attributes ADD CONSTRAINT ux_c_product_attributes_name UNIQUE USING INDEX ux_c_product_attributes_name;

-- Products (SKU)
ALTER TABLE c_products DROP CONSTRAINT IF EXISTS ux_c_products_sku;
ALTER TABLE c_products ADD CONSTRAINT ux_c_products_sku UNIQUE USING INDEX ux_c_products_sku;

-- Quotations (share_token)
ALTER TABLE c_quotations DROP CONSTRAINT IF EXISTS ux_c_quotations_share_token;
ALTER TABLE c_quotations ADD CONSTRAINT ux_c_quotations_share_token UNIQUE USING INDEX ux_c_quotations_share_token;

-- Purchase Orders (po_no)
ALTER TABLE c_purchase_orders DROP CONSTRAINT IF EXISTS ux_c_purchase_orders_po_no;
ALTER TABLE c_purchase_orders ADD CONSTRAINT ux_c_purchase_orders_po_no UNIQUE USING INDEX ux_c_purchase_orders_po_no;

-- Invoices (invoice_no)
ALTER TABLE c_invoices DROP CONSTRAINT IF EXISTS ux_c_invoices_invoice_no;
ALTER TABLE c_invoices ADD CONSTRAINT ux_c_invoices_invoice_no UNIQUE USING INDEX ux_c_invoices_invoice_no;

-- Projects (project_no)
ALTER TABLE c_projects DROP CONSTRAINT IF EXISTS ux_c_projects_project_no;
ALTER TABLE c_projects ADD CONSTRAINT ux_c_projects_project_no UNIQUE USING INDEX ux_c_projects_project_no;

-- Other tables with unique indexes
ALTER TABLE c_roles DROP CONSTRAINT IF EXISTS ux_c_roles_name;
ALTER TABLE c_roles ADD CONSTRAINT ux_c_roles_name UNIQUE USING INDEX ux_c_roles_name;

ALTER TABLE c_users DROP CONSTRAINT IF EXISTS ux_c_users_email;
ALTER TABLE c_users ADD CONSTRAINT ux_c_users_email UNIQUE USING INDEX ux_c_users_email;

ALTER TABLE c_settings DROP CONSTRAINT IF EXISTS ux_c_settings_key;
ALTER TABLE c_settings ADD CONSTRAINT ux_c_settings_key UNIQUE USING INDEX ux_c_settings_key;

ALTER TABLE c_crm_config_sets DROP CONSTRAINT IF EXISTS ux_c_crm_config_sets_key;
ALTER TABLE c_crm_config_sets ADD CONSTRAINT ux_c_crm_config_sets_key UNIQUE USING INDEX ux_c_crm_config_sets_key;

ALTER TABLE c_schema_migrations DROP CONSTRAINT IF EXISTS ux_c_schema_migrations_id;
ALTER TABLE c_schema_migrations ADD CONSTRAINT ux_c_schema_migrations_id UNIQUE USING INDEX ux_c_schema_migrations_id;

-- Verify
SELECT conname, conrelid::regclass, contype
FROM pg_constraint
WHERE conname LIKE 'ux_%'
ORDER BY conrelid::regclass, conname;
```

---

## 6. SEED DATA VERIFICATION

### Current Seed Status (from SUPABASE_SEED_DATA.sql)

| Entity | Count | Status | Issues |
|--------|-------|--------|--------|
| Brands | 5 | ✅ Seeded | Only 5 of 21 master brands (L-Acoustics, RCF, DiGiCo, KLANG, Fourier) |
| Products | ~100 | ✅ Seeded | Missing `dealer_price`, `distributor_price`, `sku`, `brand_id`, `category_id` |
| Packages | 10 | ✅ Seeded | Reference product_ids correctly; have `fixed_price_inr` |
| Product Categories | 0 | ❌ MISSING | Not seeded - needed for taxonomy |
| GST Config | 0 | ❌ MISSING | Hardcoded 18% in frontend/backend |
| Pricing Tiers | 0 | ❌ MISSING | Hardcoded in frontend |

### Required Seed Data Actions

1. **Run `backend/fix_generated_columns.sql`** - Adds generated columns + constraints
2. **Run `backend/hitech_new_brand_master.sql`** - Seeds all 21 master brands + 13 categories
3. **Run `backend/hitech_new_product_catalog.sql`** - Seeds 214 products with full fields
4. **Run `SUPABASE_SEED_DATA.sql`** - Seeds 5 brands + packages (supplementary)
5. **Create new seed files** for: `price_lists`, `pricing_tiers`, `gst_config`, `shipping_rules`, `installation_rules`, `amc_rules`, `quotation_templates`

---

## 7. MIGRATION REQUIREMENTS

### New Migrations Needed

| Migration ID | Description | Collections Affected |
|--------------|-------------|---------------------|
| `m024` | Add pricing configuration tables | `price_lists`, `price_list_items`, `pricing_tiers` |
| `m025` | Add GST configuration tables | `gst_config`, `gst_product_mapping` |
| `m026` | Add commercial charges tables | `shipping_rules`, `installation_rules`, `amc_rules` |
| `m027` | Add quotation templates table | `quotation_templates` |
| `m028` | Add missing unique constraints | All tables with unique indexes |
| `m029` | Backfill product pricing tiers | `products` (dealer_price, distributor_price) |
| `m030` | Add brand_id/category_id to products | `products` |
| `m031` | Seed product categories taxonomy | `product_categories` |
| `m032` | Seed default price lists | `price_lists`, `price_list_items` |
| `m033` | Seed GST configuration | `gst_config`, `gst_product_mapping` |

### Rollback Strategy

Each migration must be **additive only** (per project rules). Rollback = new migration that:
- Archives new collections (`status: "archived"`)
- Removes added indexes/constraints (if safe)
- Does NOT drop tables or delete data

---

## 8. PERFORMANCE INDEXES NEEDED

### Additional Indexes for Quotation Queries

```sql
-- Quotation line item lookups (for reopening/editing)
CREATE INDEX ix_c_quotations_items_product_id ON c_quotations USING gin ((body #> '{items}') jsonb_path_ops);

-- Quotation by customer for customer portal
CREATE INDEX ix_c_quotations_customer_id_status ON c_quotations ((body #>> '{customer_id}'), (body #>> '{status}'));

-- Package item product lookups
CREATE INDEX ix_c_packages_items_product_id ON c_packages USING gin ((body #> '{items}') jsonb_path_ops);

-- Inventory available stock by product
CREATE INDEX ix_c_inventory_product_status ON c_inventory ((body #>> '{product_id}'), (body #>> '{status}')) WHERE (body #>> '{status}') = 'in_stock';

-- Price list item lookups
CREATE INDEX ix_c_price_list_items_price_list_product ON c_price_list_items ((body #>> '{price_list_id}'), (body #>> '{product_id}'));
```

---

## 9. DATA INTEGRITY CHECKLIST

| Check | Status | Action |
|-------|--------|--------|
| All quotation `lead_id` reference valid leads | 📋 PENDING | Verify with JOIN query |
| All quotation `customer_id` reference valid customers | 📋 PENDING | Verify with JOIN query |
| All quotation `project_id` reference valid projects | 📋 PENDING | Verify with JOIN query |
| All product `brand_id` reference valid brands | 📋 PENDING | Verify with JOIN query |
| All product `category_id` reference valid categories | 📋 PENDING | Verify with JOIN query |
| All package `items[].product_id` reference valid products | 📋 PENDING | Verify with JOIN query |
| All inventory `product_id` reference valid products | 📋 PENDING | Verify with JOIN query |
| Unique constraints exist for all ON CONFLICT targets | ❌ FAILING | Run fix script above |
| No orphaned quotation items (deleted products) | 📋 PENDING | Check `product_id` in items vs products table |
| GST rates configured for all product categories | ❌ MISSING | Create gst_config seed |

---

## 10. CONCLUSION

The database foundation is **solid but incomplete**. The document-store pattern works well for the CRM's dynamic schema needs. However, the quotation engine requires:

1. **Immediate:** Fix 15 missing unique constraints (blocking brand/product seeding)
2. **High Priority:** Add 9 configuration tables for pricing, tax, commercial charges
3. **High Priority:** Seed product categories, pricing tiers, GST config
4. **Medium Priority:** Backfill product `dealer_price`, `distributor_price`, `sku`, `brand_id`, `category_id`
5. **Ongoing:** Add performance indexes as query patterns emerge

**Next Step:** Execute the constraint fix script, then proceed with Phase 3 API repairs.