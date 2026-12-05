# CODEBASE_AUDIT

Generated during repair sprint on branch `feat/pro-crm-overhaul`.
Database: not reachable (no active tunnel). Backend runtime/API behavior therefore unverified.
Status values: PASS / FAIL / BLOCKED / NOT APPLICABLE. Untested connections are BLOCKED, never PASS.

## Build verification (frontend)
- `npm run build`: Compiled successfully with zero warnings.

## Pages repaired (premium UI)
| Page | UI | API | Database | Buttons | Forms | Tests | Status |
|---|---|---|---|---|---|---|---|
| Login | PASS | BLOCKED | BLOCKED | PASS | PASS | BLOCKED | BLOCKED |
| Dashboard | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |

## Changes in this sprint
- `frontend/src/components/ThemeProvider.jsx` — light/dark persistence + system preference.
- `frontend/src/index.css` — dark-mode design tokens, theme-aware `.glass`/`.card`/`.input` classes.
- `frontend/src/components/layout/Header.jsx` — theme toggle + accessible user/profile menu.
- `frontend/src/pages/Dashboard.js` — premium glass KPI cards, dark-mode text, sticky header.
- `frontend/src/pages/Login.js` — premium glassmorphism login with dark mode.
- Design system migrated to sole primary brand `#2B579A` (tints: bg `#EEF3FA`/border `#C9D8EC`, darker `#234A7E`/active `#1E4074`); semantic status colors (emerald/amber/rose) preserved.

## Repository
- Branch: `feat/pro-crm-overhaul` (backup: `backup/before-crm-upgrade`)
- Working tree clean after initial repair commit.

## Pages (frontend/src/pages)
39 pages exist. Routing in App.js covers all listed pages with protected/public split.

| Page | Route | UI | API | Database | Buttons | Forms | Tests | Status |
|---|---|---|---|---|---|---|---|---|
| Login | /login | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Dashboard | / | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Leads | /leads | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| LeadForm | /leads/new | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| LeadDetail | /leads/:id | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Pipeline | /pipeline | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Quotations | /quotations | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| QuotationBuilder | /quotations/new | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Catalog | /catalog | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Packages | /packages | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Shipments | /shipments | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Inventory | /inventory | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| AMCs | /amcs | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Projects | /projects | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| ProjectDetail | /projects/:id | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Customers | /customers | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Contacts | /contacts | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Accounting | /accounting | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Calendar | /calendar | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Tasks | /tasks | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| WorkOrders | /work-orders | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Suppliers | /suppliers | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| SocialMedia | /social | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| DigitalMarketing | /marketing | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| BookingSystem | /booking | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| CustomerPortal | /portal | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| CompanySettings | /settings/company | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| SystemSettings | /settings/system | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Team | /team | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Integrations | /integrations | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Import | /import | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Webhooks | /webhooks | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| ResendSettings | /resend | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| Qualification | /qualification | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| FollowUps | /follow-ups | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| DesignTeam | /design-team | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| BoqGenerator | /boq-generator | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| PurchaseOrders | /purchase-orders | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| GenericModulePage | /module/:moduleName | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| PublicLeadForm | /capture | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |
| PublicQuotation | /public/quotation/:token | PASS | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED | BLOCKED |

## Backend
- backend/server.py present; FastAPI routes not runtime-tested (no DB).
- Supabase schema: SUPABASE_SCHEMA.sql / SUPABASE_SEED_DATA.sql present; not modified.
- No migrations executed.

## Blocker
PostgreSQL/Supabase not reachable from this environment (tunnel to 127.0.0.1:15432 not active). All API/database-dependent rows remain BLOCKED until a working `DATABASE_URL` is available.
