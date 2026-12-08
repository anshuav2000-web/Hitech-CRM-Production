# TEAM DATABASE AUDIT REPORT

**Project:** Hi-Tech AVL CRM — Employee Directory & Roles Module  
**Date:** 2026-12-08  
**Database:** PostgreSQL 16 (Supabase compatible)  
**Schema Source:** `backend/pgschema.py`, `SUPABASE_SCHEMA.sql`

---

## EXECUTIVE SUMMARY

The database uses a document-store pattern (one table per collection with `doc_id`, `body` jsonb, `pub_id`, `updated_at`). The `c_users` and `c_roles` collections exist but are missing critical structures for the Team module: no `c_departments` collection, no `employee_id` or `reporting_manager` fields on users, and no department-to-user relationship indexes.

---

## 1. EXISTING TABLES FOR TEAM MODULE

### c_users — Employee/Staff Records

```sql
CREATE TABLE c_users (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_users_pub_id ON c_users (pub_id);
CREATE INDEX ix_c_users_body ON c_users USING gin (body jsonb_path_ops);
CREATE INDEX ix_c_users_updated_at ON c_users (updated_at);
CREATE UNIQUE INDEX ux_c_users_id ON c_users ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
CREATE UNIQUE INDEX ux_c_users_email ON c_users ((body #>> '{email}')) WHERE ((body #>> '{email}') IS NOT NULL);
CREATE INDEX ix_c_users_role ON c_users ((body #>> '{role}'));
CREATE INDEX ix_c_users_name ON c_users ((body #>> '{name}'));
```

