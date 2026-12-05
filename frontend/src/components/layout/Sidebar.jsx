import {
  LayoutDashboard, Users, KanbanSquare, Receipt, FolderKanban, UserCircle,
  LogOut, Package, Boxes, Truck, Warehouse, ShieldCheck, CalendarDays,
  ClipboardList, Store, Wallet, Clock, Wrench, Tag, Settings2,
  Search, Star, Pin, ChevronLeft, ChevronRight, Bell, Sparkles,
  Ship, Mail, MessageSquare, Target, CheckSquare, UserPlus, Building2,
  Handshake, Activity, Phone, FileText, FolderOpen, GitBranch, Flag,
  BarChart3, CalendarClock, CalendarX, UserCheck,
  Factory, Settings as SettingsIcon, IdCard, CheckCircle2,
  ShoppingCart, FileSignature, CreditCard, Percent, FileMinus, FilePlus,
  Landmark, Layers, MapPin, Hash, PackageCheck, List, RefreshCw,
  HandCoins, ClipboardCheck, Repeat, AlertTriangle, TrendingUp,
  CalendarCheck, Briefcase, Globe, Image, BarChart2, Inbox, Type,
  Share2, UserCircle2, Info, Palette, Database as DbIcon,
  Code2, ScrollText, HardDrive, KeyRound, Cog, Timer, Webhook,
  UploadCloud, GitMerge, Award, SearchIcon, FileSearch,
  PanelLeftClose, PanelLeftOpen, MoreHorizontal,
  User as UserIcon, BookOpen, RotateCcw, Plus as PlusIcon, Calendar as CalendarIcon, MessageSquare as MsgSquareIcon,
} from "lucide-react";
import { useState, useEffect, useMemo, useCallback, useRef } from "react";
import { Link, NavLink, useNavigate, useLocation } from "react-router-dom";
import { motion, AnimatePresence } from "framer-motion";
import { useAuth } from "@/context/AuthContext";
import { HitechLogo } from "@/components/Brand";
import NAVIGATION_CONFIG, { getItemById, getSectionById, isItemActive } from "./navigationConfig";

const ICON_MAP = {
  LayoutDashboard, Users, KanbanSquare, Receipt, FolderKanban, UserCircle,
  LogOut, Package, Boxes, Truck, Warehouse, ShieldCheck, CalendarDays,
  ClipboardList, Store, Wallet, Clock, Wrench, Tag, Settings2,
  Search, Star, Pin, ChevronLeft, ChevronRight, Bell, Sparkles,
  Ship, Mail, MessageSquare, Target, CheckSquare, UserPlus, Building2,
  Handshake, Activity, Phone, FileText, FolderOpen, GitBranch, Flag,
  BarChart3, CalendarClock, CalendarX, UserCheck,
  Factory, SettingsIcon, IdCard, CheckCircle2,
  ShoppingCart, FileSignature, CreditCard, Percent, FileMinus, FilePlus,
  Landmark, Layers, MapPin, Hash, PackageCheck, List, RefreshCw,
  HandCoins, ClipboardCheck, Repeat, AlertTriangle, TrendingUp,
  CalendarCheck, Briefcase, Globe, Image, BarChart2, Inbox, Type,
  Share2, UserCircle2, Info, Palette, DbIcon,
  Code2, ScrollText, HardDrive, KeyRound, Cog, Timer, Webhook,
  UploadCloud, GitMerge, Award, SearchIcon, FileSearch,
  PanelLeftClose, PanelLeftOpen, MoreHorizontal,
  UserIcon, BookOpen, RotateCcw, PlusIcon, CalendarIcon, MsgSquareIcon,
};

const RECENT_KEY = "hai_recent_pages_v2";
const FAVORITES_KEY = "hai_favorites_v2";
const EXPANDED_KEY = "hai_expanded_sections_v2";
const SIDEBAR_MODE_KEY = "hai_sidebar_mode_v2";

const ADMIN_ROLES = ["admin", "superadmin", "management"];

