# Release check script for all three projects.
# This script runs smoke checks and prints a summary report.

param(
  [switch]$SkipBackendSmoke = $false
)

$ErrorActionPreference = "Stop"

$WorkspaceRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$BackendPath = Join-Path $WorkspaceRoot "perler-beads-backend"
$AdminPath = Join-Path $WorkspaceRoot "perler-beads-admin"
$UniappPath = Join-Path $WorkspaceRoot "perler-beads-uniapp"

$Results = New-Object System.Collections.Generic.List[object]

function Add-Result {
  param(
    [string]$Name,
    [bool]$Passed,
    [string]$Detail
  )
  $Results.Add([PSCustomObject]@{
      Name   = $Name
      Passed = $Passed
      Detail = $Detail
    })
}

function Run-Step {
  param(
    [string]$Name,
    [string]$WorkingDir,
    [string]$Command
  )
  Write-Host "`n=== $Name ===" -ForegroundColor Cyan
  Push-Location $WorkingDir
  try {
    Invoke-Expression $Command
    if ($LASTEXITCODE -ne 0) {
      throw "ExitCode=$LASTEXITCODE"
    }
    Add-Result -Name $Name -Passed $true -Detail "OK"
  } catch {
    Add-Result -Name $Name -Passed $false -Detail $_.Exception.Message
  } finally {
    Pop-Location
  }
}

function Run-NodeInline {
  param(
    [string]$Name,
    [string]$WorkingDir,
    [string]$ScriptText
  )
  Write-Host "`n=== $Name ===" -ForegroundColor Cyan
  Push-Location $WorkingDir
  try {
    node -e $ScriptText
    if ($LASTEXITCODE -ne 0) {
      throw "ExitCode=$LASTEXITCODE"
    }
    Add-Result -Name $Name -Passed $true -Detail "OK"
  } catch {
    Add-Result -Name $Name -Passed $false -Detail $_.Exception.Message
  } finally {
    Pop-Location
  }
}

function Test-BackendHealth {
  Write-Host "`n=== Backend health check ===" -ForegroundColor Cyan
  try {
    $response = Invoke-RestMethod -Method Get -Uri "http://localhost:3000/health" -TimeoutSec 5
    if ($response.status -eq "ok") {
      Add-Result -Name "Backend health check" -Passed $true -Detail "http://localhost:3000/health OK"
      return $true
    }
    Add-Result -Name "Backend health check" -Passed $false -Detail "Unexpected health response"
    return $false
  } catch {
    Add-Result -Name "Backend health check" -Passed $false -Detail "Backend is not running or unreachable"
    return $false
  }
}

Write-Host "Starting release checks..." -ForegroundColor Yellow
Write-Host "Workspace: $WorkspaceRoot"

# Admin checks
Run-Step -Name "Admin lint" -WorkingDir $AdminPath -Command "npm run lint"
Run-Step -Name "Admin build" -WorkingDir $AdminPath -Command "npm run build"

# Uniapp checks
Run-Step -Name "Uniapp build:h5" -WorkingDir $UniappPath -Command "npm run build:h5"

# Backend static checks
Run-Step -Name "Backend syntax check: admin.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/admin.js`""
Run-Step -Name "Backend syntax check: orders.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/orders.js`""
Run-Step -Name "Backend syntax check: coupons.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/coupons.js`""
Run-Step -Name "Backend syntax check: templates.js" -WorkingDir $BackendPath -Command "node --check `"src/routes/templates.js`""

if (-not $SkipBackendSmoke) {
  $healthOk = Test-BackendHealth

  if ($healthOk) {
    $adminSmoke = @'
(async () => {
  const base = 'http://localhost:3000/api';
  const login = await fetch(base + '/auth/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: 'admin', password: 'admin123' })
  });
  const loginJson = await login.json();
  if (!loginJson.success) {
    console.error('admin login failed');
    process.exit(1);
  }
  const token = loginJson.data.token;
  const headers = { Authorization: 'Bearer ' + token };
  const urls = ['/admin/coupons', '/admin/ai-template-jobs', '/admin/orders?limit=5', '/orders?status=shipped&limit=5'];
  for (const url of urls) {
    const r = await fetch(base + url, { headers });
    const j = await r.json();
    if (!r.ok || !j.success) {
      console.error('smoke failed', url, r.status);
      process.exit(2);
    }
  }
  console.log('admin smoke ok');
})();
'@
    Run-NodeInline -Name "Backend API smoke (admin)" -WorkingDir $BackendPath -ScriptText $adminSmoke

    $securitySmoke = @'
(async () => {
  const base = 'http://localhost:3000/api';
  const userLogin = await fetch(base + '/auth/login', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: 'testuser', password: 'user123' })
  });
  const uj = await userLogin.json();
  if (!uj.success) {
    console.error('user login failed');
    process.exit(1);
  }
  const uToken = uj.data.token;
  const forbidden = await fetch(base + '/coupons/admin/list', {
    headers: { Authorization: 'Bearer ' + uToken }
  });
  if (forbidden.status !== 403) {
    console.error('security check failed: coupons admin list should be 403');
    process.exit(3);
  }
  console.log('security smoke ok');
})();
'@
    Run-NodeInline -Name "Backend security smoke" -WorkingDir $BackendPath -ScriptText $securitySmoke
  } else {
    Add-Result -Name "Backend API smoke (admin)" -Passed $false -Detail "Skipped: backend not running"
    Add-Result -Name "Backend security smoke" -Passed $false -Detail "Skipped: backend not running"
  }
} else {
  Add-Result -Name "Backend API smoke (admin)" -Passed $true -Detail "Skipped by -SkipBackendSmoke"
  Add-Result -Name "Backend security smoke" -Passed $true -Detail "Skipped by -SkipBackendSmoke"
}

Write-Host "`n================ Release Check Summary ================" -ForegroundColor Yellow
$failed = $Results | Where-Object { -not $_.Passed }
foreach ($item in $Results) {
  $status = if ($item.Passed) { "PASS" } else { "FAIL" }
  $color = if ($item.Passed) { "Green" } else { "Red" }
  Write-Host ("[{0}] {1} - {2}" -f $status, $item.Name, $item.Detail) -ForegroundColor $color
}

if ($failed.Count -gt 0) {
  Write-Host "`nRelease checks failed: $($failed.Count) item(s)." -ForegroundColor Red
  exit 1
}

Write-Host "`nAll release checks passed." -ForegroundColor Green
exit 0

