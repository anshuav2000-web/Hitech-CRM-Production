# PROJECT MAP — Hi-Tech AVL CRM

**Project Root:** `D:\updateing crm\Hitech-update-working-crm`  
**Date:** 2026-12-08  
**Architecture:** React 19 SPA + FastAPI + PostgreSQL/Supabase (document-store via JSONB)  
**Deployment:** Docker Compose + Coolify on Hostinger VPS

---

## 1. REPOSITORY STRUCTURE

```
Hitech-update-working-crm/
├── README.md                        # Project overview, quick start
├── DEPLOYMENT.md                    # Coolify production deployment guide
├── .env.local                       # Local environment (DATABASE_URL, JWT_SECRET, etc.)
├── .env.example                     # Environment template
├── docker-compose.yml               # Production Docker Compose (Supabase external DB)
├── docker-compose.local.yml         # Local development Docker Compose
├── deploy-local.ps1                 # Windows PowerShell local deploy script
├── deploy-local.sh                  # Unix local deploy script
├── coolify/                         # Coolify deployment configuration
├── database/                        # SQL migration and seed files
├── backend/                         # FastAPI backend (Python 3.12)
│   ├── server.py                    # MAIN API FILE — 9,350 lines, ~250 endpoints
│   ├── pgdb.py                      # MongoDB-compatible document store over PostgreSQL JSONB
│   ├── pgschema.py                  # Single source of truth for DB schema (collections, indexes)
│   ├── permissions.py               # RBAC module/permission registry
│   ├── pgbootstrap.py               # Database bootstrap/seeding on startup
│   ├── audit.py                     # Audit logging
│   ├── media.py                     # Media file storage
│   ├── migrations.py                # Data migrations
│   ├── migrations_brands.py         # Brand migrations
│   ├── migrations_seed_data.py      # Seed data migrations
│   ├── migrations_staff.py          # Staff migrations
│   ├── migrations_superadmin.py     # SuperAdmin migrations
│   ├── requirements.txt             # Python dependencies
│   ├── Dockerfile                   # Backend container
│   ├── supabase_schema.sql          # Generated schema SQL (from pgschema.py)
│   ├── fix_constraints.sql          # Constraint fix script
│   ├── fix_generated_columns.sql    # Generated columns fix script
│   ├── fix_indexes.sql              # Index fix script
│   ├── hitech_complete_catalog_migration.sql
│   ├── hitech_new_brand_master.sql  # Brand master seeding
│   ├── hitech_new_product_catalog.sql # Product catalog seeding
│   ├── API_AUDIT.md                 # Existing API audit
│   ├── tests/                       # Backend tests
│   ├── fonts/                       # Font assets for PDF
│   └── seed_data/                   # Seed data directory
├── frontend/                        # React 19 SPA
│   ├── package.json                 # Node dependencies
│   ├── Dockerfile                   # Frontend container
│   ├── nginx.conf.template          # Nginx config with /api/* proxy
│   ├── craco.config.js              # CRACO config
│   ├── tailwind.config.js           # Tailwind CSS config
│   ├── postcss.config.js            # PostCSS config
│   ├── components.json              # shadcn/ui components config
│   ├── src/
│   │   ├── App.js                   # Route definitions (~50 routes)
│   │   ├── index.js                 # Entry point
│   │   ├── index.css                # Global styles
│   │   ├── App.css                  # Component styles
│   │   ├── lib/
│   │   │   ├── api.js               # Axios API client (baseURL = /api)
│   │   │   └── utils.js             # Utility functions
│   │   ├── context/
│   │   │   └── AuthContext.js       # Auth provider (JWT token management)
│   │   ├── components/              # Reusable UI components
│   │   │   └── layout/              # Layout components (AppShell, navigation)
│   │   ├── config/                  # App configuration
│   │   ├── constants/               # App constants
│   │   ├── hooks/                   # Custom React hooks
│   │   └── pages/                   # 41 page components
│   │       ├── AppShell             # Layout wrapper
│   │       ├── Login                # Authentication
│   │       ├── Dashboard            # KPI cards, widgets
│   │       ├── Leads, LeadDetail, LeadForm, Pipeline
│   │       ├── Quotations, QuotationBuilder
│   │       ├── Team                 # Employee directory & roles
│   │       ├── Catalog, Packages
│   │       ├── Shipments, Inventory, AMCs
│   │       ├── Projects, ProjectDetail
│   │       ├── Customers, Contacts, Companies, Opportunities
│   │       ├── Tasks, WorkOrders
│   │       ├── PurchaseOrders
│   │       ├── Accounting, Invoices
│   │       ├── Settings (company, system)
│   │       ├── Integrations, Webhooks, Import, ResendSettings
│   │       ├── PublicLeadForm, PublicQuotation
│   │       └── ~20 more ERP/process modules
│   └── build/                       # Production build output
├── tests/                           # Root test directory
├── memory/                          # Project memory/context files
├── .kilo/                           # Kilo agent configuration
├── PROJECT_MAP.md                   # This file
├── AUDIT_REPORT.md                  # Existing audit report
├── AUDIT.md                         # Existing audit
├── BUG_FIX_REPORT.md                # Bug fix history
├── CATALOGUE_IMPORT_REPORT.md       # Catalogue import report
├── CHANGELOG.md                     # Change log
├── CODEBASE_AUDIT.md                # Codebase audit
├── CONNECTION_AUDIT.md              # Connection audit
├── IMPLEMENTATION_PLAN.md           # Implementation plan
├── MODULE_AUDIT.md                  # Module audit
├── QUOTATION_SYSTEM_AUDIT.md        # Quotation system audit
├── QUOTATION_DATABASE_AUDIT.md      # Quotation database audit
├── QUOTATION_API_AUDIT.md           # Quotation API audit
├── QUOTATION_INTEGRATION_REPORT.md  # Quotation integration report
├── TEAM_MODULE_AUDIT.md             # Team module audit
├── TEAM_DATABASE_AUDIT.md           # Team database audit
├── TEAM_API_AUDIT.md                # Team API audit
├── TEAM_MODULE_TEST_REPORT.md       # Team test report
├── SUPABASE_COMPLETE_SETUP.sql      # Complete Supabase setup SQL
├── SUPABASE_SCHEMA.sql              # Root-level schema SQL
├── SUPABASE_SEED_DATA.sql           # Root-level seed data SQL
├── test_result.md                   # Test results
├── TEST_RESULTS.md                  # Test results
├── design_guidelines.json           # Design system guidelines
└── .gitignore, .gitattributes, .dockerignore
```

