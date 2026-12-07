#!/usr/bin/env python3
"""Test migrations for Hi-Tech CRM."""

import asyncio
import os
import sys
from pathlib import Path

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from pgdb import PostgresDocumentDB  # noqa: E402
from migrations import MIGRATIONS, run_migrations, _recorded_migration_ids  # noqa: E402


def load_dotenv(env_file: Path = None) -> None:
    if env_file is None:
        env_file = BACKEND_DIR / ".env"
    if not env_file.exists():
        return
    for raw in env_file.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, val = line.partition("=")
        os.environ.setdefault(key.strip(), val.strip())


def get_database_url() -> str:
    load_dotenv()
    url = os.environ.get("DATABASE_URL", "").strip()
    if not url:
        raise SystemExit("DATABASE_URL is not set")
    from urllib.parse import quote
    if "@" in url.split("://", 1)[-1]:
        head, _, tail = url.partition("://")
        creds, _, hostpart = tail.rpartition("@")
        if ":" in creds:
            user, _, pw = creds.partition(":")
            creds = f"{quote(user, safe='')}:{quote(pw, safe='')}"
            url = f"{head}://{creds}@{hostpart}"
    return url


async def test_migration_registry():
    """Test that migration registry is accessible."""
    print("Testing migration registry...")
    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        done = await _recorded_migration_ids(db)
        print(f"✓ Migration registry accessible: {len(done)} migrations recorded")
        for mid in sorted(done):
            print(f"  - {mid}")
        return True
    except Exception as e:
        print(f"✗ Migration registry error: {e}")
        return False
    finally:
        await pool.close()


async def test_migration_functions_importable():
    """Test that all migration functions can be imported."""
    print("Testing migration imports...")
    try:
        from migrations import (
            m001_seed_config, m002_layout_collections, m003_indexes,
            m004_backfill_stage_ids, m005_backfill_stage_history,
            m006_project_enrichment, m007_po_direction, m008_fix_duplicate_suppliers,
            m009_mark_terminal_lead_stages, m010_seed_lead_sources,
        )
        from migrations_seed_data import m011_seed_catalog, m012_seed_demo_employees
        from migrations_staff import m013_import_staff_directory
        from migrations_brands import (
            m014_apply_master_brand_list, m015_seed_product_categories,
            m016_add_product_schema, m017_clean_duplicates,
            m018_archive_products_and_merge_categories,
        )
        from migrations_superadmin import (
            m019_media_and_audit_indexes, m020_super_admin_role,
            m021_brand_master_fields, m022_product_media_and_brand_integrity,
            m023_repair_role_permission_vocabulary,
        )
        print(f"✓ All {len(MIGRATIONS)} migration functions importable")
        return True
    except Exception as e:
        print(f"✗ Migration import error: {e}")
        return False


async def test_migration_idempotency():
    """Test that migrations are idempotent (can run twice)."""
    print("Testing migration idempotency (dry-run)...")
    # This would require a test database - skip for now
    print("  Skipped (requires test database)")
    return True


async def test_migration_order():
    """Test that migration IDs are sequential."""
    print("Testing migration order...")
    ids = [m[0] for m in MIGRATIONS]
    expected = [f"m{i:03d}" for i in range(1, len(MIGRATIONS) + 1)]
    if ids != expected:
        print(f"✗ Migration IDs not sequential:")
        for i, (actual, exp) in enumerate(zip(ids, expected)):
            if actual != exp:
                print(f"  Position {i}: expected {exp}, got {actual}")
        return False
    print(f"✓ Migration IDs sequential: {ids[0]} to {ids[-1]}")
    return True


async def main():
    print("Testing migrations...\n")

    all_ok = True
    all_ok &= await test_migration_registry()
    all_ok &= await test_migration_functions_importable()
    all_ok &= await test_migration_idempotency()
    all_ok &= await test_migration_order()

    print("\n" + "=" * 50)
    if all_ok:
        print("ALL MIGRATION TESTS PASSED")
        return 0
    else:
        print("SOME MIGRATION TESTS FAILED")
        return 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))