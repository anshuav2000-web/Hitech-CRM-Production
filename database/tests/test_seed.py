#!/usr/bin/env python3
"""Test seed data for Hi-Tech CRM."""

import asyncio
import os
import sys
from pathlib import Path

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from pgdb import PostgresDocumentDB  # noqa: E402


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


async def test_reference_brands():
    """Test that reference brands exist and match master list."""
    print("Testing reference brands...")
    import asyncpg
    from migrations_brands import MASTER_BRANDS, APPROVED_BRAND_NAMES

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        # Check brands collection exists
        brands = await db.brands.find({"status": "active", "approved": True}).to_list(100)
        brand_names = {b.get("name") for b in brands}

        missing = []
        for name, _ in MASTER_BRANDS:
            if name not in brand_names:
                missing.append(name)

        if missing:
            print(f"✗ Missing approved brands: {missing}")
            return False

        print(f"✓ All {len(MASTER_BRANDS)} approved brands present")
        return True
    finally:
        await pool.close()


async def test_product_categories():
    """Test that product categories exist."""
    print("Testing product categories...")
    import asyncpg
    from migrations_brands import PRODUCT_CATEGORIES

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        cats = await db.product_categories.find({}).to_list(100)
        cat_names = {c.get("name") for c in cats}

        missing = []
        for name in PRODUCT_CATEGORIES:
            if name not in cat_names:
                missing.append(name)

        if missing:
            print(f"✗ Missing product categories: {missing}")
            return False

        print(f"✓ All {len(PRODUCT_CATEGORIES)} product categories present")
        return True
    finally:
        await pool.close()


async def test_demo_employees():
    """Test that demo employees exist and are tagged correctly."""
    print("Testing demo employees...")
    import asyncpg
    from migrations_seed_data import DEMO_EMPLOYEES

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        demo_users = await db.users.find({"is_demo": True}).to_list(100)
        demo_emails = {u.get("email") for u in demo_users}

        expected_emails = {f"demo-{local}@hitech.example" for _, local, _, _, _ in DEMO_EMPLOYEES}
        missing = expected_emails - demo_emails

        if missing:
            print(f"✗ Missing demo employees: {missing}")
            return False

        # Verify tags
        for u in demo_users:
            if not u.get("is_demo"):
                print(f"✗ Demo user missing is_demo tag: {u.get('email')}")
                return False
            if not u.get("demo_note"):
                print(f"✗ Demo user missing demo_note: {u.get('email')}")
                return False

        print(f"✓ All {len(DEMO_EMPLOYEES)} demo employees present and tagged")
        return True
    finally:
        await pool.close()


async def test_staff_directory():
    """Test that staff directory was imported."""
    print("Testing staff directory...")
    import asyncpg
    from migrations_staff import STAFF_DIRECTORY, SOURCE_TAG

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        staff = await db.users.find({"staff_source": SOURCE_TAG}).to_list(200)

        if len(staff) != len(STAFF_DIRECTORY):
            print(f"✗ Staff count mismatch: expected {len(STAFF_DIRECTORY)}, got {len(staff)}")
            return False

        # Verify no email (they don't have emails yet)
        for s in staff:
            if s.get("email") is not None:
                print(f"✗ Staff member has email (should be None): {s.get('name')}")
                return False

        print(f"✓ All {len(STAFF_DIRECTORY)} staff members imported")
        return True
    finally:
        await pool.close()


async def test_no_duplicate_brands():
    """Test that no duplicate brands exist."""
    print("Testing no duplicate brands...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        brands = await db.brands.find({"status": "active"}).to_list(200)
        names = {}
        for b in brands:
            name = b.get("name", "").strip().lower()
            if name in names:
                print(f"✗ Duplicate brand: {b.get('name')}")
                return False
            names[name] = b.get("id")

        print(f"✓ No duplicate brands among {len(brands)} active brands")
        return True
    finally:
        await pool.close()


async def main():
    print("Testing seed data...\n")

    all_ok = True
    all_ok &= await test_reference_brands()
    all_ok &= await test_product_categories()
    all_ok &= await test_demo_employees()
    all_ok &= await test_staff_directory()
    all_ok &= await test_no_duplicate_brands()

    print("\n" + "=" * 50)
    if all_ok:
        print("ALL SEED TESTS PASSED")
        return 0
    else:
        print("SOME SEED TESTS FAILED")
        return 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))