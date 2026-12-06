import { useEffect, useState } from "react";
import { Link, useNavigate, useLocation } from "react-router-dom";
import { api, formatApiError } from "@/lib/api";
import { useAuth } from "@/context/AuthContext";
import { Plus, FolderKanban, Search, CheckCircle2, AlertCircle, Sparkles, X } from "lucide-react";

export default function GenericModulePage() {
  const location = useLocation();
  const navigate = useNavigate();
  const { user } = useAuth();
  const [items, setItems] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [search, setSearch] = useState("");
  const [reloadTick, setReloadTick] = useState(0);
  const [showModal, setShowModal] = useState(false);
  const [form, setForm] = useState({ title: "", description: "", status: "active", priority: "medium" });

  const pathSegments = location.pathname.split("/").filter(Boolean);
  // Path is /module/:moduleName, so pathSegments = ["module", "projects"].
  // moduleKey must be pathSegments[1], not pathSegments[0] (which is "module").
  const moduleKey = pathSegments.length > 1 ? pathSegments[1] : pathSegments[0] || "dashboard";
  const moduleName = moduleKey.charAt(0).toUpperCase() + moduleKey.slice(1).replace(/-/g, " ");

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setError(null);
    const endpoint = `/${moduleKey}`;
    api.get(endpoint)
      .then((r) => {
        if (!cancelled) {
          setItems(Array.isArray(r.data) ? r.data : r.data?.items || []);
          setLoading(false);
        }
      })
      .catch((err) => {
        if (!cancelled) {
          setError(formatApiError(err));
          setItems([]);
          setLoading(false);
        }
      });
    return () => { cancelled = true; };
  }, [moduleKey, moduleName, reloadTick]);

  const handleCreate = async (e) => {
    e.preventDefault();
    if (!moduleKey || moduleKey === "module") {
      setError("Invalid module key. Cannot create record.");
      return;
    }
    try {
      const payload = moduleKey === "categories"
        ? { name: form.title, description: form.description }
        : form;
      const r = await api.post(`/${moduleKey}`, payload);
      setItems((prev) => [r.data, ...prev]);
      setShowModal(false);
      setForm({ title: "", description: "", status: "active", priority: "medium" });
    } catch (err) {
      setError(formatApiError(err));
    }
  };

  const filtered = search.trim()
    ? items.filter((i) => (i.title || i.name || "").toLowerCase().includes(search.toLowerCase()))
    : items;

  return (
    <div className="p-6 lg:p-10 max-w-[1600px] mx-auto space-y-6 bg-card text-foreground min-h-screen" data-testid={`${moduleKey}-page`}>
      {/* Header */}
      <div className="flex flex-col md:flex-row md:items-end justify-between gap-4 border-b border-border pb-6">
        <div>
          <div className="flex items-center gap-2 text-xs text-[#234A7E] font-bold uppercase tracking-wider mb-2">
            <span>Enterprise ERP</span>
            <span>/</span>
            <span className="text-foreground">{moduleName}</span>
          </div>
          <h1 className="font-display text-3xl lg:text-4xl font-extrabold tracking-tight text-foreground flex items-center gap-3">
            <FolderKanban className="w-8 h-8 text-[#2B579A]" />
            {moduleName} Management
          </h1>
          <p className="text-sm text-muted-foreground mt-1 max-w-2xl">
            Manage records, track status lifecycles, and review detailed operational data.
          </p>
        </div>
        <div className="flex items-center gap-3">
          <button
            onClick={() => setShowModal(true)}
            className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl text-xs font-bold text-white bg-[#2B579A] hover:bg-[#2B579A] shadow-md shadow-[#2B579A]/20 transition-all cursor-pointer"
          >
            <Plus className="w-4 h-4" /> Add {moduleName.slice(0, -1) || moduleName}
          </button>
        </div>
      </div>

      {/* Search Bar */}
      <div className="bg-accent border border-border rounded-xl flex flex-col sm:flex-row items-center justify-between gap-4 p-4">
        <div className="relative w-full sm:w-80">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground" />
          <input
            type="text"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder={`Search ${moduleName.toLowerCase()}...`}
            className="w-full bg-card border border-border rounded-xl pl-9 pr-4 py-2 text-sm text-foreground placeholder:text-muted-foreground focus:outline-none focus:border-[#2B579A] transition-all font-medium"
          />
        </div>
        <span className="text-xs text-muted-foreground font-semibold">Showing {filtered.length} records</span>
      </div>

      {/* Modal */}
      {showModal && (
        <div className="fixed inset-0 z-50 bg-card/40 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="bg-card border border-border rounded-2xl w-full max-w-lg p-6 space-y-4 shadow-2xl animate-scale-in">
            <div className="flex items-center justify-between border-b border-border pb-3">
              <h3 className="font-display text-xl font-bold text-foreground flex items-center gap-2">
                <Sparkles className="w-5 h-5 text-[#2B579A]" /> Create New {moduleName.slice(0, -1) || moduleName}
              </h3>
              <button onClick={() => setShowModal(false)} className="text-muted-foreground hover:text-foreground"><X className="w-5 h-5" /></button>
            </div>
            <form onSubmit={handleCreate} className="space-y-4">
              <div>
                <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground block mb-1">Title / Name *</label>
                <input
                  required
                  type="text"
                  value={form.title}
                  onChange={(e) => setForm({ ...form, title: e.target.value })}
                  placeholder="Enter title..."
                  className="w-full bg-card border border-border rounded-xl px-4 py-2.5 text-sm text-foreground focus:outline-none focus:border-[#2B579A] font-medium"
                />
              </div>
              <div>
                <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground block mb-1">Description</label>
                <textarea
                  rows={3}
                  value={form.description}
                  onChange={(e) => setForm({ ...form, description: e.target.value })}
                  placeholder="Add notes or details..."
                  className="w-full bg-card border border-border rounded-xl px-4 py-2.5 text-sm text-foreground focus:outline-none focus:border-[#2B579A] font-medium"
                />
              </div>
              <div className="grid grid-cols-2 gap-4">
                <div>
                  <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground block mb-1">Status</label>
                  <select
                    value={form.status}
                    onChange={(e) => setForm({ ...form, status: e.target.value })}
                    className="w-full bg-card border border-border rounded-xl px-4 py-2.5 text-sm text-foreground focus:outline-none focus:border-[#2B579A] font-medium"
                  >
                    <option value="active">Active</option>
                    <option value="pending">Pending</option>
                    <option value="completed">Completed</option>
                  </select>
                </div>
                <div>
                  <label className="text-xs font-bold uppercase tracking-wider text-muted-foreground block mb-1">Priority</label>
                  <select
                    value={form.priority}
                    onChange={(e) => setForm({ ...form, priority: e.target.value })}
                    className="w-full bg-card border border-border rounded-xl px-4 py-2.5 text-sm text-foreground focus:outline-none focus:border-[#2B579A] font-medium"
                  >
                    <option value="low">Low</option>
                    <option value="medium">Medium</option>
                    <option value="high">High</option>
                  </select>
                </div>
              </div>
              <div className="flex justify-end gap-3 pt-4 border-t border-border">
                <button
                  type="button"
                  onClick={() => setShowModal(false)}
                  className="px-4 py-2 rounded-xl text-xs font-semibold text-muted-foreground hover:text-foreground hover:bg-accent"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  className="px-5 py-2 rounded-xl text-xs font-bold text-white bg-[#2B579A] hover:bg-[#2B579A]"
                >
                  Save Record
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Main Table */}
      <div className="bg-card border border-border rounded-xl overflow-hidden shadow-xs">
        {loading ? (
          <div className="p-12 text-center text-muted-foreground text-sm font-medium">Loading records...</div>
        ) : error ? (
          <div className="p-12 text-center space-y-3">
            <AlertCircle className="w-10 h-10 text-[#2B579A] mx-auto opacity-70" />
            <h3 className="font-display text-lg font-bold text-foreground">Unable to load records</h3>
            <p className="text-sm text-muted-foreground max-w-sm mx-auto">{error}</p>
            <button
              onClick={() => setReloadTick((t) => t + 1)}
              className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs font-bold text-white bg-[#2B579A] hover:bg-[#234A7E]"
            >
              Refresh
            </button>
          </div>
        ) : filtered.length === 0 ? (
          <div className="p-16 text-center space-y-3">
            <AlertCircle className="w-10 h-10 text-[#2B579A] mx-auto opacity-70" />
            <h3 className="font-display text-lg font-bold text-foreground">No records found</h3>
            <p className="text-sm text-muted-foreground max-w-sm mx-auto">Get started by creating your first record.</p>
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm text-muted-foreground">
              <thead className="bg-accent text-xs uppercase tracking-wider text-muted-foreground border-b border-border font-bold">
                <tr>
                  <th className="px-6 py-4 font-bold">Title / Name</th>
                  <th className="px-6 py-4 font-bold">Status</th>
                  <th className="px-6 py-4 font-bold">Priority</th>
                  <th className="px-6 py-4 font-bold">Date</th>
                  <th className="px-6 py-4 font-bold text-right">Value / Metric</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-border">
                {filtered.map((item, idx) => (
                  <tr key={item.id || idx} className="hover:bg-accent transition-colors group">
                    <td className="px-6 py-4 font-bold text-foreground flex items-center gap-3">
                      <div className="w-8 h-8 rounded-lg bg-[#EEF3FA] border border-[#C9D8EC] flex items-center justify-center text-[#234A7E] font-bold text-xs shrink-0">
                        {(item.title || item.name || "R")[0].toUpperCase()}
                      </div>
                      <span className="group-hover:text-[#2B579A] transition-colors">{item.title || item.name || "Untitled Record"}</span>
                    </td>
                    <td className="px-6 py-4">
                      <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-bold bg-[#ECFDF5] text-[#059669] border border-[#BBF7D0]">
                        <CheckCircle2 className="w-3 h-3" /> {item.status || "Active"}
                      </span>
                    </td>
                    <td className="px-6 py-4">
                      <span className="text-xs font-semibold text-muted-foreground uppercase tracking-wide">
                        {item.priority || "Medium"}
                      </span>
                    </td>
                    <td className="px-6 py-4 text-muted-foreground text-xs font-mono">
                      {item.date || new Date().toISOString().split("T")[0]}
                    </td>
                    <td className="px-6 py-4 text-right font-bold text-foreground">
                      {item.value || "—"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
