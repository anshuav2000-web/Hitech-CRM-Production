# Hitech AVL CRM — Coolify Deployment & Seeding

This folder is the deploy-ready package for hosting this CRM on **Coolify**.

## 1. Architecture (from `DEPLOYMENT.md`)

```
Internet → Coolify (Traefik) → frontend Nginx  :3080
                              → /api/* → backend FastAPI :8000 (internal)
                              → Supabase PostgreSQL (external)
```

- No local DB container: the database is Supabase (`DATABASE_URL`).
- The backend creates its own schema on first boot (`pgbootstrap`) and loads the
  backup/schema on deployment; seed scripts load the demo/brand data separately.
- Backend image: `python:3.12-slim` + FastAPI (uvicorn, 2 workers, port 8000).
- Frontend image: React + Nginx (port 3080→80).

## 2. What you need to give the person deploying

| Value | Where to find it | Used for |
|-------|------------------|----------|
| Coolify URL | `https://coolify.yourdomain.com` | Point the deployer at your Coolify |
| Coolify API token | Coolify → **Settings → API → Create token** | Authenticate to Coolify (v2 API) |
| Supabase **Direct connection** string | Supabase → **Connection String** (session mode) `postgresql://…` | DB schema + seed loading |
| Admin bootstrap | `ADMIN_EMAIL`, `ADMIN_PASSWORD`, `JWT_SECRET` (≥32 chars) | First login credentials |
| Integration keys | Twilio / Meta / Gemini / Resend / Zoho SMTP | WhatsApp, AI catalogue, email, webhooks |

You can hand these to me as files in the workspace, or paste only the non-secret
values (I leave them as placeholders and never echo secrets back).

## 3. Files in this package

| File | Purpose |
|------|---------|
| `env.example` | The exact environment variables the `docker-compose.yml` passes to the Coolify app (fill in, do not commit). |
| `seed_setup.sh` | One-shot script to apply the schema and load **all** data seeds into Supabase. |
| `guidelines.md` | Step-by-step: create the Coolify app → set env vars → deploy → seed. |

Run `seed_setup.sh` **once**, after Coolify has deployed the backend image and the
Supabase project exists.
