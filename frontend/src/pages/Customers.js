import { useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { api } from "@/lib/api";
import { useAuth } from "@/context/AuthContext";
import { Plus, UserCircle } from "lucide-react";

const SEGMENTS = ["enterprise", "smb", "startup", "government", "education"];

export default function Customers() {
  const navigate = useNavigate();
  const { user } = useAuth();
  const [items, setItems] = useState([]);
  const [showForm, setShowForm] = useState(false);
  const [form, setForm] = useState({ name: "", company: "", email: "", phone: "", city: "", segment: "enterprise", total_value: "" });
  // Shown after a save so the user learns the address the CRM derived for them
  // instead of wondering where the contact went.
  const [notice, setNotice] = useState(null);

  useEffect(() => {
    api.get("/customers").then((r) => setItems(r.data));
  }, []);

  const update = (k, v) => setForm((f) => ({ ...f, [k]: v }));

  const submit = async (e) => {
    e.preventDefault();
    try {
      const r = await api.post("/customers", form);
      setItems((prev) => [...prev, r.data]);
      setShowForm(false);
      setForm({ name: "", company: "", email: "", phone: "", city: "", segment: "enterprise", total_value: "" });
      setNotice(r.data?.email_generated
        ? `No email was entered, so one was generated: ${r.data.email}`
        : null);
    } catch (err) {
      console.error(err);
    }
  };

  return (
    <div className="p-8 max-w-[1400px] mx-auto" data-testid="customers-page">
      <header className="flex items-end justify-between mb-6">
        <div>
          <div className="label-eyebrow mb-2">Clients</div>
          <h1 className="font-display text-4xl font-bold tracking-tighter text-foreground">Customers</h1>
          <p className="text-sm text-muted-foreground mt-1">{items.length} customers in your workspace</p>
        </div>
        <button onClick={() => setShowForm(true)} data-testid="customers-add-btn" className="inline-flex items-center gap-2 bg-card text-white px-4 py-2.5 rounded-md text-sm font-medium hover:bg-accent transition-colors">
          <Plus className="w-4 h-4" /> Add New
        </button>
      </header>

      {notice && (
        <div
          data-testid="customers-generated-email"
          className="mb-4 rounded-md border border-[#C9D8EC] bg-[#EEF3FA] px-4 py-3 text-sm text-[#1E4074]"
        >
          {notice}
        </div>
      )}

      {showForm && (
        <form onSubmit={submit} className="glass-card bg-card border border-border p-6 mb-6 space-y-4">
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <Field label="Name *" value={form.name} onChange={(v) => update("name", v)} testid="cf-name" />
            <Field label="Company" value={form.company} onChange={(v) => update("company", v)} testid="cf-company" />
            {/* Not type="email" and not required: leaving it blank is a normal
                path, and the API generates an address from the name. */}
            <Field
              label="Email (optional — generated from the name if left blank)"
              value={form.email}
              onChange={(v) => update("email", v)}
              testid="cf-email"
            />
            <Field label="Phone" value={form.phone} onChange={(v) => update("phone", v)} testid="cf-phone" />
            <Field label="City" value={form.city} onChange={(v) => update("city", v)} testid="cf-city" />
            <Select label="Segment" value={form.segment} onChange={(v) => update("segment", v)} options={SEGMENTS} testid="cf-segment" />
            <Field label="Total Value (₹)" type="number" value={form.total_value} onChange={(v) => update("total_value", v)} testid="cf-value" />
          </div>
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setShowForm(false)} className="px-4 py-2 text-sm text-muted-foreground hover:bg-accent rounded-md">Cancel</button>
            <button type="submit" data-testid="cf-submit" className="inline-flex items-center gap-2 bg-card text-white px-4 py-2 rounded-md text-sm font-medium hover:bg-accent">Save</button>
          </div>
        </form>
      )}

      <div className="glass-card bg-card border border-border rounded-md overflow-hidden">
        <table className="w-full text-sm">
          <thead>
            <tr className="text-xs uppercase tracking-wider text-muted-foreground bg-accent/50 border-b border-border">
              <th className="text-left px-6 py-3 font-medium">Name</th>
              <th className="text-left px-6 py-3 font-medium">Company</th>
              <th className="text-left px-6 py-3 font-medium">Email</th>
              <th className="text-left px-6 py-3 font-medium">Phone</th>
              <th className="text-left px-6 py-3 font-medium">City</th>
              <th className="text-left px-6 py-3 font-medium">Segment</th>
              <th className="text-left px-6 py-3 font-medium">Total Value</th>
            </tr>
          </thead>
          <tbody>
            {items.length === 0 && (
              <tr><td colSpan={7} className="px-6 py-14 text-center text-muted-foreground">No customers yet.</td></tr>
            )}
            {items.map((c) => (
              <tr key={c.id} className="border-b border-border hover:bg-accent/50 transition-colors">
                <td className="px-6 py-3.5"><Link to={`/customers/${c.id}`} className="font-medium text-foreground hover:underline" data-testid={`customer-row-${c.id}`}>{c.name}</Link></td>
                <td className="px-6 py-3.5 text-muted-foreground">{c.company || "—"}</td>
                <td className="px-6 py-3.5 text-muted-foreground">{c.email || "—"}</td>
                <td className="px-6 py-3.5 text-muted-foreground">{c.phone || "—"}</td>
                <td className="px-6 py-3.5 text-muted-foreground">{c.city || "—"}</td>
                <td className="px-6 py-3.5"><SegmentBadge segment={c.segment} /></td>
                <td className="px-6 py-3.5 text-muted-foreground">{c.total_value ? `₹${Number(c.total_value).toLocaleString("en-IN")}` : "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function SegmentBadge({ segment }) {
  const map = {
    enterprise: "bg-purple-50 text-purple-700 border-purple-200",
    smb: "bg-[#EFF6FF] text-[#1D4ED8] border-[#BFDBFE]",
    startup: "bg-[#F0FDF4] text-[#15803D] border-[#BBF7D0]",
    government: "bg-[#FFFBEB] text-amber-700 border-[#FDE68A]",
    education: "bg-pink-50 text-pink-700 border-pink-200",
  };
  return (
    <span className={`inline-block px-2 py-0.5 rounded-sm text-xs font-medium border capitalize ${map[segment] || ""}`}>{segment || "—"}</span>
  );
}

function Field({ label, value, onChange, type = "text", testid }) {
  return (
    <div>
      <label className="label-eyebrow block mb-2">{label}</label>
      <input data-testid={testid} type={type} value={value} onChange={(e) => onChange(e.target.value)} className="w-full px-3 py-2 border border-border rounded-md text-sm focus:ring-2 focus:ring-[#2B579A]/20 focus:border-[#2B579A] outline-none" />
    </div>
  );
}

function Select({ label, value, onChange, options, testid }) {
  const opts = options.map((o) => (typeof o === "string" ? { value: o, label: o } : o));
  return (
    <div>
      <label className="label-eyebrow block mb-2">{label}</label>
      <select data-testid={testid} value={value} onChange={(e) => onChange(e.target.value)} className="w-full px-3 py-2 border border-border rounded-md text-sm bg-card focus:ring-2 focus:ring-[#2B579A]/20 focus:border-[#2B579A] outline-none capitalize">
        {opts.map((o) => (
          <option key={o.value} value={o.value} className="capitalize">{o.label}</option>
        ))}
      </select>
    </div>
  );
}