---

## 2. FRONTEND ROUTES (from App.js)

| Route | Component | Auth | Notes |
|-------|-----------|------|-------|
| /login | Login | No | Authentication |
| /capture | PublicLeadForm | No | Public lead capture |
| /public/quotation/:token | PublicQuotation | No | Customer-facing quote view |
| / | Dashboard | Yes | Protected shell |
| /leads | Leads | Yes | Lead management |
| /leads/new | LeadForm | Yes | Create lead |
| /leads/:id | LeadDetail | Yes | Lead detail |
| /pipeline | Pipeline | Yes | Sales pipeline |
| /quotations | Quotations | Yes | Quotation listing |
| /quotations/new | QuotationBuilder | Yes | Build quotation |
| /catalog | Catalog | Yes | Product catalogue |
| /packages | Packages | Yes | Package bundles |
| /shipments | Shipments | Yes | Shipment tracking |
| /inventory | Inventory | Yes | Stock management |
| /amcs | AMCs | Yes | Annual maintenance contracts |
| /projects | Projects | Yes | Project management |
| /projects/:id | ProjectDetail | Yes | Project detail |
| /customers | Customers | Yes | Customer management |
| /contacts | Contacts | Yes | Contact management |
| /accounting | Accounting | Yes | Financials |
| /calendar | Calendar | Yes | Calendar/scheduling |
| /tasks | Tasks | Yes | Task management |
| /work-orders | WorkOrders | Yes | Work orders |
| /suppliers | Suppliers | Yes | Supplier management |
| /social | SocialMedia | Yes | Social media |
| /marketing | DigitalMarketing | Yes | Marketing campaigns |
| /booking | BookingSystem | Yes | Booking system |
| /portal | CustomerPortal | Yes | Customer portal |
| /settings/company | CompanySettings | Yes | Company settings |
| /settings/system | SystemSettings | Yes | System settings |
| /module/:moduleName | GenericModulePage | Yes | Generic module |
| /qualification | Qualification | Yes | Lead qualification |
| /follow-ups | FollowUps | Yes | Follow-up scheduler |
| /design-team | DesignTeam | Yes | Design team CAD |
| /boq-generator | BoqGenerator | Yes | BOQ generation |
| /purchase-orders | PurchaseOrders | Yes | Purchase orders |
| /team | Team (adminOnly) | Yes + Admin | Employee directory & roles |
| /integrations | Integrations (adminOnly) | Yes + Admin | Third-party integrations |
| /import | Import (adminOnly) | Yes + Admin | Data import |
| /webhooks | Webhooks (adminOnly) | Yes + Admin | Webhook management |
| /resend | ResendSettings (adminOnly) | Yes + Admin | Email settings |

**Total: 41 page components**

---

## 3. BACKEND API ENDPOINTS (from server.py)

**~250 endpoints across all modules.** Key groups:

### Authentication
- POST /auth/login, POST /auth/logout, GET /auth/me

### Users & Team
- GET /users/roster, GET /users, POST /users, PATCH /users/{id}
- POST /users/{id}/deactivate, POST /users/{id}/reactivate
- POST /users/{id}/send-welcome-email, DELETE /users/{id}
- GET /users/{id}/profile

### Departments
- GET /departments, POST /departments

