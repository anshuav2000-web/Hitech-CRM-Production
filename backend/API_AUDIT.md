# Backend API Audit — Hi-Tech AVL CRM

Generated: 2026-12-07
Source: `backend/server.py` (264 endpoints, ~8,944 lines)

---

## Summary

| Metric | Count |
|--------|-------|
| Total endpoints | 264 |
| GET | 92 |
| POST | 110 |
| PATCH | 36 |
| PUT | 13 |
| DELETE | 13 |
| Modules covered | 25+ |

---

## Endpoint Inventory by Module

### Auth & Core (7)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/` | none | Root health/info |
| POST | `/api/auth/login` | none | JWT login |
| POST | `/api/auth/logout` | auth | Logout |
| GET | `/api/auth/me` | auth | Current user |
| GET | `/api/health` | none | Liveness/readiness |
| GET | `/api/users/roster` | users.view | Simplified user list |
| GET | `/api/users` | users.view | Paginated users |

### Users & RBAC (10)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/users` | users.manage | Create user |
| PATCH | `/api/users/{user_id}` | users.manage | Update user |
| POST | `/api/users/{user_id}/deactivate` | users.manage | Soft delete |
| POST | `/api/users/{user_id}/reactivate` | users.manage | Restore |
| POST | `/api/users/{user_id}/send-welcome-email` | users.manage | Email invite |
| DELETE | `/api/users/{user_id}` | users.manage | Hard delete (superadmin) |
| GET | `/api/roles` | admins.view | List roles |
| POST | `/api/roles` | admins.manage | Create role |
| PATCH | `/api/roles/{role_id}` | admins.manage | Update role |
| DELETE | `/api/roles/{role_id}` | admins.manage | Delete role |

### Permissions (4)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/permissions` | admins.view | Module/action catalog |
| GET | `/api/roles/permissions` | admins.view | Role->perm matrix |
| GET | `/api/audit-logs` | admins.view | Audit trail |
| GET | `/api/audit-logs/{entry_id}` | admins.view | Single entry |
| GET | `/api/audit-logs/record/{record_type}/{record_id}` | admins.view | Record history |

### Leads (16)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/leads` | leads.manage | Create lead |
| POST | `/api/public/leads` | none | Public capture |
| GET | `/api/leads` | leads.view | List (paginated, filtered) |
| GET | `/api/leads/{lead_id}` | leads.view | Get one |
| PATCH | `/api/leads/{lead_id}` | leads.manage | Update |
| DELETE | `/api/leads/{lead_id}` | leads.manage | Soft delete |
| POST | `/api/leads/{lead_id}/stage` | leads.manage | Stage transition |
| GET | `/api/leads/{lead_id}/stage-history` | leads.view | Stage audit |
| GET | `/api/leads/{lead_id}/activities` | leads.view | Activity feed |
| POST | `/api/leads/{lead_id}/activities` | leads.manage | Add activity |
| POST | `/api/leads/{lead_id}/ai-summary` | leads.view | AI summary |
| POST | `/api/leads/{lead_id}/qualify` | leads.manage | Qualification |
| GET | `/api/leads/{lead_id}/qualification` | leads.view | Qual details |
| POST | `/api/leads/{lead_id}/contact-attempts` | leads.manage | Log attempt |
| GET | `/api/leads/{lead_id}/contact-attempts` | leads.view | Attempts |
| POST | `/api/leads/{lead_id}/lost` | leads.manage | Mark lost |
| POST | `/api/leads/{lead_id}/requirements` | leads.manage | Add requirements |
| GET | `/api/leads/{lead_id}/requirements` | leads.view | View requirements |
| POST | `/api/lead-sources` | leads.manage | Create source |

