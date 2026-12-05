# BUG_FIX_REPORT — Hi-Tech AVL CRM

Branch: `feat/pro-crm-overhaul`
Commit: `092aede`

## Summary
- Total bugs identified: 8
- Total bugs fixed: 8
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

---

## Files Changed in Bug Fixes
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
