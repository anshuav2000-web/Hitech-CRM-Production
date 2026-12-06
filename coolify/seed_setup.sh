#!/usr/bin/env bash
#
# Hitech AVL CRM — seed the Supabase PostgreSQL database.
#
# Run **once**, on the Coolify host (or any host with port 5432 outbound), after
# Coolify has started the backend image. The schema and the full demo data set
# are loaded in one pass.
#
# Prerequisites (set in the host environment):
#   DATABASE_URL  Supabase "Direct connection" (session mode) string, e.g.:
#               postgresql://postgres.axxxx@xxx.pooler.supabase.com:6543/postgres
#   PGPASSWORD    (optional) equal to the password part of DATABASE_URL; otherwise
#               the password is read from DATABASE_URL itself.
#
# Usage:
#   export DATABASE_URL="postgresql://..."
#   chmod +x coolify/seed_setup.sh
#   ./coolify/seed_setup.sh
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$SCRIPT_DIR/pgbootstrap.py" ]; then
  cd "$SCRIPT_DIR"
elif [ -f "$SCRIPT_DIR/../backend/pgbootstrap.py" ]; then
  cd "$SCRIPT_DIR/../backend"
else
  echo "ERROR: Cannot locate backend/pgbootstrap.py from $SCRIPT_DIR" >&2
  exit 1
fi

: "${DATABASE_URL:?DATABASE_URL is not set. Export it with the Supabase Direct (session) connection string before running this script.}"

# Extract PGPASSWORD from DATABASE_URL if not already set
if [ -z "${PGPASSWORD:-}" ]; then
  PGPASSWORD="${DATABASE_URL##*:}"
  PGPASSWORD="${PGPASSWORD%%@*}"
  export PGPASSWORD
fi

echo "DATABASE_URL: ${DATABASE_URL:0:8}****@${DATABASE_URL##*@}"

# 1) Apply the schema (idempotent, additive, never drops data).
echo "=== Step 1: applying Supabase schema ==="
python pgbootstrap.py --schema

# 2) Load all demo/brand data seeds.
echo ""
echo "=== Step 2: loading data seeds ==="
for seed in seed_demo seed_lacoustics seed_digico seed_digico_packages \
            seed_full_demo seed_lacoustics_packages seed_ops; do
  if [ -f "$seed.py" ]; then
    echo "--- $seed.py ---"
    python "$seed.py"
  fi
done

# 3) Verify row counts.
echo ""
echo "=== Step 3: verifying ==="
python pgbootstrap.py --verify

echo ""
echo "Seeding complete."
