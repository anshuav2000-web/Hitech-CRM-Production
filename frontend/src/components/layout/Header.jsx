import { useState, useEffect, useRef } from "react";
import { Link, useLocation, useNavigate } from "react-router-dom";
import { motion, AnimatePresence } from "framer-motion";
import {
  Search, Bell, ChevronRight, Command, Menu, X, Sun, Moon, Settings, User, LogOut
} from "lucide-react";
import { useAuth } from "@/context/AuthContext";
import { useTheme } from "@/components/ThemeProvider";
import { HitechLogo } from "@/components/Brand";
import { api } from "@/lib/api";

const PAGES = [
  { to: "/", label: "Dashboard" },
  { to: "/leads", label: "Leads" },
  { to: "/pipeline", label: "Pipeline" },
  { to: "/quotations", label: "Quotations" },
  { to: "/projects", label: "Projects" },
  { to: "/customers", label: "Customers" },
  { to: "/accounting", label: "Accounting" },
  { to: "/calendar", label: "Calendar" },
];

const inr = (n) =>
  Number(n || 0).toLocaleString("en-IN", { maximumFractionDigits: 0 });

const RESULT_META = {
  leads: {
    path: (i) => `/leads/${i.id}`,
    title: (i) => i.name || "Unnamed lead",
    sub: (i) => [i.company, i.stage].filter(Boolean).join(" · "),
    amount: () => "",
  },
  customers: {
    path: () => "/customers",
    title: (i) => i.name || i.company || "Customer",
    sub: (i) => i.email || "",
    amount: () => "",
  },
  contacts: {
    path: () => "/contacts",
    title: (i) => i.name || "Contact",
    sub: (i) => [i.company, i.role].filter(Boolean).join(" · "),
    amount: () => "",
  },
  quotations: {
    path: () => "/quotations",
    title: (i) => i.quote_no || "Quotation",
    sub: (i) => i.status || "",
    amount: (i) => `₹${inr(i.total)}`,
  },
  purchase_orders: {
    path: () => "/purchase-orders",
    title: (i) => i.po_no || "PO",
    sub: (i) => [i.direction, i.status].filter(Boolean).join(" · "),
    amount: (i) => `₹${inr(i.total)}`,
  },
  projects: {
    path: (i) => `/projects/${i.id}`,
    title: (i) => i.name || "Project",
    sub: (i) => [i.project_no, i.status].filter(Boolean).join(" · "),
    amount: (i) => (i.budget ? `₹${inr(i.budget)}` : ""),
  },
  products: {
    path: () => "/catalog",
    title: (i) => i.name || "Product",
    sub: (i) => [i.brand, i.sku].filter(Boolean).join(" · "),
    amount: () => "",
  },
  tasks: {
    path: () => "/tasks",
    title: (i) => i.title || "Task",
    sub: (i) => [i.status, i.due_date].filter(Boolean).join(" · "),
    amount: () => "",
  },
  invoices: {
    path: () => "/accounting",
    title: (i) => i.invoice_no || "Invoice",
    sub: (i) => i.status || "",
    amount: (i) => `₹${inr(i.total)}`,
  },
  events: {
    path: () => "/calendar",
    title: (i) => i.title || "Meeting",
    sub: (i) => i.start_time || "",
    amount: () => "",
  },
};

const metaFor = (key) => RESULT_META[key] || { path: () => "/", title: (i) => i.name || "Record", sub: () => "", amount: () => "" };
const resultPath = (key, item) => metaFor(key).path(item);
const resultTitle = (key, item) => metaFor(key).title(item);
const resultSub = (key, item) => metaFor(key).sub(item);
const resultAmount = (key, item) => metaFor(key).amount(item);

