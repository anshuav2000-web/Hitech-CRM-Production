#!/usr/bin/env python3
"""Test RBAC permissions for Hi-Tech CRM."""

import asyncio
import os
import sys
from pathlib import Path

# Add backend to path
BACKEND_DIR = Path(__file__).resolve().parent.parent.parent / "backend"
sys.path.insert(0, str(BACKEND_DIR))

from pgdb import PostgresDocumentDB  # noqa: E402
from permissions import (
    SUPER_ADMIN_ROLE_NAME,
    ADMIN_ROLE_NAMES,
    DEFAULT_ROLE_PERMISSIONS,
    MODULES,
    has_permission,
    role_grants,
    is_super_admin,
    is_admin_user,
    super_admin_role_document,
)  # noqa: E402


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


async def test_super_admin_role_exists():
    """Test that Super Admin role document exists."""
    print("Testing Super Admin role document...")
    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        role = await db.roles.find_one({"name": SUPER_ADMIN_ROLE_NAME}, {"_id": 0})
        if not role:
            print(f"✗ Super Admin role not found")
            return False

        # Check required fields
        required = ["id", "name", "display_name", "description", "permission_level", "permissions", "is_system"]
        for field in required:
            if field not in role:
                print(f"✗ Super Admin role missing field: {field}")
                return False

        if role["permission_level"] != "all":
            print(f"✗ Super Admin permission_level should be 'all', got '{role['permission_level']}'")
            return False

        if "all" not in role["permissions"] and "*" not in role["permissions"]:
            print(f"✗ Super Admin permissions missing wildcard")
            return False

        print(f"✓ Super Admin role document correct")
        return True
    finally:
        await pool.close()


async def test_admin_roles_have_permissions():
    """Test that admin roles have expanded permissions."""
    print("Testing admin role permissions...")
    import asyncpg
    url = get_database_url()
    pool = await asyncpg.create_pool(url, min_size=1, max_size=3, command_timeout=30)
    db = PostgresDocumentDB(pool)
    try:
        for role_name in ("admin", "management"):
            role = await db.roles.find_one({"name": role_name}, {"_id": 0, "permissions": 1})
            if not role:
                print(f"  Role '{role_name}' not found (may not exist yet)")
                continue

            perms = set(role.get("permissions") or [])
            # Should have expanded permissions from m020
            if not any(p.startswith("users.") for p in perms):
                print(f"✗ {role_name} missing expanded permissions")
                return False

        print(f"✓ Admin roles have expanded permissions")
        return True
    finally:
        await pool.close()


async def test_default_role_permissions():
    """Test that DEFAULT_ROLE_PERMISSIONS matches expectations."""
    print("Testing default role permissions...")

    # Check all expected roles have defaults
    expected_roles = {
        SUPER_ADMIN_ROLE_NAME, "admin", "management", "sales", "marketing",
        "accounts", "logistics", "service", "projects", "design",
        "staff", "warehouse"
    }
    missing = expected_roles - set(DEFAULT_ROLE_PERMISSIONS.keys())
    if missing:
        print(f"✗ Missing default permissions for roles: {missing}")
        return False

    # Check Super Admin has all
    super_perms = DEFAULT_ROLE_PERMISSIONS[SUPER_ADMIN_ROLE_NAME]
    if "all" not in super_perms and "*" not in super_perms:
        print(f"✗ Super Admin defaults missing wildcard")
        return False

    # Check sales has core permissions
    sales_perms = DEFAULT_ROLE_PERMISSIONS["sales"]
    required_sales = {"leads.view", "leads.manage", "customers.view", "quotations.view", "quotations.manage"}
    if not required_sales.issubset(sales_perms):
        print(f"✗ Sales role missing required permissions")
        return False

    print(f"✓ Default role permissions correct")
    return True


async def test_permission_checking():
    """Test has_permission function."""
    print("Testing permission checking...")

    # Test wildcard
    assert has_permission(["all"], "users", "manage") == True
    assert has_permission(["*"], "users", "manage") == True

    # Test exact match
    assert has_permission(["users.manage"], "users", "manage") == True
    assert has_permission(["users.view"], "users", "view") == True

    # Test manage implies view
    assert has_permission(["users.manage"], "users", "view") == True

    # Test deny by default
    assert has_permission([], "users", "manage") == False
    assert has_permission(["products.view"], "users", "manage") == False

    # Test legacy coarse permissions (view only)
    assert has_permission(["crm"], "leads", "view") == True
    assert has_permission(["crm"], "leads", "manage") == False

    print(f"✓ Permission checking logic correct")
    return True


async def test_is_super_admin():
    """Test is_super_admin function."""
    print("Testing is_super_admin...")

    assert is_super_admin({"role": "superadmin"}) == True
    assert is_super_admin({"role": "SUPERADMIN"}) == True
    assert is_super_admin({"role": "SuperAdmin"}) == True
    assert is_super_admin({"role": "admin"}) == False
    assert is_super_admin({"role": "management"}) == False
    assert is_super_admin({"role": "sales"}) == False
    assert is_super_admin({}) == False
    assert is_super_admin(None) == False

    print(f"✓ is_super_admin logic correct")
    return True


async def test_is_admin_user():
    """Test is_admin_user function."""
    print("Testing is_admin_user...")

    assert is_admin_user({"role": "superadmin"}) == True
    assert is_admin_user({"role": "admin"}) == True
    assert is_admin_user({"role": "management"}) == True
    assert is_admin_user({"role": "sales"}) == False
    assert is_admin_user({"role": "staff"}) == False
    assert is_admin_user({}) == False
    assert is_admin_user(None) == False

    print(f"✓ is_admin_user logic correct")
    return True


async def test_module_definitions():
    """Test MODULES dictionary."""
    print("Testing module definitions...")

    expected_modules = {
        "users", "admins", "brands", "products", "categories",
        "inventory", "customers", "orders", "quotations", "invoices",
        "reports", "settings", "media", "system"
    }
    actual = set(MODULES.keys())
    if actual != expected_modules:
        print(f"✗ Module mismatch:")
        print(f"  Missing: {expected_modules - actual}")
        print(f"  Extra: {actual - expected_modules}")
        return False

    # Each module should have label and actions
    for key, spec in MODULES.items():
        if "label" not in spec or "actions" not in spec:
            print(f"✗ Module {key} missing label or actions")
            return False
        if "manage" not in spec["actions"] or "view" not in spec["actions"]:
            print(f"✗ Module {key} missing view/manage actions")
            return False

    print(f"✓ Module definitions correct")
    return True


async def main():
    print("Testing RBAC permissions...\n")

    all_ok = True
    all_ok &= await test_super_admin_role_exists()
    all_ok &= await test_admin_roles_have_permissions()
    all_ok &= await test_default_role_permissions()
    all_ok &= await test_permission_checking()
    all_ok &= await test_is_super_admin()
    all_ok &= await test_is_admin_user()
    all_ok &= await test_module_definitions()

    print("\n" + "=" * 50)
    if all_ok:
        print("ALL PERMISSION TESTS PASSED")
        return 0
    else:
        print("SOME PERMISSION TESTS FAILED")
        return 1


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))