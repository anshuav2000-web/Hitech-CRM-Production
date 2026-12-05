# MODULE_AUDIT — Hi-Tech AVL CRM

Branch: `feat/pro-crm-overhaul`

## Safety Confirmation
- No production database accessed
- Module statuses marked BLOCKED where live database verification is required
- No fake data presented as real persisted data

---

## Module Inventory

| Module | Frontend | Backend | CRUD | Routing | Permissions | Status | Notes |
|---|---|---|---|---|---|---|---|
| Dashboard | ✓ | ✓ | Partial (read) | ✓ | ✓ | BLOCKED | Requires DB for KPI data |
| Leads | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Lead Detail | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Lead Form | ✓ | ✓ | Create | ✓ | ✓ | BLOCKED | Requires DB |
| Pipeline | ✓ | ✓ | Read | ✓ | ✓ | BLOCKED | Requires DB |
| Quotations | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Quotation Builder | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Quotation PDF | — | ✓ | Read | — | ✓ | BLOCKED | Backend-only endpoint |
| Catalog | ✓ | ✓ | Read | ✓ | ✓ | BLOCKED | Requires DB |
| Packages | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Shipments | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Inventory | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| AMCs | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Accounting | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Calendar | ✓ | Partial | Partial | ✓ | ✓ | BLOCKED | Fixed route → `/api/events` |
| Tasks | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Work Orders | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Suppliers | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Social Media | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Digital Marketing | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Booking System | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Customer Portal | ✓ | Partial | Read | ✓ | ✓ | BLOCKED | Fixed route → `/api/portal/me` |
| Company Settings | ✓ | ✓ | Read/Write | ✓ | Admin | BLOCKED | Requires DB |
| System Settings | ✓ | ✓ | Read/Write | ✓ | Admin | BLOCKED | Requires DB |
| Team | ✓ | ✓ | Full | ✓ | Admin | BLOCKED | Requires DB |
| Integrations | ✓ | ✓ | Read/Write | ✓ | Admin | BLOCKED | Requires DB |
| Import | ✓ | ✓ | Write | ✓ | Admin | BLOCKED | Requires DB |
| Webhooks | ✓ | ✓ | Read/Write | ✓ | Admin | BLOCKED | Requires DB |
| Resend Settings | ✓ | ✓ | Read/Write | ✓ | Admin | BLOCKED | Requires DB |
| Generic Module | ✓ | Partial | Read | ✓ | ✓ | FIXED | Path segment fixed, fake data removed |
| Qualification | ✓ | ✓ | Read/Write | ✓ | ✓ | BLOCKED | Requires DB |
| Follow-ups | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Design Team | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| BOQ Generator | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Purchase Orders | ✓ | ✓ | Full | ✓ | ✓ | BLOCKED | Requires DB |
| Public Lead Form | ✓ | ✓ | Write | Public | — | BLOCKED | Requires DB |
| Public Quotation | ✓ | ✓ | Read | Public | — | BLOCKED | Requires DB |

## Status Key
- **PASS** — Frontend builds, backend route exists, API contract verified statically
- **BLOCKED** — Cannot verify runtime behavior without live database (DATABASE_URL / SSH tunnel not active)
- **FIXED** — Bug was identified and fixed in source code

## Modules with No Backend Route
None — all frontend API calls have corresponding backend routes (after fixes applied).

## Modules with Fake Data (Removed)
- GenericModulePage.jsx — Had hardcoded 3 sample records in `.catch()` handler. **Removed.**

## Authentication/Permissions Notes
- Frontend `Protected` component mirrors backend `is_admin_role()` — includes `admin`, `superadmin`, `management` roles
- Admin-only routes: `/team`, `/integrations`, `/import`, `/webhooks`, `/resend`
- All other routes: authenticated users only
