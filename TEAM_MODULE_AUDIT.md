# TEAM MODULE AUDIT REPORT

**Project:** Hi-Tech AVL CRM — Employee Directory & Roles Module  
**Date:** 2026-12-08  
**URL:** `/team`  
**Auditor:** Senior Full-Stack Developer, Database Architect, RBAC Security Engineer  
**Status:** ❌ BROKEN — Multiple critical gaps in frontend, backend, and database layers

---

## EXECUTIVE SUMMARY

The Team / Employee Directory & Roles module has a functional frontend shell but suffers from **12 critical root causes** preventing production use. The UI renders but lacks pagination, employee ID, reporting manager, employee profiles, department listing API, and proper permission category granularity. Backend endpoints exist for CRUD but lack a departments endpoint, employee profile endpoint, and role-to-user assignment view. Database has no departments collection or reporting manager relationships.

---

## 1. FRONTEND COMPONENT AUDIT — `frontend/src/pages/Team.js`

### Current State

| Feature | Status | Issues |
|---------|--------|--------|
| Employee listing | ⚠️ PARTIAL | No pagination; shows all records at once |
| Search by name/email/extension/phone | ✅ WORKS | Client-side filter only; no server-side search |
| Filter by department | ✅ WORKS | Hardcoded DEPARTMENTS array; not from database |
| Filter by role | ❌ MISSING | No role filter control |
| Add staff member | ⚠️ PARTIAL | Missing employee_id, reporting_manager fields |
| Edit employee | ✅ WORKS | Missing reporting manager field |
| View employee profile | ❌ MISSING | No profile view modal/page |
| Activate/deactivate | ❌ MISSING | No UI controls; only backend endpoints exist |
| Delete employee | ⚠️ PARTIAL | Hard delete only; no confirmation safeguards |
| Role management matrix | ⚠️ PARTIAL | Shows roles but not assigned employees per role |
| Create custom role | ✅ WORKS | Limited permission granularity (8 modules only) |
| Permission assignment | ❌ MISSING | 7 permission levels not supported; only view/manage |

### Missing Fields in Add/Edit Staff Form

| Required Field | Present? | Notes |
|---------------|----------|-------|
| Full name | ✅ | |
| Work email | ✅ | |
| Contact number | ✅ | |
| Extension number | ✅ | |
| Department | ✅ | Hardcoded list, not from DB |
| Designation | ✅ | |
| Employee ID | ❌ MISSING | Not in form or model |
| Reporting manager | ❌ MISSING | Not in form or model |
| Assigned role | ✅ | Dropdown from roles API |
| Account status | ❌ MISSING | No is_active toggle in form |
| Login access | ❌ MISSING | No login access flag |

### UI/UX Issues

| Issue | Location | Impact |
|-------|----------|--------|
| No pagination | Table renders all users | Performance degradation with large datasets |
| Empty state not handled | `filteredUsers.length === 0` | No "no results" message |
| No loading state during save | `submitUser` | Button shows no feedback during API call |
| No error notification per-field | `err` state only | Global error only, no inline validation |
| Role matrix doesn't show assigned employees | Roles tab | Cannot see which users have which role |
| Delete without soft-delete confirmation | `removeUser` | Immediate deletion without safeguards |

---

## 2. BACKEND API AUDIT — `backend/server.py`

### Existing Endpoints

| Endpoint | Method | Line | Status | Auth Required | Purpose |
|----------|--------|------|--------|---------------|---------|
| `/users/roster` | GET | 1472 | ✅ WORKS | Any user | Minimal id→name lookup |
| `/users` | GET | 1478 | ✅ WORKS | `require_admin` | List all users (no pagination) |
| `/users` | POST | 1483 | ✅ WORKS | `require_user_manager` | Create user |
| `/users/{id}` | PATCH | 1529 | ✅ WORKS | `require_user_manager` | Update user |
| `/users/{id}/deactivate` | POST | 1595 | ✅ WORKS | `require_user_manager` | Deactivate user |
| `/users/{id}/reactivate` | POST | 1625 | ✅ WORKS | `require_user_manager` | Reactivate user |
| `/users/{id}/send-welcome-email` | POST | 1643 | ✅ WORKS | `require_admin` | Send onboarding email |
| `/users/{id}` | DELETE | 1709 | ✅ WORKS | `require_user_manager` | Delete/deactivate user |
| `/roles` | GET | 1758 | ✅ WORKS | Any user | List all roles |
| `/roles` | POST | 1763 | ✅ WORKS | `require_superadmin` | Create role |
| `/roles/{id}` | PATCH | 1784 | ✅ WORKS | `require_superadmin` | Update role |
| `/roles/{id}` | DELETE | 1812 | ✅ WORKS | `require_superadmin` | Delete/deactivate role |
| `/permissions` | GET | 1846 | ✅ WORKS | Any user | List permission vocabulary |

