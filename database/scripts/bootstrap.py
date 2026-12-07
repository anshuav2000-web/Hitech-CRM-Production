#!/usr/bin/env python3
"""Database bootstrap script.

Creates the CRM schema in Postgres and optionally imports the backup.
Run anywhere that can reach the database.

Usage:
    python -m database.scripts.bootstrap            # apply schema, then import
    python -m database.scripts.bootstrap --schema   # schema only
    python -m database.scripts.bootstrap --import   # import only
    python -m database.scripts.bootstrap --verify   # row counts per collection
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import sys
from pathlib import Path
from typing import Any, Dict

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from database.config.database_config import COLLECTIONS, DatabaseConfig  # noqa: E402
from pgschema import build_schema, _table  # noqa: E402


DEFAULT_BACKUP = BACKEND_DIR / "backups" / "pre_brand_cleanup_20261001_155606"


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
            "  Set it in backend/.env or the environment before running bootstrap."
        )
    return normalize_url(url)


def normalize_url(url: str) -> str:
    """Percent-encode reserved characters (notably '@') in the password."""
    from urllib.parse import quote

    if "@" in url.split("://", 1)[-1]:
        head, _, tail = url.partition("://")
        creds, _, hostpart = tail.rpartition("@")
        if ":" in creds:
            user, _, pw = creds.partition(":")
            creds = f"{quote(user, safe='')}:{quote(pw, safe='')}"
            url = f"{head}://{creds}@{hostpart}"
    return url


def redact_url(url: str) -> str:
    """Redact password from URL for logging."""
    if "@" not in url:
        return url
    head, _, tail = url.partition("://")
    _, _, hostpart = tail.rpartition("@")
    return f"{head}://***:***@{hostpart}"


async def connect():
    """Create asyncpg connection."""
    try:
        import asyncpg
    except ImportError:
        raise SystemExit("asyncpg is required: pip install asyncpg")
    return await asyncpg.connect(normalize_url(get_database_url()))


async def apply_schema(conn) -> None:
    """Apply the complete schema from pgschema.py."""
    sql = build_schema()
    print(f"Applying schema for {len(COLLECTIONS)} collections ...")

    # Split on statement terminator, respecting dollar-quoted strings (DO blocks)
    statements = []
    current = []
    in_dollar = False
    dollar_tag = None
    i = 0
    while i < len(sql):
        ch = sql[i]
        if ch == "$" and not in_dollar:
            j = sql.find("$", i + 1)
            if j != -1:
                tag = sql[i:j+1]
                if all(c.isalnum() or c == "_" for c in tag[1:-1]):
                    in_dollar = True
                    dollar_tag = tag
                    current.append(tag)
                    i = j + 1
                    continue
        elif in_dollar and dollar_tag:
            if sql.startswith(dollar_tag, i):
                current.append(dollar_tag)
                i += len(dollar_tag)
                in_dollar = False
                dollar_tag = None
                continue
        if ch == ";" and not in_dollar:
            stmt = "".join(current).strip()
            if stmt:
                statements.append(stmt)
            current = []
            i += 1
            continue
        current.append(ch)
        i += 1
    stmt = "".join(current).strip()
    if stmt:
        statements.append(stmt)

    for stmt in statements:
        try:
            await conn.execute(stmt)
        except AttributeError:
            pass  # PG18 asyncpg quirk: some statements return no command tag
    print("Schema applied.")


def norm(doc: Any) -> Dict[str, Any]:
    """Ensure document has _id and id."""
    if not isinstance(doc, dict):
        return {}
    d = dict(doc)
    if "_id" not in d or d["_id"] in (None, ""):
        import uuid
        d["_id"] = uuid.uuid4().hex[:24]
    d["_id"] = str(d["_id"])
    if "id" in d and d["id"] is not None:
        d["id"] = str(d["id"])
    return d


async def import_backup(conn, backup_dir: Path) -> Dict[str, int]:
    """Import backup JSON files into PostgreSQL."""
    files = sorted(backup_dir.glob("*.json"))
    if not files:
        raise SystemExit(f"no .json files in {backup_dir}")

    counts: Dict[str, int] = {}
    for path in files:
        name = path.stem
        if name not in COLLECTIONS:
            print(f"  ! {name} is not in COLLECTIONS; adding the table")
            await conn.execute(
                f"CREATE TABLE IF NOT EXISTS {_table(name)} ("
                " doc_id text PRIMARY KEY, body jsonb NOT NULL,"
                " pub_id text, updated_at timestamptz NOT NULL DEFAULT now())"
            )
        table = _table(name)

        raw = json.loads(path.read_text(encoding="utf-8"))
        docs = raw if isinstance(raw, list) else [raw]
        docs = [d for d in (norm(d) for d in docs) if d]

        if not docs:
            counts[name] = 0
            continue

        # Skip what is already there so the script can be re-run safely
        existing = set()
        try:
            rows = await conn.fetch(f"SELECT doc_id FROM {table}")
            existing = {r["doc_id"] for r in rows}
        except Exception:
            pass

        todo = [d for d in docs if d["_id"] not in existing]
        if not todo:
            counts[name] = len(docs)
            print(f"  = {name:26s} {len(docs):5d} (already present)")
            continue

        # Deduplicate inside the batch, then upsert
        seen = set()
        args = []
        for d in todo:
            if d["_id"] in seen:
                continue
            seen.add(d["_id"])
            args.append((d["_id"], json.dumps(d, default=str), d.get("id")))

        await conn.executemany(
            f"INSERT INTO {table} (doc_id, body, pub_id) VALUES ($1, $2::jsonb, $3) "
            "ON CONFLICT (doc_id) DO UPDATE SET body = EXCLUDED.body, pub_id = EXCLUDED.pub_id",
            args,
        )
        counts[name] = len(docs)
        print(f"  + {name:26s} {len(docs):5d} ({len(args)} written)")

    return counts


async def verify(conn) -> int:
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
    return total


async def main() -> int:
    ap = argparse.ArgumentParser(description="Create the CRM schema in Postgres and import the backup")
    ap.add_argument("--schema", action="store_true", help="apply schema only")
    ap.add_argument("--import", dest="do_import", action="store_true", help="import only")
    ap.add_argument("--verify", action="store_true", help="print row counts and exit")
    ap.add_argument("--backup-dir", default=str(DEFAULT_BACKUP))
    args = ap.parse_args()

    if not (args.schema or args.do_import or args.verify):
        args.schema = args.do_import = True

    conn = await connect()
    try:
        print(f"Connected to {redact_url(get_database_url())}\n")
        if args.verify:
            await verify(conn)
            return 0
        if args.schema:
            await apply_schema(conn)
        if args.do_import:
            print("\nImporting backup documents ...")
            counts = await import_backup(conn, Path(args.backup_dir))
            print(f"\nImported {sum(counts.values())} documents across {len(counts)} collections.")
        if args.schema or args.do_import:
            await verify(conn)
        return 0
    finally:
        await conn.close()


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))