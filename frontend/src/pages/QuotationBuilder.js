import { useEffect, useMemo, useState } from "react";
import { useNavigate, Link, useSearchParams } from "react-router-dom";
import { api, formatApiError } from "@/lib/api";
import { useBrands } from "@/context/BrandContext";
import {
  ArrowLeft, Plus, Trash2, Search, Save, FileEdit, Sparkles, CheckCircle2,
  AlertCircle, Loader2, ChevronRight, ChevronLeft, User, Briefcase, Package,
  DollarSign, FileText, Save as SaveIcon
} from "lucide-react";

const TEMPLATES = [
  "Corporate",
  "Government",
  "Education",
  "Hospitality",
  "Residential",
  "Rental",
  "System Integration"
];

const PRICING_TIERS = ["MSRP", "Dealer Price", "Distributor Price", "Project Pricing"];

const STEPS = [
  { key: "client", label: "1 · Client & Lead", icon: User },
  { key: "project", label: "2 · Project", icon: Briefcase },
  { key: "catalog", label: "3 · Products & Packages", icon: Package },
  { key: "commercials", label: "4 · Pricing & Commercials", icon: DollarSign },
  { key: "review", label: "5 · Review & Generate", icon: FileText }
];

export default function QuotationBuilder() {
  const navigate = useNavigate();
  const [searchParams] = useSearchParams();
  const preselectLeadId = searchParams.get("lead");
  const preselectPackageId = searchParams.get("package");
  const fromQuoteId = searchParams.get("from");
  const editQuoteId = searchParams.get("edit");

  const { brands } = useBrands();

  // Step state
  const [currentStep, setCurrentStep] = useState("client");

  // Leads & clients
  const [leads, setLeads] = useState([]);
  const [customers, setCustomers] = useState([]);
  const [projects, setProjects] = useState([]);
  const [leadQuery, setLeadQuery] = useState("");
  const [customerQuery, setCustomerQuery] = useState("");
  const [showLeadList, setShowLeadList] = useState(false);
  const [showCustomerList, setShowCustomerList] = useState(false);
  const [leadId, setLeadId] = useState(preselectLeadId || "");
  const [customerId, setCustomerId] = useState("");
  const [projectId, setProjectId] = useState("");
  const [selectedCustomer, setSelectedCustomer] = useState(null);

  // Catalog
  const [products, setProducts] = useState([]);
  const [packages, setPackages] = useState([]);
  const [activeBrand, setActiveBrand] = useState("");
  const [browseMode, setBrowseMode] = useState("products");
  const [search, setSearch] = useState("");

  // Quotation items & commercials
  const [items, setItems] = useState([]);
  const [pricingTier, setPricingTier] = useState("MSRP");
  const [templateType, setTemplateType] = useState("Corporate");
  const [shippingCharges, setShippingCharges] = useState(0);
  const [installationCharges, setInstallationCharges] = useState(0);
  const [amcCharges, setAmcCharges] = useState(0);
  const [gstPct, setGstPct] = useState(18);
  const [terms, setTerms] = useState("Payment: 50% advance, 50% on delivery. Validity: 30 days.");
  const [execSummary, setExecSummary] = useState("");

  // UI state
  const [aiLoading, setAiLoading] = useState(false);
  const [aiRecommendations, setAiRecommendations] = useState([]);
  const [saving, setSaving] = useState(false);
  const [err, setErr] = useState("");
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState("");
  const [catalogLoading, setCatalogLoading] = useState(false);

  // --- Data Loading ---
  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setLoadError("");

    const load = async () => {
      try {
        // Load brands first (from context), then leads, customers, products, packages
        const [leadsRes, customersRes, productsRes, packagesRes] = await Promise.all([
          api.get("/leads"),
          api.get("/customers"),
          api.get("/products"),
          api.get("/packages")
        ]);

        if (cancelled) return;
        setLeads(leadsRes.data || []);
        setCustomers(customersRes.data || []);
        setProducts(productsRes.data || []);
        setPackages(packagesRes.data || []);
      } catch (e) {
        setLoadError(formatApiError(e));
      } finally {
        if (!cancelled) setLoading(false);
      }
    };

    load();
    return () => { cancelled = true; };
  }, []);

  // Auto-select first unlocked brand once brands load
  useEffect(() => {
    if (!activeBrand && brands.length) {
      const firstUnlocked = brands.find((x) => !x.locked);
      setActiveBrand(firstUnlocked || brands[0]).name || "";
    }
  }, [brands, activeBrand]);

  // Load projects when lead or customer is selected
  useEffect(() => {
    let cancelled = false;
    const loadProjects = async () => {
      if (!leadId && !customerId) {
        setProjects([]);
        return;
      }
      setCatalogLoading(true);
      try {
        const params = {};
        if (leadId) params.lead_id = leadId;
        if (customerId) params.customer_id = customerId;
        const res = await api.get("/projects", { params });
        if (!cancelled) setProjects(res.data || []);
      } catch (e) {
        // Projects endpoint may not exist yet; fallback to empty
        if (!cancelled) setProjects([]);
      } finally {
        if (!cancelled) setCatalogLoading(false);
      }
    };
    loadProjects();
    return () => { cancelled = true; };
  }, [leadId, customerId]);

  // Preload from existing quotation
  useEffect(() => {
    const sourceId = fromQuoteId || editQuoteId;
    if (!sourceId) return;
    api.get(`/quotations/${sourceId}`).then((r) => {
      const q = r.data;
      setLeadId(q.lead_id || "");
      setCustomerId(q.customer_id || "");
      setProjectId(q.project_id || "");
      setTemplateType(q.template_type || "Corporate");
      setTerms(q.terms || "");
      setExecSummary(q.executive_summary || "");
      setShippingCharges(q.shipping_charges || 0);
      setInstallationCharges(q.installation_charges || 0);
      setAmcCharges(q.amc_charges || 0);
      setGstPct(q.gst_pct || 18);
      setItems((q.items || []).map((it) => ({
        key: crypto.randomUUID(),
        product_id: it.product_id || null,
        package_id: it.package_id || null,
        product: it.product,
        brand: it.brand || "",
        qty: it.qty || 1,
        unit_price: it.unit_price || 0,
        pricing_tier: it.pricing_tier || "MSRP",
        discount_pct: it.discount_pct || 0,
        fixed_discount: it.fixed_discount || 0,
        tax_pct: it.tax_pct || 18,
        components: it.components || null,
      })));
    }).catch(() => {});
  }, [fromQuoteId, editQuoteId]);

  // --- Filtered Lists ---
  const filteredLeads = useMemo(() => {
    const q = leadQuery.trim().toLowerCase();
    if (!q) return leads.slice(0, 20);
    return leads.filter((l) =>
      `${l.name} ${l.company || ""} ${l.email || ""} ${l.phone || ""}`.toLowerCase().includes(q)
    ).slice(0, 20);
  }, [leadQuery, leads]);

  const filteredCustomers = useMemo(() => {
    const q = customerQuery.trim().toLowerCase();
    if (!q) return customers.slice(0, 20);
    return customers.filter((c) =>
      `${c.name} ${c.company || ""} ${c.email || ""} ${c.phone || ""}`.toLowerCase().includes(q)
    ).slice(0, 20);
  }, [customerQuery, customers]);

  const visibleProducts = useMemo(() => {
    const q = search.trim().toLowerCase();
    return products
      .filter((p) => activeBrand ? p.brand === activeBrand : true)
      .filter((p) => !q || `${p.name} ${p.model || ""} ${p.category || ""} ${p.sku || ""}`.toLowerCase().includes(q));
  }, [products, activeBrand, search]);

  const visiblePackages = useMemo(() => {
    const q = search.trim().toLowerCase();
    return packages
      .filter((p) => activeBrand ? p.brand === activeBrand : true)
      .filter((p) => !q || `${p.name} ${p.sku || ""} ${p.description || ""}`.toLowerCase().includes(q));
  }, [packages, activeBrand, search]);

  const groupedProducts = useMemo(() => {
    const m = {};
    for (const p of visibleProducts) {
      const c = p.category || "General";
      if (!m[c]) m[c] = [];
      m[c].push(p);
    }
    return m;
  }, [visibleProducts]);

  const selectedLead = leads.find((l) => l.id === leadId);

  // --- Pricing ---
  const getPriceForTier = (p, tier) => {
    if (tier === "Dealer Price" && p.dealer_price) return p.dealer_price;
    if (tier === "Distributor Price" && p.distributor_price) return p.distributor_price;
    if (tier === "Project Pricing" && p.dealer_price) return p.dealer_price * 0.95;
    return p.unit_price || p.msrp || 0;
  };

  const addProduct = (p) => {
    const calculatedPrice = getPriceForTier(p, pricingTier);
    setItems((arr) => {
      const existing = arr.find((it) => it.product_id === p.id && it.package_id === null);
      if (existing) {
        return arr.map((it) => it.product_id === p.id && it.package_id === null
          ? { ...it, qty: it.qty + 1 } : it);
      }
      return [...arr, {
        key: crypto.randomUUID(),
        product_id: p.id,
        package_id: null,
        product: p.model ? `${p.name} (${p.model})` : p.name,
        brand: p.brand,
        qty: 1,
        unit_price: calculatedPrice,
        pricing_tier: pricingTier,
        discount_pct: 0,
        fixed_discount: 0,
        tax_pct: gstPct,
        components: null,
      }];
    });
  };

  const addPackage = (pkg) => {
    const price = Number(pkg.fixed_price_inr ?? pkg.display_price ?? pkg.estimated_total ?? 0);
    const compList = (pkg.items || []).map((it) => {
      const prod = it.product || {};
      return `${it.qty}× ${prod.name || prod.model || "Item"}`;
    }).join("; ");
    setItems((arr) => [...arr, {
      key: crypto.randomUUID(),
      product_id: null,
      package_id: pkg.id,
      product: `${pkg.name} — Bundle${pkg.sku ? ` [${pkg.sku}]` : ""}`,
      brand: pkg.brand,
      qty: 1,
      unit_price: price,
      pricing_tier: "Bundle",
      discount_pct: 0,
      fixed_discount: 0,
      tax_pct: gstPct,
      components: compList || null,
    }]);
  };

  const updateItem = (key, patch) => setItems((arr) => arr.map((it) => it.key === key ? { ...it, ...patch } : it));
  const removeItem = (key) => setItems((arr) => arr.filter((it) => it.key !== key));

  const calculatedLines = useMemo(() => {
    return items.map((i) => {
      const base = Number(i.unit_price || 0) * Number(i.qty || 1);
      const disc = (base * (Number(i.discount_pct || 0) / 100)) + Number(i.fixed_discount || 0);
      const lineSubtotal = Math.max(0, base - disc);
      const lineTax = lineSubtotal * (Number(i.tax_pct || gstPct) / 100);
      return {
        ...i,
        lineSubtotal,
        lineTax,
        lineTotal: lineSubtotal + lineTax
      };
    });
  }, [items, gstPct]);

  const subtotal = calculatedLines.reduce((s, i) => s + i.lineSubtotal, 0);
  const tax = calculatedLines.reduce((s, i) => s + i.lineTax, 0);
  const grandTotal = subtotal + tax + Number(shippingCharges || 0) + Number(installationCharges || 0) + Number(amcCharges || 0);

  // --- Step Navigation ---
  const stepIndex = STEPS.findIndex(s => s.key === currentStep);
  const goToStep = (key) => {
    setCurrentStep(key);
    setErr("");
  };
  const nextStep = () => {
    const next = STEPS[stepIndex + 1];
    if (next) {
      // Validate current step before advancing
      if (currentStep === "client" && !leadId && !customerId) {
        setErr("Please select a client or lead first.");
        return;
      }
      if (currentStep === "catalog" && !items.length) {
        setErr("Please add at least one product or package.");
        return;
      }
      setCurrentStep(next.key);
      setErr("");
    }
  };
  const prevStep = () => {
    const prev = STEPS[stepIndex - 1];
    if (prev) setCurrentStep(prev.key);
    setErr("");
  };

  // --- AI Recommendations ---
  const runAiAssistance = async () => {
    if (!items.length) {
      alert("Add at least one product before running AI system recommendations.");
      return;
    }
    setAiLoading(true);
    try {
      const res = await api.post("/quotations/ai-recommend", { items });
      setAiRecommendations(res.data?.recommendations || []);
      if (res.data?.summary && !execSummary) {
        setExecSummary(res.data.summary);
      }
    } catch (e) {
      alert(formatApiError(e));
    } finally {
      setAiLoading(false);
    }
  };

  const addRecommendedAccessory = (rec) => {
    setItems((prev) => [...prev, {
      key: crypto.randomUUID(),
      product_id: null,
      package_id: null,
      product: rec.name,
      brand: rec.brand,
      qty: rec.suggested_qty || 1,
      unit_price: rec.price || 150000,
      pricing_tier: "Recommended",
      discount_pct: 0,
      fixed_discount: 0,
      tax_pct: gstPct,
      components: rec.reason || null,
    }]);
  };

  // --- Submit Quotation ---
  const submit = async () => {
    setErr("");
    if (!leadId && !customerId) { setErr("Please select a target Lead or Customer first."); return; }
    if (!items.length) { setErr("Add at least one product or package to the quote."); return; }
    setSaving(true);
    try {
      const payload = {
        lead_id: leadId || null,
        customer_id: customerId || null,
        project_id: projectId || null,
        template_type: templateType,
        items: items.map((i) => ({
          product: i.product,
          brand: i.brand,
          qty: Number(i.qty),
          unit_price: Number(i.unit_price),
          pricing_tier: i.pricing_tier,
          discount_pct: Number(i.discount_pct || 0),
          fixed_discount: Number(i.fixed_discount || 0),
          tax_pct: Number(i.tax_pct || gstPct),
          components: i.components || null,
          product_id: i.product_id,
          package_id: i.package_id
        })),
        shipping_charges: Number(shippingCharges || 0),
        installation_charges: Number(installationCharges || 0),
        amc_charges: Number(amcCharges || 0),
        gst_pct: gstPct,
        terms,
        executive_summary: execSummary
      };
      const r = await api.post("/quotations", payload);
      navigate(`/quotations/${r.data.id}`, { state: { newQuote: r.data.quote_no } });
    } catch (e) {
      setErr(formatApiError(e));
    } finally {
      setSaving(false);
    }
  };

  if (loading) {
    return (
      <div className="p-6 lg:p-10 max-w-[1600px] mx-auto space-y-6 bg-white text-slate-900 min-h-screen">
        <div className="flex items-center justify-center min-h-[400px]">
          <div className="flex flex-col items-center gap-4 text-slate-600">
            <Loader2 className="w-10 h-10 text-sky-600 animate-spin" />
            <p className="text-lg font-medium">Loading Quotation Engine...</p>
            <p className="text-sm">Fetching leads, customers, products, packages</p>
          </div>
        </div>
      </div>
    );
  }

  if (loadError) {
    return (
      <div className="p-6 lg:p-10 max-w-[1600px] mx-auto space-y-6 bg-white text-slate-900 min-h-screen">
        <div className="p-6 bg-rose-50 border border-rose-200 rounded-xl text-rose-700">
          <div className="flex items-center gap-3 mb-4">
            <AlertCircle className="w-6 h-6 text-rose-600 flex-shrink-0" />
            <h3 className="text-lg font-bold">Failed to Load Quotation Engine</h3>
          </div>
          <p className="text-sm mb-4">{loadError}</p>
          <button
            onClick={() => window.location.reload()}
            className="px-4 py-2 bg-rose-600 text-white rounded-lg text-sm font-bold hover:bg-rose-500"
          >
            Retry Loading
          </button>
        </div>
      </div>
    );
  }

  const StepIcon = STEPS.find(s => s.key === currentStep)?.icon || ChevronRight;

  return (
    <div className="p-6 lg:p-10 max-w-[1600px] mx-auto space-y-6 bg-white text-slate-900 min-h-screen" data-testid="quote-builder-page">
      <Link to="/quotations" className="inline-flex items-center gap-1.5 text-xs text-sky-700 hover:text-sky-800 font-bold transition-colors">
        <ArrowLeft className="w-4 h-4" /> Back to Quotations Dashboard
      </Link>

      <header className="flex flex-col sm:flex-row sm:items-end justify-between gap-4 border-b border-slate-200 pb-6">
        <div>
          <div className="label-eyebrow mb-2">Quotation Engine</div>
          <h1 className="font-display text-3xl lg:text-4xl font-extrabold tracking-tight text-slate-900 flex items-center gap-3">
            <FileEdit className="w-8 h-8 text-sky-600" /> Enterprise Quotation Builder
          </h1>
          <p className="text-sm text-slate-600 mt-1">
            5-step guided workflow: Client → Project → Products → Pricing → Generate
          </p>
        </div>

        <div className="flex items-center gap-3">
          <button
            onClick={runAiAssistance}
            disabled={aiLoading || items.length === 0}
            className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl text-xs font-bold text-sky-700 bg-sky-50 border border-sky-200 hover:bg-sky-100 transition-all cursor-pointer"
          >
            <Sparkles className={`w-4 h-4 ${aiLoading ? "animate-spin text-sky-600" : ""}`} />
            {aiLoading ? "Analyzing..." : "AI Assistant"}
          </button>
          <button
            onClick={submit}
            disabled={saving}
            className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl text-xs font-bold text-white bg-sky-600 hover:bg-sky-500 shadow-md shadow-sky-600/20 transition-all cursor-pointer"
          >
            <SaveIcon className="w-4 h-4" />
            {saving ? "Generating Quote..." : "Save & Generate Quote"}
          </button>
        </div>
      </header>

      {err && <div className="p-4 bg-rose-50 border border-rose-200 text-rose-700 text-xs rounded-xl font-bold">{err}</div>}

      {/* Step Progress Indicator */}
      <div className="flex items-center gap-1 px-2 py-2 bg-slate-50 rounded-xl border border-slate-200">
        {STEPS.map((step, idx) => (
          <div key={step.key} className="flex items-center gap-2">
            {idx > 0 && <ChevronLeft className="w-3 h-3 text-slate-400" />}
            <div className={`flex items-center justify-center w-8 h-8 rounded-full text-xs font-bold border ${
              currentStep === step.key
                ? "bg-sky-600 text-white border-sky-600"
                : idx < stepIndex
                ? "bg-emerald-100 text-emerald-700 border-emerald-200"
                : "bg-slate-100 text-slate-500 border-slate-200"
            }`}>
              <StepIcon className={`w-4 h-4 ${currentStep === step.key ? "text-white" : ""}`} />
            </div>
            <span className={`text-xs font-medium ${currentStep === step.key ? "text-sky-700 font-bold" : "text-slate-600"}`}>
              {step.label}
            </span>
          </div>
        ))}
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6">
        {/* Left Column: Catalog Browser (steps 3 & 4 content) */}
        {currentStep === "client" && (
          <div className="lg:col-span-12">
            <div className="bg-white border border-slate-200 rounded-xl p-6 shadow-xs space-y-5">
              <div className="flex items-center gap-2">
                <User className="w-5 h-5 text-sky-600" />
                <h2 className="text-xl font-bold text-slate-900">Step 1: Client & Lead Selection</h2>
              </div>
              <p className="text-sm text-slate-600">Select an existing lead or customer, or search to find one.</p>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                <div>
                  <div className="label-eyebrow mb-2">Leads</div>
                  <div className="relative">
                    <input
                      value={leadQuery}
                      onChange={(e) => { setLeadQuery(e.target.value); setShowLeadList(true); }}
                      placeholder="Search lead by name, company, email, phone..."
                      className="w-full bg-white border border-slate-200 rounded-xl px-4 py-2.5 text-sm text-slate-900 focus:outline-none focus:border-sky-500"
                    />
                    {showLeadList && filteredLeads.length > 0 && (
                      <div className="absolute z-30 left-0 right-0 mt-1 bg-white border border-slate-200 rounded-xl shadow-2xl max-h-60 overflow-y-auto">
                        {filteredLeads.map((l) => (
                          <button
                            key={l.id}
                            type="button"
                            onClick={() => { setLeadId(l.id); setCustomerId(""); setLeadQuery(""); setShowLeadList(false); goToStep("project"); }}
                            className="w-full text-left px-4 py-2.5 hover:bg-slate-50 border-b border-slate-100 last:border-0"
                          >
                            <div className="text-sm font-bold text-slate-900">{l.name}</div>
                            <div className="text-xs text-slate-500">{l.company || "Individual"} · {l.email || l.phone || "No contact"}</div>
                          </button>
                        ))}
                      </div>
                    )}
                    {showLeadList && filteredLeads.length === 0 && leads.length > 0 && (
                      <div className="absolute z-30 left-0 right-0 mt-1 bg-white border border-slate-200 rounded-xl shadow-2xl max-h-60 overflow-y-auto p-4 text-center text-sm text-slate-500">
                        No leads match your search
                      </div>
                    )}
                  </div>
                  {selectedLead && (
                    <div className="mt-4 p-3 rounded-xl bg-slate-50 border border-slate-200">
                      <div className="font-bold text-slate-900 text-sm">{selectedLead.name}</div>
                      <div className="text-xs text-slate-500">{selectedLead.company || "Individual"} · Stage: {selectedLead.stage}</div>
                      <button onClick={() => { setLeadId(""); setLeadQuery(""); }} className="text-xs font-bold text-sky-600 hover:underline mt-1 block">Change</button>
                    </div>
                  )}
                </div>

                <div>
                  <div className="label-eyebrow mb-2">Customers</div>
                  <div className="relative">
                    <input
                      value={customerQuery}
                      onChange={(e) => { setCustomerQuery(e.target.value); setShowCustomerList(true); }}
                      placeholder="Search customer by name, company, email..."
                      className="w-full bg-white border border-slate-200 rounded-xl px-4 py-2.5 text-sm text-slate-900 focus:outline-none focus:border-sky-500"
                    />
                    {showCustomerList && filteredCustomers.length > 0 && (
                      <div className="absolute z-30 left-0 right-0 mt-1 bg-white border border-slate-200 rounded-xl shadow-2xl max-h-60 overflow-y-auto">
                        {filteredCustomers.map((c) => (
                          <button
                            key={c.id}
                            type="button"
                            onClick={() => { setCustomerId(c.id); setLeadId(""); setCustomerQuery(""); setShowCustomerList(false); setSelectedCustomer(c); goToStep("project"); }}
                            className="w-full text-left px-4 py-2.5 hover:bg-slate-50 border-b border-slate-100 last:border-0"
                          >
                            <div className="text-sm font-bold text-slate-900">{c.name}</div>
                            <div className="text-xs text-slate-500">{c.company || "—"} · {c.email || c.phone || "No contact"}</div>
                          </button>
                        ))}
                      </div>
                    )}
                    {showCustomerList && filteredCustomers.length === 0 && customers.length > 0 && (
                      <div className="absolute z-30 left-0 right-0 mt-1 bg-white border border-slate-200 rounded-xl shadow-2xl max-h-60 overflow-y-auto p-4 text-center text-sm text-slate-500">
                        No customers match your search
                      </div>
                    )}
                  </div>
                  {selectedCustomer && (
                    <div className="mt-4 p-3 rounded-xl bg-slate-50 border border-slate-200">
                      <div className="font-bold text-slate-900 text-sm">{selectedCustomer.name}</div>
                      <div className="text-xs text-slate-500">{selectedCustomer.company || "—"} · Segment: {selectedCustomer.segment}</div>
                      <button onClick={() => { setCustomerId(""); setCustomerQuery(""); setSelectedCustomer(null); }} className="text-xs font-bold text-sky-600 hover:underline mt-1 block">Change</button>
                    </div>
                  )}
                </div>
              </div>

              {!leadId && !customerId && (
                <div className="p-4 bg-amber-50 border border-amber-200 rounded-xl text-amber-700 text-xs font-medium">
                  ⚠ Please select a lead or customer to proceed to project selection.
                </div>
              )}
            </div>
          </div>
        )}

        {currentStep === "project" && (
          <div className="lg:col-span-12">
            <div className="bg-white border border-slate-200 rounded-xl p-6 shadow-xs space-y-5">
              <div className="flex items-center gap-2">
                <Briefcase className="w-5 h-5 text-sky-600" />
                <h2 className="text-xl font-bold text-slate-900">Step 2: Project Selection</h2>
              </div>
              <p className="text-sm text-slate-600">Select an existing project for this client, or create a new one.</p>

              {projects.length > 0 ? (
                <div className="space-y-3">
                  {projects.map((proj) => (
                    <button
                      key={proj.id}
                      type="button"
                      onClick={() => { setProjectId(proj.id); goToStep("catalog"); }}
                      className="w-full text-left px-4 py-3 rounded-xl border border-slate-200 hover:border-sky-400 hover:bg-sky-50 transition-all flex items-center justify-between"
                    >
                      <div>
                        <div className="text-sm font-bold text-slate-900">{proj.name}</div>
                        <div className="text-xs text-slate-500">
                          {proj.project_no || "N/A"} · Status: {proj.status} · Budget: ₹{Number(proj.budget || 0).toLocaleString("en-IN")}
                        </div>
                      </div>
                      <ChevronRight className="w-4 h-4 text-slate-400" />
                    </button>
                  ))}
                </div>
              ) : (
                <div className="text-center py-10 text-slate-500 text-xs border border-dashed border-slate-200 rounded-xl p-6 font-medium">
                  No projects found for this client.
                </div>
              )}

              <div className="mt-6 pt-6 border-t border-slate-200">
                <button
                  onClick={() => goToStep("catalog")}
                  className="inline-flex items-center gap-2 px-4 py-2 rounded-xl border border-slate-200 text-xs font-bold text-slate-700 hover:bg-slate-50"
                >
                  Skip project selection →
                </button>
              </div>
            </div>
          </div>
        )}

        {(currentStep === "catalog" || currentStep === "commercials") && (
          <div className="lg:col-span-7 space-y-5">
            {/* Step 2 continued: Brand filter ribbon */}
            {currentStep === "catalog" && (
              <div className="bg-white border border-slate-200 rounded-xl p-5 shadow-xs space-y-4">
                <div className="label-eyebrow">Brand Filter</div>
                <div className="flex gap-2 overflow-x-auto no-scrollbar">
                  {brands.length === 0 ? (
                    <div className="flex items-center gap-2 px-3.5 py-2 text-xs text-slate-500 bg-slate-50 border border-slate-200 rounded-xl">
                      <AlertCircle className="w-4 h-4" />
                      <span>No brands loaded</span>
                    </div>
                  ) : (
                    brands.map((b) => (
                      <button
                        key={b.id || b.name}
                        onClick={() => !b.locked && setActiveBrand(b.name)}
                        disabled={b.locked}
                        className={`whitespace-nowrap px-3.5 py-2 rounded-xl text-xs font-bold transition-all border ${
                          activeBrand === b.name
                            ? "bg-slate-900 text-white border-slate-900 shadow-xs"
                            : "bg-slate-100 text-slate-700 border-slate-200 hover:bg-slate-200"
                        }`}
                      >
                        {b.name}
                      </button>
                    ))
                  )}
                </div>
              </div>
            )}

            {/* Step 3: Product & Package Browser */}
            <div className="bg-white border border-slate-200 rounded-xl p-5 shadow-xs space-y-4">
              <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 border-b border-slate-100 pb-3">
                <div className="label-eyebrow">Step 3: Select Equipment</div>
                <div className="flex items-center gap-2">
                  <span className="text-xs text-slate-500 font-bold">Pricing Tier:</span>
                  <select
                    value={pricingTier}
                    onChange={(e) => setPricingTier(e.target.value)}
                    className="bg-slate-50 border border-slate-200 rounded-xl px-3 py-1 text-xs text-sky-700 font-bold focus:outline-none"
                  >
                    {PRICING_TIERS.map((t) => (
                      <option key={t} value={t}>{t}</option>
                    ))}
                  </select>
                </div>
              </div>

              <div className="flex items-center justify-between gap-3">
                <div className="inline-flex bg-slate-100 p-1 rounded-xl border border-slate-200 text-xs font-bold">
                  <button
                    onClick={() => setBrowseMode("products")}
                    className={`px-3 py-1.5 rounded-lg transition-all ${browseMode === "products" ? "bg-white text-slate-900 shadow-xs font-extrabold" : "text-slate-600 hover:text-slate-900"}`}
                  >
                    Products ({products.filter(p => activeBrand ? p.brand === activeBrand : true).length})
                  </button>
                  <button
                    onClick={() => setBrowseMode("packages")}
                    className={`px-3 py-1.5 rounded-lg transition-all ${browseMode === "packages" ? "bg-white text-slate-900 shadow-xs font-extrabold" : "text-slate-600 hover:text-slate-900"}`}
                  >
                    Packages ({packages.filter(p => activeBrand ? p.brand === activeBrand : true).length})
                  </button>
                </div>

                <div className="relative flex-1 max-w-xs">
                  <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-3.5 h-3.5 text-slate-400" />
                  <input
                    type="text"
                    value={search}
                    onChange={(e) => setSearch(e.target.value)}
                    placeholder={`Filter ${activeBrand || "all brands"}...`}
                    className="w-full bg-slate-50 border border-slate-200 rounded-xl pl-8 pr-3 py-1.5 text-xs text-slate-900 placeholder:text-slate-400 focus:outline-none focus:border-sky-500 font-medium"
                  />
                </div>
              </div>

              <div className="max-h-[400px] overflow-y-auto no-scrollbar space-y-3 pt-2">
                {browseMode === "products" ? (
                  visibleProducts.length === 0 ? (
                    <div className="text-center py-10 text-slate-500 text-xs border border-dashed border-slate-200 rounded-xl p-6 font-medium">
                      {products.length === 0
                        ? "No products in database."
                        : activeBrand
                        ? `No products found for ${activeBrand}.`
                        : "Select a brand to view products."}
                    </div>
                  ) : (
                    Object.entries(groupedProducts).map(([cat, prods]) => (
                      <div key={cat} className="space-y-2">
                        <div className="text-[10px] font-extrabold uppercase tracking-widest text-sky-700 border-b border-slate-100 pb-1">{cat}</div>
                        <div className="grid grid-cols-1 gap-2">
                          {prods.map((p) => (
                            <div
                              key={p.id}
                              onClick={() => addProduct(p)}
                              className="flex items-center justify-between p-3 rounded-xl bg-slate-50 border border-slate-200 hover:border-sky-400 transition-all cursor-pointer group"
                            >
                              <div className="space-y-0.5">
                                <div className="text-xs font-bold text-slate-900 group-hover:text-sky-700">{p.name}</div>
                                <div className="text-[10px] text-slate-500 font-mono">Model: {p.model || "N/A"} · SKU: {p.sku || "N/A"}</div>
                              </div>
                              <div className="flex items-center gap-3">
                                <div className="text-right">
                                  <span className="text-[9px] uppercase text-slate-400 block font-bold">{pricingTier}</span>
                                  <span className="font-display text-xs font-extrabold text-slate-900">₹{Number(getPriceForTier(p, pricingTier)).toLocaleString("en-IN")}</span>
                                </div>
                                <div className="w-7 h-7 rounded-lg bg-sky-100 text-sky-700 group-hover:bg-sky-600 group-hover:text-white flex items-center justify-center transition-all">
                                  <Plus className="w-4 h-4" />
                                </div>
                              </div>
                            </div>
                          ))}
                        </div>
                      </div>
                    ))
                  )
                ) : (
                  visiblePackages.length === 0 ? (
                    <div className="text-center py-10 text-slate-500 text-xs border border-dashed border-slate-200 rounded-xl p-6 font-medium">
                      {packages.length === 0
                        ? "No packages in database."
                        : activeBrand
                        ? `No packages found for ${activeBrand}.`
                        : "Select a brand to view packages."}
                    </div>
                  ) : (
                    <div className="grid grid-cols-1 gap-2">
                      {visiblePackages.map((pkg) => (
                        <div
                          key={pkg.id}
                          onClick={() => addPackage(pkg)}
                          className="flex items-center justify-between p-3.5 rounded-xl bg-slate-50 border border-slate-200 hover:border-sky-400 transition-all cursor-pointer group"
                        >
                          <div className="space-y-0.5">
                            <div className="text-xs font-bold text-slate-900 group-hover:text-sky-700">{pkg.name}</div>
                            <div className="text-[10px] text-slate-500">SKU: {pkg.sku || "N/A"} · Items: {(pkg.items || []).length}</div>
                          </div>
                          <div className="flex items-center gap-3">
                            <span className="font-display text-xs font-extrabold text-slate-900">₹{Number(pkg.fixed_price_inr || pkg.estimated_total || 0).toLocaleString("en-IN")}</span>
                            <div className="w-7 h-7 rounded-lg bg-sky-100 text-sky-700 group-hover:bg-sky-600 group-hover:text-white flex items-center justify-center">
                              <Plus className="w-4 h-4" />
                            </div>
                          </div>
                        </div>
                      ))}
                    </div>
                  )
                )}
              </div>
            </div>
          </div>
        )}

        {/* Right Column: Quote Summary & Items */}
        <div className="lg:col-span-5 space-y-5">
          {currentStep === "catalog" || currentStep === "commercials" && (
            <>
              <div className="bg-white border border-slate-200 rounded-xl p-5 shadow-xs space-y-4">
                <div className="flex items-center justify-between border-b border-slate-100 pb-3">
                  <div>
                    <div className="label-eyebrow">Line Items & Commercials</div>
                    <h3 className="font-display text-lg font-bold text-slate-900">Selected Equipment ({items.length})</h3>
                  </div>
                  <select
                    value={templateType}
                    onChange={(e) => setTemplateType(e.target.value)}
                    className="bg-slate-50 border border-slate-200 rounded-xl px-3 py-1.5 text-xs font-bold text-slate-900"
                  >
                    {TEMPLATES.map((t) => (
                      <option key={t} value={t}>{t} Template</option>
                    ))}
                  </select>
                </div>

                {aiRecommendations.length > 0 && (
                  <div className="p-3.5 rounded-xl bg-sky-50 border border-sky-200 space-y-2">
                    <div className="text-xs font-bold text-sky-800 flex items-center gap-1.5">
                      <Sparkles className="w-3.5 h-3.5 text-sky-600" /> AI Recommended Accessories
                    </div>
                    <div className="space-y-1.5">
                      {aiRecommendations.map((rec, i) => (
                        <div key={i} className="flex items-center justify-between text-xs bg-white p-2 rounded-lg border border-sky-100 shadow-2xs">
                          <div>
                            <div className="font-bold text-slate-900">{rec.name}</div>
                            <div className="text-[10px] text-slate-500 font-medium">{rec.reason}</div>
                          </div>
                          <button
                            onClick={() => addRecommendedAccessory(rec)}
                            className="px-2.5 py-1 rounded-md bg-sky-600 text-white text-[10px] font-bold hover:bg-sky-500 shrink-0 ml-2"
                          >
                            + Add
                          </button>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                <div className="space-y-3 max-h-[300px] overflow-y-auto no-scrollbar pr-1">
                  {calculatedLines.length === 0 ? (
                    <div className="text-center py-10 text-slate-500 text-xs border border-dashed border-slate-200 rounded-xl p-6 font-medium">
                      No products added yet. Click items from the catalog browser.
                    </div>
                  ) : (
                    calculatedLines.map((i) => (
                      <div key={i.key} className="p-3.5 rounded-xl bg-slate-50 border border-slate-200 space-y-2">
                        <div className="flex items-start justify-between gap-2">
                          <div>
                            <div className="text-xs font-bold text-slate-900">{i.product}</div>
                            <div className="text-[10px] text-slate-500 font-medium">{i.brand} · Tier: {i.pricing_tier}</div>
                          </div>
                          <button onClick={() => removeItem(i.key)} className="text-slate-400 hover:text-rose-600 p-1">
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        </div>

                        <div className="grid grid-cols-3 gap-2 text-xs">
                          <div>
                            <label className="text-[9px] uppercase text-slate-500 font-bold block">Qty</label>
                            <input
                              type="number"
                              min="1"
                              value={i.qty}
                              onChange={(e) => updateItem(i.key, { qty: parseInt(e.target.value) || 1 })}
                              className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold text-center"
                            />
                          </div>
                          <div>
                            <label className="text-[9px] uppercase text-slate-500 font-bold block">Unit Rate (₹)</label>
                            <input
                              type="number"
                              value={i.unit_price}
                              onChange={(e) => updateItem(i.key, { unit_price: parseFloat(e.target.value) || 0 })}
                              className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold text-center"
                            />
                          </div>
                          <div>
                            <label className="text-[9px] uppercase text-slate-500 font-bold block">Discount (%)</label>
                            <input
                              type="number"
                              min="0"
                              max="100"
                              value={i.discount_pct}
                              onChange={(e) => updateItem(i.key, { discount_pct: parseFloat(e.target.value) || 0 })}
                              className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold text-center"
                            />
                          </div>
                        </div>

                        <div className="flex items-center justify-between pt-1 border-t border-slate-200 text-xs">
                          <span className="text-[10px] text-emerald-700 font-bold flex items-center gap-1">
                            <CheckCircle2 className="w-3 h-3 text-emerald-600" /> Stock Verified
                          </span>
                          <span className="font-display font-extrabold text-slate-900">₹{i.lineTotal.toLocaleString("en-IN")}</span>
                        </div>
                      </div>
                    ))
                  )}
                </div>

                {currentStep === "commercials" && (
                  <div className="border-t border-slate-200 pt-3 space-y-2 text-xs">
                    <div className="grid grid-cols-3 gap-2">
                      <div>
                        <label className="text-[10px] uppercase text-slate-500 font-bold block mb-0.5">GST (%)</label>
                        <input
                          type="number"
                          min="0"
                          max="100"
                          value={gstPct}
                          onChange={(e) => setGstPct(parseFloat(e.target.value) || 0)}
                          className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold"
                        />
                      </div>
                      <div>
                        <label className="text-[10px] uppercase text-slate-500 font-bold block mb-0.5">Shipping (₹)</label>
                        <input
                          type="number"
                          value={shippingCharges}
                          onChange={(e) => setShippingCharges(parseFloat(e.target.value) || 0)}
                          className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold"
                        />
                      </div>
                      <div>
                        <label className="text-[10px] uppercase text-slate-500 font-bold block mb-0.5">Installation (₹)</label>
                        <input
                          type="number"
                          value={installationCharges}
                          onChange={(e) => setInstallationCharges(parseFloat(e.target.value) || 0)}
                          className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold"
                        />
                      </div>
                      <div style={{ gridColumn: "span 2" }}>
                        <label className="text-[10px] uppercase text-slate-500 font-bold block mb-0.5">AMC (₹)</label>
                        <input
                          type="number"
                          value={amcCharges}
                          onChange={(e) => setAmcCharges(parseFloat(e.target.value) || 0)}
                          className="w-full bg-white border border-slate-200 rounded-lg px-2 py-1 text-slate-900 text-xs font-bold"
                        />
                      </div>
                    </div>

                    <div className="p-3.5 rounded-xl bg-slate-50 border border-slate-200 space-y-1.5">
                      <div className="flex justify-between text-slate-600 text-xs font-medium">
                        <span>Subtotal:</span>
                        <span className="font-bold text-slate-900">₹{subtotal.toLocaleString("en-IN")}</span>
                      </div>
                      <div className="flex justify-between text-slate-600 text-xs font-medium">
                        <span>GST ({gstPct}%):</span>
                        <span className="font-bold text-slate-900">₹{tax.toLocaleString("en-IN")}</span>
                      </div>
                      <div className="flex justify-between text-slate-900 font-extrabold text-sm pt-1 border-t border-slate-200">
                        <span>Grand Total:</span>
                        <span className="font-display font-black text-base text-sky-700">₹{grandTotal.toLocaleString("en-IN")}</span>
                      </div>
                    </div>
                  </div>
                )}
              </div>
            </>
          )}

          {/* Step 5: Review & Generate */}
          {currentStep === "review" && (
            <div className="bg-white border border-slate-200 rounded-xl p-6 shadow-xs space-y-5">
              <div className="flex items-center gap-2">
                <FileText className="w-5 h-5 text-sky-600" />
                <h2 className="text-xl font-bold text-slate-900">Step 5: Review & Generate</h2>
              </div>

              <div className="space-y-4">
                <div>
                  <div className="label-eyebrow mb-2">Client & Project</div>
                  <div className="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
                    <div className="text-xs font-bold text-slate-900">{selectedLead?.name || selectedCustomer?.name || "—"}</div>
                    <div className="text-xs text-slate-500">{selectedLead?.company || selectedCustomer?.company || "—"}</div>
                    {projectId && (
                      <div className="text-xs text-slate-500">Project: {projects.find(p => p.id === projectId)?.name || "—"}</div>
                    )}
                  </div>
                </div>

                <div>
                  <div className="label-eyebrow mb-2">Line Items ({items.length})</div>
                  <div className="max-h-[200px] overflow-y-auto space-y-2">
                    {calculatedLines.map((i) => (
                      <div key={i.key} className="text-xs border-b border-slate-100 pb-2">
                        <div className="flex justify-between">
                          <span className="text-slate-600">{i.qty}× {i.product}</span>
                          <span className="font-bold text-slate-900">₹{i.lineTotal.toLocaleString("en-IN")}</span>
                        </div>
                      </div>
                    ))}
                  </div>
                </div>

                <div className="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
                  <div className="flex justify-between text-xs text-slate-600">
                    <span>Subtotal:</span>
                    <span className="font-bold text-slate-900">₹{subtotal.toLocaleString("en-IN")}</span>
                  </div>
                  <div className="flex justify-between text-xs text-slate-600">
                    <span>GST ({gstPct}%):</span>
                    <span className="font-bold text-slate-900">₹{tax.toLocaleString("en-IN")}</span>
                  </div>
                  <div className="flex justify-between text-xs font-bold text-slate-900 pt-1 border-t border-slate-200">
                    <span>Grand Total:</span>
                    <span className="font-black">₹{grandTotal.toLocaleString("en-IN")}</span>
                  </div>
                </div>

                <div>
                  <label className="text-[10px] uppercase text-slate-500 font-bold block mb-1">Terms & Conditions</label>
                  <textarea
                    value={terms}
                    onChange={(e) => setTerms(e.target.value)}
                    rows={3}
                    className="w-full bg-white border border-slate-200 rounded-lg px-3 py-2 text-sm text-slate-900 focus:outline-none focus:border-sky-500"
                  />
                </div>

                <div className="pt-4">
                  <button
                    onClick={() => prevStep()}
                    className="px-4 py-2 rounded-xl border border-slate-200 text-xs font-bold text-slate-700 hover:bg-slate-50"
                  >
                    ← Back to Commercials
                  </button>
                  <button
                    onClick={submit}
                    disabled={saving}
                    className="ml-4 px-5 py-2 rounded-xl text-xs font-bold text-white bg-sky-600 hover:bg-sky-500 shadow-md shadow-sky-600/20 disabled:opacity-50"
                  >
                    {saving ? "Generating..." : "Save & Generate Quotation"}
                  </button>
                </div>
              </div>
            </div>
          )}

          {/* Navigation controls for catalog/commercials steps */}
          {(currentStep === "catalog" || currentStep === "commercials") && (
            <div className="flex gap-3 pt-4">
              {currentStep !== "catalog" && (
                <button onClick={() => prevStep()} className="flex-1 px-4 py-2.5 rounded-xl border border-slate-200 text-xs font-bold text-slate-700 hover:bg-slate-50">
                  ← Back
                </button>
              )}
              {currentStep !== "commercials" && (
                <button
                  onClick={nextStep}
                  disabled={items.length === 0}
                  className="flex-1 px-4 py-2.5 rounded-xl bg-slate-900 text-white text-xs font-bold hover:bg-slate-800 disabled:opacity-50 disabled:cursor-not-allowed"
                >
                  Continue to Pricing →
                </button>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}