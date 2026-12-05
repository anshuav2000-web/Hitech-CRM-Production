import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "@/lib/api";
import { useAuth } from "@/context/AuthContext";
import DashboardGrid from "@/components/dashboard/DashboardGrid";
import { useDashboardLayout } from "@/components/dashboard/hooks/useDashboardLayout";
import { Plus, Users, Target, Trophy, TrendingUp, ArrowUpRight, Mail, Clock, Users as UsersIcon } from "lucide-react";
import { StageBadge, SourceBadge } from "@/components/badges";

function greet() {
  const h = new Date().getHours();
  if (h < 12) return "morning";
  if (h < 17) return "afternoon";
  return "evening";
}

function formatINR(value) {
  const v = Number(value || 0);
  if (v >= 10000000) return `₹${(v / 10000000).toFixed(2)}Cr`;
  if (v >= 100000) return `₹${(v / 100000).toFixed(2)}L`;
  if (v >= 1000) return `₹${(v / 1000).toFixed(1)}K`;
  return `₹${v}`;
}

function KPICard({ label, value, icon: Icon, trend, trendLabel, color = "sky" }) {
  const colorMap = {
    sky: { bg: "bg-[#EEF3FA] border-[#C9D8EC]", iconBg: "bg-[#D9E4F2]", iconColor: "text-[#2B579A]", text: "text-[#234A7E]", trend: "text-emerald-600", border: "border" },
    indigo: { bg: "bg-indigo-50 border-indigo-100", iconBg: "bg-indigo-100", iconColor: "text-indigo-600", text: "text-indigo-700", trend: "text-emerald-600", border: "border" },
    emerald: { bg: "bg-emerald-50 border-emerald-100", iconBg: "bg-emerald-100", iconColor: "text-emerald-600", text: "text-emerald-700", trend: "text-emerald-600", border: "border" },
    amber: { bg: "bg-amber-50 border-amber-100", iconBg: "bg-amber-100", iconColor: "text-amber-600", text: "text-amber-700", trend: "text-rose-600", border: "border" },
    rose: { bg: "bg-rose-50 border-rose-100", iconBg: "bg-rose-100", iconColor: "text-rose-600", text: "text-rose-700", trend: "text-rose-600", border: "border" },
  };
  const c = colorMap[color] || colorMap.sky;

  return (
    <div className={`${c.bg} ${c.border} ${c.border} rounded-xl p-5 shadow-sm transition-all duration-300 hover:shadow-md hover:border-[#9FB4D8]/60 glass-card`} data-testid={`kpi-${label.toLowerCase().replace(/\s+/g, '-')}`}>
      <div className="flex items-start justify-between gap-4">
        <div className="min-w-0 flex-1">
          <p className="text-xs font-semibold uppercase tracking-wider text-muted-foreground dark:text-muted-foreground mb-1.5">{label}</p>
          <p className="font-display text-2xl lg:text-3xl font-black tracking-tight text-foreground dark:text-white">{value}</p>
          {trend !== undefined && (
            <div className="flex items-center gap-1 mt-2">
              <span className={`text-xs font-bold ${trend >= 0 ? c.trend : 'text-rose-600'}`}>
                {trend >= 0 ? '▲' : '▼'} {Math.abs(trend)}%
              </span>
              <span className="text-xs text-muted-foreground dark:text-muted-foreground">{trendLabel}</span>
            </div>
          )}
        </div>
        <div className={`w-10 h-10 rounded-xl ${c.iconBg} flex items-center justify-center shrink-0 shadow-sm`}>
          <Icon className={`w-5 h-5 ${c.iconColor}`} />
        </div>
      </div>
    </div>
  );
}

function QuickActionButton({ label, icon: Icon, onClick, color = "sky", testid }) {
  const colorMap = {
    sky: "bg-[#2B579A] hover:bg-[#2B579A] text-white",
    slate: "bg-card border border-border hover:bg-accent text-foreground",
    indigo: "bg-indigo-600 hover:bg-indigo-500 text-white",
    emerald: "bg-emerald-600 hover:bg-emerald-500 text-white",
  };
  return (
    <button
      type="button"
      onClick={onClick}
      data-testid={testid}
      className={`inline-flex items-center gap-2 px-4 py-2.5 rounded-xl text-xs font-bold shadow-sm transition-all duration-300 ${colorMap[color] || colorMap.sky}`}
    >
      <Icon className="w-4 h-4" />
      {label}
    </button>
  );
}

