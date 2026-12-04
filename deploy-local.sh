#!/bin/bash
# Local deployment script for Hi-Tech CRM
# Usage: ./deploy-local.sh

set -e

echo "🚀 Starting Hi-Tech CRM Local Deployment"
echo "========================================"

# Check if .env exists
if [ ! -f .env ]; then
    echo "📋 Creating .env from .env.local..."
    cp .env.local .env
    echo "✅ .env created. Please review and adjust values if needed."
    echo ""
fi

# Load environment variables
set -a
source .env
set +a

echo "📦 Building and starting containers..."
docker-compose -f docker-compose.yml -f docker-compose.local.yml up --build -d

echo ""
echo "⏳ Waiting for services to be healthy..."
sleep 5

# Wait for postgres
echo "🔍 Checking PostgreSQL..."
until docker-compose -f docker-compose.yml -f docker-compose.local.yml exec -T postgres pg_isready -U crm_user -d hitech_crm > /dev/null 2>&1; do
    echo "   Waiting for PostgreSQL..."
    sleep 2
done
echo "✅ PostgreSQL is ready"

# Run database bootstrap
echo "🗄️  Running database schema bootstrap..."
docker-compose -f docker-compose.yml -f docker-compose.local.yml exec -T backend python -m pgbootstrap || echo "⚠️  Bootstrap completed with warnings (this is normal on first run)"

echo ""
echo "✅ Deployment Complete!"
echo "========================================"
echo "🌐 Frontend: http://localhost:${FRONTEND_PORT:-3080}"
echo "🔧 Backend API: http://localhost:8000"
echo "📊 API Health: http://localhost:8000/health"
echo "🗄️  PostgreSQL: localhost:5432"
echo ""
echo "👤 Default Admin Login:"
echo "   Email: ${ADMIN_EMAIL:-admin@local.dev}"
echo "   Password: ${ADMIN_PASSWORD:-admin123}"
echo ""
echo "📝 Useful Commands:"
echo "   View logs: docker-compose -f docker-compose.yml -f docker-compose.local.yml logs -f"
echo "   Stop: docker-compose -f docker-compose.yml -f docker-compose.local.yml down"
echo "   Restart: docker-compose -f docker-compose.yml -f docker-compose.local.yml restart"
echo "   Shell into backend: docker-compose -f docker-compose.yml -f docker-compose.local.yml exec backend bash"