### Quotations & Sales (22)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/quotations` | quotations.manage | Create |
| POST | `/api/quotations/{id}/duplicate` | quotations.manage | Clone |
| POST | `/api/quotations/{id}/share` | quotations.manage | Public link |
| POST | `/api/quotations/{id}/approval` | quotations.manage | Approve/reject |
| GET | `/api/public/quotation/{token}` | none | Public view |
| POST | `/api/quotations/ai-recommend` | quotations.view | AI line items |
| POST | `/api/quotations/{id}/convert-to-sales-order` | quotations.manage | → Sales order |
| POST | `/api/quotations/{id}/convert-to-po` | quotations.manage | → PO |
| POST | `/api/quotations/{id}/convert-to-project` | quotations.manage | → Project |
| POST | `/api/quotations/{id}/convert-to-invoice` | quotations.manage | → Invoice |
| GET | `/api/quotations/{id}/pdf` | quotations.view | PDF download |
| GET | `/api/quotations/{id}/tally-xml` | quotations.view | Tally export |
| POST | `/api/quotations/{id}/tally-push` | quotations.manage | Push to Tally |
| POST | `/api/quotations/{id}/send-webhook` | quotations.manage | Webhook send |
| GET | `/api/quotations` | quotations.view | List |
| GET | `/api/quotations/{id}` | quotations.view | Get one |
| PATCH | `/api/quotations/{id}` | quotations.manage | Update |
| DELETE | `/api/quotations/{id}` | quotations.manage | Delete |
| POST | `/api/quotations/{id}/approval` | quotations.manage | Approve |
| POST | `/api/purchase-orders` | quotations.manage | Create PO |
| GET | `/api/purchase-orders` | quotations.view | List POs |
| PATCH | `/api/purchase-orders/{id}` | quotations.manage | Update PO |
| DELETE | `/api/purchase-orders/{id}` | quotations.manage | Delete PO |

### Brands (10)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/brands` | brands.view | List |
| GET | `/api/brands/{id}` | brands.view | Get one |
| POST | `/api/brands` | brands.manage | Create |
| PUT | `/api/brands/{id}` | brands.manage | Full replace |
| PATCH | `/api/brands/{id}` | brands.manage | Partial update |
| DELETE | `/api/brands/{id}` | brands.manage | Soft delete |
| POST | `/api/brands/{id}/restore` | brands.manage | Restore |
| POST | `/api/brands/{id}/logo` | brands.manage | Upload logo |
| DELETE | `/api/brands/{id}/logo` | brands.manage | Remove logo |
| GET | `/api/brand-access-requests` | brands.view | Access requests |
| POST | `/api/brand-access-requests` | brands.manage | Request access |
| PATCH | `/api/brand-access-requests/{id}` | brands.manage | Approve request |

### Products & Categories (18)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/products` | products.view | List |
| GET | `/api/products/{id}` | products.view | Get one |
| POST | `/api/products` | products.manage | Create |
| PUT | `/api/products/{id}` | products.manage | Full replace |
| PATCH | `/api/products/{id}` | products.manage | Partial update |
| POST | `/api/products/{id}/duplicate` | products.manage | Clone |
| POST | `/api/products/bulk` | products.manage | Bulk import |
| DELETE | `/api/products/{id}` | products.manage | Delete |
| POST | `/api/products/{id}/image` | products.manage | Upload image |
| DELETE | `/api/products/{id}/image` | products.manage | Remove image |
| GET | `/api/categories` | categories.view | List |
| POST | `/api/categories` | categories.manage | Create |
| PATCH | `/api/categories/{id}` | categories.manage | Update |
| DELETE | `/api/categories/{id}` | categories.manage | Delete |
| GET | `/api/product-attributes` | products.view | Attributes |
| POST | `/api/product-attributes` | products.manage | Create attr |
| PATCH | `/api/product-attributes/{id}` | products.manage | Update attr |
| DELETE | `/api/product-attributes/{id}` | products.manage | Delete attr |

### Packages & Inventory (7)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/packages` | products.view | List packages |
| POST | `/api/packages` | products.manage | Create package |
| DELETE | `/api/packages/{id}` | products.manage | Delete package |
| GET | `/api/inventory` | inventory.view | Stock levels |
| GET | `/api/inventory/summary` | inventory.view | Summary |
| POST | `/api/inventory` | inventory.manage | Create stock |
| PUT | `/api/inventory/{id}` | inventory.manage | Full replace |
| PATCH | `/api/inventory/{id}` | inventory.manage | Partial update |

### AMCs (5)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/amcs` | inventory.view | List AMCs |
| GET | `/api/amcs/expiring` | inventory.view | Expiring soon |
| POST | `/api/amcs` | inventory.manage | Create AMC |
| PATCH | `/api/amcs/{id}` | inventory.manage | Update AMC |
| DELETE | `/api/amcs/{id}` | inventory.manage | Delete AMC |

