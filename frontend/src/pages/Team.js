import { useEffect, useMemo, useState, useCallback } from "react";
import { api, formatApiError } from "@/lib/api";
import { useAuth } from "@/context/AuthContext";
import { useBrands } from "@/context/BrandContext";
import {
  Plus, Trash2, UserCog, Check, X, ShieldCheck, Sparkles, Search, Phone,
  PhoneCall, Building2, Shield, Layers, Pencil, Send, Mail, Key, User,
  ChevronLeft, ChevronRight, Eye, Clock, AlertCircle, Save, RefreshCw
} from "lucide-react";

const MODULE_PERMISSIONS = [
  { id: "crm", label: "CRM & Sales" },
  { id: "accounting", label: "Accounting & Finance" },
  { id: "inventory", label: "Warehouse & Inventory" },
  { id: "marketing", label: "Digital Marketing & Social" },
  { id: "projects", label: "Projects & Production" },
  { id: "work_orders", label: "Work Orders & AMCs" },
  { id: "team", label: "Team & Permissions" },
  { id: "settings", label: "System Settings" },
];

const PERMISSION_ACTIONS = [
  { id: "view", label: "View" },
  { id: "create", label: "Create" },
  { id: "edit", label: "Edit" },
  { id: "delete", label: "Delete" },
  { id: "approve", label: "Approve" },
  { id: "export", label: "Export" },
  { id: "manage", label: "Manage" },
];