function getRecent() {
  try { return JSON.parse(localStorage.getItem(RECENT_KEY) || "[]"); } catch { return []; }
}
function pushRecent(path, label) {
  try {
    const list = getRecent().filter((r) => r.path !== path);
    list.unshift({ path, label, at: Date.now() });
    localStorage.setItem(RECENT_KEY, JSON.stringify(list.slice(0, 15)));
  } catch {}
}
function getFavorites() {
  try { return JSON.parse(localStorage.getItem(FAVORITES_KEY) || "[]"); } catch { return []; }
}
function toggleFavorite(id, label) {
  try {
    const favs = getFavorites();
    const idx = favs.findIndex((f) => f.id === id);
    if (idx >= 0) favs.splice(idx, 1);
    else favs.push({ id, label, at: Date.now() });
    localStorage.setItem(FAVORITES_KEY, JSON.stringify(favs));
    return favs;
  } catch { return []; }
}
function getExpanded() {
  try { return JSON.parse(localStorage.getItem(EXPANDED_KEY) || "{}"); } catch { return {}; }
}
function setExpanded(expanded) {
  try { localStorage.setItem(EXPANDED_KEY, JSON.stringify(expanded)); } catch {}
}
function getInitialMode() {
  try { return localStorage.getItem(SIDEBAR_MODE_KEY) || "full"; } catch { return "full"; }
}
function getInitialExpanded() {
  const saved = getExpanded();
  const defaults = {
    main: true,
    "sales-crm": true,
    "business-operations": true,
    "products-inventory": true,
    finance: true,
    management: true,
    others: false,
  };
  return { ...defaults, ...saved };
}

function LucideIcon({ name, className }) {
  const Icon = ICON_MAP[name] || ICON_MAP["LayoutDashboard"];
  return <Icon className={className || "w-4 h-4"} />;
}