### Projects (15)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/projects` | projects.view | List |
| POST | `/api/projects` | projects.manage | Create |
| PATCH | `/api/projects/{id}` | projects.manage | Update |
| DELETE | `/api/projects/{id}` | projects.manage | Delete |
| GET | `/api/projects/reports` | projects.view | Reports |
| GET | `/api/projects/{id}` | projects.view | Get one |
| GET | `/api/projects/{id}/related` | projects.view | Related data |
| PATCH | `/api/projects/{id}/stage` | projects.manage | Stage change |
| GET | `/api/projects/{id}/activity` | projects.view | Activity feed |
| GET | `/api/projects/{id}/contacts` | projects.view | Contacts |
| POST | `/api/projects/{id}/contacts` | projects.manage | Add contact |
| DELETE | `/api/projects/{id}/contacts/{cid}` | projects.manage | Remove contact |
| GET | `/api/projects/{id}/documents` | projects.view | Documents |
| POST | `/api/projects/{id}/documents` | projects.manage | Upload doc |
| GET | `/api/projects/{id}/integrations` | projects.view | Integrations |
| POST | `/api/projects/{id}/integrations/{int_id}` | projects.manage | Add integration |

### Customers & Contacts (8)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/customers` | customers.view | List |
| POST | `/api/customers` | customers.manage | Create |
| PATCH | `/api/customers/{id}` | customers.manage | Update |
| DELETE | `/api/customers/{id}` | customers.manage | Delete |
| GET | `/api/contacts` | customers.view | List |
| POST | `/api/contacts` | customers.manage | Create |
| PATCH | `/api/contacts/{id}` | customers.manage | Update |
| DELETE | `/api/contacts/{id}` | customers.manage | Delete |

### Accounting (6)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/accounting` | accounting.view | List |
| POST | `/api/accounting` | accounting.manage | Create |
| PATCH | `/api/accounting/{id}` | accounting.manage | Update |
| DELETE | `/api/accounting/{id}` | accounting.manage | Delete |
| GET | `/api/accounting/{id}/pdf` | accounting.view | PDF |
| POST | `/api/accounting/{id}/send-webhook` | accounting.manage | Webhook |

### Invoices (5)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/invoices` | invoices.manage | Create |
| GET | `/api/invoices` | invoices.view | List |
| PATCH | `/api/invoices/{id}` | invoices.manage | Update |
| DELETE | `/api/invoices/{id}` | invoices.manage | Delete |

### Shipments (4)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/shipments` | inventory.view | List |
| POST | `/api/shipments` | inventory.manage | Create |
| PATCH | `/api/shipments/{id}` | inventory.manage | Update |
| DELETE | `/api/shipments/{id}` | inventory.manage | Delete |

### Media (5)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/media/{id}` | none | Serve bytes (public) |
| GET | `/api/media` | media.view | List metadata |
| POST | `/api/media` | media.manage | Upload |
| GET | `/api/media/{id}/info` | none | Metadata (public) |
| DELETE | `/api/media/{id}` | media.manage | Delete |

### Dashboard (8)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/dashboard/stats` | leads.view | KPI cards |
| GET | `/api/dashboard/summary` | leads.view | Summary |
| GET | `/api/dashboard/widgets` | leads.view | Widget grid |
| GET | `/api/dashboard/layout` | leads.view | Saved layout |
| PUT | `/api/dashboard/layout` | leads.manage | Save layout |
| POST | `/api/dashboard/layout/reset` | leads.manage | Reset |
| GET | `/api/dashboard/sales` | leads.view | Sales dashboard |
| GET | `/api/dashboard/executive` | leads.view | Executive |
| GET | `/api/dashboard/executive-detailed` | leads.view | Detailed exec |

### Sidebar (4)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/sidebar/layout` | users.view | Saved layout |
| PUT | `/api/sidebar/layout` | users.manage | Save layout |
| POST | `/api/sidebar/layout/reset` | users.manage | Reset |
| GET | `/api/portal/me` | auth | Portal user |

### Activities & Notifications (8)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/activities` | leads.view | All activities |
| POST | `/api/activities` | leads.manage | Create activity |
| POST | `/api/notifications` | users.manage | Create notification |
| GET | `/api/notifications` | users.view | List notifications |
| PATCH | `/api/notifications/{id}` | users.manage | Mark read |
| DELETE | `/api/notifications/{id}` | users.manage | Delete |
| GET | `/api/notifications/unread-count` | users.view | Badge count |
| GET | `/api/activity-timeline` | leads.view | Timeline view |