**Body JSON Structure:**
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
  "created_at": "ISO-8601",
  "updated_at": "ISO-8601"
}
```

**Missing Fields:**
- `employee_id` — unique employee identifier (e.g., "EMP-001")
- `reporting_manager` — reference to manager's user id

**Missing Indexes:**
- `ix_c_users_department` — for filtering users by department
- `ix_c_users_reporting_manager` — for reporting hierarchy queries
- `ux_c_users_employee_id` — unique constraint on employee_id

### c_roles — Role Definitions

```sql
CREATE TABLE c_roles (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_roles_pub_id ON c_roles (pub_id);
CREATE INDEX ix_c_roles_body ON c_roles USING gin (body jsonb_path_ops);
CREATE INDEX ix_c_roles_updated_at ON c_roles (updated_at);
CREATE UNIQUE INDEX ux_c_roles_id ON c_roles ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
CREATE UNIQUE INDEX ux_c_roles_name ON c_roles ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
```

**Body JSON Structure:**
```json
{
  "id": "uuid",
  "name": "string",
  "display_name": "string",
  "description": "string",
  "permissions": ["string"],
  "is_system": false,
  "created_by": "string",
  "created_at": "ISO-8601",
  "updated_at": "ISO-8601"
}
```

---

## 2. MISSING TABLES

### c_departments — Department Master (REQUIRED)

This table does not exist and must be created.

```sql
CREATE TABLE c_departments (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- Indexes
CREATE INDEX ix_c_departments_pub_id ON c_departments (pub_id);
CREATE INDEX ix_c_departments_body ON c_departments USING gin (body jsonb_path_ops);
CREATE INDEX ix_c_departments_updated_at ON c_departments (updated_at);
CREATE UNIQUE INDEX ux_c_departments_id ON c_departments ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
CREATE UNIQUE INDEX ux_c_departments_name ON c_departments ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);
```

**Body JSON Structure:**
```json
{
  "id": "uuid",
  "name": "string",
  "description": "string",
  "is_active": true,
  "created_at": "ISO-8601",
  "updated_at": "ISO-8601"
}
```

**Required Departments (11 total):**
1. Management
2. Sales
3. Marketing
4. Service
5. AMC & Tender
6. Application Engineering
7. Design Team
8. Store & Warehouse
9. Accounts & Finance
10. Administration
11. HR Department

---

## 3. RELATIONSHIP MAP

```
┌─────────────────────────────────────────────────────────────────────────────┐
                        TEAM MODULE DATABASE RELATIONSHIPS
└─────────────────────────────────────────────────────────────────────────────┘

c_departments (1) ──────< (N) c_users
    │                            │
    │                            ├── role ───────────► c_roles
    │                            │
    │                            └── reporting_manager ─► c_users (self-ref)
    │
    └── name ───────────────────► department filter on c_users

c_roles (1) ─────────────────────< (N) c_users (via role field)
    │
    ├── permissions[] ───────────► permission vocabulary
    │
    └── is_system ───────────────► protects built-in roles from deletion

c_users (1) ───────────────────< (N) c_users (reporting_manager self-reference)
    │
    ├── created_by ─────────────► audit trail
    ├── updated_at ─────────────► last modification
    └── is_active ──────────────► account status (active/deactivated)
```

---

## 4. INDEX REQUIREMENTS

### New Indexes for c_users

| Index Name | Columns | Type | Purpose |
|------------|---------|------|---------|
| `ix_c_users_department` | `(body #>> '{department}')` | btree | Filter users by department |
| `ix_c_users_reporting_manager` | `(body #>> '{reporting_manager}')` | btree | Find employees reporting to a manager |
| `ux_c_users_employee_id` | `(body #>> '{employee_id}')` | unique | Unique employee identifier constraint |

### New Indexes for c_departments

| Index Name | Columns | Type | Purpose |
|------------|---------|------|---------|
| `ix_c_departments_name` | `(body #>> '{name}')` | btree | Lookup department by name |
| `ux_c_departments_name` | `(body #>> '{name}')` | unique | Unique department names |

---

## 5. MIGRATION SQL

### Migration: Add Departments Collection and User Fields

```sql
-- ===========================================================================
-- Migration: Team Module — Departments + Employee Fields
-- Version: m034
-- ===========================================================================

-- Create c_departments table
CREATE TABLE IF NOT EXISTS c_departments (
    doc_id     text PRIMARY KEY,
    body       jsonb NOT NULL,
    pub_id     text,
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_c_departments_pub_id ON c_departments (pub_id);
CREATE INDEX IF NOT EXISTS ix_c_departments_body ON c_departments USING gin (body jsonb_path_ops);
CREATE INDEX IF NOT EXISTS ix_c_departments_updated_at ON c_departments (updated_at);
CREATE UNIQUE INDEX IF NOT EXISTS ux_c_departments_id ON c_departments ((body #>> '{id}')) WHERE ((body #>> '{id}') IS NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS ux_c_departments_name ON c_departments ((body #>> '{name}')) WHERE ((body #>> '{name}') IS NOT NULL);

-- Add indexes to c_users for department and reporting_manager
CREATE INDEX IF NOT EXISTS ix_c_users_department ON c_users ((body #>> '{department}'));
CREATE INDEX IF NOT EXISTS ix_c_users_reporting_manager ON c_users ((body #>> '{reporting_manager}'));

-- Seed default departments
INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_management', '{"id":"dept_management","name":"Management","description":"Executive and senior management","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_management')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_sales', '{"id":"dept_sales","name":"Sales","description":"Sales and business development team","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_sales')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_marketing', '{"id":"dept_marketing","name":"Marketing","description":"Marketing and brand promotion","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_marketing')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_service', '{"id":"dept_service","name":"Service","description":"Customer service and support","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_service')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_amc_tender', '{"id":"dept_amc_tender","name":"AMC & Tender","description":"Annual Maintenance Contracts and tender management","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_amc_tender')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_app_eng', '{"id":"dept_app_eng","name":"Application Engineering","description":"Application engineering and technical solutions","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_app_eng')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_design', '{"id":"dept_design","name":"Design Team","description":"CAD design and system design team","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_design')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_warehouse', '{"id":"dept_warehouse","name":"Store & Warehouse","description":"Inventory, store and warehouse operations","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_warehouse')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_accounts', '{"id":"dept_accounts","name":"Accounts & Finance","description":"Accounts, finance and billing","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_accounts')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_admin', '{"id":"dept_admin","name":"Administration","description":"General administration and office management","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_admin')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

INSERT INTO c_departments (doc_id, body, pub_id) VALUES
('dept_hr', '{"id":"dept_hr","name":"HR Department","description":"Human resources and personnel management","is_active":true,"created_at":"2026-12-08T00:00:00Z","updated_at":"2026-12-08T00:00:00Z"}', 'dept_hr')
ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, updated_at = now();

-- Verify
SELECT doc_id, body->>'name' as department_name, body->>'is_active' as is_active
FROM c_departments
ORDER BY body->>'name';
```

---

## 6. DATA INTEGRITY CHECKLIST

| Check | Status | Action |
|-------|--------|--------|
| All users have valid department values | 📋 PENDING | Backfill null departments to "Sales" |
| All users have valid role values | 📋 PENDING | Validate against c_roles |
| No duplicate emails | ✅ EXISTING | `ux_c_users_email` constraint |
| No duplicate employee_ids | ❌ MISSING | Create `ux_c_users_employee_id` |
| Reporting manager references valid user | ❌ MISSING | Application-level validation |
| Department references valid department | ❌ MISSING | Application-level validation (no FK in doc-store) |

---

## 7. ROLLBACK STRATEGY

All migrations are additive only:
- **Rollback:** New migration that sets `is_active = false` on departments collection
- **No DROP TABLE or DELETE operations**
- **No field removals** from existing user documents

---

## 8. CONCLUSION

The database foundation supports the Team module but requires:
1. **Immediate:** Create `c_departments` table with 11 seed departments
2. **Immediate:** Add `department`, `reporting_manager`, `employee_id` indexes on `c_users`
3. **Medium:** Add `employee_id` and `reporting_manager` fields to user documents via application logic