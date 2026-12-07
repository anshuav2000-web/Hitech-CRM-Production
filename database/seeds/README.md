# Seed Data Guidelines

## Overview

Seed data is organized by purpose and environment. All seeding is idempotent (uses upserts on natural keys).

## Directory Structure

```
seeds/
├── reference/      # Authoritative reference data (production-safe)
├── initial/        # Minimal data for new production deployments
└── development/    # Demo/test data for development environments
```

## Seed Categories

### Reference Data (`seeds/reference/`)
- **Approved brands** - 21 brands from business master list
- **Product categories** - 13 canonical categories
- **Lead sources** - 11 canonical lead sources
- **Lead stages** - 24 pipeline stages with groups/colors
- **Project stages** - 13 project stages
- **Task statuses** - 4 task statuses
- **Quote statuses** - 7 quotation statuses
- **PO statuses** - 6 purchase order statuses
- **Customer types** - 7 customer types
- **Project types** - 5 project types
- **Contact types** - 7 contact types

Source: `backend/migrations_brands.py` (MASTER_BRANDS, PRODUCT_CATEGORIES, etc.)

### Initial Data (`seeds/initial/`)
- Super Admin role document
- Default admin user (from ADMIN_EMAIL/ADMIN_PASSWORD env)
- Default config sets (if not created by migrations)
- System settings

### Development Data (`seeds/development/`)
- 13 fictional demo employees (tagged `is_demo: true`, email domain `hitech.example`)
- Demo leads, contacts, customers for testing
- Sample quotations, projects, tasks

Source: `backend/migrations_seed_data.py` (DEMO_EMPLOYEES, CATALOG_BRANDS, CATALOG_PRODUCTS)

## Running Seeds

Seeds are applied by migrations automatically:
- `m011_seed_catalog` - Reference brands and products (prices pending)
- `m012_seed_demo_employees` - Demo team
- `m013_import_staff_directory` - Real staff (no email, cannot login until IT assigns)

To re-run seeds manually:
```bash
python -m backend.migrations_seed_data
python -m backend.migrations_staff
```

## Purging Demo Data

Before go-live, purge demo accounts:
```sql
-- Via backend:
DELETE FROM c_users WHERE body->>'is_demo' = 'true';
DELETE FROM c_users WHERE body->>'email' LIKE '%@hitech.example';
```

## Brand Master List (21 Approved Brands)

| Brand | Category | Website |
|-------|----------|---------|
| RCF | Professional Audio | https://www.rcf.it/ |
| L-Acoustics | Professional Audio | https://www.l-acoustics.com/ |
| DiGiCo | Professional Audio | https://digico.biz/ |
| TT+ Audio | Professional Audio | https://www.ttaudio.com/ |
| Sound Devices | Professional Audio | https://www.sounddevices.com/ |
| Klang Technologies | Monitoring & Intercom | https://www.klang.com/ |
| Radial Engineering | Accessories | https://www.radialeng.com/ |
| Fourier Audio | Live & Broadcast Audio | https://fourieraudio.com/ |
| Audio Press Box | Accessories | https://www.audiopressbox.com/ |
| MA Lighting | Lighting | https://www.malighting.com/ |
| MADRIX | Control & Automation | https://www.madrix.com/ |
| ETC | Lighting | https://www.etcconnect.com/ |
| Zactrack | Video & Projection | https://www.zactrack.com/ |
| Luminex | Lighting | https://www.luminex.be/ |
| Klotz | Professional Audio | https://www.klotz-ais.com/ |
| K&M | Professional Audio | https://www.k-m.de/ |
| Sennheiser | Professional Audio | https://www.sennheiser.com/ |
| Cotodama | Video & Projection | https://www.cotodama.com/ |
| DPA Microphones | Microphones | https://www.dpamicrophones.com/ |
| JH Audio | Microphones | https://jhaudio.com/ |
| Wisycom | Professional Audio | https://wisycom.com/ |

## Product Categories (13 Canonical)

1. Amplifiers
2. Consoles
3. Microphones
4. Loudspeakers
5. Processing & DSP
6. Wireless & RF
7. Monitoring & Headphones
8. Intercom & Communication
9. Lighting
10. Video & Projection
11. Control & Automation
12. Accessories