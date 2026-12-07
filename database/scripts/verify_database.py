#!/usr/bin/env python3
"""Database verification script for Hi-Tech CRM.

Verifies schema, indexes, constraints, and data integrity.

Usage:
    python -m database.scripts.verify_database           # full verification
    python -m database.scripts.verify_database --schema  # schema only
    python -m database.scripts.verify_database --indexes # indexes only
    python -m database.scripts.verify_database --counts  # row counts only
    python -m database.scripts.verify_database --fk      # foreign key integrity
"""

from __future__ import annotations

import argparse
import asyncio
import os
import sys
from pathlib import Path

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from pgdb import PostgresDocumentDB  # noqa: E402
from pgschema import COLLECTIONS, INDEXES, UNIQUE_PUB_ID, _table, _index_name, _U  # noqa: E402


def load_dotenv(env_file: Path = None) -> None:
    """Load .env file into environment."""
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
    """Get DATABASE_URL from environment."""
    load_dotenv()
    url = os.environ.get("DATABASE_URL", "").strip()
    if not url:
        raise SystemExit(
            "DATABASE_URL is not set.\n"
            "  Set it in backend/.env or the environment before running verification."
        )
    from urllib.parse import quote

    if "@" in url.split("://", 1)[-1]:
        head, _, tail = url.partition("://")
        creds, _, hostpart = tail.rpartition("@")
        if ":" in creds:
            user, _, pw = creds.partition(":")
            creds = f"{quote(user, safe='')}:{quote(pw, safe='')}"
            url = f"{head}://{creds}@{hostpart}"
    return url


async def verify_schema(conn) -> bool:
    """Verify all tables exist."""
    print("Verifying schema (tables)...")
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
            print(f"  MISSING: {table}")
        else:
            print(f"  OK: {table}")

    if missing:
        print(f"\nFAIL: {len(missing)} table(s) missing")
        return False
    print(f"\nOK: All {len(COLLECTIONS)} tables exist")
    return True


async def verify_indexes(conn) -> bool:
    """Verify all indexes exist."""
    print("\nVerifying indexes...")
    from pgschema import _effective_indexes

    missing = []
    for idx in _effective_indexes():
        name = _index_name(idx)
        exists = await conn.fetchval(
            "SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = $1",
            name,
        )
        if not exists:
            missing.append(name)
            print(f"  MISSING: {name} on {_table(idx.collection)}")
        else:
            print(f"  OK: {name}")

    if missing:
        print(f"\nFAIL: {len(missing)} index(es) missing")
        return False
    print(f"\nOK: All indexes exist")
    return True


async def verify_pub_id_uniqueness(conn) -> bool:
    """Verify pub_id unique indexes exist for required collections."""
    print("\nVerifying pub_id unique indexes...")
    missing = []
    for name in UNIQUE_PUB_ID:
        idx_name = _index_name(type('obj', (object,), {'collection': name, 'fields': ['id']})())
        # The actual index name uses the pattern ux_c_<table>_id
        expected = f"ux_c_{name}_id"
        exists = await conn.fetchval(
            "SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = $1",
            expected,
        )
        if not exists:
            missing.append(expected)
            print(f"  MISSING: {expected} on c_{name}")
        else:
            print(f"  OK: {expected}")

    if missing:
        print(f"\nFAIL: {len(missing)} pub_id unique index(es) missing")
        return False
    print(f"\nOK: All pub_id unique indexes exist")
    return True


async def verify_row_counts(conn) -> bool:
    """Print row counts per collection."""
    print("\nRow counts:")
    total = 0
    for name in COLLECTIONS:
        table = _table(name)
        try:
            n = await conn.fetchval(f"SELECT count(*) FROM {table}")
        except Exception:
            continue
        total += int(n or 0)
        if n:
            print(f"  {name:26s} {int(n):5d}")
    print(f"\n  TOTAL {total} documents")
    return True


