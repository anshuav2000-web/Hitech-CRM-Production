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