### Missing Critical Endpoints

| Endpoint | Method | Priority | Purpose |
|----------|--------|----------|---------|
| `/departments` | GET | 🔴 CRITICAL | List departments dynamically from DB |
| `/departments` | POST | 🔴 CRITICAL | Create department |
| `/users/{id}/profile` | GET | 🔴 CRITICAL | View detailed employee profile |
| `/roles/{id}/users` | GET | 🟡 HIGH | List employees assigned to a role |
| `/users` | GET | 🟡 HIGH | Add pagination (limit/offset) |
| `/users` | GET | 🟡 HIGH | Add server-side search/filter |

### Model Gaps

| Model | Missing Fields | Impact |
|-------|---------------|--------|
| `UserCreate` | `employee_id`, `reporting_manager`, `is_active` | Cannot create employees with these fields |
| `UserUpdate` | `employee_id`, `reporting_manager`, `is_active` | Cannot update these fields |

### Permission Granularity Issues

The `permissions.py` `MODULES` registry has only 15 modules with `view`/`manage` actions. The task requires:
- 19 permission categories (Dashboard, Sales & CRM, Leads, Pipeline, Customers, Contacts, Companies, Opportunities, Activities & Calls, Follow-Up Scheduler, Quotations, Projects, Tasks & To Dos, Work Orders, Purchase Orders, Products & Catalog, Packages & Bundles, Inventory, Team Management, Reports, Settings)
- 7 permission levels (View, Create, Edit, Delete, Approve, Export, Manage)

---

## 3. DATABASE SCHEMA AUDIT — `backend/pgschema.py`

### Collections Relevant to Team Module

| Collection | Table | Status | Purpose |
|------------|-------|--------|---------|
| `c_users` | users | ✅ EXISTS | Employee/staff records |
| `c_roles` | roles | ✅ EXISTS | Role definitions with permissions |
| `c_schema_migrations` | schema_migrations | ✅ EXISTS | Migration tracking |

### Missing Database Structures

| Structure | Status | Required For |
|-----------|--------|--------------|
| `c_departments` table | ❌ MISSING | Dynamic department listing |
| `reporting_manager` field | ❌ MISSING | Manager-employee hierarchy |
| `employee_id` field | ❌ MISSING | Unique employee identifier |
| Department → User relationship | ❌ MISSING | Filter users by department from DB |
| Manager → Employee relationship | ❌ MISSING | Reporting hierarchy queries |

### User Document Structure (c_users)

```json
{
  "id": "uuid",
  "name": "string",
  "email": "string",
  "password_hash": "string",
  "temp_password": "string",
  "role": "string",
  "department": "string",
  "designation": "string",
  "phone": "string",
  "extension": "string",
  "allowed_brands": ["string"],
  "is_active": true,
  "created_at": "ISO",
  "updated_at": "ISO"
}
```

**Missing:** `employee_id`, `reporting_manager`

---

## 4. RBAC / AUTHORIZATION AUDIT — `backend/permissions.py`

### Current Module Registry (15 modules)

| Module | Actions | Status |
|--------|---------|--------|
| users | view, manage | ✅ |
| admins | view, manage | ✅ |
| brands | view, manage | ✅ |
| products | view, manage | ✅ |
| categories | view, manage | ✅ |
| inventory | view, manage | ✅ |
| customers | view, manage | ✅ |
| orders | view, manage | ✅ |
| quotations | view, manage | ✅ |
| invoices | view, manage | ✅ |
| reports | view, manage | ✅ |
| settings | view, manage | ✅ |
| media | view, manage | ✅ |
| system | view, manage | ✅ |

### Required Permission Categories (19 total)

Missing modules:
- Dashboard
- Sales & CRM (partial - "orders" exists)
- Leads (missing)
- Pipeline (missing)
- Contacts (missing)
- Companies (missing)
- Opportunities (missing)
- Activities & Calls (missing)
- Follow-Up Scheduler (missing)
- Tasks & To Dos (missing)
- Work Orders (missing)
- Purchase Orders (partial - "orders" exists)
- Products & Catalog (partial - "products" + "categories" exist)
- Packages & Bundles (missing)
- Inventory (exists)
- Team Management (partial - "users" exists)
- Reports (exists)
- Settings (exists)

### Required Permission Levels (7 total)

Current: `view`, `manage` only  
Required: `view`, `create`, `edit`, `delete`, `approve`, `export`, `manage`

---

## 5. DATA FLOW ISSUES

### Broken Connections

