# QUOTATION SYSTEM AUDIT REPORT

**Project:** Hi-Tech AVL CRM — Enterprise Quotation Builder  
**Date:** 2026-12-08  
**Auditor:** Senior Full-Stack Architect  
**Scope:** End-to-end audit of the Quotation Builder module and all connected components

---

## EXECUTIVE SUMMARY

The Enterprise Quotation Builder is a critical revenue-generating module that connects clients, leads, projects, products, packages, pricing, inventory, and PDF generation. This audit identifies **12 critical root causes** preventing the system from functioning as an integrated whole. The frontend renders but returns empty data for products and packages; the backend API endpoints exist but have incorrect field mappings; the database has missing constraints; and the data flow from frontend → API → database → response is broken at multiple points.

**Overall Status:** ❌ **BROKEN** — The quotation builder cannot create valid quotations with real data.

---

## PHASE 1: FRONTEND COMPONENT AUDIT

### Files Inspected
| File | Status | Issues Found |
|------|--------|--------------|
| `frontend/src/pages/QuotationBuilder.js` | ⚠️ PARTIAL | Empty product/package catalogs; hardcoded pricing tiers; missing project selection; no client search integration |
| `frontend/src/pages/Quotations.js` | 📋 PENDING | Dashboard listing page - not yet audited |
| `frontend/src/pages/PublicQuotation.jsx` | 📋 PENDING | Public view - not yet audited |
| `frontend/src/components/quotations/QuotationActions.jsx` | 📋 PENDING | Actions component - not yet audited |

### QuotationBuilder.js Critical Issues

| # | Issue | Location | Severity | Root Cause |
|---|-------|----------|----------|------------|
| 1 | **Empty Products Catalog** | Lines 62-69, 161-166 | 🔴 CRITICAL | API `/products` returns brand-filtered data but `activeBrand` state defaults to empty string; brands loaded from `BrandContext` but not synchronized |
| 2 | **Empty Packages Catalog** | Lines 62-69, 168-173 | 🔴 CRITICAL | Same as products - `activeBrand` filter returns empty when no brand selected |
| 3 | **No Client Search** | Lines 30-37, 378-423 | 🔴 CRITICAL | Only searches `leads` collection; no `customers`/`contacts` integration; `leadQuery` searches lead fields only |
| 4 | **No Project Selection** | Missing entirely | 🔴 CRITICAL | No project fetch, no project dropdown, no project-quotation association |
| 5 | **Hardcoded Pricing Tiers** | Line 20, 185-190 | 🟡 MEDIUM | `PRICING_TIERS` array hardcoded; `getPriceForTier()` uses product fields (`dealer_price`, `distributor_price`) that may not exist in DB |
| 6 | **Missing GST/Tax Configuration** | Lines 241-258 | 🟡 MEDIUM | Tax hardcoded at 18%; no GST config from database |
| 7 | **No Loading States for Catalog Tabs** | Lines 499-571 | 🟡 MEDIUM | No loading spinner when switching Products↔Packages tabs |
| 8 | **AI Recommendations Mock Data** | Lines 260-297 | 🟡 MEDIUM | Calls `/quotations/ai-recommend` but recommendations are hardcoded in backend |
| 9 | **Package Items Not Enriched** | Lines 216-236 | 🟡 MEDIUM | `addPackage()` uses `pkg.components` but backend returns enriched `items` with product objects |
| 10 | **Stock Availability Fake** | Line 673 | 🟡 MEDIUM | Shows "Stock Available" badge but reads from `i.stock` (frontend state) not real inventory |

### Data Flow Issues (Frontend → API)

```
QuotationBuilder.js
  → api.get("/leads")           ✅ Works
  → api.get("/products")        ⚠️ Returns data but filtered by activeBrand=""
  → api.get("/packages")        ⚠️ Returns data but filtered by activeBrand=""
  → api.post("/quotations")     ✅ Endpoint exists
  → api.post("/quotations/ai-recommend")  ✅ Endpoint exists
```

---

## PHASE 2: BACKEND API AUDIT

### Quotation-Related Endpoints

| Endpoint | Method | Status | Issues |
|----------|--------|--------|--------|
| `/quotations` | POST | ✅ WORKS | Creates quotation, advances lead stage |
| `/quotations/{id}/duplicate` | POST | ✅ WORKS | Duplicates with new quote_no |
| `/quotations/{id}/share` | POST | ✅ WORKS | Email/WhatsApp/link/print |
| `/quotations/{id}/approval` | POST | ✅ WORKS | Status ladder with audit |
| `/public/quotation/{token}` | GET | ✅ WORKS | Unauthenticated view |
| `/quotations/ai-recommend` | POST | ⚠️ MOCK | Returns hardcoded recommendations |
| `/quotations/{id}/convert-to-sales-order` | POST | ✅ WORKS | Creates accounting doc |
| `/quotations/{id}/convert-to-po` | POST | ✅ WORKS | Creates customer PO |
| `/quotations/{id}/convert-to-project` | POST | ✅ WORKS | Creates project |
| `/quotations/{id}/convert-to-invoice` | POST | ✅ WORKS | Creates invoice |
| `/quotations` | GET | ❌ MISSING | **No list endpoint for quotations dashboard** |
| `/quotations/{id}` | GET | ❌ MISSING | **No single quotation fetch for editing** |
| `/quotations/{id}/pdf` | GET | 📋 PENDING | PDF generation - not verified |