export default function AppSidebar({ onMobileClose }) {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const [mode, setMode] = useState(getInitialMode);
  const [search, setSearch] = useState("");
  const [recent, setRecent] = useState(getRecent());
  const [favorites, setFavorites] = useState(getFavorites());
  const [expandedSections, setExpandedSections] = useState(getInitialExpanded);
  const searchInputRef = useRef(null);

  const isMini = mode === "mini";
  const isFull = mode === "full";
  const isCollapsed = mode === "collapsed";

  useEffect(() => {
    const handler = () => {
      setRecent(getRecent());
      setFavorites(getFavorites());
    };
    window.addEventListener("storage", handler);
    return () => window.removeEventListener("storage", handler);
  }, []);

  useEffect(() => {
    localStorage.setItem(SIDEBAR_MODE_KEY, mode);
  }, [mode]);

  useEffect(() => {
    setExpanded(expandedSections);
  }, [expandedSections]);

  const handleToggleSection = useCallback((sectionId) => {
    setExpandedSections((prev) => {
      const next = { ...prev, [sectionId]: !prev[sectionId] };
      setExpanded(next);
      return next;
    });
  }, []);

  const handleNavigate = useCallback((item) => {
    if (item.to) {
      pushRecent(item.to, item.label);
      setRecent(getRecent());
    }
    setSearch("");
    onMobileClose?.();
  }, [onMobileClose]);

  const handleToggleFavorite = useCallback((e, id, label) => {
    e.preventDefault();
    e.stopPropagation();
    const favs = toggleFavorite(id, label);
    setFavorites(favs);
  }, []);

  const handleLogout = useCallback(async () => {
    await logout();
    navigate("/login");
  }, [logout, navigate]);

  const cycleMode = useCallback(() => {
    setMode((m) => (m === "full" ? "mini" : m === "mini" ? "collapsed" : "full"));
  }, []);

  const filteredItems = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return null;
    const results = [];
    NAVIGATION_CONFIG.forEach((section) => {
      if (!section.children) {
        if (section.label.toLowerCase().includes(q) || section.id.toLowerCase().includes(q)) {
          results.push({ item: section, section, level: 0 });
        }
      } else {
        section.children.forEach((child) => {
          if (child.label.toLowerCase().includes(q) || child.id.toLowerCase().includes(q)) {
            results.push({ item: child, section, level: 1 });
          }
        });
      }
    });
    return results;
  }, [search]);

  useEffect(() => {
    const handler = (e) => {
      if ((e.metaKey || e.ctrlKey) && e.key === "b") {
        e.preventDefault();
        cycleMode();
      }
      if (e.key === "Escape" && search) {
        setSearch("");
      }
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  }, [cycleMode, search]);

  const sidebarContent = (
    <div className="flex flex-col h-full bg-card text-foreground">
      {/* Logo Header */}
      <div className="flex items-center gap-3 h-16 px-4 border-b border-border shrink-0 bg-card/80 backdrop-blur">
        <Link to="/" onClick={() => handleNavigate({ id: "dashboard", label: "Dashboard", to: "/" })} className="shrink-0">
          <HitechLogo className="h-8" />
        </Link>
        {isFull && (
          <button
            onClick={cycleMode}
            className="ml-auto p-1.5 rounded-xl text-muted-foreground hover:text-foreground hover:bg-accent transition-colors"
            title="Collapse sidebar (Ctrl+B)"
            aria-label="Collapse sidebar"
          >
            <PanelLeftClose className="w-4 h-4" />
          </button>
        )}
        {isMini && (
          <button
            onClick={cycleMode}
            className="absolute -right-3 top-5 z-50 p-1.5 rounded-xl bg-card border border-border text-foreground hover:bg-accent shadow-md transition-colors"
            title="Expand sidebar (Ctrl+B)"
            aria-label="Expand sidebar"
          >
            <PanelLeftOpen className="w-3.5 h-3.5" />
          </button>
        )}
      </div>

      {/* Search Input */}
      <AnimatePresence>
        {isFull && (
          <motion.div
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: "auto" }}
            exit={{ opacity: 0, height: 0 }}
            className="px-3 py-2 border-b border-border bg-accent/50"
          >
            <div className="relative">
              <Search className="absolute left-2.5 top-1/2 -translate-y-1/2 w-3.5 h-3.5 text-muted-foreground" />
              <input
                ref={searchInputRef}
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Search menu..."
                className="w-full bg-background border border-border rounded-xl pl-8 pr-2.5 py-1.5 text-xs text-foreground placeholder:text-muted-foreground outline-none focus:border-primary focus:bg-card transition-all font-medium"
                aria-label="Search navigation"
              />
              {search && (
                <button
                  onClick={() => { setSearch(""); searchInputRef.current?.focus(); }}
                  className="absolute right-2 top-1/2 -translate-y-1/2 text-[10px] text-muted-foreground hover:text-foreground px-1 font-bold"
                  aria-label="Clear search"
                >
                  ESC
                </button>
              )}
            </div>
          </motion.div>
        )}
      </AnimatePresence>

      {/* Navigation List */}
      <nav className="flex-1 overflow-y-auto no-scrollbar py-2 space-y-1 px-2" aria-label="Main navigation">
        {search ? (
          <SearchResults
            results={filteredItems || []}
            onNavigate={handleNavigate}
            search={search}
            isMini={isMini}
            favorites={favorites}
            onToggleFavorite={handleToggleFavorite}
          />
        ) : (
          <>
            {/* Favorites */}
            {isFull && favorites.length > 0 && (
              <FavoritesSection
                favorites={favorites}
                onNavigate={handleNavigate}
                onToggleFavorite={handleToggleFavorite}
                currentPath={location.pathname}
              />
            )}

            {/* Main sections */}
            {NAVIGATION_CONFIG.map((section) => {
              if (!user) return null;
              const userRole = (user.role || "").toLowerCase();
              const isSuperOrAdmin = ADMIN_ROLES.includes(userRole);

              const canAccessChild = (c) => isSuperOrAdmin || !c.roles || c.roles.includes(userRole);
              const canAccessSection =
                isSuperOrAdmin ||
                !section.roles ||
                section.roles.includes(userRole) ||
                (section.children || []).some(canAccessChild);
              if (!canAccessSection) return null;

              const hasChildren = section.children && section.children.length > 0;
              const isExpanded = expandedSections[section.id];
              const visibleChildren = hasChildren ? section.children.filter(canAccessChild) : [];

              if (hasChildren && visibleChildren.length === 0) return null;

              const isOthersSection = section.id === "others";

              return (
                <Section
                  key={section.id}
                  section={section}
                  visibleChildren={visibleChildren}
                  isExpanded={isExpanded}
                  onToggle={() => handleToggleSection(section.id)}
                  isMini={isMini}
                  isFull={isFull}
                  isCollapsed={isCollapsed}
                  currentPath={location.pathname}
                  onNavigate={handleNavigate}
                  favorites={favorites}
                  onToggleFavorite={handleToggleFavorite}
                  isOthersSection={isOthersSection}
                />
              );
            })}

            {/* Recent */}
            {isFull && recent.length > 0 && (
              <RecentSection
                recent={recent}
                onNavigate={handleNavigate}
                currentPath={location.pathname}
              />
            )}
          </>
        )}
      </nav>

      {/* Bottom User Area */}
      <div className="border-t border-border p-2 shrink-0 space-y-1 bg-card/80 backdrop-blur">
        {isCollapsed && (
          <button
            onClick={cycleMode}
            className="w-full flex items-center justify-center py-2 rounded-xl text-muted-foreground hover:text-foreground hover:bg-accent transition-colors"
            title="Expand sidebar (Ctrl+B)"
            aria-label="Expand sidebar"
          >
            <PanelLeftOpen className="w-4 h-4" />
          </button>
        )}

        <div className={`flex items-center gap-2.5 px-2 py-1.5 ${isCollapsed ? 'justify-center' : ''}`}>
          <div className="w-8 h-8 rounded-xl bg-primary text-primary-foreground flex items-center justify-center font-display font-black text-xs shrink-0 shadow-sm">
            {user?.name?.[0]?.toUpperCase() || "A"}
          </div>
          {isFull && (
            <div className="flex-1 min-w-0">
              <div className="text-xs font-bold text-foreground truncate">{user?.name}</div>
              <div className="text-[10px] uppercase font-semibold tracking-wider text-primary">{user?.role}</div>
            </div>
          )}
          {isFull && (
            <button
              onClick={handleLogout}
              className="p-1.5 rounded-lg text-muted-foreground hover:text-foreground hover:bg-accent transition-colors shrink-0"
              title="Logout"
              aria-label="Logout"
            >
              <LogOut className="w-4 h-4" />
            </button>
          )}
        </div>
      </div>
    </div>
  );

  return (
    <motion.aside
      animate={{ width: isMini ? 72 : isFull ? 260 : 72 }}
      transition={{ type: "spring", stiffness: 300, damping: 30 }}
      className="hidden lg:flex flex-col h-screen border-r border-border bg-card relative z-30 select-none shadow-xs"
      aria-label="Sidebar navigation"
    >
      {sidebarContent}
    </motion.aside>
  );
}

