# Migration Guidelines

## Overview

This directory contains versioned migrations for the Hi-Tech CRM database. Migrations are managed by the Python migration runner in `backend/migrations.py` and related modules.

## Migration Principles

1. **ADDITIVE ONLY** - No migration may drop a collection, drop a field, or rename a key. Existing documents must keep working untouched after every migration.

2. **IDEMPOTENT** - Every migration must be safe to run repeatedly. Index creation is naturally idempotent; `update_many`/`$set` calls no-op on re-run.

3. **SEEDED FROM CURRENT BEHAVIOUR** - New config collections are seeded from constants hard-coded in the application, so switching to config-driven values is behaviour-preserving.

4. **FORWARD ONLY** - There is no `down`. A bad migration is superseded by a new one.

## Migration Structure

Migrations are defined in:
- `backend/migrations.py` - Core migrations (m001-m023)
- `backend/migrations_brands.py` - Brand master list, categories, product schema (m014-m018)
- `backend/migrations_seed_data.py` - Catalogue and demo team seeding (m011-m012)
- `backend/migrations_staff.py` - Real staff directory import (m013)
- `backend/migrations_superadmin.py` - Super Admin system, media, audit, roles (m019-m023)

## Running Migrations

```bash
# Run all pending migrations
python -m backend.migrations

# Migrations also run automatically on FastAPI startup
```

## Migration Registry

Applied migrations are tracked in the `schema_migrations` collection:
```json
{
  "id": "m001",
  "name": "seed_config_sets",
  "applied_at": "2026-01-01T00:00:00Z",
  "status": "applied"
}
```

A cross-process lock (`schema_migration_lock`) prevents multiple workers from running migrations simultaneously.

## Creating New Migrations

1. Add a new async function in the appropriate migration module
2. Register it in the `MIGRATIONS` list in `backend/migrations.py`
3. Follow the naming convention: `mXXX_description`
4. Ensure idempotency (use `$setOnInsert`, check existence before insert)
5. Test on a copy of production data before deploying

## Version History

| ID | Name | Description |
|----|------|-------------|
| m001 | seed_config_sets | Seed CRM config sets from hard-coded defaults |
| m002 | layout_collections | Per-user dashboard/sidebar layout stores |
| m003 | indexes | Indexes for fields added by upgrade |
| m004 | backfill_stage_ids | Add leads.stage_id alongside stage slug |
| m005 | backfill_stage_history | Seed stage_history from creation date |
| m006 | project_enrichment | Give projects stable project_no and default stage |
| m007 | po_direction | Tag existing POs as supplier-side |
| m008 | fix_duplicate_suppliers | Remove supplier rows duplicated by startup seed bug |
| m009 | mark_terminal_lead_stages | Flag won/lost stages on lead_stages config |
| m010 | seed_lead_sources | Expose LEAD_SOURCES as admin-configurable set |
| m011 | seed_catalog | Real brands + product model names, prices pending |
| m012 | seed_demo_employees | Fictional demo accounts for permissions/routing |
| m013 | import_staff_directory | 43-person staff directory from floor sheet |
| m014 | apply_master_brand_list | 21 approved brands, archive others |
| m015 | seed_product_categories | Normalize catalogue taxonomy |
| m016 | add_product_schema | Add brand_id, category_id, slug with backfill |
| m017 | clean_duplicates | Remove duplicate products/brands, fix invalid emails |
| m018 | archive_products_and_merge_categories | Archive non-approved brand products, merge categories |
| m019 | media_and_audit_indexes | Indexes for media and audit_logs |
| m020 | super_admin_role | Explicit Super Admin role with full permissions |
| m021 | brand_master_fields | Logo pointer, status vocabulary for brands |
| m022 | product_media_and_brand_integrity | Image/stock fields, repair dangling brand pointers |
| m023 | repair_role_permission_vocabulary | Fix malformed permission names from m020 |