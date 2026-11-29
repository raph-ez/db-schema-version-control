# Database Schema Comparison & Version Control System - Windows setup script
# Run from the project root using: powershell -ExecutionPolicy Bypass -File .\setup.ps1

$ErrorActionPreference = "Stop"

function Test-CommandExists {
    param([string]$CommandName)
    return [bool](Get-Command $CommandName -ErrorAction SilentlyContinue)
}

Write-Host ""
Write-Host "===============================================" -ForegroundColor Cyan
Write-Host " Database Schema Version Control - Setup"
Write-Host "===============================================" -ForegroundColor Cyan
Write-Host ""

# Confirm this script is being run from the project root.
if (-not (Test-Path ".\package.json") -or -not (Test-Path ".\docker-compose.yml")) {
    Write-Host "ERROR: Run this script from the project root (the folder containing package.json and docker-compose.yml)." -ForegroundColor Red
    exit 1
}

# Check Node.js and npm.
if (-not (Test-CommandExists "node")) {
    Write-Host "ERROR: Node.js is not installed. Install the LTS version from https://nodejs.org/ and reopen PowerShell." -ForegroundColor Red
    exit 1
}
if (-not (Test-CommandExists "npm")) {
    Write-Host "ERROR: npm was not found. Reinstall Node.js (which includes npm), then reopen PowerShell." -ForegroundColor Red
    exit 1
}

Write-Host "Node.js: $(node --version)"
Write-Host "npm:     $(npm --version)"

# Check Docker CLI and Docker Engine.
if (-not (Test-CommandExists "docker")) {
    Write-Host "ERROR: Docker was not found. Install Docker Desktop and reopen PowerShell." -ForegroundColor Red
    exit 1
}

try {
    docker info *> $null
    if ($LASTEXITCODE -ne 0) { throw "Docker Engine is not responding." }
} catch {
    Write-Host "ERROR: Docker Desktop is installed but its engine is not running." -ForegroundColor Red
    Write-Host "Open Docker Desktop, wait until it says Docker is running, then run this script again."
    exit 1
}

# Verify Docker Compose is available.
docker compose version *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: Docker Compose is unavailable. Update Docker Desktop and try again." -ForegroundColor Red
    exit 1
}

# Create .env.local if it does not already exist.
if (-not (Test-Path ".\.env.local")) {
    if (-not (Test-Path ".\.env.example")) {
        Write-Host "ERROR: .env.example is missing. Cannot create .env.local." -ForegroundColor Red
        exit 1
    }

    Copy-Item ".\.env.example" ".\.env.local"
    Write-Host "Created .env.local from .env.example." -ForegroundColor Green
} else {
    Write-Host ".env.local already exists; keeping your existing configuration." -ForegroundColor Yellow
}

# Generate unique secrets only when the template placeholders are still present.
$envText = [System.IO.File]::ReadAllText((Resolve-Path ".\.env.local"))

if ($envText -match '(?m)^ENCRYPTION_SECRET=change-this-to-a-strong-32-character-secret-key\s*$') {
    $encryptionSecret = node -e "process.stdout.write(require('crypto').randomBytes(32).toString('hex'))"
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($encryptionSecret)) {
        throw "Could not generate ENCRYPTION_SECRET."
    }
    $envText = [regex]::Replace(
        $envText,
        '(?m)^ENCRYPTION_SECRET=.*$',
        "ENCRYPTION_SECRET=$encryptionSecret"
    )
    Write-Host "Generated a new ENCRYPTION_SECRET." -ForegroundColor Green
}

if ($envText -match '(?m)^NEXTAUTH_SECRET=replace-with-openssl-rand-base64-32\s*$') {
    $nextAuthSecret = node -e "process.stdout.write(require('crypto').randomBytes(32).toString('base64'))"
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($nextAuthSecret)) {
        throw "Could not generate NEXTAUTH_SECRET."
    }
    $envText = [regex]::Replace(
        $envText,
        '(?m)^NEXTAUTH_SECRET=.*$',
        "NEXTAUTH_SECRET=$nextAuthSecret"
    )
    Write-Host "Generated a new NEXTAUTH_SECRET." -ForegroundColor Green
}

# Save as UTF-8 without a BOM.
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path (Get-Location) ".env.local"), $envText, $utf8NoBom)

# Install JavaScript dependencies.
Write-Host ""
Write-Host "Installing application dependencies..." -ForegroundColor Cyan
npm install
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: npm install failed. Check the error above and try again." -ForegroundColor Red
    exit 1
}

# Start the three PostgreSQL containers defined in docker-compose.yml.
Write-Host ""
Write-Host "Starting PostgreSQL containers..." -ForegroundColor Cyan
docker compose up -d
if ($LASTEXITCODE -ne 0) {
    Write-Host "ERROR: Docker Compose could not start the databases. Check Docker Desktop and port availability." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Setup completed." -ForegroundColor Green
Write-Host "The PostgreSQL containers have been started."
Write-Host "Starting the Next.js application at http://localhost:3000 ..."
Write-Host "Press Ctrl+C to stop the development server. The database containers will remain running."
Write-Host ""

npm run dev
exit $LASTEXITCODE