export default function Team() {
  const { user } = useAuth();
  const isSuperAdmin = user?.role === "superadmin" || user?.role === "admin";

  const [activeTab, setActiveTab] = useState("users");

  // Pagination state
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(20);
  const [totalUsers, setTotalUsers] = useState(0);

  // Filters
  const [deptFilter, setDeptFilter] = useState("All Departments");
  const [roleFilter, setRoleFilter] = useState("All Roles");
  const [statusFilter, setStatusFilter] = useState("All");
  const [search, setSearch] = useState("");
  const [msg, setMsg] = useState("");
  const [err, setErr] = useState("");

  // Data
  const [users, setUsers] = useState([]);
  const [departments, setDepartments] = useState([]);
  const [roles, setRoles] = useState([]);
  const { brands } = useBrands();
  const [requests, setRequests] = useState([]);

  // Modals
  const [showUserModal, setShowUserModal] = useState(false);
  const [editingUser, setEditingId] = useState(null);
  const [showRoleModal, setShowRoleModal] = useState(false);
  const [showProfileModal, setShowProfileModal] = useState(false);
  const [profileUser, setProfileUser] = useState(null);

  // Forms
  const [userForm, setUserForm] = useState({
    name: "", email: "", password: "Hitech@F12", role: "sales",
    department: "Sales", designation: "", extension: "", phone: "",
    allowed_brands: [], employee_id: "", reporting_manager: "", is_active: true
  });
  const [roleForm, setRoleForm] = useState({ name: "", display_name: "", description: "", permissions: [] });

  // Loading states
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);

  // --- Data Loading ---
  const load = useCallback(async () => {
    setLoading(true);
    setErr("");
    try {
      const [usersRes, deptsRes, rolesRes, reqsRes] = await Promise.all([
        api.get("/users", {
          params: {
            limit: pageSize,
            offset: (page - 1) * pageSize,
            search: search || undefined,
            department: deptFilter === "All Departments" ? undefined : deptFilter,
            role: roleFilter === "All Roles" ? undefined : roleFilter,
            is_active: statusFilter === "All" ? undefined : statusFilter === "Active"
          }
        }),
        api.get("/departments").catch(() => ({ data: [] })),
        api.get("/roles").catch(() => ({ data: [] })),
        api.get("/brand-access-requests", { params: { status_filter: "pending" } }).catch(() => ({ data: [] }))
      ]);

      setUsers(usersRes.data?.users || []);
      setTotalUsers(usersRes.data?.total || 0);
      setDepartments(deptsRes.data || []);
      setRoles(rolesRes.data || []);
      setRequests(reqsRes.data || []);
    } catch (e) {
      setErr(formatApiError(e));
    } finally {
      setLoading(false);
    }
  }, [page, pageSize, search, deptFilter, roleFilter, statusFilter]);

  useEffect(() => { load(); }, [load]);

  // Reset page when filters change
  useEffect(() => { setPage(1); }, [search, deptFilter, roleFilter, statusFilter]);

  // --- User Actions ---
  const openAddUser = () => {
    setEditingId(null);
    setUserForm({
      name: "", email: "", password: "Hitech@F12", role: "sales",
      department: "Sales", designation: "", extension: "", phone: "",
      allowed_brands: brands.map((b) => b.name),
      employee_id: "", reporting_manager: "", is_active: true
    });
    setShowUserModal(true);
  };

  const openEditUser = (u) => {
    setEditingId(u.id);
    setUserForm({
      name: u.name || "",
      email: u.email || "",
      password: "",
      role: u.role || "sales",
      department: u.department || "Sales",
      designation: u.designation || "",
      extension: u.extension || "",
      phone: u.phone || "",
      allowed_brands: u.allowed_brands || [],
      employee_id: u.employee_id || "",
      reporting_manager: u.reporting_manager || "",
      is_active: u.is_active !== false
    });
    setShowUserModal(true);
  };

  const viewProfile = (u) => {
    setProfileUser(u);
    setShowProfileModal(true);
  };

  const submitUser = async (e) => {
    e.preventDefault();
    setErr("");
    try {
      const payload = { ...userForm };
      if (!payload.password) delete payload.password;
      if (editingUser) {
        await api.patch(`/users/${editingUser}`, payload);
        setMsg(`Updated employee details for ${userForm.name}`);
      } else {
        await api.post("/users", payload);
        setMsg(`Created employee ${userForm.name} with email ${userForm.email}`);
      }
      setShowUserModal(false);
      setEditingId(null);
      await load();
    } catch (e2) { setErr(formatApiError(e2)); }
  };

  const sendWelcomeEmail = async (userId, employeeName, email) => {
    try {
      const res = await api.post(`/users/${userId}/send-welcome-email`);
      setMsg(res.data?.message || `Welcome email sent to ${employeeName} (${email})!`);
    } catch (e) {
      setErr(formatApiError(e));
    }
  };

  const toggleStatus = async (u) => {
    const newStatus = !u.is_active;
    try {
      await api.patch(`/users/${u.id}`, { is_active: newStatus });
      setMsg(`${u.name} ${newStatus ? "activated" : "deactivated"} successfully`);
      await load();
    } catch (e) { setErr(formatApiError(e)); }
  };

  const removeUser = async (id) => {
    if (!window.confirm("Remove this team employee? Their records will be preserved and account deactivated.")) return;
    try {
      await api.delete(`/users/${id}`);
      setMsg("Employee removed/deactivated");
      await load();
    } catch (e) { alert(formatApiError(e)); }
  };

  // --- Role Actions ---
  const submitRole = async (e) => {
    e.preventDefault();
    setErr("");
    try {
      await api.post("/roles", roleForm);
      setRoleForm({ name: "", display_name: "", description: "", permissions: [] });
      setShowRoleModal(false);
      await load();
    } catch (e2) { setErr(formatApiError(e2)); }
  };

  const deleteCustomRole = async (roleId) => {
    if (!window.confirm("Delete this custom role? Users with this role will lose permissions.")) return;
    try {
      await api.delete(`/roles/${roleId}`);
      await load();
    } catch (e) { alert(formatApiError(e)); }
  };

  const viewRoleUsers = (role) => {
    // Navigate to users tab filtered by this role
    setRoleFilter(role.name);
    setActiveTab("users");
  };

  const toggleBrandInUserForm = (brandName) => {
    setUserForm((prev) => {
      const current = new Set(prev.allowed_brands || []);
      if (current.has(brandName)) current.delete(brandName);
      else current.add(brandName);
      return { ...prev, allowed_brands: Array.from(current) };
    });
  };

  const actionRequest = async (id, action) => {
    try {
      await api.patch(`/brand-access-requests/${id}`, { action });
      await load();
    } catch (e) {
      setErr(formatApiError(e));
    }
  };

  const togglePermission = (permId) => {
    setRoleForm((prev) => {
      const current = new Set(prev.permissions || []);
      if (current.has(permId)) current.delete(permId);
      else current.add(permId);
      return { ...prev, permissions: Array.from(current) };
    });
  };

  const toggleRolePermission = (role, module, action) => {
    const perm = `${module}.${action}`;
    setRoles(prev => prev.map(r => {
      if (r.id === role.id || r.name === role.name) {
        const current = new Set(r.permissions || []);
        if (current.has(perm)) current.delete(perm);
        else current.add(perm);
        return { ...r, permissions: Array.from(current) };
      }
      return r;
    }));
  };

  // --- Filtered / Paginated Users ---
  const filteredUsers = useMemo(() => {
    let list = users;
    if (deptFilter !== "All Departments") {
      list = list.filter((u) => (u.department || "").toLowerCase() === deptFilter.toLowerCase());
    }
    if (roleFilter !== "All Roles") {
      list = list.filter((u) => (u.role || "").toLowerCase() === roleFilter.toLowerCase());
    }
    if (statusFilter !== "All") {
      const active = statusFilter === "Active";
      list = list.filter((u) => u.is_active === active);
    }
    if (search.trim()) {
      const q = search.toLowerCase();
      list = list.filter((u) =>
        `${u.name} ${u.email} ${u.extension || ""} ${u.department || ""} ${u.designation || ""} ${u.phone || ""} ${u.employee_id || ""}`.toLowerCase().includes(q)
      );
    }
    return list;
  }, [users, deptFilter, roleFilter, statusFilter, search]);

  const totalPages = Math.max(1, Math.ceil(totalUsers / pageSize));

  // --- Users grouped by role (for role matrix) ---
  const usersByRole = useMemo(() => {
    const m = {};
    for (const u of users) {
      const r = u.role || "unassigned";
      if (!m[r]) m[r] = [];
      m[r].push(u);
    }
    return m;
  }, [users]);

  const DEPARTMENT_LIST = [
    "All Departments",
    "Management", "Sales", "Marketing", "Service",
    "AMC & Tender", "Application Engineering", "Design Team",
    "Store & Warehouse", "Accounts & Finance", "Administration", "HR Department"
  ];

  const STATUS_LIST = ["All", "Active", "Inactive"];

  return (
    <div className="p-6 lg:p-10 max-w-[1600px] mx-auto space-y-6 bg-card text-foreground min-h-screen" data-testid="team-page">
      {/* Header */}
      <header className="flex flex-col sm:flex-row sm:items-end justify-between gap-4 border-b border-border pb-6">
        <div>
          <div className="label-eyebrow mb-2">Corporate Staff Directory & ACL</div>
          <h1 className="font-display text-3xl lg:text-4xl font-extrabold tracking-tight text-foreground flex items-center gap-3">
            <ShieldCheck className="w-8 h-8 text-[#2B579A]" /> Employee Directory & Roles
          </h1>
          <p className="text-sm text-muted-foreground mt-1">
            {totalUsers} staff members across departments · Extension directory, emails, brand ACLs & onboarding
          </p>
        </div>

        <div className="flex items-center gap-3">
          <button
            onClick={() => setShowRoleModal(true)}
            disabled={!isSuperAdmin}
            className={`inline-flex items-center gap-2 bg-accent border border-border text-foreground px-4 py-2.5 rounded-xl text-xs font-bold hover:bg-accent transition-all cursor-pointer ${!isSuperAdmin ? "opacity-50 cursor-not-allowed" : ""}`}
          >
            <Shield className="w-4 h-4 text-[#2B579A]" /> Create Custom Role
          </button>
          <button
            onClick={openAddUser}
            data-testid="team-add-btn"
            className="inline-flex items-center gap-2 bg-[#2B579A] text-white px-5 py-2.5 rounded-xl text-xs font-bold hover:bg-[#2B579A] shadow-md shadow-[#2B579A]/20 transition-all cursor-pointer"
          >
            <Plus className="w-4 h-4" /> Add Staff Member
          </button>
        </div>
      </header>

      {msg && (
        <div className="p-4 rounded-xl border border-emerald-300 bg-[#ECFDF5] text-emerald-800 text-xs flex items-center justify-between font-bold">
          <div className="flex items-center gap-2">
            <Check className="w-4 h-4 text-emerald-600" />
            <span>{msg}</span>
          </div>
          <button onClick={() => setMsg("")} className="hover:text-foreground text-muted-foreground">Dismiss</button>
        </div>
      )}

      {err && (
        <div className="p-4 rounded-xl border border-rose-300 bg-[#FFF1F2] text-rose-800 text-xs flex items-center justify-between font-bold">
          <div className="flex items-center gap-2">
            <AlertCircle className="w-4 h-4 text-rose-600" />
            <span>{err}</span>
          </div>
          <button onClick={() => setErr("")} className="hover:text-foreground text-muted-foreground">Dismiss</button>
        </div>
      )}

      {/* Navigation Tabs */}
      <div className="flex gap-2 border-b border-border pb-1">
        <button
          onClick={() => setActiveTab("users")}
          className={`px-5 py-2.5 rounded-xl text-xs font-bold transition-all ${
            activeTab === "users" ? "bg-[#2B579A] text-white shadow-sm" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          Employee Directory ({totalUsers})
        </button>
        <button
          onClick={() => setActiveTab("roles")}
          className={`px-5 py-2.5 rounded-xl text-xs font-bold transition-all ${
            activeTab === "roles" ? "bg-[#2B579A] text-white shadow-sm" : "text-muted-foreground hover:bg-accent"
          }`}
        >
          Role Management Matrix ({roles.length})
        </button>
      </div>

      {/* Tab 1: Staff Directory View */}
      {activeTab === "users" && (
        <div className="bg-card border border-border rounded-2xl overflow-hidden shadow-xs space-y-3">
          {/* Filters */}
          <div className="p-4 bg-accent/50 border-b border-border">
            <div className="flex gap-2 overflow-x-auto no-scrollbar mb-3">
              {DEPARTMENT_LIST.map((dept) => (
                <button
                  key={dept}
                  onClick={() => setDeptFilter(dept)}
                  className={`whitespace-nowrap px-3.5 py-1.5 rounded-xl text-xs font-bold transition-all border ${
                    deptFilter === dept
                      ? "bg-[#2B579A] text-white border-[#2B579A] shadow-xs"
                      : "bg-card text-muted-foreground border-border hover:bg-card/80"
                  }`}
                >
                  {dept}
                </button>
              ))}
            </div>

            <div className="flex gap-2 overflow-x-auto no-scrollbar mb-3">
              {[...new Set([...roles.map(r => r.name), ...users.map(u => u.role)])].map((role) => (
                <button
                  key={role}
                  onClick={() => setRoleFilter(role)}
                  className={`whitespace-nowrap px-3.5 py-1.5 rounded-xl text-xs font-bold transition-all border ${
                    roleFilter === role
                      ? "bg-[#2B579A] text-white border-[#2B579A] shadow-xs"
                      : "bg-card text-muted-foreground border-border hover:bg-card/80"
                  }`}
                >
                  {role}
                </button>
              ))}
              <button
                onClick={() => setRoleFilter("All Roles")}
                className={`whitespace-nowrap px-3.5 py-1.5 rounded-xl text-xs font-bold transition-all border ${
                  roleFilter === "All Roles"
                    ? "bg-[#2B579A] text-white border-[#2B579A] shadow-xs"
                    : "bg-card text-muted-foreground border-border hover:bg-card/80"
                }`}
              >
                All Roles
              </button>
            </div>

            <div className="flex gap-2 items-end">
              <select
                value={statusFilter}
                onChange={(e) => setStatusFilter(e.target.value)}
                className="bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A]"
              >
                {STATUS_LIST.map((s) => <option key={s} value={s}>{s}</option>)}
              </select>
              <div className="relative flex-1 max-w-md">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-muted-foreground" />
                <input
                  type="text"
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  placeholder="Search staff by name, email, extension, dept, phone, employee ID..."
                  className="w-full bg-card border border-border rounded-xl pl-9 pr-4 py-2 text-xs font-medium text-foreground focus:outline-none focus:border-[#2B579A]"
                />
              </div>
              <button
                onClick={() => setPage(1)}
                disabled={loading}
                className="px-4 py-2 rounded-xl border border-border text-xs font-bold text-foreground hover:bg-card/80 disabled:opacity-50"
              >
                <RefreshCw className="w-4 h-4" />
              </button>
            </div>
          </div>

          {/* Empty State */}
          {filteredUsers.length === 0 && (
            <div className="p-12 text-center">
              <AlertCircle className="w-10 h-10 text-muted-foreground mx-auto mb-3" />
              <h3 className="text-sm font-bold text-foreground mb-1">No staff members found</h3>
              <p className="text-xs text-muted-foreground mb-4">Try adjusting your search or filter criteria.</p>
              <button onClick={openAddUser} className="px-4 py-2 rounded-xl bg-[#2B579A] text-white text-xs font-bold">
                Add First Staff Member
              </button>
            </div>
          )}

          {/* Staff Table */}
          {filteredUsers.length > 0 && (
            <div className="overflow-x-auto border border-border rounded-xl">
              <table className="w-full text-left text-sm text-muted-foreground">
                <thead className="bg-accent/80 text-xs uppercase tracking-wider text-muted-foreground border-b border-border font-bold">
                  <tr>
                    <th className="px-6 py-4 font-bold">Staff Member</th>
                    <th className="px-6 py-4 font-bold">Employee ID</th>
                    <th className="px-6 py-4 font-bold">Email</th>
                    <th className="px-6 py-4 font-bold">Ext #</th>
                    <th className="px-6 py-4 font-bold">Department</th>
                    <th className="px-6 py-4 font-bold">Designation</th>
                    <th className="px-6 py-4 font-bold">Role</th>
                    <th className="px-6 py-4 font-bold">Status</th>
                    <th className="px-6 py-4 font-bold text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border">
                  {filteredUsers.map((u) => (
                    <tr key={u.id} className="hover:bg-accent/30 transition-colors group" data-testid={`user-row-${u.id}`}>
                      <td className="px-6 py-4 font-bold text-foreground">
                        <div className="flex items-center gap-3">
                          <div className="w-8 h-8 rounded-xl bg-[#2B579A] text-white flex items-center justify-center font-display font-black text-xs shrink-0">
                            {u.name[0]?.toUpperCase()}
                          </div>
                          <div>
                            <div className="font-bold text-foreground">{u.name}</div>
                            <div className="text-xs text-[#234A7E] font-mono font-semibold">{u.email}</div>
                            {u.phone && <div className="text-xs text-muted-foreground">📞 {u.phone}</div>}
                          </div>
                        </div>
                      </td>
                      <td className="px-6 py-4 text-xs font-mono font-bold text-foreground">
                        {u.employee_id || "—"}
                      </td>
                      <td className="px-6 py-4 text-xs font-mono text-foreground">
                        {u.email}
                      </td>
                      <td className="px-6 py-4">
                        {u.extension ? (
                          <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg text-xs font-mono font-extrabold bg-[#EEF3FA] text-[#1E4074] border border-[#C9D8EC]">
                            <PhoneCall className="w-3 h-3 text-[#2B579A]" /> Ext {u.extension}
                          </span>
                        ) : (
                          <span className="text-muted-foreground text-xs">—</span>
                        )}
                      </td>
                      <td className="px-6 py-4 text-xs font-medium">
                        <span className={`text-foreground ${u.department ? "font-bold" : "text-muted-foreground"}`}>
                          {u.department || "Operations"}
                        </span>
                      </td>
                      <td className="px-6 py-4 text-xs text-muted-foreground">
                        {u.designation || "Staff"}
                      </td>
                      <td className="px-6 py-4">
                        <span className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-bold uppercase ${
                          u.role === "superadmin" || u.role === "admin"
                            ? "bg-[#DC2626] text-white border-[#DC2626]"
                            : "bg-accent text-foreground border border-border"
                        }`}>
                          {u.role}
                        </span>
                      </td>
                      <td className="px-6 py-4">
                        <span className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-bold ${
                          u.is_active !== false
                            ? "bg-[#ECFDF5] text-[#059669] border-[#BBF7D0]"
                            : "bg-[#FEF2F2] text-[#DC2626] border-[#FECACA]"
                        }`}>
                          {u.is_active !== false ? "Active" : "Inactive"}
                        </span>
                      </td>
                      <td className="px-6 py-4 text-right">
                        <div className="inline-flex items-center gap-1.5 justify-end">
                          <button
                            onClick={() => viewProfile(u)}
                            className="p-1.5 text-[#234A7E] hover:bg-[#EEF3FA] rounded-lg" title="View Profile"
                          >
                            <Eye className="w-4 h-4" />
                          </button>
                          <button
                            onClick={() => toggleStatus(u)}
                            className="p-1.5 text-[#2B579A] hover:bg-[#EEF3FA] rounded-lg" title={u.is_active !== false ? "Deactivate" : "Activate"}
                          >
                            {u.is_active !== false ? <Clock className="w-4 h-4" /> : <Check className="w-4 h-4 text-[#059669]" />}
                          </button>
                          <button
                            onClick={() => openEditUser(u)}
                            className="p-1.5 text-muted-foreground hover:bg-accent rounded-lg" title="Edit"
                          >
                            <Pencil className="w-3 h-3" />
                          </button>
                          {!["admin", "superadmin"].includes(u.role) && (
                            <button onClick={() => removeUser(u.id)} className="p-1.5 text-[#E11D48] hover:bg-[#FFF1F2] rounded-lg" title="Remove">
                              <Trash2 className="w-4 h-4" />
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}

          {/* Pagination */}
          {totalUsers > 0 && (
            <div className="px-4 py-3 flex items-center justify-between bg-accent/30 border-t border-border">
              <div className="text-xs text-muted-foreground font-bold">
                Showing {((page - 1) * pageSize) + 1} to {Math.min(page * pageSize, totalUsers)} of {totalUsers} staff members
              </div>
              <div className="flex items-center gap-1">
                <button
                  onClick={() => setPage(p => Math.max(1, p - 1))}
                  disabled={page === 1 || loading}
                  className="px-3 py-1.5 rounded-lg text-xs font-bold border border-border text-foreground hover:bg-card/50 disabled:opacity-50 disabled:cursor-not-allowed"
                >
                  <ChevronLeft className="w-4 h-4" />
                </button>
                <button
                  onClick={() => setPage(p => Math.min(totalPages, p + 1))}
                  disabled={page >= totalPages || loading}
                  className="px-3 py-1.5 rounded-lg text-xs font-bold border border-border text-foreground hover:bg-card/50 disabled:opacity-50 disabled:cursor-not-allowed"
                >
                  <ChevronRight className="w-4 h-4" />
                </button>
                <span className="px-2 py-1.5 text-xs text-muted-foreground">
                  Page {page} of {totalPages}
                </span>
              </div>
            </div>
          )}
        </div>
      )}

      {/* Tab 2: Roles Matrix View */}
      {activeTab === "roles" && (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
          {roles.map((r) => {
            const roleUsers = usersByRole[r.name] || usersByRole[r.id] || [];
            return (
              <div key={r.id || r.name} className="bg-card border border-border rounded-2xl p-5 shadow-xs flex flex-col justify-between space-y-4">
                <div className="space-y-2">
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-extrabold uppercase tracking-widest text-[#234A7E]">{r.name}</span>
                    {r.is_system ? (
                      <span className="px-2 py-0.5 rounded-full text-[10px] font-bold bg-accent text-muted-foreground border border-border">System Built-In</span>
                    ) : (
                      <button onClick={() => deleteCustomRole(r.id)} className="text-muted-foreground hover:text-[#E11D48] p-1">
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    )}
                  </div>
                  <h3 className="font-display text-lg font-bold text-foreground">{r.display_name}</h3>
                  <p className="text-xs text-muted-foreground font-medium leading-relaxed">{r.description || "System role definition."}</p>
                </div>

                <div className="pt-3 border-t border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-2">Assigned Employees ({roleUsers.length})</div>
                  <div className="space-y-1 max-h-40 overflow-y-auto">
                    {roleUsers.length > 0 ? (
                      roleUsers.map((u) => (
                        <div key={u.id} className="flex items-center justify-between px-2 py-1.5 rounded hover:bg-accent/50 text-xs">
                          <div className="flex items-center gap-2">
                            <span className="w-6 h-6 rounded-full bg-[#2B579A] text-white flex items-center justify-center text-[10px] font-bold">
                              {u.name[0]?.toUpperCase()}
                            </span>
                            <span className="font-medium text-foreground">{u.name}</span>
                          </div>
                          <span className="text-muted-foreground">{u.email}</span>
                        </div>
                      ))
                    ) : (
                      <div className="px-2 py-2 text-center text-xs text-muted-foreground">No employees assigned</div>
                    )}
                  </div>
                  {roleUsers.length > 0 && (
                    <button
                      onClick={() => viewRoleUsers(r)}
                      className="mt-2 w-full text-xs font-bold text-[#2B579A] hover:underline"
                    >
                      View all {roleUsers.length} users →
                    </button>
                  )}
                </div>

                <div className="pt-3 border-t border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-2">Module Access Permissions:</div>
                  <div className="flex flex-wrap gap-1.5">
                    {(r.permissions || []).map((perm, i) => (
                      <span key={i} className="px-2.5 py-1 rounded-lg text-[11px] font-bold bg-[#EEF3FA] text-[#1E4074] border border-[#C9D8EC] capitalize">
                        {perm}
                      </span>
                    ))}
                  </div>
                </div>

                {!r.is_system && (
                  <div className="mt-3 pt-3 border-t border-border flex gap-2">
                    <button
                      onClick={() => {
                        setRoleForm({
                          name: r.name,
                          display_name: r.display_name || "",
                          description: r.description || "",
                          permissions: r.permissions || []
                        });
                        setShowRoleModal(true);
                      }}
                      className="flex-1 px-3 py-2 rounded-xl border border-border text-xs font-bold text-foreground hover:bg-accent"
                    >
                      Edit Role
                    </button>
                    <button
                      onClick={() => deleteCustomRole(r.id)}
                      className="flex-1 px-3 py-2 rounded-xl border border-[#FECACA] text-xs font-bold text-[#E11D48] hover:bg-[#FFF1F2]"
                    >
                      Delete
                    </button>
                  </div>
                )}
              </div>
            );
          })}
        </div>
      )}

      {/* Add / Edit Employee Modal */}
      {showUserModal && (
        <div className="fixed inset-0 z-50 bg-card/40 backdrop-blur-sm flex items-center justify-center p-4 overflow-y-auto">
          <div className="bg-card border border-border rounded-2xl w-full max-w-2xl p-6 space-y-4 shadow-2xl max-h-[90vh] overflow-y-auto">
            <div className="flex items-center justify-between border-b border-border pb-3">
              <h3 className="font-display text-xl font-bold text-foreground">
                {editingUser ? "Edit Employee Details & Brand Access" : "Add New Staff Member"}
              </h3>
              <button onClick={() => setShowUserModal(false)} className="text-muted-foreground hover:text-foreground"><X className="w-5 h-5" /></button>
            </div>

            {err && <div className="p-3 text-xs bg-[#FFF1F2] border border-[#FECACA] text-rose-700 rounded-xl font-bold">{err}</div>}

            <form onSubmit={submitUser} className="space-y-4">
              <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Full Name *</label>
                  <input required type="text" value={userForm.name} onChange={(e) => setUserForm({ ...userForm, name: e.target.value })} className="w-full bg-card border border-border rounded-xl px-4 py-2 text-sm text-foreground font-medium focus:outline-none focus:border-[#2B579A]" />
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Email Address *</label>
                  <input required type="email" value={userForm.email} onChange={(e) => setUserForm({ ...userForm, email: e.target.value })} className="w-full bg-card border border-border rounded-xl px-4 py-2 text-sm text-foreground font-medium focus:outline-none focus:border-[#2B579A] font-mono" />
                </div>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Employee ID</label>
                  <input type="text" value={userForm.employee_id} onChange={(e) => setUserForm({ ...userForm, employee_id: e.target.value })} placeholder="e.g. EMP-001" className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-medium text-foreground focus:outline-none focus:border-[#2B579A] font-mono" />
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Mobile Phone</label>
                  <input type="text" value={userForm.phone} onChange={(e) => setUserForm({ ...userForm, phone: e.target.value })} placeholder="e.g. 9871059125" className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-medium text-foreground focus:outline-none focus:border-[#2B579A]" />
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Extension No.</label>
                  <input type="text" value={userForm.extension} onChange={(e) => setUserForm({ ...userForm, extension: e.target.value })} placeholder="e.g. 301" className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-medium text-foreground focus:outline-none focus:border-[#2B579A] font-mono" />
                </div>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Department</label>
                  <select value={userForm.department} onChange={(e) => setUserForm({ ...userForm, department: e.target.value })} className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A]">
                    {departments.length > 0 ? departments.map((d) => <option key={d.id} value={d.name}>{d.name}</option>) : DEPARTMENT_LIST.filter((d) => d !== "All Departments").map((d) => <option key={d} value={d}>{d}</option>)}
                  </select>
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Designation</label>
                  <input type="text" value={userForm.designation} onChange={(e) => setUserForm({ ...userForm, designation: e.target.value })} placeholder="e.g. Senior Sales Manager" className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-medium text-foreground focus:outline-none focus:border-[#2B579A]" />
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Assigned System Role</label>
                  <select value={userForm.role} onChange={(e) => setUserForm({ ...userForm, role: e.target.value })} className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A]">
                    {roles.map((r) => <option key={r.name} value={r.name}>{r.display_name || r.name}</option>)}
                  </select>
                </div>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Reporting Manager</label>
                  <select value={userForm.reporting_manager} onChange={(e) => setUserForm({ ...userForm, reporting_manager: e.target.value })} className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A]">
                    <option value="">None</option>
                    {users.filter((u) => u.id !== editingUser).map((m) => (
                      <option key={m.id} value={m.id}>{m.name} ({m.email})</option>
                    ))}
                  </select>
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Account Status</label>
                  <select value={userForm.is_active ? "true" : "false"} onChange={(e) => setUserForm({ ...userForm, is_active: e.target.value === "true" })} className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A]">
                    <option value="true">Active</option>
                    <option value="false">Inactive</option>
                  </select>
                </div>
              </div>

              <div>
                <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">
                  Password {editingUser && "(Leave blank to keep unchanged)"}
                </label>
                <input
                  type="password"
                  value={userForm.password}
                  onChange={(e) => setUserForm({ ...userForm, password: e.target.value })}
                  placeholder={editingUser ? "••••••••" : "Hitech@F12"}
                  className="w-full bg-card border border-border rounded-xl px-4 py-2 text-sm text-foreground font-medium focus:outline-none focus:border-[#2B579A]"
                />
              </div>

              {/* Brands Access Matrix */}
              <div>
                <div className="flex items-center justify-between mb-2">
                  <label className="text-xs font-bold uppercase tracking-wider text-[#234A7E]">Manufacturer Brands Granted ({userForm.allowed_brands?.length || 0} / {brands.length})</label>
                  <button type="button" onClick={() => setUserForm({ ...userForm, allowed_brands: brands.map((b) => b.name) })} className="text-[10px] font-bold text-[#234A7E] hover:underline">Select All Brands</button>
                </div>
                <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 gap-2 bg-accent p-3 rounded-xl border border-border max-h-48 overflow-y-auto">
                  {brands.map((b) => {
                    const checked = (userForm.allowed_brands || []).includes(b.name);
                    return (
                      <label key={b.id || b.name} className="flex items-center gap-2 text-xs font-bold text-foreground cursor-pointer select-none p-1 rounded hover:bg-card">
                        <input type="checkbox" checked={checked} onChange={() => toggleBrandInUserForm(b.name)} className="rounded text-[#2B579A] focus:ring-[#2B579A]/20" />
                        <span className="truncate">{b.name}</span>
                      </label>
                    );
                  })}
                </div>
              </div>

              <div className="flex justify-end gap-2 pt-3 border-t border-border">
                <button type="button" onClick={() => setShowUserModal(false)} className="px-4 py-2 rounded-xl text-xs font-bold text-muted-foreground hover:text-foreground">Cancel</button>
                <button type="submit" disabled={saving} className={`px-5 py-2 rounded-xl text-xs font-bold text-white ${saving ? "opacity-70" : "bg-[#2B579A] hover:bg-[#2B579A]"}`}>
                  {saving ? "Saving..." : editingUser ? "Update Employee" : "Create Employee"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Employee Profile Modal */}
      {showProfileModal && profileUser && (
        <div className="fixed inset-0 z-50 bg-card/40 backdrop-blur-sm flex items-center justify-center p-4 overflow-y-auto">
          <div className="bg-card border border-border rounded-2xl w-full max-w-lg p-6 space-y-4 shadow-2xl max-h-[90vh] overflow-y-auto">
            <div className="flex items-center justify-between border-b border-border pb-3">
              <h3 className="font-display text-xl font-bold text-foreground">Employee Profile</h3>
              <button onClick={() => setShowProfileModal(false)} className="text-muted-foreground hover:text-foreground"><X className="w-5 h-5" /></button>
            </div>

            <div className="space-y-4">
              <div className="flex items-center gap-4">
                <div className="w-12 h-12 rounded-xl bg-[#2B579A] text-white flex items-center justify-center font-display font-black text-shrink-0">
                  {profileUser.name[0]?.toUpperCase()}
                </div>
                <div>
                  <div className="font-bold text-foreground text-lg">{profileUser.name}</div>
                  <div className="text-xs text-muted-foreground font-mono">{profileUser.email}</div>
                  <div className="text-xs text-muted-foreground">ID: {profileUser.employee_id || "Not assigned"}</div>
                </div>
              </div>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Role</div>
                  <div className="text-sm font-medium text-foreground">{profileUser.role}</div>
                  <div className="text-[10px] text-muted-foreground">{profileUser.designation || "Staff"}</div>
                </div>
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Department</div>
                  <div className="text-sm font-medium text-foreground">{profileUser.department || "Not assigned"}</div>
                </div>
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Phone</div>
                  <div className="text-sm font-medium text-foreground">{profileUser.phone || "Not provided"}</div>
                </div>
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Extension</div>
                  <div className="text-sm font-medium text-foreground font-mono">{profileUser.extension || "Not assigned"}</div>
                </div>
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Status</div>
                  <div className={`text-sm font-medium ${profileUser.is_active !== false ? "text-[#059669]" : "text-[#DC2626]"}`}>
                    {profileUser.is_active !== false ? "Active" : "Inactive"}
                  </div>
                </div>
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Direct Reports</div>
                  <div className="text-sm font-medium text-foreground">{profileUser.direct_reports_count || 0}</div>
                </div>
              </div>

              {profileUser.role_details && (
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Role Permissions</div>
                  <div className="flex flex-wrap gap-1.5">
                    {(profileUser.role_details.permissions || []).map((perm) => (
                      <span key={perm} className="px-2 py-1 rounded text-[10px] font-bold bg-[#EEF3FA] text-[#1E4074] border border-[#C9D8EC]">{perm}</span>
                    ))}
                  </div>
                </div>
              )}

              {profileUser.reporting_manager_details && (
                <div className="p-3 rounded-xl bg-accent/50 border border-border">
                  <div className="text-[10px] uppercase font-bold text-muted-foreground mb-1">Reporting Manager</div>
                  <div className="text-sm font-medium text-foreground">{profileUser.reporting_manager_details.name}</div>
                  <div className="text-xs text-muted-foreground">{profileUser.reporting_manager_details.email}</div>
                </div>
              )}

              <div className="pt-4">
                <button
                  onClick={() => sendWelcomeEmail(profileUser.id, profileUser.name, profileUser.email)}
                  className="px-4 py-2 rounded-xl border border-[#2B579A] text-xs font-bold text-[#2B579A] hover:bg-[#2B579A] hover:text-white"
                >
                  <Send className="w-4 h-4" /> Send Welcome Email
                </button>
                <button onClick={() => openEditUser(profileUser)} className="ml-2 px-4 py-2 rounded-xl bg-[#2B579A] text-white text-xs font-bold">
                  Edit Employee
                </button>
              </div>
            </div>
          </div>
        </div>
      )}

      {/* Add Custom Role Modal */}
      {showRoleModal && (
        <div className="fixed inset-0 z-50 bg-card/40 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="bg-card border border-border rounded-2xl w-full max-w-xl p-6 space-y-4 shadow-2xl animate-scale-in">
            <div className="flex items-center justify-between border-b border-border pb-3">
              <h3 className="font-display text-xl font-bold text-foreground flex items-center gap-2">
                <Sparkles className="w-5 h-5 text-[#2B579A]" /> Create Custom User Role
              </h3>
              <button onClick={() => setShowRoleModal(false)} className="text-muted-foreground hover:text-foreground"><X className="w-5 h-5" /></button>
            </div>
            {err && <div className="p-3 text-xs bg-[#FFF1F2] border border-[#FECACA] text-rose-700 rounded-xl">{err}</div>}

            <form onSubmit={submitRole} className="space-y-4">
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Role Key (ID) *</label>
                  <input required type="text" value={roleForm.name} onChange={(e) => setRoleForm({ ...roleForm, name: e.target.value })} placeholder="e.g. engineering" className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A] font-mono" />
                </div>
                <div>
                  <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Display Title *</label>
                  <input required type="text" value={roleForm.display_name} onChange={(e) => setRoleForm({ ...roleForm, display_name: e.target.value })} placeholder="e.g. Systems Engineer" className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-bold text-foreground focus:outline-none focus:border-[#2B579A]" />
                </div>
              </div>

              <div>
                <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Role Description</label>
                <textarea rows={2} value={roleForm.description} onChange={(e) => setRoleForm({ ...roleForm, description: e.target.value })} placeholder="Describe access responsibilities..." className="w-full bg-card border border-border rounded-xl px-4 py-2 text-xs font-medium text-foreground focus:outline-none focus:border-[#2B579A]" />
              </div>

              <div>
                <label className="text-xs font-bold uppercase text-muted-foreground block mb-2">Module Access Permissions</label>
                <div className="grid grid-cols-2 gap-2 bg-accent p-3 rounded-xl border border-border">
                  {MODULE_PERMISSIONS.map((mp) => {
                    const checked = (roleForm.permissions || []).includes(mp.id);
                    return (
                      <label key={mp.id} className="flex items-center gap-2 text-xs font-bold text-foreground cursor-pointer select-none p-1.5 hover:bg-card rounded-lg">
                        <input type="checkbox" checked={checked} onChange={() => togglePermission(mp.id)} className="rounded text-[#2B579A] focus:ring-[#2B579A]/20" />
                        <span>{mp.label}</span>
                      </label>
                    );
                  })}
                </div>
              </div>

              <div className="mt-4">
                <label className="text-xs font-bold uppercase text-muted-foreground block mb-1">Permission Actions</label>
                <div className="flex flex-wrap gap-2">
                  {PERMISSION_ACTIONS.map((pa) => (
                    <span key={pa.id} className="px-3 py-1 rounded text-[10px] font-bold bg-accent border border-border text-foreground">{pa.label}</span>
                  ))}
                </div>
                <p className="text-[10px] text-muted-foreground mt-2">Note: Permission granularity (View/Create/Edit/Delete/Approve/Export/Manage) is enforced on the backend. The role permissions above map to module-level access.</p>
              </div>

              <div className="flex justify-end gap-2 pt-3 border-t border-border">
                <button type="button" onClick={() => setShowRoleModal(false)} className="px-4 py-2 rounded-xl text-xs font-bold text-muted-foreground hover:text-foreground">Cancel</button>
                <button type="submit" className="px-5 py-2 rounded-xl text-xs font-bold text-white bg-[#2B579A] hover:bg-[#2B579A]">Save Custom Role</button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}