export default function AppHeader({ onToggleSidebar, sidebarOpen }) {
  const { pathname } = useLocation();
  const navigate = useNavigate();
  const { user } = useAuth();
  const { theme, setTheme, resolvedTheme } = useTheme();
  const [searchOpen, setSearchOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [results, setResults] = useState(null);
  const [searching, setSearching] = useState(false);
  const [unread, setUnread] = useState(0);
  const [showUserMenu, setShowUserMenu] = useState(false);
  const inputRef = useRef(null);
  const userMenuRef = useRef(null);

  useEffect(() => {
    if (!user?.id) return;
    let alive = true;
    const load = () =>
      api.get("/notifications/unread-count")
        .then(({ data }) => alive && setUnread(data?.unread_count ?? 0))
        .catch(() => {});
    load();
    const timer = setInterval(load, 60000);
    return () => { alive = false; clearInterval(timer); };
  }, [user?.id]);

  useEffect(() => {
    const term = query.trim();
    if (term.length < 2) { setResults(null); return; }
    let alive = true;
    setSearching(true);
    const timer = setTimeout(() => {
      api.get("/search", { params: { q: term } })
        .then(({ data }) => alive && setResults(data))
        .catch(() => alive && setResults({ categories: [], total: 0 }))
        .finally(() => alive && setSearching(false));
    }, 250);
    return () => { alive = false; clearTimeout(timer); };
  }, [query]);

  useEffect(() => {
    const handler = (e) => {
      if ((e.metaKey || e.ctrlKey) && e.key === "k") {
        e.preventDefault();
        setSearchOpen((s) => !s);
      }
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  }, []);

  useEffect(() => {
    if (searchOpen && inputRef.current) {
      inputRef.current.focus();
    }
  }, [searchOpen]);

  useEffect(() => {
    function handleClickOutside(event) {
      if (userMenuRef.current && !userMenuRef.current.contains(event.target)) {
        setShowUserMenu(false);
      }
    }
    document.addEventListener("mousedown", handleClickOutside);
    return () => document.removeEventListener("mousedown", handleClickOutside);
  }, []);

  const breadcrumbs = pathname
    .split("/")
    .filter(Boolean)
    .map((seg, i, arr) => {
      const path = "/" + arr.slice(0, i + 1).join("/");
      const label = seg.charAt(0).toUpperCase() + seg.slice(1).replace(/-/g, " ");
      return { path, label };
    });

  const goTo = (to) => {
    setSearchOpen(false);
    setQuery("");
    navigate(to);
  };

  const handleLogout = async () => {
    const { logout } = await import("@/context/AuthContext");
    await logout();
    navigate("/login");
  };

  return (
    <>
      <header className="h-16 border-b border-border bg-card/90 backdrop-blur-xl flex items-center justify-between px-4 lg:px-6 sticky top-0 z-20 shadow-xs">
        <div className="flex items-center gap-3">
          <button
            onClick={onToggleSidebar}
            className="lg:hidden p-2 rounded-lg text-muted-foreground hover:text-foreground hover:bg-accent transition-colors"
            aria-label={sidebarOpen ? "Close sidebar" : "Open sidebar"}
          >
            {sidebarOpen ? <X className="w-5 h-5" /> : <Menu className="w-5 h-5" />}
          </button>

          <nav className="hidden md:flex items-center gap-1.5 text-xs">
            <Link to="/" className="flex items-center gap-2 mr-3" aria-label="Hi-Tech CRM Home">
              <HitechLogo className="h-6" />
            </Link>
            {breadcrumbs.map((b, i) => (
              <div key={b.path} className="flex items-center gap-1.5">
                {i > 0 && <ChevronRight className="w-3.5 h-3.5 text-muted-foreground" />}
                {i === breadcrumbs.length - 1 ? (
                  <span className="font-bold text-foreground">{b.label}</span>
                ) : (
                  <button
                    onClick={() => goTo(b.path)}
                    className="text-muted-foreground hover:text-[#2B579A] font-medium transition-colors"
                  >
                    {b.label}
                  </button>
                )}
              </div>
            ))}
          </nav>
        </div>

        <div className="flex items-center gap-2">
          {/* Global Search Trigger */}
          <button
            onClick={() => setSearchOpen(true)}
            className="hidden sm:flex items-center gap-2 bg-accent border border-border rounded-xl px-3 py-1.5 text-xs text-muted-foreground hover:text-foreground hover:border-[#9FB4D8] hover:bg-[#EEF3FA]/50 transition-all"
            aria-label="Search CRM (Ctrl+K)"
          >
            <Search className="w-3.5 h-3.5 text-muted-foreground" />
            <span className="font-medium">Search CRM</span>
            <kbd className="ml-3 px-1.5 py-0.5 rounded bg-card border border-border text-[10px] text-muted-foreground font-mono shadow-sm">
              {navigator.platform.includes("Mac") ? "⌘" : "Ctrl"}K
            </kbd>
          </button>

          {/* Notifications */}
          <div className="relative">
            <button
              onClick={() => goTo("/")}
              className="relative p-2 rounded-lg text-muted-foreground hover:text-foreground hover:bg-accent transition-colors"
              aria-label={unread ? `${unread} unread notifications` : "No unread notifications"}
              data-testid="notification-bell"
            >
              <Bell className="w-4 h-4" />
              {unread > 0 ? (
                <span
                  className="absolute -top-0.5 -right-0.5 min-w-[16px] h-4 px-1 bg-[#FFF1F2]0 text-white rounded-full text-[10px] font-bold flex items-center justify-center"
                  data-testid="notification-badge"
                >
                  {unread > 99 ? "99+" : unread}
                </span>
              ) : null}
            </button>
          </div>

          {/* Theme Toggle */}
          <button
            onClick={() => setTheme(theme === "light" ? "dark" : "light")}
            className="relative p-2 rounded-lg text-muted-foreground hover:text-foreground hover:bg-accent transition-colors"
            aria-label={resolvedTheme === "light" ? "Switch to dark mode" : "Switch to light mode"}
            data-testid="theme-toggle"
          >
            {resolvedTheme === "light" ? (
              <Moon className="w-4 h-4" />
            ) : (
              <Sun className="w-4 h-4 text-yellow-500" />
            )}
          </button>

          {/* User Profile Menu */}
          <div className="relative" ref={userMenuRef}>
            <button
              onClick={() => setShowUserMenu(!showUserMenu)}
              className="hidden lg:flex items-center gap-2.5 pl-3 border-l border-border ml-1 p-1.5 rounded-lg hover:bg-accent transition-colors"
              aria-expanded={showUserMenu}
              aria-haspopup="true"
            >
              <div className="w-8 h-8 rounded-lg bg-card text-white flex items-center justify-center font-display font-black text-xs shadow-sm">
                {user?.name?.[0]?.toUpperCase() || "A"}
              </div>
              <div className="flex flex-col">
                <span className="text-xs font-bold text-foreground leading-tight">{user?.name}</span>
                <span className="text-[10px] uppercase font-semibold text-[#2B579A] leading-tight">{user?.role}</span>
              </div>
            </button>

            {showUserMenu && (
              <motion.div
                initial={{ opacity: 0, y: -8, scale: 0.98 }}
                animate={{ opacity: 1, y: 0, scale: 1 }}
                exit={{ opacity: 0, y: -8, scale: 0.98 }}
                transition={{ duration: 0.15 }}
                className="absolute right-0 mt-2 w-56 bg-card border border-border rounded-xl shadow-lg py-1 z-50"
              >
                <div className="px-3 py-2 border-b border-border">
                  <p className="text-xs font-bold text-foreground">{user?.name}</p>
                  <p className="text-xs text-muted-foreground">{user?.email}</p>
                </div>
                <button
                  onClick={() => { goTo("/settings/company"); setShowUserMenu(false); }}
                  className="dropdown-item"
                >
                  <User className="w-3.5 h-3.5" />
                  Profile
                </button>
                <button
                  onClick={() => { goTo("/settings/system"); setShowUserMenu(false); }}
                  className="dropdown-item"
                >
                  <Settings className="w-3.5 h-3.5" />
                  Settings
                </button>
                <div className="dropdown-divider" />
                <button
                  onClick={handleLogout}
                  className="dropdown-item dropdown-item-danger"
                >
                  <LogOut className="w-3.5 h-3.5" />
                  Logout
                </button>
              </motion.div>
            )}
          </div>
        </div>
      </header>

      {/* Global Search Overlay */}
      <AnimatePresence>
        {searchOpen && (
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            className="fixed inset-0 z-50 bg-card/40 backdrop-blur-sm flex items-start justify-center pt-[15vh]"
            onClick={() => setSearchOpen(false)}
          >
            <motion.div
              initial={{ opacity: 0, scale: 0.97, y: 8 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.97, y: 8 }}
              transition={{ type: "spring", stiffness: 300, damping: 25 }}
              onClick={(e) => e.stopPropagation()}
              className="w-full max-w-xl bg-card border border-border rounded-2xl shadow-2xl overflow-hidden"
            >
              <div className="flex items-center gap-3 px-4 py-3 border-b border-border bg-accent">
                <Search className="w-4 h-4 text-[#2B579A] shrink-0" />
                <input
                  ref={inputRef}
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Escape") setSearchOpen(false);
                  }}
                  placeholder="Type a command or module name..."
                  className="flex-1 bg-transparent text-sm text-foreground placeholder:text-muted-foreground outline-none font-medium"
                  autoFocus
                />
                <kbd className="px-1.5 py-0.5 rounded bg-card border border-border text-[10px] text-muted-foreground font-mono">
                  ESC
                </kbd>
              </div>
              <div className="max-h-96 overflow-y-auto p-2" data-testid="search-results">
                {query.trim().length < 2 ? (
                  <div className="px-2 py-3">
                    <div className="text-[10px] uppercase tracking-widest text-muted-foreground font-bold mb-2 px-2">
                      Type 2+ characters to search records
                    </div>
                    <div className="space-y-1">
                      {PAGES.map((p) => (
                        <button
                          key={p.to}
                          onClick={() => goTo(p.to)}
                          className="w-full flex items-center gap-3 px-3 py-2 rounded-xl text-sm font-semibold text-muted-foreground hover:text-foreground hover:bg-accent transition-colors"
                        >
                          <Command className="w-3.5 h-3.5 text-[#2B579A]" />
                          {p.label}
                        </button>
                      ))}
                    </div>
                  </div>
                ) : searching ? (
                  <p className="px-3 py-6 text-center text-sm text-muted-foreground">Searching...</p>
                ) : results && results.total > 0 ? (
                  <div className="space-y-3">
                    <div className="px-2 text-[10px] uppercase tracking-widest text-muted-foreground font-bold">
                      {results.total} result{results.total === 1 ? "" : "s"}
                    </div>
                    {results.categories.map((cat) => (
                      <div key={cat.key}>
                        <div className="px-2 text-[10px] uppercase tracking-widest text-muted-foreground font-bold mb-1">
                          {cat.label}
                        </div>
                        {cat.items.map((item) => (
                          <button
                            key={`${cat.key}-${item.id}`}
                            onClick={() => goTo(resultPath(cat.key, item))}
                            className="w-full flex items-center justify-between gap-3 px-3 py-2 rounded-xl text-sm text-muted-foreground hover:bg-accent transition-colors text-left"
                          >
                            <span className="font-semibold truncate">
                              {resultTitle(cat.key, item)}
                              {resultSub(cat.key, item) ? (
                                <span className="ml-2 font-normal text-xs text-muted-foreground truncate">
                                  {resultSub(cat.key, item)}
                                </span>
                              ) : null}
                            </span>
                            <span className="ml-auto text-xs font-bold text-muted-foreground shrink-0">
                              {resultAmount(cat.key, item)}
                            </span>
                          </button>
                        ))}
                      </div>
                    ))}
                  </div>
                ) : (
                  <p className="px-3 py-6 text-center text-sm text-muted-foreground">
                    No matches for &ldquo;{query}&rdquo;
                  </p>
                )}
              </div>
            </motion.div>
          </motion.div>
        )}
      </AnimatePresence>
    </>
  );
}