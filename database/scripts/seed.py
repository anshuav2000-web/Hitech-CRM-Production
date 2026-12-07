#!/usr/bin/env python3
"""Seed data runner for Hi-Tech CRM.

Runs seed migrations for reference data, demo employees, and staff directory.

Usage:
    python -m database.scripts.seed                    # run all seed migrations
    python -m database.scripts.seed --reference        # reference data only (brands, categories)
    python -m database.scripts.seed --demo             # demo employees only
    python -m database.scripts.seed --staff            # real staff directory only
    python -m database.scripts.seed --purge-demo       # purge demo accounts (pre-go-live)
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
            "  Set it in backend/.env or the environment before running seeds."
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


async def main() -> int:
    ap = argparse.ArgumentParser(description="Run seed migrations")
    ap.add_argument("--reference", action="store_true", help="run reference data seeds (brands, categories)")
    ap.add_argument("--demo", action="store_true", help="run demo employee seeds")
    ap.add_argument("--staff", action="store_true", help="run real staff directory import")
    ap.add_argument("--purge-demo", action="store_true", help="purge demo accounts (pre-go-live)")
    args = ap.parse_args()

    if not (args.reference or args.demo or args.staff or args.purge_demo):
        args.reference = args.demo = args.staff = True

    import asyncpg
    from pgdb import PostgresDocumentDB

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)

    try:
        print(f"Connected to PostgreSQL")

        if args.purge_demo:
            print("\nPurging demo accounts...")
            result = await db.users.delete_many({"is_demo": True})
            print(f"  Deleted {result.deleted_count} demo user(s)")
            result = await db.users.delete_many({"email": {"$regex": "@hitech\\.example$"}})
            print(f"  Deleted {result.deleted_count} @hitech.example user(s)")
            return 0

        if args.reference:
            print("\nRunning reference data seeds...")
            from migrations_brands import m014_apply_master_brand_list, m015_seed_product_categories
            from migrations_seed_data import m011_seed_catalog

            # m011 seeds catalog brands (50+ brands), m014 applies master list (21 brands)
            # Run m011 first for broad catalog, then m014 to enforce master list
            result = await m011_seed_catalog(db)
            print(f"  m011: {result}")
            result = await m014_apply_master_brand_list(db)
            print(f"  m014: {result}")
            result = await m015_seed_product_categories(db)
            print(f"  m015: {result}")

        if args.demo:
            print("\nRunning demo employee seeds...")
            from migrations_seed_data import m012_seed_demo_employees
            result = await m012_seed_demo_employees(db)
            print(f"  m012: {result}")

        if args.staff:
            print("\nRunning real staff directory import...")
            from migrations_staff import m013_import_staff_directory
            result = await m013_import_staff_directory(db)
            print(f"  m013: {result}")

        print("\nAll seed operations completed.")
        return 0
    finally:
        await pool.close()


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))