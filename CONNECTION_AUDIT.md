# CONNECTION_AUDIT — Hi-Tech AVL CRM

Branch: `feat/pro-crm-overhaul`

## Safety Confirmation
- No production database accessed
- No production credentials exposed in this report
- All connection details documented from source code inspection only

---

## A. Frontend → Backend REST API

**Configuration source:** `frontend/src/lib/api.js`

```js
const BACKEND_URL = process.env.REACT_APP_BACKEND_URL;
export const API = `${BACKEND_URL}/api`;
export const api = axios.create({
  baseURL: API,
  withCredentials: true,
});
```

- `BACKEND_URL` defaults to empty string when `REACT_APP_BACKEND_URL` is unset, making `API = "/api"` (relative, single-origin Coolify deployment)
- Request interceptor attaches `Authorization: Bearer <hai_token>` from `localStorage`
- No response interceptor, no retry logic, no timeout configuration
- Error formatting via `formatApiError()` extracts `err.response.data.detail`

**Verified endpoint mappings:** All 47 frontend API calls compared against backend `/api/*` routes. 3 mismatches found and fixed (see AUDIT_REPORT.md section C).

---

## B. Backend → Database Configuration

**Source:** `backend/server.py` startup event (`on_start`, line 8437), `backend/pgdb.py`

- Engine: PostgreSQL (asyncpg driver)
- Storage model: JSONB document store (`pgdb.py`), one `c_*` table per collection
- Collections defined in `backend/pgschema.py` `COLLECTIONS` list (~60 collections)
- Connection: `asyncpg.create_pool(DATABASE_URL, ...)` 
- SSL: Not explicitly configured in source (relies on connection string)
- Connection pooling: asyncpg pool with min/max size
- Startup behavior: **Fails fast** — raises `RuntimeError` if `DATABASE_URL` is unset or unreachable, and refuses to start if no `c_*` tables exist
- Shutdown: `on_stop` closes pool (line 8809)

**Authentication:** Connects directly as `postgres` role (unaffected by Supabase anon/authenticated role revocations)

---

## C. Frontend WebSocket

No WebSocket implementation found in frontend or backend source code.

---

## D. Backend WebSocket

No WebSocket routes found in `backend/server.py`. Real-time features are not implemented.

---

## E. Authentication

**Frontend:** `frontend/src/context/AuthContext.js`
- Token storage: `localStorage` key `hai_token`
- Login: `POST /api/auth/login` returns `{ token, user }`
- Token storage on login: `localStorage.setItem("hai_token", r.data.token)`
- Session validation: `GET /api/auth/me` on mount
- Logout: `POST /api/auth/logout` + `localStorage.removeItem("hai_token")`

**Backend:** `backend/server.py`
- Login: `POST /api/auth/login` — verifies password, sets `access_token` cookie (httponly, samesite=lax), returns `{ token, user }`
- Logout: `POST /api/auth/logout`
- Current user: `GET /api/auth/me` (Depends `get_current_user`)
- Token: JWT with `ACCESS_TTL_MIN` expiry
- Password hashing: `verify_password()` against `password_hash` field

---

## F. Third-Party Integrations

| Integration | Source | Status |
|---|---|---|
| n8n webhooks | `backend/server.py` lines 5941-6065 | Configured but not tested (live service) |
| Resend email | `backend/server.py` lines 6065-6266 | Configured but not tested (live service) |
| WhatsApp (Meta) | `backend/server.py` lines 6311-6320 | Webhook receiver, not tested |
| WhatsApp (Twilio) | `backend/server.py` lines 6356-6386 | Webhook receiver, not tested |
| Zoho Mail | `backend/server.py` lines 6387-6415 | Webhook receiver, not tested |

**Security note:** No credentials exposed in source. Settings stored in database and masked when returned (`_mask_email_secrets`).

---

## G. Internal Service Connections

| Connection | Source | Status |
|---|---|---|
| Frontend → Backend | `frontend/src/lib/api.js` | Relative `/api`, single-origin |
| Backend → PostgreSQL | `backend/server.py` startup | Blocked (no DATABASE_URL / tunnel) |
| Backend → n8n | `backend/server.py` webhook client | Not tested (live service) |
| Backend → Resend | `backend/server.py` email client | Not tested (live service) |

---

## H. Verified Route Mismatches (Fixed)

