"""Database configuration for Hi-Tech CRM.

Centralized configuration for PostgreSQL/Supabase connections, pooling, and schema.
"""

import os
from dataclasses import dataclass
from pathlib import Path
from typing import Optional


@dataclass
class DatabaseConfig:
    """PostgreSQL connection configuration."""

    host: str
    port: int
    database: str
    user: str
    password: str
    ssl_mode: str = "require"
    pool_min_size: int = 2
    pool_max_size: int = 10
    command_timeout: int = 30

    @property
    def dsn(self) -> str:
        """Return asyncpg-compatible DSN."""
        from urllib.parse import quote_plus
        pw = quote_plus(self.password)
        return (
            f"postgresql://{self.user}:{pw}@{self.host}:{self.port}/{self.database}"
            f"?sslmode={self.ssl_mode}"
        )

    @classmethod
    def from_env(cls, env_file: Optional[Path] = None) -> "DatabaseConfig":
        """Load configuration from environment variables."""
        if env_file and env_file.exists():
            from dotenv import load_dotenv
            load_dotenv(env_file)

        return cls(
            host=os.environ.get("DB_HOST", os.environ.get("POSTGRES_HOST", "localhost")),
            port=int(os.environ.get("DB_PORT", os.environ.get("POSTGRES_PORT", "5432"))),
            database=os.environ.get("DB_NAME", os.environ.get("POSTGRES_DB", "postgres")),
            user=os.environ.get("DB_USER", os.environ.get("POSTGRES_USER", "postgres")),
            password=os.environ.get("DB_PASSWORD", os.environ.get("POSTGRES_PASSWORD", "")),
            ssl_mode=os.environ.get("DB_SSL_MODE", "require"),
            pool_min_size=int(os.environ.get("DB_POOL_MIN", "2")),
            pool_max_size=int(os.environ.get("DB_POOL_MAX", "10")),
            command_timeout=int(os.environ.get("DB_COMMAND_TIMEOUT", "30")),
        )

    @classmethod
    def from_database_url(cls, database_url: str) -> "DatabaseConfig":
        """Parse DATABASE_URL into config."""
        from urllib.parse import urlparse, parse_qs

        parsed = urlparse(database_url)
        query = parse_qs(parsed.query)

        return cls(
            host=parsed.hostname or "localhost",
            port=parsed.port or 5432,
            database=parsed.path.lstrip("/") if parsed.path else "postgres",
            user=parsed.username or "postgres",
            password=parsed.password or "",
            ssl_mode=query.get("sslmode", ["require"])[0],
            pool_min_size=int(query.get("pool_min", ["2"])[0]),
            pool_max_size=int(query.get("pool_max", ["10"])[0]),
            command_timeout=int(query.get("command_timeout", ["30"])[0]),
        )


# Schema configuration
SCHEMA_VERSION = "1.0.0"
MIGRATIONS_TABLE = "schema_migrations"
MIGRATION_LOCK_TABLE = "schema_migration_lock"

# Collection names (mapped to c_* tables in PostgreSQL)
COLLECTIONS = [
    # Application, auth, configuration
    "users",
    "roles",
    "schema_migrations",
    "schema_migration_lock",
    "settings",
    "crm_config_sets",
    "sidebar_layouts",
    "dashboard_layouts",
    "audit_logs",
    "activity_logs",
    "notification_rules",
    # Sales pipeline
    "leads",
    "lost_leads",
    "lead_qualifications",
    "activities",
    "follow_ups",
    "negotiations",
    "requirement_discussions",
    "contact_attempts",
    "sales_targets",
    "notifications",
    "tasks",
    # Customers
    "customers",
    "contacts",
    "project_contacts",
    # Catalogue
    "products",
    "brands",
    "product_categories",
    "product_attributes",
    "packages",
    "inventory",
    "amcs",
    # Quotes, orders, delivery
    "quotations",
    "purchase_orders",
    "boqs",
    "work_orders",
    "shipments",
    "bookings",
    "design_tasks",
    "accounting",
    "invoices",
    # Projects
    "projects",
    "project_documents",
    "reports",
    # Generic ERP modules & customer portal
    "module_records",
    "portal_access",
    # Suppliers
    "suppliers",
    "brand_requests",
    # Comms / integrations
    "email_logs",
    "webhook_settings",
    "webhook_logs",
    "resend_settings",
    "meta_settings",
    "tally_settings",
    "sync_logs",
    "events",
    "campaigns",
    "social_posts",
    # Binary payloads
    "media",
]

# Collections requiring unique pub_id index
UNIQUE_PUB_ID_COLLECTIONS = [
    "users",
    "roles",
    "schema_migrations",
    "settings",
    "crm_config_sets",
    "webhook_settings",
    "resend_settings",
    "meta_settings",
    "tally_settings",
    "leads",
    "customers",
    "contacts",
    "products",
    "brands",
    "product_categories",
    "product_attributes",
    "packages",
    "projects",
    "project_documents",
    "quotations",
    "purchase_orders",
    "boqs",
    "work_orders",
    "accounting",
    "invoices",
    "events",
    "tasks",
    "shipments",
    "bookings",
    "design_tasks",
    "suppliers",
    "social_posts",
    "campaigns",
    "amcs",
    "inventory",
    "reports",
    "sales_targets",
    "module_records",
    "portal_access",
]


def get_sql_dir() -> Path:
    """Return the database/sql directory path."""
    return Path(__file__).parent.parent / "sql"


def get_migrations_dir() -> Path:
    """Return the database/migrations/versioned_migrations directory path."""
    return Path(__file__).parent.parent / "migrations" / "versioned_migrations"


def get_seeds_dir() -> Path:
    """Return the database/seeds directory path."""
    return Path(__file__).parent.parent / "seeds"