### Product/Package API Issues

| Endpoint | Method | Status | Issues |
|----------|--------|--------|--------|
| `/products` | GET | ⚠️ PARTIAL | Filters by `brand` (string name) not `brand_id`; `brand` field in products may not match brand `name` exactly |
| `/products/{id}` | GET | ✅ WORKS | Enriches with brand_doc and category_doc |
| `/packages` | GET | ⚠️ PARTIAL | Filters by `brand` (string name); enriches items with product data but uses `product_id` lookup |
| `/packages` | POST | ✅ WORKS | Creates package with items/components |
| `/brands` | GET | ✅ WORKS | Returns brands with resolved media URLs |

### Critical API Bug: Brand Filtering Mismatch

**File:** `server.py` lines 4348-4368, 5261-5284

```python
# Products endpoint filters by "brand" (string)
if brand:
    q["brand"] = brand  # Looks for body->>'brand' = "L-Acoustics"

# But products stored with brand_id reference
# BrandContext provides brands with .name field
# Frontend sends activeBrand = "L-Acoustics" (name)
# Products have body.brand = "L-Acoustics" (string) - THIS MAY WORK

# Packages endpoint same issue
if brand:
    q["brand"] = brand
```

**However:** Products seeded in `SUPABASE_SEED_DATA.sql` have `"brand": "L-Acoustics"` in body, so string match *should* work. The issue is `activeBrand` defaulting to `""` on frontend.

---

## PHASE 3: DATABASE SCHEMA AUDIT

### Quotation-Related Collections (from pgschema.py)

| Collection | Table | Key Fields | Indexes | Status |
|------------|-------|------------|---------|--------|
| `quotations` | `c_quotations` | `lead_id`, `client_name`, `company_name`, `items`, `subtotal`, `tax`, `total`, `status`, `quote_no`, `share_token`, `project_id`, `customer_id` | `lead_id`, `created_by`, `status`, `quote_status`, `customer_id`, `project_id`, `share_token` (unique) | ✅ EXISTS |
| `products` | `c_products` | `brand`, `name`, `model`, `category`, `unit_price`, `dealer_price`, `distributor_price`, `brand_id`, `category_id`, `sku`, `stock_quantity` | `brand_id`, `category_id`, `sku` (unique), `status`, `name` | ✅ EXISTS |
| `packages` | `c_packages` | `brand`, `name`, `sku`, `description`, `items[]`, `components[]`, `fixed_price_inr` | `name` | ✅ EXISTS |
| `brands` | `c_brands` | `name`, `slug`, `logo_media_id`, `banner_media_id`, `description`, `country`, `brand_category` | `name` (unique) | ✅ EXISTS |
| `product_categories` | `c_product_categories` | `name`, `slug`, `parent_id`, `description` | `name` (unique), `parent_id` | ✅ EXISTS |
| `leads` | `c_leads` | `name`, `company`, `email`, `phone`, `stage`, `assigned_to`, `customer_id` | `assigned_to`, `stage`, `customer_id`, `created_by` | ✅ EXISTS |
| `customers` | `c_customers` | `name`, `company`, `email`, `phone`, `city`, `segment` | `name`, `email` | ✅ EXISTS |
| `projects` | `c_projects` | `name`, `client`, `status`, `budget`, `lead_id`, `customer_id`, `project_no` | `project_no` (unique), `name`, `created_by`, `manager_id`, `lead_id`, `customer_id` | ✅ EXISTS |
| `inventory` | `c_inventory` | `product_id`, `serial_no`, `shipment_id`, `location`, `status`, `landed_cost_inr` | `product_id`, `shipment_id`, `status` | ✅ EXISTS |

### Missing Quotation-Related Collections