```
┌─────────────────────────────────────────────────────────────────┐
│ TEAM MODULE DATA FLOW GAPS                                       │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  Frontend (Team.js)                                             │
│    │                                                            │
│    ├── GET /users        ───►  ✅ Returns users (no pagination)│
│    ├── GET /roles        ───►  ✅ Returns roles               │
│    ├── GET /permissions  ───►  ✅ Returns permission vocab     │
│    ├── GET /departments  ───►  ❌ ENDPOINT MISSING            │
│    ├── POST /users       ───►  ⚠️ Missing employee_id field   │
│    │                          Missing reporting_manager        │
│    │                          Missing is_active field          │
│    ├── GET /users/{id}   ───►  ❌ ENDPOINT MISSING (profile)  │
│    └── GET /roles/{id}/users ───►  ❌ ENDPOINT MISSING        │
│                                                                 │
│  Backend (server.py)                                            │
│    │                                                            │
│    ├── UserCreate model ───►  ⚠️ Missing employee_id,          │
│    │                           reporting_manager, is_active   │
│    ├── UserUpdate model ───►  ⚠️ Missing same fields           │
│    ├── /departments     ───►  ❌ ENDPOINT MISSING              │
│    └── c_departments    ───►  ❌ COLLECTION MISSING             │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```

---

## 6. ROOT CAUSES IDENTIFIED

| # | Root Cause | Severity | Affected Layer |
|---|------------|----------|----------------|
| 1 | No `/departments` API endpoint | 🔴 CRITICAL | Backend |
| 2 | No `c_departments` collection | 🔴 CRITICAL | Database |
| 3 | No employee profile endpoint | 🔴 CRITICAL | Backend |
| 4 | No role→users assignment endpoint | 🟡 HIGH | Backend |
| 5 | No pagination on `/users` list | 🟡 HIGH | Backend + Frontend |
| 6 | Missing `employee_id` field | 🟡 HIGH | Backend model + Frontend form |
| 7 | Missing `reporting_manager` field | 🟡 HIGH | Backend model + Frontend form |
| 8 | Missing `is_active` in create form | 🟡 HIGH | Frontend form |
| 9 | Permission granularity too coarse | 🟡 HIGH | Backend permissions.py |
| 10 | Role matrix doesn't show assigned users | 🟢 MEDIUM | Frontend |
| 11 | Departments hardcoded, not from DB | 🟢 MEDIUM | Frontend |
| 12 | No employee status toggle UI | 🟢 MEDIUM | Frontend |

---

## 7. FILES REQUIRING CHANGES

### Backend Files
| File | Changes Needed |
|------|----------------|
| `backend/server.py` | Add `/departments` GET/POST, `/users/{id}/profile` GET, `/roles/{id}/users` GET, pagination on `/users`, enhance UserCreate/UserUpdate models |
| `backend/permissions.py` | Add 19 modules, 7 permission levels |
| `backend/pgschema.py` | Add `departments` collection, `reporting_manager` index, `employee_id` index |

### Frontend Files
| File | Changes Needed |
|------|----------------|
| `frontend/src/pages/Team.js` | Add pagination, employee ID, reporting manager, profile view, role matrix with assigned users, department filter from API, status toggle, employee ID display |

### Database Files
| File | Changes Needed |
|------|----------------|
| `backend/pgschema.py` | Add `departments` to COLLECTIONS list, add indexes |
| New migration SQL | Create departments seed data, add employee_id/reporting_manager fields |

---

## 8. TESTING SCENARIOS

| # | Test | Expected Result |
|---|------|-----------------|
| 1 | Open /team page | Employee directory loads with real records |
| 2 | Search employees by name | Filtered results returned |
| 3 | Filter by department | Only employees in that department shown |
| 4 | Add new employee | Record created in DB, directory refreshes |
| 5 | Edit employee | Changes saved and reflected |
| 6 | Create custom role | Role saved with permissions |
| 7 | Assign role to employee | Employee's role updated |
| 8 | Deactivate employee | is_active = false, cannot log in |
| 9 | Reactivate employee | is_active = true, can log in |
| 10 | Delete employee with records | Soft-deactivated instead of hard delete |
| 11 | View permissions endpoint | Returns 19 modules with 7 actions each |
| 12 | Refresh page | Data persists in PostgreSQL |

---

## NEXT STEPS

1. **Phase 1:** Add `/departments` endpoint and `c_departments` collection
2. **Phase 2:** Enhance UserCreate/UserUpdate models with employee_id, reporting_manager, is_active
3. **Phase 3:** Add `/users/{id}/profile` and `/roles/{id}/users` endpoints
4. **Phase 4:** Add pagination to `/users` list endpoint
5. **Phase 5:** Expand permissions.py with 19 modules and 7 action levels
6. **Phase 6:** Rewrite Team.js frontend with all required features
7. **Phase 7:** Create migration SQL files for departments and new fields