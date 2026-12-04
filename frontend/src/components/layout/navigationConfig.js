const NAVIGATION_CONFIG = [
  {
    id: "main",
    label: "Main",
    icon: "LayoutDashboard",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "sales", "design_engineer", "management", "superadmin"],
    children: [
      { id: "dashboard", label: "Dashboard", to: "/", icon: "LayoutDashboard", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "design_engineer", "management", "superadmin"] },
    ],
  },
  {
    id: "sales-crm",
    label: "Sales & CRM",
    icon: "Users",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "sales", "management", "superadmin"],
    children: [
      { id: "leads", label: "Leads", to: "/leads", icon: "Users", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "pipeline", label: "Pipeline", to: "/pipeline", icon: "KanbanSquare", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "customers", label: "Customers", to: "/customers", icon: "UserCircle", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "contacts", label: "Contacts", to: "/contacts", icon: "UserIcon", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-companies", label: "Companies", to: "/module/companies", icon: "Building2", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-opportunities", label: "Opportunities", to: "/module/opportunities", icon: "Target", badge: "New", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-activities", label: "Activities & Calls", to: "/module/activities", icon: "Activity", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "follow-ups", label: "Follow-Up Scheduler", to: "/follow-ups", icon: "Calendar", badge: "Live", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
    ],
  },
  {
    id: "business-operations",
    label: "Business Operations",
    icon: "FolderKanban",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "sales", "management", "superadmin"],
    children: [
      { id: "quotations", label: "Quotations", to: "/quotations", icon: "Receipt", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "projects", label: "Projects", to: "/projects", icon: "FolderKanban", badge: "Beta", isNew: false, isBeta: true, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "tasks", label: "Tasks & To Dos", to: "/tasks", icon: "ClipboardList", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "work-orders", label: "Work Orders & Production", to: "/work-orders", icon: "Wrench", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "purchase-orders", label: "Purchase Orders (PO)", to: "/purchase-orders", icon: "Wallet", badge: "Approval", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
    ],
  },
  {
    id: "products-inventory",
    label: "Products & Inventory",
    icon: "Package",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "sales", "management", "superadmin"],
    children: [
      { id: "products-list", label: "Products & Catalog", to: "/catalog", icon: "Package", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "product-groups", label: "Packages & Bundles", to: "/packages", icon: "Boxes", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-categories", label: "Categories & Variants", to: "/module/categories", icon: "Layers", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "inv-dashboard", label: "Warehouse & Inventory", to: "/inventory", icon: "Warehouse", badge: "Beta", isNew: false, isBeta: true, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "suppliers-list", label: "Suppliers & Brands", to: "/suppliers", icon: "Store", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
    ],
  },
  {
    id: "finance",
    label: "Finance",
    icon: "Wallet",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "management", "superadmin"],
    children: [
      { id: "invoices", label: "Accounting & Finance", to: "/accounting", icon: "FileText", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "module-expenses", label: "Expenses & Payments", to: "/module/expenses", icon: "CreditCard", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "module-tax-reports", label: "Taxes & P&L Reports", to: "/module/tax-reports", icon: "BarChart3", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
    ],
  },
  {
    id: "management",
    label: "Management",
    icon: "Clock",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "sales", "management", "superadmin"],
    children: [
      { id: "my-calendar", label: "Calendar & Schedule", to: "/calendar", icon: "CalendarDays", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-timesheets", label: "Timesheets & Leave", to: "/module/timesheets", icon: "ClipboardList", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
    ],
  },
  {
    id: "others",
    label: "Others",
    icon: "MoreHorizontal",
    badge: null,
    isNew: false,
    isBeta: false,
    roles: ["admin", "management", "superadmin"],
    children: [
      { id: "qualification", label: "BANT Qualification", to: "/qualification", icon: "ShieldCheck", badge: "Auto", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "design-team", label: "Design Team CAD", to: "/design-team", icon: "Wrench", badge: "Stage", isNew: true, isBeta: false, roles: ["admin", "sales", "design_engineer", "management", "superadmin"] },
      { id: "boq-generator", label: "BOQ Generator", to: "/boq-generator", icon: "Receipt", badge: "v2", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-contracts", label: "Contracts", to: "/module/contracts", icon: "FileSignature", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-milestones", label: "Milestones", to: "/module/milestones", icon: "Flag", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-gantt", label: "Gantt Chart", to: "/module/gantt", icon: "BarChart3", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "purchase-history", label: "Shipments & Imports", to: "/shipments", icon: "Ship", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-vendor-perf", label: "Vendor Performance", to: "/module/vendor-performance", icon: "TrendingUp", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-stocktakes", label: "Stocktakes & Auditing", to: "/module/stocktakes", icon: "ClipboardCheck", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "booking-dashboard", label: "Appointments & Bookings", to: "/booking", icon: "CalendarCheck", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "campaigns", label: "Digital Marketing", to: "/marketing", icon: "Megaphone", badge: "New", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-seo", label: "SEO & Analytics", to: "/module/seo", icon: "TrendingUp", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "sm-dashboard", label: "Social Media Hub", to: "/social", icon: "Share2", badge: "New", isNew: true, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "emails", label: "Email Services", to: "/resend", icon: "Mail", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "webhooks", label: "Webhooks & Events", to: "/webhooks", icon: "Webhook", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "company-info", label: "Company Information", to: "/settings/company", icon: "Building2", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "roles", label: "Roles & Permissions", to: "/team", icon: "ShieldCheck", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "system-settings-link", label: "General & Integrations", to: "/settings/system", icon: "Settings2", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "int-import", label: "Import Data", to: "/import", icon: "UploadCloud", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "amcs", label: "AMC & Maintenance", to: "/amcs", icon: "ShieldCheck", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
      { id: "module-manufacturing", label: "Job Cards & Quality", to: "/module/manufacturing", icon: "Factory", badge: null, isNew: false, isBeta: false, roles: ["admin", "management", "superadmin"] },
      { id: "customer-portal", label: "Customer Portal", to: "/portal", icon: "Globe", badge: null, isNew: false, isBeta: false, roles: ["admin", "sales", "management", "superadmin"] },
    ],
  },
];

export const FLAT_NAV_ITEMS = NAVIGATION_CONFIG.flatMap((section) =>
  section.children
    ? section.children.map((child) => ({
        ...child,
        parentId: section.id,
        parentLabel: section.label,
      }))
    : [
        {
          ...section,
          parentId: null,
          parentLabel: null,
        },
      ]
);

export const SECTION_IDS = new Set(NAVIGATION_CONFIG.map((s) => s.id));

export function getSectionById(id) {
  return NAVIGATION_CONFIG.find((s) => s.id === id) || null;
}

export function getItemById(id) {
  for (const section of NAVIGATION_CONFIG) {
    if (section.children) {
      const found = section.children.find((c) => c.id === id);
      if (found) return found;
    }
  }
  return null;
}

export function isItemActive(to, pathname) {
  if (!to) return false;
  if (to === "/") return pathname === "/";
  return pathname.startsWith(to);
}

export default NAVIGATION_CONFIG;