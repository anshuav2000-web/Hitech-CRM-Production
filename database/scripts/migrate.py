#!/usr/bin/env python3
"""Migration runner for Hi-Tech CRM.

Runs pending migrations from backend/migrations.py and related modules.

Usage:
    python -m database.scripts.migrate           # run all pending migrations
    python -m database.scripts.migrate --list    # list all migrations and status
    python -m database.scripts.migrate --status  # show applied migrations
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
            "  Set it in backend/.env or the environment before running migrations."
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
    ap = argparse.ArgumentParser(description="Run database migrations")
    ap.add_argument("--list", action="store_true", help="list all migrations and status")
    ap.add_argument("--status", action="store_true", help="show applied migrations")
    args = ap.parse_args()

    import asyncpg
    from migrations import MIGRATIONS, run_migrations, _recorded_migration_ids

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)

    try:
        if args.list or args.status:
            done = await _recorded_migration_ids(db)
            print("Migration Status:")
            print("=" * 60)
            for mid, name, _fn in MIGRATIONS:
                status = "APPLIED" if mid in done else "PENDING"
                print(f"  {mid:6s}  {name:40s}  [{status}]")
            print("=" * 60)
            print(f"Total: {len(MIGRATIONS)}  Applied: {len(done)}  Pending: {len(MIGRATIONS) - len(done)}")
            return 0

        print(f"Connected to PostgreSQL")
        applied = await run_migrations(db, log=lambda m: print("  " + m))
        if applied:
            print(f"Applied {len(applied)} migration(s): {', '.join(applied)}")
        else:
            print("Database already up to date.")
        return 0
    finally:
        await pool.close()


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))