| Collection | Needed For | Status |
|------------|------------|--------|
| `quotation_items` | Line-item level detail, history | ❌ MISSING - items embedded in quotation body |
| `quotation_packages` | Package-quotation many-to-many | ❌ MISSING - packages embedded in items |
| `price_lists` | Multi-tier pricing (MSRP/Dealer/Distributor) | ❌ MISSING - prices on product directly |
| `pricing_tiers` | Configurable pricing tiers | ❌ MISSING - hardcoded in frontend |
| `gst_config` | GST rates by product/category/state | ❌ MISSING - hardcoded 18% |
| `shipping_charges` | Shipping rules | ❌ MISSING - manual entry only |
| `installation_charges` | Installation rules | ❌ MISSING - manual entry only |
| `amc_charges` | AMC pricing | ❌ MISSING - manual entry only |
| `quotation_templates` | Template types with sections | ❌ MISSING - hardcoded in frontend |

### Critical Database Constraint Issue

**File:** `backend/hitech_new_brand_master.sql` lines 24-42, 118+

```sql
-- Creates unique INDEX but NOT a CONSTRAINT
CREATE UNIQUE INDEX IF NOT EXISTS ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);

-- Then tries to use ON CONFLICT ON CONSTRAINT
ON CONFLICT ON CONSTRAINT ux_c_brands_name DO UPDATE SET ...

-- ERROR: constraint "ux_c_brands_name" for table "c_brands" does not exist
```

**PostgreSQL Requirement:** `ON CONFLICT ON CONSTRAINT` requires a **constraint**, not just an index. Need:
```sql
CREATE UNIQUE INDEX ux_c_brands_name ON c_brands ((body #>> '{name}')) WHERE ...;
ALTER TABLE c_brands ADD CONSTRAINT ux_c_brands_name UNIQUE USING INDEX ux_c_brands_name;
```

This affects: `c_brands.name`, `c_brands.id`, `c_product_categories.name`, `c_product_categories.id`, `c_product_attributes.name`

---

## PHASE 4: DATA FLOW TRACE

### Current Broken Flow

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         QUOTATION BUILDER DATA FLOW                      │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                          │
│  FRONTEND (QuotationBuilder.js)                                          │
│    │                                                                     │
│    ├── useEffect: api.get("/leads")  ──────────────────►  ✅ WORKS      │
│    │                                                         (returns leads)      │
│    ├── useEffect: api.get("/products") ───────────────►  ⚠️ BROKEN    │
│    │       │                                                         │
│    │       └─► activeBrand = "" (default)                            │
│    │           └─► products.filter(p => p.brand === "") = []         │
│    │           └─► visibleProducts = []                              │
│    │                                                                     │
│    ├── useEffect: api.get("/packages") ───────────────►  ⚠️ BROKEN   │
│    │       │                                                         │
│    │       └─► activeBrand = "" (default)                            │
│    │           └─► packages.filter(p => p.brand === "") = []         │
│    │           └─► visiblePackages = []                              │
│    │                                                                     │
│    ├── BrandContext provides brands[] ──────────────►  ✅ WORKS     │
│    │       │                                                         │
│    │       └─► useEffect sets activeBrand to first unlocked brand   │
│    │           BUT: runs AFTER initial product/package fetch         │
│    │                                                                     │
│    └── User clicks Save ────────────────────────────►  ✅ WORKS     │
│            │                                                         │
│            └─► api.post("/quotations", payload)                     │
│                │                                                    │
│                └─► Backend creates quotation                        │
│                    └─► Advances lead to "convert_to_quotation"      │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

### Required Fixed Flow

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         FIXED QUOTATION BUILDER DATA FLOW               │
├─────────────────────────────────────────────────────────────────────────┤
│                                                                          │
│  STEP 1: Client Selection                                                │
│    ├─► Search: GET /api/leads?q=search  +  GET /api/customers?q=search  │
│    ├─► Select lead OR customer                                           │
│    └─► If lead: auto-fetch associated projects (GET /api/projects?lead_id=)│
│                                                                          │
│  STEP 2: Project Selection                                               │
│    ├─► Display projects for selected client                              │
│    ├─► Select existing project OR create new                             │
│    └─► Store project_id on quotation                                     │
│                                                                          │
│  STEP 3: Product & Package Selection                                     │
│    ├─► GET /api/products?brand=X&category=Y&search=Z                    │
│    ├─► GET /api/packages?brand=X&search=Z                                │
│    ├─► Products: show name, model, SKU, brand, price by tier, stock     │
│    ├─► Packages: show name, description, items (enriched), fixed price  │
│    └─► Add to quotation lines with qty, pricing_tier, discount          │
│                                                                          │
│  STEP 4: Pricing & Commercials                                           │
│    ├─► MSRP / Dealer / Distributor / Project pricing from DB            │
│    ├─► Product-level discount % + fixed                                  │
│    ├─► Package-level discount                                            │
│    ├─► Shipping / Installation / AMC charges (from config or manual)    │
│    ├─► GST from gst_config (default 18%)                                 │
│    └─► Calculate: Subtotal → Tax → Grand Total                          │
│                                                                          │
│  STEP 5: Review & Generate                                               │
│    ├─► POST /api/quotations with full payload                           │
│    ├─► Backend: validate, compute totals, assign quote_no               │
│    ├─► Store: quotation + items + packages + commercials                │
│    ├─► PDF: GET /api/quotations/{id}/pdf                                │
│    └─► Share: POST /api/quotations/{id}/share                           │
│                                                                          │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## PHASE 5: ROOT CAUSES IDENTIFIED