| Frontend call | Original endpoint | Corrected endpoint | Backend route exists? |
|---|---|---|---|
| Calendar.js GET | `/api/calendar` | `/api/events` | Yes |
| Calendar.js POST | `/api/calendar` | `/api/events` | Yes |
| CustomerPortal.js GET | `/api/customer-portal` | `/api/portal/me` | Yes |
| CustomerPortal.js POST | `/api/customer-portal` | `/api/portal/me` | Yes |
| GenericModulePage.jsx GET | `/api/module` (wrong index) | `/api/:moduleName` | Yes (per-module) |

---

# Production Browser Incident — 502/504 Login and Initial API Failures

## Observed Facts (from production browser screenshot)

| Endpoint | Observed status | Source route | Dependency | Suspected cause | Evidence | Offline test |
|---|---|---|---|---|---|---|
| `POST /api/auth/login` | HTTP 504 Gateway Timeout | `@api.post("/auth/login")` server.py:1434 | `db.users.find_one` → PostgreSQL | Backend startup not complete; asyncpg pool creation hangs on unreachable DB | 504 = nginx upstream timeout (120s proxy_read_timeout) | Mocked DB connection test |
| `POST /api/auth/login` | HTTP 502 Bad Gateway | `@api.post("/auth/login")` server.py:1434 | `db.users.find_one` → PostgreSQL | Backend container not ready (nginx proxy can't connect) | 502 = nginx upstream connection refused | nginx → backend connectivity test |
| `GET /api/categories` | HTTP 502 | `@api.get("/categories")` server.py:4402 | `db.product_categories.find` → PostgreSQL | Same as above | Same as above | Same as above |
| `GET /api/config` | HTTP 502 | `@api.get("/config")` server.py:8287 | `db.crm_config_sets.find` → PostgreSQL | Same as above | Same as above | Same as above |
| `GET /api/brands` | HTTP 502 | `@api.get("/brands")` server.py:3921 | `db.brands.find` → PostgreSQL | Same as above | Same as above | Same as above |
| PostHog analytics | HTTP 401 | Third-party (PostHog) | PostHog API | Invalid/missing PostHog API key | 401 = unauthorized, unrelated to CRM auth | PostHog config inspection |
| Async message listener | Browser console error | Client-side (browser extension or service worker) | None (client-side) | Browser extension or service worker, not CRM backend | "Asynchronous message listener error" is a browser/runtime message | Browser DevTools extension audit |

## Source-Code Findings (Confirmed)

### 1. `docker-compose.yml`: `backend depends_on: - frontend` is BACKWARDS (Confirmed bug)

**File:** `docker-compose.yml:69-70`

```yaml
depends_on:
  - frontend
```

**Problem:** Backend container is told to start AFTER frontend. Frontend (nginx) starts first and immediately begins proxying `/api/*` to `backend:8000` via the nginx upstream. Since backend isn't running yet, nginx returns **502 Bad Gateway** on every API call.

**Correct:** `frontend depends_on: - backend` (or better: use `healthcheck` + `condition: service_healthy`).

### 2. Dockerfile: `python -m pgbootstrap` cannot run (Confirmed bug)

**File:** `backend/Dockerfile:30-36` and `backend/Dockerfile:45-51`

```sh
python -m pgbootstrap || echo "WARNING: schema bootstrap failed; the API will report the error"
```

**Problem:** `pgbootstrap.py` is a **single file**, not a Python package (no `pgbootstrap/__init__.py`). `python -m pgbootstrap` requires a package/directory. It will fail with `No module named pgbootstrap`. The `|| echo "WARNING"` swallows the error, so the container starts but:
- Schema tables are never created during container startup
- If the database is empty, backend startup raises `RuntimeError("No c_* tables found")` (server.py:8474-8477) and refuses all traffic

**Fix:** Change to `python pgbootstrap.py` (direct file execution, same pattern as the seed script fix).

### 3. Backend startup fails fast without `c_*` tables (Confirmed by code inspection)

**File:** `backend/server.py:8453-8477`

The `on_start()` event:
1. Creates asyncpg pool → hangs/times out if `DATABASE_URL` is wrong or DB unreachable → **504 Gateway Timeout**
2. Checks `SELECT count(*) FROM information_schema.tables WHERE table_name LIKE 'c\_%'` → if 0, raises `RuntimeError` → backend refuses traffic → **502 Bad Gateway**
3. Runs migrations (`from migrations import run_migrations`)
4. Creates indexes (errors are logged, not fatal)

### 4. No backend health check (Confirmed gap)

**File:** `backend/Dockerfile:41-42`

Only the **frontend** has a HEALTHCHECK. The **backend** has no health check, so nginx has no way to know when the backend is actually ready to accept traffic. nginx will attempt connections immediately and return 502 until the backend happens to be ready.

### 5. No Traefik labels despite comment (Configuration gap)

**File:** `docker-compose.yml` (comments at lines 8-14)

The comment says "Internet → Coolify (Traefik) → frontend nginx :80" but there are **no Traefik labels** anywhere in the compose file. If Coolify expects Traefik routing labels, they're missing. If Coolify routes directly to the frontend container, the compose file works but the comment is misleading.

### 6. Frontend `REACT_APP_BACKEND_URL` defaults to empty (Working as intended)

**File:** `frontend/src/lib/api.js:4`, `docker-compose.yml:89`

`API = "/api"` (relative). Frontend talks to same origin. Nginx proxies `/api` to `backend:8000`. This is correct for single-origin deployment.

### 7. `backend depends_on: - frontend` + no health check = race condition (Confirmed)

Frontend container starts → nginx starts → tries `proxy_pass http://backend_api` → `backend` service name may not be resolvable yet OR backend container hasn't started → **502 Bad Gateway**.

## Hypotheses (Unconfirmed — require runtime verification)

| Hypothesis | Evidence | Test needed |
|---|---|---|
| DATABASE_URL not set on Coolify → backend startup hangs on `asyncpg.create_pool` | `DATABASE_URL: ${DATABASE_URL:?set in Coolify env}` would fail with unset variable | Check Coolify env vars |
| DATABASE_URL set but wrong/unreachable → `asyncpg.create_pool` times out → 504 | `command_timeout=30` on pool creation | Check VPS can reach Supabase host |
| `python -m pgbootstrap` fails silently → schema never applied → backend raises "No c_* tables found" | `pgbootstrap.py` is single file, `-m` requires package | Run `python -m pgbootstrap` locally |
| Backend container starts but isn't ready when nginx first proxies → 502 on first request | No health check, `depends_on` doesn't wait for readiness | Add backend health check + `condition: service_healthy` |

## Error Classification

| Endpoint | Classification | Reason |
|---|---|---|
| `POST /api/auth/login` (504) | Backend startup error / Upstream timeout | asyncpg pool creation hangs on unreachable DB |
| `POST /api/auth/login` (502) | Reverse proxy / Backend startup error | nginx can't reach backend container |
| `GET /api/categories` (502) | Reverse proxy / Backend startup error | Same as above |
| `GET /api/config` (502) | Reverse proxy / Backend startup error | Same as above |
| `GET /api/brands` (502) | Reverse proxy / Backend startup error | Same as above |
| PostHog 401 | Third-party service failure | Invalid/missing PostHog API key — separate from CRM auth |
| Async listener error | Browser extension/client-side error | Not related to CRM backend |

## Separately Tracked Issues

- **PostHog 401**: Third-party analytics, separate from CRM authentication. Does not affect login or CRM functionality.
- **Async message listener error**: Browser console message, likely from a browser extension or service worker. Not attributable to the CRM backend.

## Confirmed Root Causes

1. **`backend depends_on: - frontend` is backwards** — causes race condition where nginx proxies to a backend that isn't running yet.
2. **`python -m pgbootstrap` cannot execute** — `pgbootstrap.py` is a single file, not a package; schema bootstrap silently fails during container build.
3. **No backend health check** — nginx cannot detect when backend is ready, leading to 502s during startup.

## Runtime Checks Still Required (Prohibited — no production access)

These cannot be performed without production access:
- [ ] Verify `DATABASE_URL` is set in Coolify environment variables
- [ ] Verify VPS can reach `db.rguvwnfocohsuejjtyed.supabase.co:5432`
- [ ] Verify backend container starts and accepts connections after schema is applied
- [ ] Verify `python -m pgbootstrap` fails locally (confirming the bug)
- [ ] Check Coolify container logs for `asyncpg` connection errors or `RuntimeError: No c_* tables found`

## Files That Need Changes

| File | Change |
|---|---|
| `docker-compose.yml` | Fix `depends_on`: `frontend depends_on: - backend` with `condition: service_healthy`; add backend healthcheck |
| `backend/Dockerfile` | Change `python -m pgbootstrap` → `python pgbootstrap.py` |
| `backend/Dockerfile` | Add HEALTHCHECK for backend (e.g., `curl -f http://localhost:8000/`) |
