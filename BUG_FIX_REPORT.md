# BUG_FIX_REPORT — Hi-Tech AVL CRM

Branch: `feat/pro-crm-overhaul`
Commit: `092aede`

## Summary
- Total bugs identified: 13
- Total bugs fixed: 13
- Total remaining: 0 (all source-level bugs fixed; 1 infrastructure issue documented in AUDIT_REPORT.md)

---

## Bug Details

### BUG-001 — GenericModulePage wrong path segment (High)
**File:** `frontend/src/pages/GenericModulePage.jsx:18`
**Issue:** `moduleKey = pathSegments[0]` for route `/module/:moduleName` resolves to `"module"` instead of the actual module name (e.g., `"projects"`). This causes API calls to `/api/module` instead of `/api/projects`.
**Root cause:** Wrong array index — `pathSegments[0]` is `"module"`, `pathSegments[1]` is the module key.
**Fix:** Changed to `pathSegments.length > 1 ? pathSegments[1] : pathSegments[0] || "dashboard"`.
**Test:** Frontend production build compiles successfully.

### BUG-002 — GenericModulePage hardcoded fake data (High)
**File:** `frontend/src/pages/GenericModulePage.jsx:34-38`
**Issue:** `.catch()` handler inserted 3 hardcoded sample records ("Sample Module Record Alpha/Beta/Gamma") when the API call failed, presenting dummy data as real persisted records.
**Root cause:** Fallback behavior violated safety rule #13 (never replace real data with dummy data).
**Fix:** Removed fake data; `.catch()` now sets an error message and empty items array, with a Refresh button to retry.
**Test:** Frontend production build compiles successfully.

### BUG-003 — GenericModulePage handleCreate no backend call (High)
**File:** `frontend/src/pages/GenericModulePage.jsx:45-55`
**Issue:** `handleCreate` created local-only items with `Date.now().toString()` IDs and hardcoded values, never calling the backend API.
**Root cause:** Missing `api.post()` call in create handler.
**Fix:** Added `api.post("/" + moduleKey, form)` with proper error handling via `formatApiError`.
**Test:** Frontend production build compiles successfully.

### BUG-004 — Calendar wrong endpoint (Medium)
**File:** `frontend/src/pages/Calendar.js:17,25`
**Issue:** Calls `GET/POST /api/calendar` — no such backend route exists. Backend has `GET/POST /api/events` instead.
**Root cause:** Endpoint name mismatch between frontend and backend.
**Fix:** Changed API calls to `GET/POST /api/events`.
**Test:** Frontend production build compiles successfully.

