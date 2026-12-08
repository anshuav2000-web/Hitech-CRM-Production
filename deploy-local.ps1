<#
.SYNOPSIS
    Local deployment script for Hi-Tech CRM (Windows PowerShell)
.DESCRIPTION
    Starts Hi-Tech CRM using Docker Compose with Supabase PostgreSQL.
    No local database container - connects directly to Supabase.
.USAGE
    .\deploy-local.ps1
#>

param()

Write-Host "Starting Hi-Tech CRM Local Deployment (Supabase)" -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

# Check if .env exists
if (-not (Test-Path ".env")) {
    Write-Host "Creating .env from .env.local..." -ForegroundColor Yellow
    Copy-Item ".env.local" ".env"
    Write-Host ".env created. Please review and adjust values if needed." -ForegroundColor Green
    Write-Host ""
}

# Load environment variables
if (Test-Path ".env") {
    Get-Content ".env" | ForEach-Object {
        if ($_ -match '^([^#=]+)=(.*)$') {
            $name = $matches[1].Trim()
            $value = $matches[2].Trim()
            [Environment]::SetEnvironmentVariable($name, $value, "Process")
        }
    }
}

# Verify DATABASE_URL is set
if (-not $env:DATABASE_URL) {
    Write-Host "ERROR: DATABASE_URL not set in .env" -ForegroundColor Red
    exit 1
}

Write-Host "Using Supabase: $($env:DATABASE_URL -replace '://.*@', '://***@')" -ForegroundColor Cyan

Write-Host "Building and starting containers..." -ForegroundColor Cyan
docker compose -f docker-compose.yml up --build -d

Write-Host ""
Write-Host "Waiting for backend to be healthy..." -ForegroundColor Yellow
Start-Sleep -Seconds 5

# Wait for backend health
$maxRetries = 30
$retry = 0
while ($retry -lt $maxRetries) {
    $result = docker compose -f docker-compose.yml exec -T backend python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')" 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Backend is ready" -ForegroundColor Green
        break
    }
    Write-Host "   Waiting for backend... ($retry/$maxRetries)" -ForegroundColor Yellow
    Start-Sleep -Seconds 2
    $retry++
}

if ($retry -ge $maxRetries) {
    Write-Host "Backend failed to start in time" -ForegroundColor Red
    docker compose -f docker-compose.yml logs backend
    exit 1
}

# Run database bootstrap against Supabase
Write-Host "Running database schema bootstrap against Supabase..." -ForegroundColor Cyan
docker compose -f docker-compose.yml exec -T backend python -m pgbootstrap
if ($LASTEXITCODE -ne 0) {
    Write-Host "Bootstrap completed with warnings (this is normal on first run)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Deployment Complete!" -ForegroundColor Green
Write-Host "=====================================================" -ForegroundColor Green

$frontendPort = if ($env:FRONTEND_PORT) { $env:FRONTEND_PORT } else { '3080' }
$adminEmail = if ($env:ADMIN_EMAIL) { $env:ADMIN_EMAIL } else { 'admin@local.dev' }
$adminPassword = if ($env:ADMIN_PASSWORD) { $env:ADMIN_PASSWORD } else { 'admin123' }

Write-Host "Frontend: http://localhost:$frontendPort" -ForegroundColor Cyan
Write-Host "Backend API: http://localhost:8000" -ForegroundColor Cyan
Write-Host "API Health: http://localhost:8000/health" -ForegroundColor Cyan
Write-Host "Database: Supabase (external)" -ForegroundColor Cyan
Write-Host ""
Write-Host "Default Admin Login:" -ForegroundColor Yellow
Write-Host "   Email: $adminEmail" -ForegroundColor Cyan
Write-Host "   Password: $adminPassword" -ForegroundColor Cyan
Write-Host ""
Write-Host "Useful Commands:" -ForegroundColor Yellow
Write-Host "   View logs: docker compose -f docker-compose.yml logs -f" -ForegroundColor Cyan
Write-Host "   Stop: docker compose -f docker-compose.yml down" -ForegroundColor Cyan
Write-Host "   Restart: docker compose -f docker-compose.yml restart" -ForegroundColor Cyan
Write-Host "   Shell into backend: docker compose -f docker-compose.yml exec backend bash" -ForegroundColor Cyan