| # | Root Cause | Affected Components | Fix Priority |
|---|------------|---------------------|--------------|
| 1 | **activeBrand defaults to empty string** causing empty catalogs | QuotationBuilder.js, BrandContext | 🔴 CRITICAL |
| 2 | **Initial data fetch runs before BrandContext loads** | QuotationBuilder.js useEffect | 🔴 CRITICAL |
| 3 | **No client/search integration** (only leads) | QuotationBuilder.js, backend /leads, /customers | 🔴 CRITICAL |
| 4 | **No project selection/integration** | QuotationBuilder.js (missing), backend /projects | 🔴 CRITICAL |
| 5 | **Database constraints missing for ON CONFLICT** | hitech_new_brand_master.sql, pgschema.py | 🔴 CRITICAL |
| 6 | **Pricing tiers hardcoded** in frontend, not from DB | QuotationBuilder.js, Product model | 🟡 HIGH |
| 7 | **GST/Tax hardcoded at 18%** | QuotationBuilder.js, _compute_totals() | 🟡 HIGH |
| 8 | **Stock availability fake** (frontend state not DB) | QuotationBuilder.js, inventory API | 🟡 HIGH |
| 9 | **Package items not properly enriched** | QuotationBuilder.js addPackage(), /packages API | 🟡 HIGH |
| 10 | **No quotation list/single fetch endpoints** | Backend server.py missing GET /quotations | 🟡 HIGH |
| 11 | **AI recommendations are hardcoded mocks** | Backend /quotations/ai-recommend | 🟢 MEDIUM |
| 12 | **Missing price_lists, gst_config, shipping_charges tables** | Database schema, pricing engine | 🟢 MEDIUM |

---

## PHASE 6: FILES REQUIRING CHANGES

### Frontend Files
| File | Changes Needed |
|------|----------------|
| `frontend/src/pages/QuotationBuilder.js` | Complete rewrite: 5-step workflow, client/project search, proper brand sync, real pricing, stock from inventory |
| `frontend/src/lib/api.js` | Add missing endpoints: GET /quotations, GET /quotations/{id}, GET /quotations/{id}/pdf |
| `frontend/src/context/BrandContext.jsx` | Ensure brands load before quotation builder mounts |

### Backend Files
| File | Changes Needed |
|------|----------------|
| `backend/server.py` | Add GET /quotations, GET /quotations/{id}, GET /quotations/{id}/pdf; fix brand filtering in /products, /packages; add pricing config endpoints |
| `backend/pgschema.py` | Add missing collections: price_lists, gst_config, shipping_charges, installation_charges, amc_charges, quotation_templates |
| `backend/hitech_new_brand_master.sql` | Fix ON CONFLICT ON CONSTRAINT with proper ALTER TABLE ADD CONSTRAINT |
| `backend/migrations.py` | Add migrations for new collections and constraints |

### Database Files
| File | Changes Needed |
|------|----------------|
| `SUPABASE_SCHEMA.sql` | Regenerate from pgschema.py with new collections |
| `backend/fix_generated_columns.sql` | Run first to add generated columns + constraints |
| New migration SQL files | For price_lists, gst_config, etc. |

---

## PHASE 7: TESTING REQUIREMENTS

### Integration Test Scenarios
1. **Client Search** → Select lead → Verify projects load → Select project
2. **Product Catalog** → Select brand → Verify products load → Add to quote
3. **Package Catalog** → Select brand → Verify packages load → Add to quote
4. **Pricing** → Change tier → Verify prices update from DB
5. **Commercials** → Enter shipping/install/AMC → Verify GST calculation
6. **Save Quote** → Verify DB record → Reopen → Verify all data persists
7. **PDF Generation** → Generate → Verify content matches quote
8. **Share** → Email/WhatsApp/Link → Verify public view works
9. **Duplicate** → Duplicate quote → Verify new quote_no, draft status
10. **Approval Flow** → Submit → Approve → Verify lead stage advances

---

## CONCLUSION

The Enterprise Quotation Builder is **architecturally sound** but **data-integration broken**. The frontend expects data shapes that the backend doesn't provide; the backend has endpoints but missing critical ones; the database has tables but missing constraints and configuration tables. 

**Estimated Fix Effort:** 3-4 days of focused full-stack work to connect all pieces end-to-end.

**Next Step:** Begin Phase 2 - Database Integration fixes (constraints, missing tables, seed data verification).