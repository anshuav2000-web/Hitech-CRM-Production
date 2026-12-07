#!/usr/bin/env python3
"""Test database schema for Hi-Tech CRM."""

import asyncio
import os
import sys
from pathlib import Path

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from pgdb import PostgresDocumentDB  # noqa: E402
from pgschema import COLLECTIONS, INDEXES, UNIQUE_PUB_ID, _table, _index_name, _U, _effective_indexes  # noqa: E402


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


async def test_tables_exist(conn):
    """Verify all tables exist."""
    print("Testing table existence...")
    missing = []
    for name in COLLECTIONS:
        table = _table(name)
        exists = await conn.fetchval(
            "SELECT 1 FROM information_schema.tables "
            "WHERE table_schema = 'public' AND table_name = $1",
            table,
        )
        if not exists:
            missing.append(table)
    if missing:
        print(f"✗ Missing tables: {missing}")
        return False
    print(f"✓ All {len(COLLECTIONS)} tables exist")
    return True


async def test_table_structure(conn):
    """Verify table structure (doc_id, body, pub_id, updated_at)."""
    print("Testing table structure...")
    issues = []
    for name in COLLECTIONS:
        table = _table(name)
        cols = await conn.fetch(
            "SELECT column_name, data_type, is_nullable, column_default "
            "FROM information_schema.columns "
            "WHERE table_schema = 'public' AND table_name = $1 "
            "ORDER BY ordinal_position",
            table,
        )
        col_dict = {c["column_name"]: c for c in cols}

        # Check required columns
        required = {
            "doc_id": ("text", "NO"),
            "body": ("jsonb", "NO"),
            "pub_id": ("text", "YES"),
            "updated_at": ("timestamp with time zone", "NO"),
        }
        for col_name, (expected_type, expected_nullable) in required.items():
            if col_name not in col_dict:
                issues.append(f"{table}: missing column {col_name}")
            else:
                actual_type = col_dict[col_name]["data_type"]
                actual_nullable = col_dict[col_name]["is_nullable"]
                if actual_type != expected_type:
                    issues.append(f"{table}.{col_name}: expected type {expected_type}, got {actual_type}")
                if actual_nullable != expected_nullable:
                    issues.append(f"{table}.{col_name}: expected nullable={expected_nullable}, got {actual_nullable}")

        # Check primary key
        pk = await conn.fetchval(
            "SELECT constraint_name FROM information_schema.table_constraints "
            "WHERE table_schema = 'public' AND table_name = $1 AND constraint_type = 'PRIMARY KEY'",
            table,
        )
        if not pk:
            issues.append(f"{table}: missing primary key")

    if issues:
        print(f"✗ Table structure issues:")
        for issue in issues[:20]:
            print(f"  - {issue}")
        return False
    print(f"✓ All table structures correct")
    return True


async def test_indexes_exist(conn):
    """Verify all indexes exist."""
    print("Testing indexes...")
    missing = []
    for idx in _effective_indexes():
        name = _index_name(idx)
        exists = await conn.fetchval(
            "SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = $1",
            name,
        )
        if not exists:
            missing.append(name)
    if missing:
        print(f"✗ Missing indexes ({len(missing)}):")
        for m in missing[:20]:
            print(f"  - {m}")
        return False
    print(f"✓ All {len(list(_effective_indexes()))} indexes exist")
    return True


async def test_pub_id_unique_indexes(conn):
    """Verify pub_id unique indexes for required collections."""
    print("Testing pub_id unique indexes...")
    missing = []
    for name in UNIQUE_PUB_ID:
        # The index name pattern for pub_id uniqueness
        expected = f"ux_c_{name}_id"
        exists = await conn.fetchval(
            "SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = $1",
            expected,
        )
        if not exists:
            missing.append(expected)
    if missing:
        print(f"✗ Missing pub_id unique indexes ({len(missing)}):")
        for m in missing[:20]:
            print(f"  - {m}")
        return False
    print(f"✓ All {len(UNIQUE_PUB_ID)} pub_id unique indexes exist")
    return True


async def test_gin_indexes(conn):
    """Verify GIN indexes on body column."""
    print("Testing GIN indexes...")
    missing = []
    for name in COLLECTIONS:
        table = _table(name)
        expected = f"ix_{table}_body"
        exists = await conn.fetchval(
            "SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = $1",
            expected,
        )
        if not exists:
            missing.append(expected)
    if missing:
        print(f"✗ Missing GIN indexes ({len(missing)}):")
        for m in missing[:20]:
            print(f"  - {m}")
        return False
    print(f"✓ All {len(COLLECTIONS)} GIN indexes exist")
    return True


async def test_pub_id_indexes(conn):
    """Verify pub_id btree indexes."""
    print("Testing pub_id btree indexes...")
    missing = []
    for name in COLLECTIONS:
        table = _table(name)
        expected = f"ix_{table}_pub_id"
        exists = await conn.fetchval(
            "SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = $1",
            expected,
        )
        if not exists:
            missing.append(expected)
    if missing:
        print(f"✗ Missing pub_id indexes ({len(missing)}):")
        for m in missing[:20]:
            print(f"  - {m}")
        return False
    print(f"✓ All {len(COLLECTIONS)} pub_id indexes exist")
    return True


async def main():
    print("Testing database schema...\n")

    import asyncpg
    url = get_database_url()
    conn = await asyncpg.connect(url)

    try:
        all_ok = True
        all_ok &= await test_tables_exist(conn)
        all_ok &= await test_table_structure(conn)
        all_ok &= await test_indexes_exist(conn)
        all_ok &= await test_pub_id_unique_indexes(conn)
        all_ok &= await test_gin_indexes(conn)
        all_ok &= await test_pub_id_indexes(conn)

        print("\n" + "=" * 50)
        if all_ok:
            print("ALL SCHEMA TESTS PASSED")
            return 0
        else:
            print("SOME SCHEMA TESTS FAILED")
            return 1
    except Exception as e:
        print(f"\n✗ TEST FAILED: {e}")
        return 1
    finally:
        await conn.close()


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))