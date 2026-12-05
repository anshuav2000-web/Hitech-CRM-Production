# CHANGELOG — Hi-Tech AVL CRM

Branch: `feat/pro-crm-overhaul`

## [Unreleased] — Premium UI/UX Repair & Bug Fixes

### Fixed
- **GenericModulePage.jsx**: Fixed dynamic route path segment (`pathSegments[0]` → `pathSegments[1]`) so `/module/:moduleName` calls the correct backend endpoint (e.g., `/api/projects` instead of `/api/module`)
- **GenericModulePage.jsx**: Removed hardcoded fake/sample data shown on API failure; replaced with proper error state and Refresh button
- **GenericModulePage.jsx**: `handleCreate` now calls `api.post("/" + moduleKey, form)` instead of creating local-only fake items
- **Calendar.js**: Fixed endpoint `/api/calendar` → `/api/events` (backend route exists); brand color updates
- **CustomerPortal.js**: Fixed endpoint `/api/customer-portal` → `/api/portal/me` (backend route exists); brand color updates
- **WorkOrders.js**: Brand `#2B579A` buttons, theme-aware text and borders
- **Webhooks.js**: Brand `#2B579A` buttons and focus rings; theme-aware checkbox colors
- **All 47 frontend source files**: Replaced hardcoded `bg-sky-*`, `text-sky-*`, `bg-[#0F172A]`, `text-slate-700`, `border-slate-100` with brand `#2B579A` tokens and theme-aware classes

### Added
- **ThemeProvider.jsx**: Light/dark mode with `localStorage` persistence and system-preference detection
- **Dashboard.js**: Premium glass KPI cards, sticky dark-aware header, trend badges
- **Login.js**: Premium glassmorphism login with dark mode support
- **Sidebar.jsx**: Premium redesign — collapsible/mini/collapsed modes, favorites, recent pages, search (Ctrl+B), user profile + logout, keyboard accessible
- **Header.jsx**: Accessible theme toggle (`data-testid="theme-toggle"`)
- **index.css**: Brand color design tokens (`#2B579A` with tints), dark mode variables, `.glass`/`.card`/`.btn-primary`/`.focus-ring` utility classes

### Changed
- `--primary` CSS token: RGB `43 87 154` → HSL `216 56% 39%` (correct Tailwind format)
- `--ring` CSS token: Updated to match brand color
- All semantic status colors (emerald success, amber warning, rose danger) preserved

### Not Changed (Safety Rules)
- Database schema: NOT modified
- Database migrations: NOT executed
- Production records: NOT modified
- Production environment variables: NOT modified
- Production deployment: NOT performed

## [Previous] — Initial Setup
- Created `backup/before-crm-upgrade` branch
- Created `feat/pro-crm-overhaul` working branch
- Created `PROJECT_MAP.md`, `AUDIT.md`, `CODEBASE_AUDIT.md`, `IMPLEMENTATION_PLAN.md`
- Pushed initial repair docs to origin
