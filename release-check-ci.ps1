param(
  [switch]$SkipBackendSmoke = $false,
  [string]$BackendBaseUrl = "http://localhost:3000"
)

$ErrorActionPreference = "Stop"

$WorkspaceRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$BackendPath = Join-Path $WorkspaceRoot "perler-beads-backend"
$AdminPath = Join-Path $WorkspaceRoot "perler-beads-admin"
$UniappPath = Join-Path $WorkspaceRoot "perler-beads-uniapp"

$failedCount = 0

function Run-CiStep {
  param(
    [string]$Name,
    [string]$WorkingDir,
    [string]$Command
  )
  Write-Output "[CI][START] $Name"
  Push-Location $WorkingDir
  try {
    Invoke-Expression $Command
    if ($LASTEXITCODE -ne 0) {
      throw "ExitCode=$LASTEXITCODE"
    }
    Write-Output "[CI][PASS] $Name"
  } catch {
    $script:failedCount += 1
    Write-Output "[CI][FAIL] $Name :: $($_.Exception.Message)"
  } finally {
    Pop-Location
  }
}

function Run-CiNodeInline {
  param(
    [string]$Name,
    [string]$WorkingDir,
    [string]$ScriptText
  )
  Write-Output "[CI][START] $Name"
  Push-Location $WorkingDir
  try {
    node -e $ScriptText
    if ($LASTEXITCODE -ne 0) {
      throw "ExitCode=$LASTEXITCODE"
    }
    Write-Output "[CI][PASS] $Name"
  } catch {
    $script:failedCount += 1
    Write-Output "[CI][FAIL] $Name :: $($_.Exception.Message)"
  } finally {
    Pop-Location
  }
}

function Test-BackendHealth {
  param([string]$BaseUrl)
  try {
    $resp = Invoke-RestMethod -Method Get -Uri "$BaseUrl/health" -TimeoutSec 5
    return $resp.status -eq "ok"
  } catch {
    return $false
  }
}

Write-Output "[CI] Release checks started"
Write-Output "[CI] Workspace: $WorkspaceRoot"
Write-Output "[CI] BackendBaseUrl: $BackendBaseUrl"

Run-CiStep -Name "Admin lint" -WorkingDir $AdminPath -Command "npm run lint"
Run-CiStep -Name "Admin build" -WorkingDir $AdminPath -Command "npm run build"
Run-CiStep -Name "Uniapp build:h5" -WorkingDir $UniappPath -Command "npm run build:h5"

Run-CiStep -Name "Backend syntax admin.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/admin.js`""
Run-CiStep -Name "Backend syntax orders.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/orders.js`""
Run-CiStep -Name "Backend syntax coupons.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/coupons.js`""
Run-CiStep -Name "Backend syntax templates.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/templates.js`""

if (-not $SkipBackendSmoke) {
  if (Test-BackendHealth -BaseUrl $BackendBaseUrl) {
    $adminSmoke = @'
(async () => {
  const base = process.env.CI_BASE_URL + '/api';
  const login = await fetch(base + '/auth/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: 'admin', password: 'admin123' })
  });
  const loginJson = await login.json();
  if (!loginJson.success) process.exit(1);
  const token = loginJson.data.token;
  const headers = { Authorization: 'Bearer ' + token };
  const urls = ['/admin/coupons', '/admin/ai-template-jobs', '/admin/orders?limit=5', '/orders?status=shipped&limit=5'];
  for (const url of urls) {
    const r = await fetch(base + url, { headers });
    const j = await r.json();
    if (!r.ok || !j.success) process.exit(2);
  }
})();
'@
    $env:CI_BASE_URL = $BackendBaseUrl
    Run-CiNodeInline -Name "Backend admin smoke" -WorkingDir $BackendPath -ScriptText $adminSmoke

    $securitySmoke = @'
(async () => {
  const base = process.env.CI_BASE_URL + '/api';
  const login = await fetch(base + '/auth/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: 'testuser', password: 'user123' })
  });
  const j = await login.json();
  if (!j.success) process.exit(1);
  const token = j.data.token;
  const r = await fetch(base + '/coupons/admin/list', { headers: { Authorization: 'Bearer ' + token } });
  if (r.status !== 403) process.exit(3);
})();
'@
    Run-CiNodeInline -Name "Backend security smoke" -WorkingDir $BackendPath -ScriptText $securitySmoke
  } else {
    $failedCount += 1
    Write-Output "[CI][FAIL] Backend health :: backend is not reachable on $BackendBaseUrl"
  }
} else {
  Write-Output "[CI][SKIP] Backend smoke checks skipped by flag"
}

if ($failedCount -gt 0) {
  Write-Output "[CI] Release checks failed, count=$failedCount"
  exit 1
}

Write-Output "[CI] Release checks passed"
exit 0

