#!/usr/bin/env python3
"""Test data relationships for Hi-Tech CRM."""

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


async def test_products_brand_integrity():
    """Products should reference valid brands."""
    print("Testing products -> brands integrity...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        # Get active brand IDs
        active_brand_ids = set()
        for b in await db.brands.find({"status": "active", "approved": True}, {"_id": 0, "id": 1}).to_list(200):
            active_brand_ids.add(b["id"])

        # Check products
        orphan_count = 0
        for p in await db.products.find({"status": "active"}, {"_id": 0, "id": 1, "brand_id": 1, "brand": 1}).to_list(5000):
            brand_id = p.get("brand_id")
            brand_name = p.get("brand", "").strip().lower()

            # Check by brand_id
            if brand_id and brand_id not in active_brand_ids:
                orphan_count += 1
                print(f"  Orphan product: {p.get('id')} brand_id={brand_id} brand={brand_name}")
                continue

            # Check by brand name
            from migrations_brands import _name_key
            if brand_name and _name_key(brand_name) not in {_name_key(n) for n in APPROVED_BRAND_NAMES}:
                orphan_count += 1
                print(f"  Orphan product (name): {p.get('id')} brand={brand_name}")
                continue

        if orphan_count:
            print(f"✗ {orphan_count} product(s) with invalid brand references")
            return False

        print(f"✓ All products reference valid brands")
        return True
    finally:
        await pool.close()


async def test_leads_assigned_to():
    """Leads assigned_to should reference valid users."""
    print("Testing leads -> users integrity...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        user_ids = set()
        for u in await db.users.find({}, {"_id": 0, "id": 1}).to_list(200):
            user_ids.add(u["id"])

        orphan_count = 0
        for l in await db.leads.find({}, {"_id": 0, "id": 1, "assigned_to": 1}).to_list(5000):
            assigned = l.get("assigned_to")
            if assigned and assigned not in user_ids:
                orphan_count += 1
                print(f"  Orphan lead: {l.get('id')} assigned_to={assigned}")

        if orphan_count:
            print(f"✗ {orphan_count} lead(s) with invalid assigned_to")
            return False

        print(f"✓ All leads reference valid users")
        return True
    finally:
        await pool.close()


async def test_quotations_lead_integrity():
    """Quotations should reference valid leads."""
    print("Testing quotations -> leads integrity...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        lead_ids = set()
        for l in await db.leads.find({}, {"_id": 0, "id": 1}).to_list(5000):
            lead_ids.add(l["id"])

        orphan_count = 0
        for q in await db.quotations.find({}, {"_id": 0, "id": 1, "lead_id": 1}).to_list(5000):
            lead_id = q.get("lead_id")
            if lead_id and lead_id not in lead_ids:
                orphan_count += 1
                print(f"  Orphan quotation: {q.get('id')} lead_id={lead_id}")

        if orphan_count:
            print(f"✗ {orphan_count} quotation(s) with invalid lead_id")
            return False

        print(f"✓ All quotations reference valid leads")
        return True
    finally:
        await pool.close()


async def test_invoices_quotation_integrity():
    """Invoices should reference valid quotations."""
    print("Testing invoices -> quotations integrity...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        quote_ids = set()
        for q in await db.quotations.find({}, {"_id": 0, "id": 1}).to_list(5000):
            quote_ids.add(q["id"])

        orphan_count = 0
        for i in await db.invoices.find({}, {"_id": 0, "id": 1, "quotation_id": 1}).to_list(5000):
            quote_id = i.get("quotation_id")
            if quote_id and quote_id not in quote_ids:
                orphan_count += 1
                print(f"  Orphan invoice: {i.get('id')} quotation_id={quote_id}")

        if orphan_count:
            print(f"✗ {orphan_count} invoice(s) with invalid quotation_id")
            return False

        print(f"✓ All invoices reference valid quotations")
        return True
    finally:
        await pool.close()


async def test_contacts_customer_integrity():
    """Contacts should reference valid customers."""
    print("Testing contacts -> customers integrity...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        cust_ids = set()
        for c in await db.customers.find({}, {"_id": 0, "id": 1}).to_list(5000):
            cust_ids.add(c["id"])

        orphan_count = 0
        for ct in await db.contacts.find({}, {"_id": 0, "id": 1, "customer_id": 1}).to_list(5000):
            cust_id = ct.get("customer_id")
            if cust_id and cust_id not in cust_ids:
                orphan_count += 1
                print(f"  Orphan contact: {ct.get('id')} customer_id={cust_id}")

        if orphan_count:
            print(f"✗ {orphan_count} contact(s) with invalid customer_id")
            return False

        print(f"✓ All contacts reference valid customers")
        return True
    finally:
        await pool.close()


async def test_projects_lead_customer_integrity():
    """Projects should reference valid leads and customers."""
    print("Testing projects -> leads/customers integrity...")
    import asyncpg

    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        lead_ids = set()
        for l in await db.leads.find({}, {"_id": 0, "id": 1}).to_list(5000):
            lead_ids.add(l["id"])

        cust_ids = set()
        for c in await db.customers.find({}, {"_id": 0, "id": 1}).to_list(5000):
            cust_ids.add(c["id"])

        issues = 0
        for p in await db.projects.find({}, {"_id": 0, "id": 1, "lead_id": 1, "customer_id": 1}).to_list(5000):
            lead_id = p.get("lead_id")
            cust_id = p.get("customer_id")

            if lead_id and lead_id not in lead_ids:
                print(f"  Orphan project: {p.get('id')} lead_id={lead_id}")
                issues += 1
            if cust_id and cust_id not in cust_ids:
                print(f"  Orphan project: {p.get('id')} customer_id={cust_id}")
                issues += 1

        if issues:
            print(f"✗ {issues} project(s) with invalid references")
            return False

        print(f"✓ All projects reference valid leads and customers")
        return True
    finally:
        await pool.close()


async def main():
    print("Testing data relationships...\n")

    all_ok = True
    all_ok &= await test_products_brand_integrity()
    all_ok &= await test_leads_assigned_to()
    all_ok &= await test_quotations_lead_integrity()
    all_ok &= await test_invoices_quotation_integrity()
    all_ok &= await test_contacts_customer_integrity()
    all_ok &= await test_projects_lead_customer_integrity()

    print("\n" + "=" * 50)
    if all_ok:
        print("ALL RELATIONSHIP TESTS PASSED")
        return 0
    else:
        print("SOME RELATIONSHIP TESTS FAILED")
        return 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))