export default function Dashboard() {
  const { user } = useAuth();
  const [summary, setSummary] = useState(null);
  const [loadError, setLoadError] = useState(null);
  const board = useDashboardLayout();

  useEffect(() => {
    api
      .get("/dashboard/summary")
      .then((r) => setSummary(r.data))
      .catch((e) => setLoadError(e));
  }, []);

  if (!summary) {
    if (loadError) {
      return (
        <div className="p-12 text-center" data-testid="dashboard-error">
          <div className="text-sm font-bold text-foreground dark:text-white mb-2">Could not load your dashboard</div>
          <div className="text-xs text-muted-foreground dark:text-muted-foreground mb-4">
            The backend did not respond. Check that the API is running, then reload.
          </div>
          <button
            type="button"
            onClick={() => window.location.reload()}
            className="inline-flex items-center gap-2 text-white px-4 py-2 rounded-xl text-xs font-bold bg-[#2B579A] hover:bg-[#2B579A]"
          >
            Retry
          </button>
        </div>
      );
    }
    return (
      <div className="p-12 text-muted-foreground dark:text-muted-foreground text-sm flex items-center justify-center gap-3" data-testid="dashboard-loading">
        <div className="w-5 h-5 border-2 border-[#2B579A] border-t-transparent rounded-full animate-spin" />
        <span>Loading Console Workspace…</span>
      </div>
    );
  }

  const stats = summary.stats;
  const byStage = stats.by_stage || {};
  const totalLeads = stats.total ?? 0;
  const wonKey = summary.won_key;
  const lostKey = summary.lost_key;
  const won = byStage[wonKey] ?? 0;
  const lost = byStage[lostKey] ?? 0;
  const inPipeline = Math.max(0, totalLeads - won - lost);
  const conversionRate = totalLeads > 0 ? ((won / totalLeads) * 100).toFixed(1) : "0";

  const recentActivities = summary.recent_activities || [];
  const topQuotes = summary.top_quotations || [];

  return (
    <div
      className="p-6 lg:p-8 max-w-[1700px] mx-auto space-y-8 min-h-screen text-foreground dark:text-slate-100"
      data-testid="dashboard-page"
      style={{ background: "hsl(var(--background))" }}
    >
      {/* Header Section */}
      <header className="flex flex-col lg:flex-row lg:items-end justify-between gap-4 border-b border-[hsl(var(--border))] pb-6 bg-[hsl(var(--card))] shadow-sm sticky top-16 z-10 rounded-xl border">
        <div>
          <div className="flex items-center gap-3 text-xs text-[#234A7E] dark:text-[#6E9FCC] font-bold uppercase tracking-widest mb-2">
            <span className="flex items-center gap-1.5 px-2.5 py-0.5 rounded-full bg-[#EEF3FA] dark:bg-[#2B579A]/20 border border-[#C9D8EC] dark:border-[#1E4074]">
              <span className="w-1.5 h-1.5 rounded-full bg-[#2B579A] animate-ping" />
              Live System Workspace
            </span>
            <span>·</span>
            <span>
              {new Date().toLocaleDateString("en-IN", {
                weekday: "long",
                day: "numeric",
                month: "long",
                year: "numeric",
              })}
            </span>
          </div>
          <h1 className="font-display text-3xl lg:text-4xl font-extrabold tracking-tight text-foreground dark:text-white">
            Good {greet()}, {user?.name?.split(" ")[0]}.
          </h1>
          <p className="text-sm text-muted-foreground dark:text-muted-foreground mt-1 max-w-xl">
            Real-time pipeline overview, active quotes, project performance, and operations.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <QuickActionButton
            label="New Lead"
            icon={Plus}
            onClick={() => window.location.href = "/leads/new"}
            color="sky"
            testid="dashboard-add-lead"
          />
          <QuickActionButton
            label="Create Quotation"
            icon={Target}
            onClick={() => window.location.href = "/quotations/new"}
            color="slate"
            testid="dashboard-create-quotation"
          />
          <QuickActionButton
            label="Add Customer"
            icon={UsersIcon}
            onClick={() => window.location.href = "/customers"}
            color="slate"
            testid="dashboard-add-customer"
          />
        </div>
      </header>

      {/* KPI Cards Row */}
      <section className="grid grid-cols-2 lg:grid-cols-4 gap-4" aria-label="Key Performance Indicators">
        <KPICard
          label="Total Leads"
          value={totalLeads.toLocaleString()}
          icon={Users}
          color="sky"
          trend={stats.leads_trend}
          trendLabel="vs last period"
        />
        <KPICard
          label="Active Pipeline"
          value={inPipeline.toLocaleString()}
          icon={Target}
          color="indigo"
          trend={stats.pipeline_trend}
          trendLabel="vs last period"
        />
        <KPICard
          label="Won Deals"
          value={won.toLocaleString()}
          icon={Trophy}
          color="emerald"
          trend={stats.won_trend}
          trendLabel="vs last period"
        />
        <KPICard
          label="Conversion Rate"
          value={`${conversionRate}%`}
          icon={TrendingUp}
          color="amber"
          trend={stats.conversion_trend}
          trendLabel="vs last period"
        />
      </section>

      {/* Dashboard Grid Widgets */}
      <DashboardGrid
        layout={board.layout}
        hidden={board.hidden}
        saving={board.saving}
        error={board.error}
        stats={stats}
        summary={summary}
        move={board.move}
        resize={board.resize}
        hide={board.hide}
        add={board.add}
        reset={board.reset}
      />
    </div>
  );
}

export { StageBadge, SourceBadge } from "@/components/badges";
