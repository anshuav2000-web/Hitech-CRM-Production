import { GripVertical, X, Maximize2, Minimize2, RotateCcw } from "lucide-react";

/**
 * Card chrome shared by every widget: title bar, drag handle, size toggle, hide.
 *
 * Widgets stay presentational -- the grid owns ordering and the layout hook owns
 * persistence. Keeping reordering as explicit "move left/right" buttons (rather
 * than free-form drag) is what makes the board keyboard-operable, which the
 * accessibility pass requires.
 */
export default function WidgetShell({
  title,
  subtitle,
  icon: Icon,
  onHide,
  onResize,
  large,
  canHide = true,
  canResize = true,
  actions,
  children,
}) {
  return (
    <section
      className="bg-card border border-border rounded-xl shadow-xs flex flex-col h-full overflow-hidden card-hover"
      aria-label={title}
    >
      <header className="flex items-center gap-2 px-5 py-3 border-b border-border">
        {Icon ? (
          <span className="w-7 h-7 rounded-lg bg-[#EEF3FA] border border-[#C9D8EC] flex items-center justify-center text-[#2B579A] shrink-0">
            <Icon className="w-3.5 h-3.5" />
          </span>
        ) : null}
        <div className="min-w-0 flex-1">
          <h2 className="font-display text-sm font-bold text-foreground truncate">{title}</h2>
          {subtitle ? <p className="text-[11px] text-muted-foreground truncate">{subtitle}</p> : null}
        </div>

        <div className="flex items-center gap-1 shrink-0">
          {actions}
          {canResize && onResize ? (
            <button
              type="button"
              onClick={() => onResize(!large)}
              title={large ? "Collapse height" : "Expand height"}
              aria-label={large ? `Collapse ${title}` : `Expand ${title}`}
              className="w-6 h-6 rounded-md text-muted-foreground hover:text-[#2B579A] hover:bg-[#EEF3FA] flex items-center justify-center transition-colors focus-ring"
            >
              {large ? <Minimize2 className="w-3.5 h-3.5" /> : <Maximize2 className="w-3.5 h-3.5" />}
            </button>
          ) : null}
          {canHide && onHide ? (
            <button
              type="button"
              onClick={onHide}
              title="Hide widget"
              aria-label={`Hide ${title}`}
              className="w-6 h-6 rounded-md text-muted-foreground hover:text-[#E11D48] hover:bg-[#FFF1F2] flex items-center justify-center transition-colors focus-ring"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          ) : null}
        </div>
      </header>

      <div className="flex-1 min-h-0 overflow-auto p-5">{children}</div>
    </section>
  );
}

/** Ordered-list controls used inside the shell header. */
export function ReorderButtons({ onMoveUp, onMoveDown, label }) {
  return (
    <span className="flex items-center text-muted-foreground">
      <GripVertical className="w-3.5 h-3.5" aria-hidden="true" />
      <button
        type="button"
        onClick={onMoveUp}
        aria-label={`Move ${label} up`}
        className="w-5 h-5 text-[10px] font-bold hover:text-[#2B579A] disabled:opacity-30 focus-ring"
        disabled={!onMoveUp}
      >
        ▲
      </button>
      <button
        type="button"
        onClick={onMoveDown}
        aria-label={`Move ${label} down`}
        className="w-5 h-5 text-[10px] font-bold hover:text-[#2B579A] disabled:opacity-30 focus-ring"
        disabled={!onMoveDown}
      >
        ▼
      </button>
    </span>
  );
}

export function ResetButton({ onClick }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="inline-flex items-center gap-1 text-[11px] font-bold text-muted-foreground bg-accent border border-border hover:bg-accent px-2.5 py-1 rounded-lg transition-all focus-ring"
    >
      <RotateCcw className="w-3 h-3" /> Reset layout
    </button>
  );
}