import { useState } from "react";
import { useNavigate, Link } from "react-router-dom";
import { useAuth } from "@/context/AuthContext";
import { formatApiError } from "@/lib/api";
import { ArrowRight } from "lucide-react";
import { HitechLogo } from "@/components/Brand";

export default function Login() {
  const { login } = useAuth();
  const navigate = useNavigate();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");
    setLoading(true);
    try {
      await login(email, password);
      navigate("/");
    } catch (err) {
      setError(formatApiError(err));
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-screen grid lg:grid-cols-2 bg-background text-foreground">
      {/* Left - Form */}
      <div className="flex flex-col px-8 lg:px-16 py-12 bg-background">
        <div className="flex items-center gap-2.5 mb-auto">
          <HitechLogo className="h-9" />
        </div>

        <div className="max-w-sm w-full mx-auto py-12">
          <div className="label-eyebrow mb-4 text-[#2B579A] dark:text-[#2B579A]">Sales OS · v1.0</div>
          <h1 className="font-display text-3xl lg:text-4xl font-extrabold tracking-tight text-foreground mb-3">
            Sign in to your<br />command center.
          </h1>
          <p className="text-sm text-muted-foreground mb-10 leading-relaxed">
            Manage prospects from WhatsApp, email & your website — all in one workspace
            built for the Hitech sales floor.
          </p>

          <form onSubmit={handleSubmit} className="space-y-5" data-testid="login-form">
            <div>
              <label className="label-eyebrow block mb-2 text-muted-foreground">Work Email</label>
              <input
                data-testid="login-email"
                type="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="you@hitechaudio.in"
                className="input"
              />
            </div>
            <div>
              <label className="label-eyebrow block mb-2 text-muted-foreground">Password</label>
              <input
                data-testid="login-password"
                type="password"
                required
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="••••••••"
                className="input"
              />
            </div>
            {error && (
              <div className="text-sm text-[#E11D48] dark:text-rose-400 bg-[#FFF1F2] dark:bg-rose-900/10 border border-[#FECACA] dark:border-rose-800 px-3 py-2 rounded-xl" data-testid="login-error">
                {error}
              </div>
            )}
            <button
              type="submit"
              disabled={loading}
              data-testid="login-submit"
              className="btn-primary w-full flex items-center justify-center gap-2"
            >
              {loading ? "Signing in…" : "Continue"}
              {!loading && <ArrowRight className="w-4 h-4" />}
            </button>
          </form>

          <div className="mt-8 text-xs text-muted-foreground">
            Need a public capture form?{" "}
            <Link to="/capture" className="text-foreground font-medium hover:underline decoration-[#2B579A]/30 underline-offset-2" data-testid="capture-link">
              Open lead form →
            </Link>
          </div>
        </div>

        <div className="text-xs text-muted-foreground mt-auto">
          © {new Date().getFullYear()} Hitech Audio and Image LLP. All brands distributed under license.
        </div>
      </div>

      {/* Right - Visual */}
      <div className="hidden lg:block relative bg-background overflow-hidden">
        <div className="absolute inset-0 bg-gradient-to-tr from-background via-slate-900/20 to-transparent dark:from-background dark:via-slate-800/30" />
        <div className="absolute inset-0 opacity-30" style={{ backgroundImage: "url('https://images.unsplash.com/photo-1642426028488-04f91c79d233?w=1600&q=80')", backgroundSize: "cover", backgroundPosition: "center" }} />
        <div className="absolute bottom-0 left-0 right-0 p-12 text-foreground">
          <div className="label-eyebrow mb-4 text-[#2B579A] dark:text-[#2B579A]">Built for India · Imported brands</div>
          <div className="font-display text-3xl font-bold leading-tight max-w-md">
            "Every prospect, every brand, every follow-up — in one ruthless workflow."
          </div>
          <div className="mt-6 flex items-center gap-3 text-sm text-muted-foreground">
            <div className="w-12 h-px border-[hsl(var(--border))]" />
            Hitech Audio · Operations Playbook
          </div>
        </div>
      </div>
    </div>
  );
}