### Follow-ups & Tasks (7)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/follow-ups` | leads.manage | Create follow-up |
| GET | `/api/follow-ups` | leads.view | List |
| PATCH | `/api/follow-ups/{id}` | leads.manage | Update |
| DELETE | `/api/follow-ups/{id}` | leads.manage | Delete |
| GET | `/api/tasks` | leads.view | List tasks |
| POST | `/api/tasks` | leads.manage | Create task |
| PATCH | `/api/tasks/{id}` | leads.manage | Update |
| DELETE | `/api/tasks/{id}` | leads.manage | Delete |

### Design Tasks & BOQs (9)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/design-tasks` | projects.manage | Create |
| GET | `/api/design-tasks` | projects.view | List |
| PATCH | `/api/design-tasks/{id}` | projects.manage | Update |
| DELETE | `/api/design-tasks/{id}` | projects.manage | Delete |
| POST | `/api/boqs` | quotations.manage | Create BOQ |
| GET | `/api/boqs` | quotations.view | List |
| GET | `/api/boqs/{id}` | quotations.view | Get one |
| PATCH | `/api/boqs/{id}` | quotations.manage | Update |
| DELETE | `/api/boqs/{id}` | quotations.manage | Delete |

### Negotiations & Lost Leads (6)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/negotiations` | quotations.manage | Create |
| GET | `/api/negotiations` | quotations.view | List |
| PATCH | `/api/negotiations/{id}` | quotations.manage | Update |
| GET | `/api/lost-leads` | leads.view | List lost |
| GET | `/api/lost-leads/analytics` | leads.view | Analytics |
| POST | `/api/leads/{id}/lost` | leads.manage | Mark lost |

### Reports & Search (6)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/reports/generate` | reports.manage | Generate |
| GET | `/api/reports` | reports.view | List |
| GET | `/api/search` | leads.view | Global search |
| GET | `/api/activity-timeline` | leads.view | Timeline |
| GET | `/api/events` | leads.view | Calendar events |
| POST | `/api/events` | leads.manage | Create event |

### Events & Work Orders (10)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/events` | leads.view | List |
| POST | `/api/events` | leads.manage | Create |
| PATCH | `/api/events/{id}` | leads.manage | Update |
| DELETE | `/api/events/{id}` | leads.manage | Delete |
| GET | `/api/work-orders` | projects.view | List |
| POST | `/api/work-orders` | projects.manage | Create |
| PATCH | `/api/work-orders/{id}` | projects.manage | Update |
| DELETE | `/api/work-orders/{id}` | projects.manage | Delete |
| GET | `/api/suppliers` | inventory.view | List |
| POST | `/api/suppliers` | inventory.manage | Create |

### Import & Sync (5)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/import/leads` | leads.manage | CSV import |
| POST | `/api/import/quotation-pdf/parse` | quotations.manage | Parse PDF |
| POST | `/api/import/quotation-pdf/confirm` | quotations.manage | Confirm import |
| POST | `/api/sync/catalog/trigger` | brands.manage | Trigger sync |
| GET | `/api/sync/catalog/status` | brands.view | Sync status |

### Webhooks & Integrations (12)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/webhooks/settings` | system.manage | Webhook config |
| POST | `/api/webhooks/settings` | system.manage | Save config |
| GET | `/api/webhooks/logs` | system.view | Webhook logs |
| POST | `/api/webhooks/test` | system.manage | Test webhook |
| POST | `/api/webhooks/n8n/callback` | none | n8n callback |
| GET | `/api/resend/settings` | system.manage | Resend config |
| POST | `/api/resend/settings` | system.manage | Save Resend |
| GET | `/api/resend/logs` | system.view | Email logs |
| POST | `/api/resend/test` | system.manage | Test email |
| GET | `/api/webhook/whatsapp` | none | WhatsApp verify |
| POST | `/api/webhook/whatsapp` | none | WhatsApp receive |
| POST | `/api/webhook/whatsapp/twilio` | none | Twilio webhook |
| POST | `/api/webhook/zoho` | none | Zoho webhook |

### Meta / Social / Marketing (15)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/meta/status` | system.view | Meta status |
| POST | `/api/meta/connect` | system.manage | Connect Meta |
| POST | `/api/meta/disconnect` | system.manage | Disconnect |
| GET | `/api/meta/campaigns` | marketing.view | Campaigns |
| GET | `/api/social` | marketing.view | Social posts |
| GET | `/api/social-media` | marketing.view | Social media |
| POST | `/api/social` | marketing.manage | Create post |
| POST | `/api/social-media` | marketing.manage | Create |
| PATCH | `/api/social/{id}` | marketing.manage | Update |
| DELETE | `/api/social/{id}` | marketing.manage | Delete |
| GET | `/api/marketing` | marketing.view | Campaigns |
| POST | `/api/marketing` | marketing.manage | Create |
| PATCH | `/api/marketing/{id}` | marketing.manage | Update |
| DELETE | `/api/marketing/{id}` | marketing.manage | Delete |

