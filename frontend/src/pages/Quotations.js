import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { api, formatApiError } from "@/lib/api";
import { useAuth } from "@/context/AuthContext";
import { Plus, Copy, Download, FileCode, ShoppingBag, FolderKanban, Receipt, CheckCircle2, Send, Eye, Pencil, Trash2 } from "lucide-react";
import PdfPreviewModal from "@/components/PdfPreviewModal";
import QuotationActions from "@/components/quotations/QuotationActions";

const STATUS = ["draft", "under_review", "sent", "viewed", "accepted", "rejected", "expired"];
const statusStyle = {
  draft: "bg-accent text-muted-foreground border-border",
  under_review: "bg-[#FFFBEB] text-amber-700 border-[#FDE68A]",
  sent: "brand-badge",
  viewed: "brand-badge",
  accepted: "status-success",
  rejected: "bg-[#FFF1F2] text-rose-700 border-[#FECACA]",
  expired: "bg-accent text-muted-foreground border-border",
};

export default function Quotations() {
  const { user } = useAuth();
  const isAdmin = user?.role === "superadmin" || user?.role === "admin";

  const [quotes, setQuotes] = useState([]);
  const [leads, setLeads] = useState([]);
  const [msg, setMsg] = useState("");
  const [err, setErr] = useState("");
  const [previewTarget, setPreviewTarget] = useState(null);

  const load = () => Promise.all([
    api.get("/quotations").catch(() => ({ data: [] })),
    api.get("/leads").catch(() => ({ data: [] }))
  ]).then(([q, l]) => {
    setQuotes(q.data || []);
    setLeads(l.data || []);
  }).catch(() => setErr("Failed to load quotations"));

  useEffect(() => { load(); }, []);

  const leadName = (id) => {
    const l = leads.find((x) => x.id === id);
    return l ? `${l.name} (${l.company || "Client"})` : "—";
  };

  const totalVal = quotes.reduce((s, q) => s + Number(q.total || 0), 0);

  const changeStatus = async (id, status) => {
    try {
      await api.patch(`/quotations/${id}`, { status });
      setMsg(`Quotation status updated to ${status}.`);
      load();
    } catch (e) {
      setErr(formatApiError(e));
    }
  };

  const deleteQuote = async (id, quoteNo) => {
    if (!window.confirm(`SUPER ADMIN: Are you sure you want to permanently delete quotation ${quoteNo}?`)) return;
    try {
      await api.delete(`/quotations/${id}`);
      setMsg(`Quotation ${quoteNo} deleted successfully.`);
      load();
    } catch (e) {
      alert("Delete failed: " + e.message);
    }
  };

  const convertToSO = async (id, quoteNo) => {
    try {
      await api.post(`/quotations/${id}/convert-to-sales-order`);
      setMsg(`Quotation ${quoteNo} converted to Sales Order in Accounting!`);
      load();
    } catch (e) {
      alert("Conversion failed: " + e.message);
    }
  };

  const convertToProject = async (id, quoteNo) => {
    try {
      await api.post(`/quotations/${id}/convert-to-project`);
      setMsg(`Quotation ${quoteNo} converted to active Production Project!`);
      load();
    } catch (e) {
      alert("Conversion failed: " + e.message);
    }
  };

  const downloadPdf = async (id, quoteNo) => {
    const r = await api.get(`/quotations/${id}/pdf`, { responseType: "blob" });
    const url = window.URL.createObjectURL(r.data);
    const a = document.createElement("a");
    a.href = url; a.download = `${quoteNo}.pdf`;
    document.body.appendChild(a); a.click(); a.remove();
    window.URL.revokeObjectURL(url);
  };

  const sendQuoteWebhook = async (id, quoteNo) => {
    try {
      const res = await api.post(`/quotations/${id}/send-webhook`);
      setMsg(res.data?.message || `Quotation PDF ${quoteNo} sent to connected webhook!`);
    } catch (e) {
      alert("Webhook error: " + e.message);
    }
  };

  const downloadTally = async (id, quoteNo) => {
    const r = await api.get(`/quotations/${id}/tally-xml`, { responseType: "blob" });
    const url = window.URL.createObjectURL(r.data);
    const a = document.createElement("a");
    a.href = url; a.download = `${quoteNo}_tally.xml`;
    document.body.appendChild(a); a.click(); a.remove();
    window.URL.revokeObjectURL(url);
  };

  return (
    <div className="p-6 lg:p-10 max-w-[1600px] mx-auto space-y-6 bg-card text-foreground min-h-screen" data-testid="quotations-page">
      <header className="flex flex-col sm:flex-row sm:items-end justify-between gap-4 border-b border-border pb-6">
        <div>
          <div className="label-eyebrow mb-2">Commercial Proposals</div>
          <h1 className="font-display text-3xl lg:text-4xl font-extrabold tracking-tight text-foreground flex items-center gap-3">
            <Receipt className="w-8 h-8 text-[#2B579A]" /> Commercial Quotations
          </h1>
          <p className="text-sm text-muted-foreground mt-1">
            {quotes.length} active quotes · Total Value: <span className="text-foreground font-extrabold font-display">₹{totalVal.toLocaleString("en-IN", { maximumFractionDigits: 0 })}</span>
          </p>
        </div>

        <Link
          to="/quotations/new"
          data-testid="quotations-new-btn"
          className="inline-flex items-center gap-2 text-white px-5 py-2.5 rounded-xl text-xs font-bold bg-[#2B579A] hover:bg-[#2B579A] shadow-md shadow-[#2B579A]/20 transition-all cursor-pointer"
        >
          <Plus className="w-4 h-4" /> Build Quotation
        </Link>
      </header>

      {msg && (
        <div className="p-4 rounded-xl border border-emerald-300 bg-[#ECFDF5] text-emerald-800 text-xs flex items-center justify-between font-bold">
          <div className="flex items-center gap-2">
            <CheckCircle2 className="w-4 h-4 text-emerald-600" />
            <span>{msg}</span>
          </div>
          <button onClick={() => setMsg("")} className="hover:text-foreground text-muted-foreground">Dismiss</button>
        </div>
      )}

      {/* Main Quotations Table */}
      <div className="bg-card border border-border rounded-xl overflow-hidden shadow-xs">
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm text-muted-foreground">
            <thead className="bg-accent/80 text-xs uppercase tracking-wider text-muted-foreground border-b border-border font-bold">
              <tr>
                <th className="px-6 py-4 font-bold">Quote Ref #</th>
                <th className="px-6 py-4 font-bold">Client / Lead</th>
                <th className="px-6 py-4 font-bold">Template</th>
                <th className="px-6 py-4 font-bold">Items</th>
                <th className="px-6 py-4 font-bold text-right">Grand Total</th>
                <th className="px-6 py-4 font-bold">Status</th>
                <th className="px-6 py-4 font-bold text-right">Preview, PDF & Super Admin Controls</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-border">
              {quotes.length === 0 && (
                <tr><td colSpan={7} className="px-6 py-12 text-center text-muted-foreground font-medium">No quotations generated yet. Click "Build Quotation" to create one.</td></tr>
              )}
              {quotes.map((q) => (
                <tr key={q.id} className="hover:bg-accent transition-colors group" data-testid={`quote-row-${q.id}`}>
                  <td className="px-6 py-4 font-bold text-foreground font-mono">{q.quote_no}</td>
                  <td className="px-6 py-4">
                    <Link to={`/leads/${q.lead_id}`} className="text-foreground hover:text-[#2B579A] font-bold transition-colors">
                      {leadName(q.lead_id)}
                    </Link>
                  </td>
                  <td className="px-6 py-4 text-xs font-bold text-[#234A7E]">
                    {q.template_type || "Corporate"}
                  </td>
                  <td className="px-6 py-4 text-xs text-muted-foreground font-mono">
                    {(q.items || []).length} lines
                  </td>
                  <td className="px-6 py-4 text-right font-display font-extrabold text-foreground">
                    ₹{Number(q.total || 0).toLocaleString("en-IN")}
                  </td>
                  <td className="px-6 py-4">
                    <select
                      value={q.status}
                      onChange={(e) => changeStatus(q.id, e.target.value)}
                      data-testid={`quote-status-${q.id}`}
                      className={`text-xs font-bold border rounded-lg px-2.5 py-1 capitalize bg-card ${statusStyle[q.status] || statusStyle.draft}`}
                    >
                      {STATUS.map((s) => <option key={s} value={s} className="bg-card text-foreground">{s.replace("_", " ")}</option>)}
                    </select>
                  </td>
                  <td className="px-6 py-4 text-right">
                    <div className="inline-flex items-center gap-1.5 flex-wrap justify-end">
                      {/* PREVIEW BUTTON */}
                      <button
                        onClick={() => setPreviewTarget({
                          id: q.id,
                          quoteNo: q.quote_no,
                          title: `Quotation Proposal — ${q.quote_no}`,
                          pdfEndpoint: `/quotations/${q.id}/pdf`,
                          webhookEndpoint: `/quotations/${q.id}/send-webhook`
                        })}
                        className="inline-flex items-center gap-1 text-[11px] font-bold text-[#1E4074] bg-[#EEF3FA] border border-[#C9D8EC] hover:bg-[#D9E4F2] px-2.5 py-1 rounded-lg transition-all cursor-pointer"
                        title="Preview PDF Document"
                      >
                        <Eye className="w-3.5 h-3.5 text-[#2B579A]" /> Preview
                      </button>

                      <button
                        onClick={() => downloadPdf(q.id, q.quote_no)}
                        data-testid={`quote-pdf-${q.id}`}
                        className="inline-flex items-center gap-1 text-[11px] font-bold text-white px-2.5 py-1 rounded-lg bg-[#2B579A] hover:bg-[#2B579A] transition-all cursor-pointer"
                        title="Download Executive PDF Proposal"
                      >
                        <Download className="w-3 h-3" /> PDF
                      </button>

                      <button
                        onClick={() => sendQuoteWebhook(q.id, q.quote_no)}
                        className="inline-flex items-center gap-1 text-[11px] font-bold text-[#234A7E] bg-[#EEF3FA] border border-[#C9D8EC] hover:bg-[#D9E4F2] px-2 py-1 rounded-lg transition-all cursor-pointer"
                        title="Send PDF Proposal to Connected Webhook"
                      >
                        <Send className="w-3 h-3 text-[#2B579A]" /> Webhook
                      </button>

                      <button
                        onClick={() => convertToSO(q.id, q.quote_no)}
                        className="inline-flex items-center gap-1 text-[11px] font-bold text-emerald-800 bg-[#ECFDF5] border border-[#BBF7D0] hover:bg-emerald-100 px-2 py-1 rounded-lg transition-all cursor-pointer"
                        title="Convert to Sales Order"
                      >
                        <ShoppingBag className="w-3 h-3 text-emerald-600" /> Sales Order
                      </button>

                      <button
                        onClick={() => convertToProject(q.id, q.quote_no)}
                        className="inline-flex items-center gap-1 text-[11px] font-bold text-indigo-800 bg-[#EEF3FA] border border-[#C9D8EC] hover:bg-[#D9E4F2] px-2 py-1 rounded-lg transition-all cursor-pointer"
                        title="Convert to Production Project"
                      >
                        <FolderKanban className="w-3 h-3 text-[#2B579A]" /> Project
                      </button>

                      {/* SUPER ADMIN EDIT & DELETE ACTIONS */}
                      <Link
                        to={`/quotations/new?edit=${q.id}`}
                        className="inline-flex items-center gap-1 text-[11px] font-bold text-muted-foreground bg-accent border border-border hover:bg-accent px-2 py-1 rounded-lg transition-all"
                        title="Super Admin Edit Quotation"
                      >
                        <Pencil className="w-3 h-3 text-muted-foreground" /> Edit
                      </Link>

                      {isAdmin && (
                        <button
                          onClick={() => deleteQuote(q.id, q.quote_no)}
                          className="inline-flex items-center gap-1 text-[11px] font-bold text-rose-700 bg-[#FFF1F2] border border-[#FECACA] hover:bg-rose-100 px-2 py-1 rounded-lg transition-all cursor-pointer"
                          title="Super Admin Delete Quotation"
                        >
                          <Trash2 className="w-3 h-3 text-[#E11D48]" /> Delete
                        </button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>

        {/* PHASE 5: Duplicate / Share / Approval ladder */}
        <div className="space-y-3">
          {quotes.map((q) => (
            <div key={q.id} className="bg-card rounded-xl border border-border p-3"
              data-testid={`quote-actionbar-${q.id}`}>
              <div className="flex items-center gap-2 mb-2">
                <span className="font-mono text-xs font-bold text-muted-foreground">{q.quote_no}</span>
                <span className="text-[11px] text-muted-foreground truncate">Duplicate, share and approve this quotation</span>
              </div>
              <QuotationActions
                quote={q}
                onDone={(result) => {
                  if (result?.message) setMsg(result.message);
                  load();
                }}
              />
            </div>
          ))}
        </div>
      </div>

      {/* PDF Preview Modal */}
      {previewTarget && (
        <PdfPreviewModal
          title={previewTarget.title}
          quoteNo={previewTarget.quoteNo}
          pdfEndpoint={previewTarget.pdfEndpoint}
          webhookEndpoint={previewTarget.webhookEndpoint}
          onClose={() => setPreviewTarget(null)}
          onWebhookSent={(m) => setMsg(m)}
        />
      )}
    </div>
  );
}