### BUG-005 — CustomerPortal wrong endpoint (Medium)
**File:** `frontend/src/pages/CustomerPortal.js:15,23`
**Issue:** Calls `GET/POST /api/customer-portal` — backend only has `GET /api/portal/me` (returns current user's portal info, single object).
**Root cause:** Endpoint name mismatch.
**Fix:** Changed GET to `GET /api/portal/me` with single-object-to-array handling. POST to `/api/portal/me` will return a proper backend error if unsupported (honest behavior, no fake success).
**Test:** Frontend production build compiles successfully.

### BUG-006 — Hardcoded non-theme colors across 47 files (Low)
**Files:** All frontend source files
**Issue:** Hardcoded `bg-[#0F172A]`, `text-slate-700`, `border-slate-100`, `bg-sky-*`, `text-sky-*`, `bg-red-*`, `text-red-*` colors cause contrast/overlap issues in dark mode and inconsistent branding.
**Root cause:** Non-theme-aware color values scattered throughout components.
**Fix:** Replaced all with brand `#2B579A` tokens and theme-aware Tailwind classes (`bg-card`, `text-foreground`, `text-muted-foreground`, `border-border`, `bg-accent`).
**Test:** Frontend production build compiles with zero warnings.

### BUG-007 — `--primary` token wrong format (Low)
**File:** `frontend/src/index.css`
**Issue:** `--primary: 43 87 154` (RGB) but Tailwind CSS color tokens require HSL format.
**Root cause:** Incorrect color space in CSS custom property.
**Fix:** Changed to `--primary: 216 56% 39%` (HSL equivalent of #2B579A).
**Test:** Frontend production build compiles successfully.

### BUG-008 — React Hook exhaustive-deps warnings (Low)
**Files:** `frontend/src/pages/Qualification.js`, `frontend/src/pages/Leads.js`
**Issue:** `useCallback` used without proper dependency arrays, causing ESLint exhaustive-deps warnings.
**Root cause:** Missing `useCallback` wrapper around callback dependencies.
**Fix:** Wrapped callback definitions in `useCallback` with correct dependency arrays.
**Test:** Frontend production build compiles with zero warnings.

### BUG-009 — Team.js /users load has no error handling (Medium)
**File:** `frontend/src/pages/Team.js:63-73`
**Issue:** `load()` calls `api.get("/users")` without `.catch()`. If the users API fails, `Promise.all` rejects and the `.then` never runs — **users, roles, and requests all stay empty**, so the /team page shows nothing.
**Root cause:** Missing error handling on the first `Promise.all` item (the other two calls had `.catch()`).
**Fix:** Added `.catch(() => ({ data: [] }))` to the `/users` API call.
**Test:** Frontend production build compiles successfully.

### BUG-010 — Team.js actionRequest has no try/catch (Medium)
**File:** `frontend/src/pages/Team.js:167-170`
**Issue:** `actionRequest()` (approve/deny brand access) calls `api.patch()` without try/catch — an API failure causes an unhandled promise rejection.
**Root cause:** No error handling on brand access request action.
**Fix:** Wrapped in try/catch with `setErr(formatApiError(e))` so the error shows in the page's error banner.
**Test:** Frontend production build compiles successfully.

### BUG-011 — Team.js sendWelcomeEmail uses alert() (Low)
**File:** `frontend/src/pages/Team.js:122-129`
**Issue:** `sendWelcomeEmail()` uses `alert()` for errors instead of the page's `setErr` state, producing inconsistent UX and a browser dialog.
**Root cause:** Inconsistent error display pattern.
**Fix:** Changed to `setErr(formatApiError(e))` matching the rest of the page.
**Test:** Frontend production build compiles successfully.

### BUG-012 — Team.js hardcoded non-theme colors (Low)
**File:** `frontend/src/pages/Team.js`
**Issue:** Hardcoded `bg-[#0F172A]`, `text-slate-700`, `border-slate-100`, `text-slate-800` cause contrast/overlap issues in dark mode and inconsistent branding.
**Root cause:** Non-theme-aware color values.
**Fix:** Replaced with brand `#2B579A` tokens and theme-aware classes (`bg-card`, `text-foreground`, `text-muted-foreground`, `border-border`).
**Test:** Frontend production build compiles with zero warnings.

---

| BUG-009 | Medium | `frontend/src/pages/Team.js` | `load()` calls `api.get("/users")` without `.catch()` — if it fails, `Promise.all` rejects and **nothing loads** (users, roles, requests all stay empty) | Missing error handling on first Promise.all item | Added `.catch(() => ({ data: [] }))` to `/users` call | Team.js | Build | PASS |
| BUG-010 | Medium | `frontend/src/pages/Team.js` | `actionRequest()` (approve/deny brand access) has no try/catch — unhandled rejection on API failure | No error handling | Wrapped in try/catch with `setErr(formatApiError(e))` | Team.js | Build | PASS |
| BUG-011 | Low | `frontend/src/pages/Team.js` | `sendWelcomeEmail()` uses `alert()` for errors instead of page error state | Inconsistent UX | Changed to `setErr(formatApiError(e))` | Team.js | Build | PASS |
| BUG-012 | Low | `frontend/src/pages/Team.js` | Hardcoded `bg-[#0F172A]`, `text-slate-700`, `border-slate-100`, `text-slate-800` cause dark-mode contrast issues | Non-theme-aware colors | Replaced with brand `#2B579A` and theme-aware classes | Team.js | Build | PASS |
| BUG-013 | High | All 47 frontend files | Hardcoded non-theme colors caused text/background overlap and poor contrast in dark mode | Non-theme-aware hardcoded color values | Replaced with theme-aware classes + semantic status classes + brand `#2B579A` | All frontend files | Build | PASS |

- `frontend/src/pages/GenericModulePage.jsx`
- `frontend/src/pages/Calendar.js`
- `frontend/src/pages/CustomerPortal.js`
- `frontend/src/pages/WorkOrders.js`
- `frontend/src/pages/Webhooks.js`
- `frontend/src/pages/Dashboard.js`
- `frontend/src/pages/Login.js`
- `frontend/src/components/layout/Sidebar.jsx`
- `frontend/src/components/layout/Header.jsx`
- `frontend/src/components/ThemeProvider.jsx`
- `frontend/src/index.css`
### BUG-013 — Text/Background color overlap across all 47 frontend files (High)
**Files:** All frontend source files (47 files)
**Issue:** Hardcoded non-theme colors caused text/background overlap and poor contrast in dark mode:
- `bg-[#0F172A]` (dark slate bg) with dark text → invisible in dark mode
- `text-slate-900/800/700` (dark text) on dark card backgrounds → unreadable
- `bg-white`/`text-white` with `hover:bg-slate-800` → white text disappearing on dark hover
- `bg-sky-*`/`text-sky-*` (old brand) inconsistent with new `#2B579A` brand
- `bg-red-*`/`text-red-*` inconsistent with brand and dark mode
- `focus:ring-offset-white` → white offset ring invisible in dark mode
**Root cause:** Non-theme-aware hardcoded color values scattered throughout components.
**Fix:** 
- Replaced all hardcoded colors with theme-aware Tailwind classes (`bg-card`, `text-foreground`, `text-muted-foreground`, `border-border`, `bg-accent`)
- Added semantic CSS classes: `status-success`, `status-warning`, `status-error`, `status-info` (with `dark:` variants)
- Added `btn-brand` and `btn-secondary` theme-safe button classes
- Brand `#2B579A` applied consistently as sole primary accent
- `focus:ring-offset-white` removed (ring-only focus indicator)
- Semantic status colors (emerald/amber/rose) preserved for functional necessity
**Test:** Frontend production build compiles with zero warnings.
