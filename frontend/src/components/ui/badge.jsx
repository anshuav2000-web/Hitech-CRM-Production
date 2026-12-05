import * as React from "react"
import { cva } from "class-variance-authority";

import { cn } from "@/lib/utils"

const badgeVariants = cva(
  "inline-flex items-center rounded-full border px-2 py-0.5 text-xs font-semibold transition-colors focus:outline-none focus:ring-2 focus:ring-ring focus:ring-offset-2",
  {
    variants: {
      variant: {
        default: "border-transparent bg-[#D9E4F2] text-[#234A7E]",
        secondary: "border-transparent bg-accent text-muted-foreground",
        destructive: "border-transparent bg-rose-100 text-rose-700",
        success: "border-transparent bg-emerald-100 text-[#059669]",
        warning: "border-transparent bg-amber-100 text-amber-700",
        outline: "border-border bg-transparent text-foreground",
      },
    },
    defaultVariants: {
      variant: "default",
    },
  }
)

function Badge({
  className,
  variant,
  ...props
}) {
  return (<div className={cn(badgeVariants({ variant }), className)} {...props} />);
}

export { Badge, badgeVariants }