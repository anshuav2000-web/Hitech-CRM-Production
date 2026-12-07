#!/usr/bin/env python3
"""Test database connections for Hi-Tech CRM."""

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


async def test_basic_connection():
    """Test basic asyncpg connection."""
    import asyncpg
    url = get_database_url()
    conn = await asyncpg.connect(url)
    try:
        result = await conn.fetchval("SELECT 1")
        assert result == 1
        print("✓ Basic asyncpg connection works")
    finally:
        await conn.close()


async def test_pool_connection():
    """Test connection pool."""
    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    try:
        async with pool.acquire() as conn:
            result = await conn.fetchval("SELECT version()")
            assert "PostgreSQL" in result
            print(f"✓ Pool connection works: {result.split()[0]} {result.split()[1]}")
    finally:
        await pool.close()


async def test_document_db():
    """Test PostgresDocumentDB wrapper."""
    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        # Test command
        result = await db.command("ping")
        assert result.get("ok") == 1
        print("✓ PostgresDocumentDB command() works")

        # Test list collections
        collections = await db.list_collection_names()
        print(f"✓ Found {len(collections)} collections: {', '.join(sorted(collections)[:5])}...")

        # Test find_one on users
        user = await db.users.find_one({})
        if user:
            print(f"✓ Found sample user: {user.get('name', 'N/A')}")
        else:
            print("✓ Users collection accessible (empty)")

        # Test count_documents
        count = await db.users.count_documents({})
        print(f"✓ Users count: {count}")

    finally:
        await pool.close()


async def test_all_collections_accessible():
    """Test that all defined collections are accessible."""
    import asyncpg
    from pgschema import COLLECTIONS

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        missing = []
        for name in COLLECTIONS:
            try:
                count = await db[name].count_documents({})
                if count > 0:
                    print(f"  ✓ {name}: {count} documents")
            except Exception as e:
                missing.append((name, str(e)))

        if missing:
            print(f"✗ {len(missing)} collection(s) have issues:")
            for name, err in missing[:10]:
                print(f"  - {name}: {err}")
            return False
        else:
            print(f"✓ All {len(COLLECTIONS)} collections accessible")
            return True
    finally:
        await pool.close()


async def main():
    print("Testing database connections...\n")

    try:
        await test_basic_connection()
        await test_pool_connection()
        await test_document_db()
        ok = await test_all_collections_accessible()

        print("\n" + "=" * 50)
        if ok:
            print("ALL CONNECTION TESTS PASSED")
            return 0
        else:
            print("SOME TESTS FAILED")
            return 1
    except Exception as e:
        print(f"\n✗ TEST FAILED: {e}")
        return 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))