# Database Directory

This directory contains all database-related SQL, migrations, seeds, scripts, and tests for the Hi-Tech CRM.

## Structure

```
database/
├── config/                 # Database configuration
│   └── database_config.py  # Connection config, collection definitions
├── sql/                    # Schema SQL files (generated from pgschema.py)
│   ├── 00_extensions.sql   # PostgreSQL extensions
│   ├── 01_tables.sql       # All c_* tables
│   ├── 02_indexes.sql      # All indexes (pub_id, GIN, expression)
│   ├── 03_constraints.sql  # Unique constraints, foreign key logic
│   ├── 04_rls_policies.sql # Row Level Security (if needed)
│   └── 05_grants.sql       # Supabase access control
├── migrations/             # Versioned migrations
│   ├── README.md           # Migration guidelines
│   ├── migration_registry  # Applied migration tracking
│   └── versioned_migrations/
├── seeds/                  # Seed data
│   ├── README.md           # Seed guidelines
│   ├── reference/          # Reference data (brands, categories, etc.)
│   ├── initial/            # Initial data for new deployments
│   └── development/        # Development/demo data
├── scripts/                # Database utility scripts
│   ├── bootstrap.py        # Schema creation + backup import
│   ├── migrate.py          # Migration runner
│   ├── seed.py             # Seed data runner
│   ├── verify_database.py  # Schema verification
│   └── backup_database.py  # Backup utilities
└── tests/                  # Database tests
    ├── test_connections.py
    ├── test_schema.py
    ├── test_migrations.py
    ├── test_seed.py
    ├── test_relationships.py
    └── test_permissions.py
```

## Single Source of Truth

The authoritative schema definition is in `backend/pgschema.py`. The SQL files in `database/sql/` are **generated** from it:

```bash
# Regenerate all SQL files
python backend/pgschema.py > database/sql/01_tables.sql
```

## Migration System

Migrations are managed by `backend/migrations.py` and related modules:
- `migrations_brands.py` - Brand master list, categories, product schema
- `migrations_seed_data.py` - Catalogue and demo team seeding
- `migrations_staff.py` - Real staff directory import
- `migrations_superadmin.py` - Super Admin system, media, audit, roles

Run migrations:
```bash
python -m backend.migrations
```

## Seed Data

Seed data is organized by purpose:
- `seeds/reference/` - Authoritative reference data (21 approved brands, 13 categories)
- `seeds/initial/` - Minimal data for new production deployments
- `seeds/development/` - Demo employees, test data for development

## Database Connection

The application uses `DATABASE_URL` environment variable. Configuration is loaded by `database/config/database_config.py`.

For local development with Docker Compose:
```bash
docker compose -f docker-compose.yml -f docker-compose.local.yml up -d
```

For Coolify production:
- Set `DATABASE_URL` in Coolify environment variables
- Backend connects to existing Supabase PostgreSQL on the VPS
- Use the Supabase network: `supabase-net` (external)

## Schema Design

The CRM uses a **document store on PostgreSQL**:
- One table per collection: `c_<collection>`
- Columns: `doc_id` (PK), `body` (jsonb), `pub_id` (indexed), `updated_at`
- Indexes: `pub_id` btree, `body` GIN (jsonb_path_ops), expression btrees for query fields
- No typed columns - schema evolves via Python migrations

This preserves the MongoDB/Motor API the endpoints were written against while using PostgreSQL as the system of record.