### Bookings (4)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/bookings` | leads.view | List |
| POST | `/api/bookings` | leads.manage | Create |
| PATCH | `/api/bookings/{id}` | leads.manage | Update |
| DELETE | `/api/bookings/{id}` | leads.manage | Delete |

### Settings (4)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/settings/company` | settings.view | Company info |
| PATCH | `/api/settings/company` | settings.manage | Update company |
| GET | `/api/settings/system` | settings.view | System config |
| PATCH | `/api/settings/system` | settings.manage | Update system |

### Sales Targets (4)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| POST | `/api/sales-targets` | reports.manage | Create target |
| GET | `/api/sales-targets` | reports.view | List targets |
| PATCH | `/api/sales-targets/{id}` | reports.manage | Update target |

### Config (7)
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/config` | settings.view | All config |
| GET | `/api/config/{key}` | settings.view | One config |
| POST | `/api/config/{key}` | settings.manage | Create item |
| PATCH | `/api/config/{key}/{item_id}` | settings.manage | Update item |
| DELETE | `/api/config/{key}/{item_id}` | settings.manage | Delete item |
| POST | `/api/config/{key}/reorder` | settings.manage | Reorder |
| POST | `/api/config/{key}/reset` | settings.manage | Reset |

### Generic Module CRUD (3) — Dynamic
| Method | Path | Permission | Notes |
|--------|------|------------|-------|
| GET | `/api/{module_key}` | {module}.view | List any module |
| POST | `/api/{module_key}` | {module}.manage | Create in module |
| DELETE | `/api/{module_key}/{id}` | {module}.manage | Delete from module |

---

## Permission Coverage

All endpoints use `require_permission(module, action)` or `require_media_manager` / `require_super_admin` / `require_admin_or_super_admin` from `permissions.py`.

| Module | View | Manage |
|--------|------|--------|
| users | ✓ | ✓ |
| admins | ✓ | ✓ |
| brands | ✓ | ✓ |
| products | ✓ | ✓ |
| categories | ✓ | ✓ |
| inventory | ✓ | ✓ |
| customers | ✓ | ✓ |
| orders | ✓ | ✓ |
| quotations | ✓ | ✓ |
| invoices | ✓ | ✓ |
| reports | ✓ | ✓ |
| settings | ✓ | ✓ |
| media | ✓ | ✓ |
| system | ✓ | ✓ |
| leads | ✓ | ✓ |
| projects | ✓ | ✓ |
| marketing | ✓ | ✓ |
| accounting | ✓ | ✓ |

---

## Gaps / Recommendations

1. **Duplicate quotation endpoints**: Both `/api/quotations/{id}` (line 3427) and `/api/quotations/{quote_id}` (line 2069) — verify routing order
2. **Generic module endpoints** (lines 8877-8913) catch-all at end — ensure they don't shadow explicit routes
3. **Webhook endpoints** unauthenticated by design — ensure rate limiting in reverse proxy
4. **Public lead/quotation endpoints** — ensure CORS and validation are strict
5. **Missing PATCH for packages, shipments, suppliers** — only GET/POST/DELETE
6. **No OpenAPI schema generation** — add `app.openapi()` export for client SDK generation

---

## Test Coverage (backend/tests/)

| Test File | Coverage |
|-----------|----------|
| `test_brand_access.py` | Brand access requests |
| `test_brand_catalogue.py` | Brand/product catalogue |
| `test_projects_module.py` | Projects CRUD |
| `test_quotation_components_pdf.py` | Quotation PDF |
| `test_quotation_flow.py` | Quotation lifecycle |
| `test_quotation_pdf_v2.py` | PDF v2 |
| `test_search_notifications.py` | Search + notifications |
| `test_security_patches.py` | Security patches |
| `test_superadmin.py` | Superadmin flows |

---

## Database Collections Referenced

All 143 collections from `pgschema.py` / `database/config/database_config.py` are accessible via the generic endpoints. Explicit routes cover the 25+ core modules.

---

*End of audit*