# PROJECT_MAP

## Structure
- backend/: FastAPI server (server.py), PostgreSQL/Supabase data layer, migrations, seed scripts.
- frontend/: React (CRA) app, pages in src/pages, components in src/components, routing in src/App.js.
- docker-compose*.yml: local/prod container orchestration.
- sql/: SUPABASE_SCHEMA.sql, SUPABASE_SEED_DATA.sql.

## Key entry points
- Backend: backend/server.py
- Frontend: frontend/src/index.js -> App.js
- Env: .env / .env.local

## Pages
See frontend/src/pages list (39 pages including Dashboard, Leads, Quotations, etc.).
