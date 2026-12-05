import { useConfig } from "@/context/ConfigContext";

// Extracted from pages/Dashboard.js because Leads.js and LeadDetail.js both
// imported StageBadge/SourceBadge from a page module -- editing the dashboard
// could silently break list rendering elsewhere.
//
// Bug B5 lived here too: the colour map was keyed on the legacy
// new/contacted/qualified/quoted/won/lost set. None of those are real stage ids
// ("quoted", "won" and "lost" never existed), so every badge fell through to
// grey. Colour now comes from the live lead_stages config, which carries a real
// `color` per stage.

export const sourceColors = {
  facebook: "#1877f2",
  instagram: "#e1306c",
  linkedin: "#0a66c2",
  website_contact_form: "#0284c7",
  direct_enquiry: "#0f172a",
  cold_call: "#64748b",
  business_whatsapp: "#25d366",
  email: "#ea4335",
  channel_partner: "#9333ea",
  internal_employee_referral: "#ec4899",
  existing_customer: "#059669",
  walk_in_customer: "#d97706",
  // Fallbacks for older data
  website: "#0284c7",
  whatsapp: "#25d366",
  manual: "#0f172a",
  referral: "#9333ea",
  exhibition: "#d97706",
};

export const statusColors = {
  draft: "#64748b",
  sent: "#0284c7",
  accepted: "#059669",
  rejected: "#e11d48",
};

const TINTS = {
  slate: "bg-accent text-muted-foreground border-border",
  sky: "brand-badge",
  blue: "bg-[#EFF6FF] text-[#1D4ED8] border-[#BFDBFE]",
  emerald: "status-success",
  teal: "bg-teal-50 text-teal-700 border-teal-200",
  amber: "bg-[#FFFBEB] text-amber-700 border-[#FDE68A]",
  orange: "bg-orange-50 text-orange-700 border-orange-200",
  rose: "bg-[#FFF1F2] text-rose-700 border-[#FECACA]",
  red: "bg-[#FFF1F2] text-rose-700 border-[#FECACA]",
  purple: "bg-purple-50 text-purple-700 border-purple-200",
  indigo: "brand-badge",
  pink: "bg-pink-50 text-pink-700 border-pink-200",
};

export const tintForColor = (color) => TINTS[color] || TINTS.slate;

export function StageBadge({ stage }) {
  const { stageByKey, stageLabels } = useConfig();
  const meta = stageByKey[stage];
  const tint = tintForColor(meta?.color);

  // Terminal stages read as outcomes, so they get a solid semantic colour even
  // if an admin picked an arbitrary palette colour for them.
  const semantic = meta?.isWon
    ? "status-success"
    : meta?.isLost
      ? "bg-[#FFF1F2] text-rose-700 border-[#FECACA]"
      : tint;

  return (
    <span
      className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-xs font-bold border ${semantic}`}
      data-testid="stage-badge"
      data-stage={stage}
    >
      {stageLabels[stage] || stage}
    </span>
  );
}

export function SourceBadge({ source }) {
  const hex = sourceColors[source] || "#0284c7";
  return (
    <span
      className="inline-flex items-center px-2.5 py-1 rounded-full text-xs font-bold border capitalize"
      style={{ borderColor: `${hex}55`, color: hex, backgroundColor: `${hex}10` }}
    >
      {source}
    </span>
  );
}