async def verify_foreign_keys(conn) -> bool:
    """Verify referential integrity for key relationships."""
    print("\nVerifying foreign key integrity (application-level)...")
    # This CRM uses JSONB document store - FK integrity is at application level
    # Check a few critical relationships

    issues = 0

    # 1. Products -> Brands (brand_id should reference existing brand)
    orphan_products = await conn.fetchval("""
        SELECT count(*) FROM c_products p
        WHERE p.body->>'brand_id' IS NOT NULL
        AND NOT EXISTS (
            SELECT 1 FROM c_brands b
            WHERE b.body->>'id' = p.body->>'brand_id'
            AND b.body->>'status' = 'active'
        )
    """)
    if orphan_products:
        print(f"  ISSUE: {orphan_products} product(s) have invalid brand_id")
        issues += orphan_products
    else:
        print(f"  OK: All product brand_ids reference active brands")

    # 2. Products -> Product Categories (category_id)
    orphan_cats = await conn.fetchval("""
        SELECT count(*) FROM c_products p
        WHERE p.body->>'category_id' IS NOT NULL
        AND NOT EXISTS (
            SELECT 1 FROM c_product_categories pc
            WHERE pc.body->>'id' = p.body->>'category_id'
        )
    """)
    if orphan_cats:
        print(f"  ISSUE: {orphan_cats} product(s) have invalid category_id")
        issues += orphan_cats
    else:
        print(f"  OK: All product category_ids reference existing categories")

    # 3. Leads -> Users (assigned_to)
    orphan_leads = await conn.fetchval("""
        SELECT count(*) FROM c_leads l
        WHERE l.body->>'assigned_to' IS NOT NULL
        AND NOT EXISTS (
            SELECT 1 FROM c_users u
            WHERE u.body->>'id' = l.body->>'assigned_to'
        )
    """)
    if orphan_leads:
        print(f"  ISSUE: {orphan_leads} lead(s) have invalid assigned_to")
        issues += orphan_leads
    else:
        print(f"  OK: All lead assigned_to reference existing users")

    # 4. Quotations -> Leads (lead_id)
    orphan_quotes = await conn.fetchval("""
        SELECT count(*) FROM c_quotations q
        WHERE q.body->>'lead_id' IS NOT NULL
        AND NOT EXISTS (
            SELECT 1 FROM c_leads l
            WHERE l.body->>'id' = q.body->>'lead_id'
        )
    """)
    if orphan_quotes:
        print(f"  ISSUE: {orphan_quotes} quotation(s) have invalid lead_id")
        issues += orphan_quotes
    else:
        print(f"  OK: All quotation lead_ids reference existing leads")

    # 5. Invoices -> Quotations (quotation_id)
    orphan_invoices = await conn.fetchval("""
        SELECT count(*) FROM c_invoices i
        WHERE i.body->>'quotation_id' IS NOT NULL
        AND NOT EXISTS (
            SELECT 1 FROM c_quotations q
            WHERE q.body->>'id' = i.body->>'quotation_id'
        )
    """)
    if orphan_invoices:
        print(f"  ISSUE: {orphan_invoices} invoice(s) have invalid quotation_id")
        issues += orphan_invoices
    else:
        print(f"  OK: All invoice quotation_ids reference existing quotations")

    if issues:
        print(f"\nFAIL: {issues} referential integrity issue(s) found")
        return False
    print(f"\nOK: All referential integrity checks passed")
    return True


async def verify_duplicates(conn) -> bool:
    """Check for duplicate unique keys."""
    print("\nVerifying no duplicate unique keys...")
    from pgschema import _effective_indexes

    issues = 0
    for idx in _effective_indexes():
        if not idx.unique:
            continue
        table = _table(idx.collection)
        cols = ", ".join(f"(body #>> '{f}')" for f in idx.fields)
        where = f"WHERE {idx.where}" if idx.where else ""
        # Check for duplicates
        sql = f"""
            SELECT {cols}, count(*) as cnt FROM {table}
            {where}
            GROUP BY {cols}
            HAVING count(*) > 1
            LIMIT 1
        """
        try:
            dup = await conn.fetchval(sql)
            if dup:
                print(f"  ISSUE: Duplicate in {table} for {idx.fields}: {dup}")
                issues += 1
        except Exception as e:
            print(f"  ERROR checking {table}: {e}")
            issues += 1

    if issues:
        print(f"\nFAIL: {issues} duplicate key issue(s) found")
        return False
    print(f"\nOK: No duplicate unique keys found")
    return True


async def main() -> int:
    ap = argparse.ArgumentParser(description="Verify database schema and data integrity")
    ap.add_argument("--schema", action="store_true", help="verify schema only")
    ap.add_argument("--indexes", action="store_true", help="verify indexes only")
    ap.add_argument("--counts", action="store_true", help="print row counts only")
    ap.add_argument("--fk", action="store_true", help="verify foreign key integrity only")
    ap.add_argument("--duplicates", action="store_true", help="check for duplicate unique keys")
    args = ap.parse_args()

    if not (args.schema or args.indexes or args.counts or args.fk or args.duplicates):
        args.schema = args.indexes = args.counts = args.fk = args.duplicates = True

    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    conn = await pool.acquire()

    try:
        print(f"Connected to PostgreSQL")
        all_ok = True

        if args.schema:
            all_ok &= await verify_schema(conn)
        if args.indexes:
            all_ok &= await verify_indexes(conn)
            all_ok &= await verify_pub_id_uniqueness(conn)
        if args.counts:
            all_ok &= await verify_row_counts(conn)
        if args.fk:
            all_ok &= await verify_foreign_keys(conn)
        if args.duplicates:
            all_ok &= await verify_duplicates(conn)

        print("\n" + "=" * 60)
        if all_ok:
            print("ALL VERIFICATIONS PASSED")
            return 0
        else:
            print("VERIFICATION FAILED")
            return 1
    finally:
        await pool.release(conn)
        await pool.close()


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))