### Roles & Permissions
- GET /roles, POST /roles, PATCH /roles/{id}, DELETE /roles/{id}
- GET /roles/{id}/users, GET /permissions, GET /roles/permissions

### Leads
- POST /leads, POST /public/leads, GET /leads, GET /leads/{id}
- PATCH /leads/{id}, DELETE /leads/{id}
- POST /leads/{id}/stage, GET /leads/{id}/stage-history
- GET /leads/{id}/activities, POST /leads/{id}/activities

### Quotations
- POST /quotations, GET /quotations, GET /quotations/{id}
- PATCH /quotations/{id}, DELETE /quotations/{id}
- GET /quotations/{id}/pdf, POST /quotations/{id}/duplicate
- POST /quotations/{id}/share, POST /quotations/{id}/approval
- GET /public/quotation/{token}, POST /quotations/ai-recommend
- POST /quotations/{id}/convert-to-sales-order, convert-to-po
- POST /quotations/{id}/convert-to-project, convert-to-invoice

### Catalogue
- GET /brands, GET /brands/{id}, POST /brands, PUT /brands/{id}
- PATCH /brands/{id}, DELETE /brands/{id}
- GET /products, GET /products/{id}, POST /products
- PUT /products/{id}, PATCH /products/{id}, DELETE /products/{id}
- GET /categories, POST /categories, PATCH /categories/{id}, DELETE /categories/{id}
- GET /product-attributes, POST /product-attributes, ...
- GET /packages, POST /packages, DELETE /packages/{id}

### Customers & Contacts
- GET /customers, POST /customers, PATCH /customers/{id}, DELETE /customers/{id}
- GET /contacts, POST /contacts, PATCH /contacts/{id}, DELETE /contacts/{id}

### Projects
- GET /projects, POST /projects, PATCH /projects/{id}, DELETE /projects/{id}
- GET /projects/{id}, GET /projects/{id}/related, PATCH /projects/{id}/stage
- GET /projects/{id}/activity, contacts, documents, integrations

### Tasks, Work Orders, Purchase Orders, Inventory, AMCs
- Full CRUD for each module

### Shipments, Events, Suppliers, Accounting
- Full CRUD for each module

### Settings & Integrations
- Webhooks, Resend, Meta, Social media, Marketing

### Generic Module
- GET /{module_key}, POST /{module_key}, DELETE /{module_key}/{record_id}

### Dashboard & Sidebar
- GET /dashboard/stats, /dashboard/summary, /dashboard/widgets
- GET /dashboard/layout, /sidebar/layout, etc.

---

## 4. DATABASE COLLECTIONS (from pgschema.py)

**145 collections** in the document-store pattern (`c_<name>` tables with `doc_id`, `body` jsonb, `pub_id`, `updated_at`).

Key collections for the Team module: `users`, `roles`, `departments`, `settings`, `audit_logs`, `activity_logs`.

Key collections for Quotation: `quotations`, `leads`, `customers`, `projects`, `products`, `packages`, `brands`.

---

## 5. KEY FILES REQUIRING ATTENTION

| File | Status | Action Needed |
|------|--------|---------------|
| `backend/server.py` | 9,350 lines, ~250 endpoints | Audit all endpoints, implement missing ones |
| `backend/pgschema.py` | Schema source of truth | Verify all collections indexed |
| `backend/permissions.py` | RBAC registry | Verify module/action coverage |
| `backend/pgdb.py` | Document store layer | Verify query compilation |
| `frontend/src/App.js` | Route definitions | Verify all routes have pages |
| `frontend/src/pages/*.js` | 41 page components | Audit each for API connectivity |
| `frontend/src/lib/api.js` | Axios client | Verify baseURL and interceptors |
| `frontend/src/context/AuthContext.js` | Auth provider | Verify JWT handling |
| `docker-compose.yml` | Production deploy | Verify Supabase connectivity |
| `.env.local` | Local env | Verify DATABASE_URL |

---

## 6. KNOWN ISSUES FROM PRIOR WORK

1. **Team Module:** Fixed departments endpoint, user profile endpoint, pagination, employee_id/reporting_manager fields
2. **Quotation Module:** Fixed ON CONFLICT ON CONSTRAINT with proper unique constraints, added GET/PATCH/DELETE/PDF endpoints
3. **Database:** Added `c_departments` collection, `department`/`reporting_manager`/`employee_id` indexes on `c_users`
4. **Supabase Connection:** Configured DATABASE_URL pointing to `db.xhzyguxiodftcqcizysz.supabase.co:5432/postgres`

---

## 7. REMAINING WORK (from this master task)

- Complete frontend page-by-page audit (all 41 pages)
- Complete SQL seed data audit
- Complete backend endpoint inventory
- API endpoint comparison matrix (frontend vs backend vs database)
- Implement any genuinely missing endpoints
- Database repair (fix queries, indexes, relationships)
- Frontend API connection repair
- End-to-end testing
- Coolify deployment verification
- Git commit and delivery