#!/usr/bin/env python3
"""Database backup and restore utilities for Hi-Tech CRM.

Creates JSON backups of all collections, compatible with pgbootstrap import.

Usage:
    python -m database.scripts.backup_database --backup           # create backup
    python -m database.scripts.backup_database --restore DIR      # restore from backup directory
    python -m database.scripts.backup_database --list             # list available backups
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import sys
from datetime import datetime
from pathlib import Path

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from pgdb import PostgresDocumentDB  # noqa: E402
from pgschema import COLLECTIONS, _table  # noqa: E402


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
            "  Set it in backend/.env or the environment before running backup."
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


def get_backup_root() -> Path:
    """Get the backup root directory."""
    return BACKEND_DIR / "backups"


async def create_backup(conn, backup_dir: Path) -> Dict[str, int]:
    """Export all collections to JSON files."""
    backup_dir.mkdir(parents=True, exist_ok=True)

    counts: Dict[str, int] = {}
    for name in COLLECTIONS:
        table = _table(name)
        try:
            rows = await conn.fetch(f"SELECT body FROM {table}")
        except Exception as e:
            print(f"  ! {name}: {e}")
            continue

        docs = [dict(r)["body"] for r in rows]
        if not docs:
            counts[name] = 0
            continue

        # Write JSON file
        out_file = backup_dir / f"{name}.json"
        out_file.write_text(json.dumps(docs, default=str, indent=2), encoding="utf-8")
        counts[name] = len(docs)
        print(f"  + {name:26s} {len(docs):5d} documents")

    return counts


async def restore_backup(conn, backup_dir: Path) -> Dict[str, int]:
    """Import backup JSON files into PostgreSQL."""
    files = sorted(backup_dir.glob("*.json"))
    if not files:
        raise SystemExit(f"no .json files in {backup_dir}")

    counts: Dict[str, int] = {}
    for path in files:
        name = path.stem
        if name not in COLLECTIONS:
            print(f"  ! {name} is not in COLLECTIONS; creating table")
            await conn.execute(
                f"CREATE TABLE IF NOT EXISTS {_table(name)} ("
                " doc_id text PRIMARY KEY, body jsonb NOT NULL,"
                " pub_id text, updated_at timestamptz NOT NULL DEFAULT now())"
            )
        table = _table(name)

        raw = json.loads(path.read_text(encoding="utf-8"))
        docs = raw if isinstance(raw, list) else [raw]
        docs = [d for d in docs if d]

        if not docs:
            counts[name] = 0
            continue

        # Upsert each document
        imported = 0
        for doc in docs:
            doc_id = doc.get("_id") or doc.get("id")
            if not doc_id:
                import uuid
                doc_id = uuid.uuid4().hex[:24]
            doc_id = str(doc_id)
            pub_id = doc.get("id")
            if pub_id is not None:
                pub_id = str(pub_id)

            try:
                await conn.execute(
                    f"INSERT INTO {table} (doc_id, body, pub_id) VALUES ($1, $2::jsonb, $3) "
                    "ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, pub_id = EXCLUDED.pub_id",
                    doc_id, json.dumps(doc, default=str), pub_id,
                )
                imported += 1
            except Exception as e:
                print(f"    ! Failed to import {name}/{doc_id}: {e}")

        counts[name] = imported
        print(f"  + {name:26s} {imported:5d} documents imported")

    return counts


def list_backups() -> list[Path]:
    """List available backup directories."""
    root = get_backup_root()
    if not root.exists():
        return []
    return sorted([d for d in root.iterdir() if d.is_dir()])


async def main() -> int:
    ap = argparse.ArgumentParser(description="Database backup and restore")
    ap.add_argument("--backup", action="store_true", help="create new backup")
    ap.add_argument("--restore", metavar="DIR", help="restore from backup directory")
    ap.add_argument("--list", action="store_true", help="list available backups")
    args = ap.parse_args()

    if not (args.backup or args.restore or args.list):
        ap.print_help()
        return 1

    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    conn = await pool.acquire()

    try:
        print(f"Connected to PostgreSQL")

        if args.list:
            backups = list_backups()
            if not backups:
                print("No backups found.")
            else:
                print("Available backups:")
                for b in backups:
                    # Count files
                    files = list(b.glob("*.json"))
                    total_docs = sum(
                        len(json.loads(f.read_text(encoding="utf-8")))
                        for f in files
                        if f.stat().st_size > 0
                    )
                    print(f"  {b.name}  ({len(files)} collections, ~{total_docs} documents)")
            return 0

        if args.backup:
            timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
            backup_dir = get_backup_root() / f"backup_{timestamp}"
            print(f"\nCreating backup in {backup_dir}...")
            counts = await create_backup(conn, backup_dir)
            total = sum(counts.values())
            print(f"\nBackup complete: {total} documents across {len(counts)} collections")
            return 0

        if args.restore:
            backup_dir = Path(args.restore)
            if not backup_dir.exists():
                raise SystemExit(f"Backup directory not found: {backup_dir}")
            if not backup_dir.is_dir():
                raise SystemExit(f"Not a directory: {backup_dir}")
            print(f"\nRestoring from {backup_dir}...")
            counts = await restore_backup(conn, backup_dir)
            total = sum(counts.values())
            print(f"\nRestore complete: {total} documents across {len(counts)} collections")
            return 0

    finally:
        await pool.release(conn)
        await pool.close()


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))