function Section({ section, visibleChildren: prefiltered, isExpanded, onToggle, isMini, isFull, isCollapsed, currentPath, onNavigate, favorites, onToggleFavorite, isOthersSection }) {
  const hasChildren = section.children && section.children.length > 0;
  const visibleChildren = prefiltered ?? [];

  const activeChildCount = visibleChildren.filter((c) => c.to && isItemActive(c.to, currentPath)).length;

  if (!hasChildren) {
    return (
      <LeafItem
        item={section}
        isMini={isMini}
        isActive={isItemActive(section.to, currentPath)}
        onClick={() => onNavigate(section)}
        isFavorite={favorites.some((f) => f.id === section.id)}
        onToggleFavorite={(e) => onToggleFavorite(e, section.id, section.label)}
      />
    );
  }

  return (
    <div className="space-y-0.5">
      {/* Section Header */}
      <button
        onClick={onToggle}
        className={`w-full flex items-center gap-2.5 px-3 py-2 rounded-xl text-muted-foreground hover:text-foreground hover:bg-accent transition-all duration-200 group ${isMini ? "justify-center" : ""}`}
        title={isMini ? section.label : undefined}
        aria-expanded={isExpanded}
        aria-controls={`${section.id}-content`}
      >
        <span className="shrink-0 text-primary group-hover:text-primary transition-colors">
          <LucideIcon name={section.icon} className="w-4 h-4" />
        </span>
        {isFull && (
          <>
            <span className="text-xs font-bold tracking-tight flex-1 text-left text-foreground group-hover:text-foreground">{section.label}</span>
            <motion.div
              animate={{ rotate: isExpanded ? 180 : 0 }}
              transition={{ duration: 0.2 }}
            >
              <ChevronRight className="w-3.5 h-3.5 text-muted-foreground" />
            </motion.div>
          </>
        )}
        {isMini && activeChildCount > 0 && (
          <span className="absolute right-1 top-1 w-1.5 h-1.5 rounded-full bg-primary" aria-label={`${activeChildCount} active items`} />
        )}
      </button>

      {/* Accordion Sub-items */}
      <AnimatePresence initial={false}>
        {isExpanded && isFull && (
          <motion.div
            id={`${section.id}-content`}
            initial={{ height: 0, opacity: 0 }}
            animate={{ height: "auto", opacity: 1 }}
            exit={{ height: 0, opacity: 0 }}
            transition={{ duration: 0.2 }}
            className="overflow-hidden pl-3 pr-1 py-1 space-y-0.5 bg-accent/40 rounded-xl my-1 border-l-2 border-primary/30"
            role="region"
            aria-label={`${section.label} items`}
          >
            {visibleChildren.map((child) => (
              <LeafItem
                key={child.id}
                item={child}
                isMini={isMini}
                isActive={isItemActive(child.to, currentPath)}
                onClick={() => onNavigate(child)}
                isFavorite={favorites.some((f) => f.id === child.id)}
                onToggleFavorite={(e) => onToggleFavorite(e, child.id, child.label)}
                parentLabel={section.label}
              />
            ))}
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

function LeafItem({ item, isMini, isActive, onClick, isFavorite, onToggleFavorite, parentLabel }) {
  const isFull = !isMini;
  const Icon = ICON_MAP[item.icon] || ICON_MAP["LayoutDashboard"];

  return (
    <div className="relative group/item">
      {item.to ? (
        <NavLink
          to={item.to}
          end={item.to === "/"}
          onClick={onClick}
          className={({ isActive: navActive }) => {
            const active = navActive || isActive;
            return [
              "flex items-center gap-2.5 px-3 py-2 rounded-xl text-xs font-semibold transition-all duration-200 relative",
              active
                ? "bg-[#EEF3FA] text-[#2B579A] border-l-[3px] border-primary shadow-xs font-bold"
                : "text-muted-foreground hover:text-foreground hover:bg-accent",
              isMini ? "justify-center" : "",
            ].join(" ");
          }}
          title={isMini ? item.label : undefined}
          aria-current={isActive ? "page" : undefined}
        >
          {({ isActive: navActive }) => {
            const active = navActive || isActive;
            return (
              <>
                <span className="shrink-0 relative">
                  <Icon className={`w-4 h-4 ${active ? "text-[#2B579A]" : "text-muted-foreground group-hover/item:text-foreground"}`} />
                  {item.badge && !isMini && (
                    <span className="absolute -top-1 -right-1 px-1 py-0.5 rounded text-[8px] font-black uppercase tracking-wider bg-primary text-white">
                      {item.badge}
                    </span>
                  )}
                </span>
                {isFull && (
                  <span className="truncate flex-1 text-left">{item.label}</span>
                )}
              </>
            );
          }}
        </NavLink>
      ) : (
        <button
          onClick={onClick}
          className={`w-full flex items-center gap-2.5 px-3 py-2 rounded-xl text-xs font-semibold transition-all duration-200 ${isMini ? "justify-center" : ""} text-muted-foreground hover:text-foreground hover:bg-accent`}
          title={isMini ? item.label : undefined}
        >
          <span className="shrink-0 relative">
            <Icon className="w-4 h-4 text-muted-foreground group-hover/item:text-foreground" />
          </span>
          {isFull && <span className="truncate">{item.label}</span>}
        </button>
      )}

      {/* Favorite button */}
      {isFull && (
        <button
          onClick={onToggleFavorite}
          className={`absolute right-1.5 top-1/2 -translate-y-1/2 p-1 rounded-md opacity-0 group-hover/item:opacity-100 transition-all ${isFavorite ? "text-amber-500 opacity-100" : "text-muted-foreground hover:text-amber-500"}`}
          title={isFavorite ? "Remove from favorites" : "Add to favorites"}
          aria-label={isFavorite ? "Remove from favorites" : "Add to favorites"}
        >
          <Star className={`w-3.5 h-3.5 ${isFavorite ? "fill-amber-500" : ""}`} />
        </button>
      )}

      {/* Mini Mode Tooltip */}
      {isMini && (
        <div className="absolute left-full top-1/2 -translate-y-1/2 ml-2 px-3 py-1.5 bg-[#0F172A] text-white border border-slate-800 rounded-xl text-xs whitespace-nowrap opacity-0 group-hover/item:opacity-100 transition-opacity duration-200 pointer-events-none z-50 shadow-xl">
          <div className="font-bold">{item.label}</div>
          {parentLabel && <div className="text-[10px] text-muted-foreground font-medium">{parentLabel}</div>}
        </div>
      )}
    </div>
  );
}

function FavoritesSection({ favorites, onNavigate, onToggleFavorite, currentPath }) {
  return (
    <div className="space-y-0.5 mb-2">
      <div className="label-eyebrow px-3 mb-1 text-muted-foreground flex items-center gap-1.5 text-[10px]">
        <Star className="w-3 h-3 text-amber-500" />
        Favorites
      </div>
      {favorites.map((fav) => (
        <LeafItem
          key={fav.id}
          item={{
            id: fav.id,
            label: fav.label,
            to: fav.path || null,
            icon: "LayoutDashboard",
            badge: null,
            isNew: false,
            isBeta: false,
            roles: ["admin", "sales"],
          }}
          isMini={false}
          isActive={currentPath === fav.path}
          onClick={() => onNavigate({ id: fav.id, label: fav.label, to: fav.path })}
          isFavorite={true}
          onToggleFavorite={(e) => onToggleFavorite(e, fav.id, fav.label)}
        />
      ))}
    </div>
  );
}

function RecentSection({ recent, onNavigate, currentPath }) {
  return (
    <div className="space-y-0.5 pt-2 border-t border-border">
      <div className="label-eyebrow px-3 mb-1 text-muted-foreground flex items-center gap-1.5 text-[10px]">
        <Clock className="w-3 h-3" />
        Recent Pages
      </div>
      {recent.slice(0, 5).map((r) => (
        <LeafItem
          key={r.path}
          item={{
            id: `recent-${r.path}`,
            label: r.label,
            to: r.path,
            icon: "Pin",
            badge: null,
            isNew: false,
            isBeta: false,
            roles: ["admin", "sales"],
          }}
          isMini={false}
          isActive={currentPath === r.path}
          onClick={() => onNavigate({ id: `recent-${r.path}`, label: r.label, to: r.path })}
          isFavorite={false}
          onToggleFavorite={() => {}}
        />
      ))}
    </div>
  );
}

function SearchResults({ results, onNavigate, search, isMini, favorites, onToggleFavorite }) {
  if (results.length === 0) {
    return (
      <div className="px-3 py-6 text-center text-xs text-muted-foreground">
        No results for "{search}"
      </div>
    );
  }

  return (
    <div className="space-y-0.5">
      {results.map(({ item, section }) => (
        <LeafItem
          key={item.id}
          item={item}
          isMini={isMini}
          isActive={isItemActive(item.to, window.location.pathname)}
          onClick={() => onNavigate(item)}
          isFavorite={favorites.some((f) => f.id === item.id)}
          onToggleFavorite={(e) => onToggleFavorite(e, item.id, item.label)}
          parentLabel={section.label}
        />
      ))}
    </div>
  );
}
