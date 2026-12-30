# =====================================================
# Build-OpenCode — clone, build, install, clean up
# =====================================================
function Build-OpenCode {
    $origLocation = Get-Location
    try {
        $repo    = "F:\git-sources\opencode-src"
        $target  = "D:\Programs\opencode\opencode.exe"
        $cliPath = "$repo\packages\cli"

        # ---- One-time Windows long-path fix (safe to run every time, cheap) ----
        git config --global core.longpaths true

        # ---- Clone / update ----
        if (-not (Test-Path $repo)) {
            git clone https://github.com/anomalyco/opencode.git $repo
        } else {
            Set-Location $repo
            git fetch origin dev
        }
        Set-Location $repo
        git checkout dev
        git pull

        # ---- Sanity check: confirm the CLI package actually landed ----
        if (-not (Test-Path $cliPath)) {
            Write-Host "✗ '$cliPath' is missing after checkout." -ForegroundColor Red
            Write-Host "  Packages found:" -ForegroundColor Yellow
            Get-ChildItem "$repo\packages" -Directory | Select-Object -ExpandProperty Name | Sort-Object
            Write-Host "  Either core.longpaths didn't take effect (re-clone after setting it)," -ForegroundColor Yellow
            Write-Host "  or the package has been renamed again upstream." -ForegroundColor Yellow
            return
        }

        # ---- Install deps + build (headless: skip the desktop web-UI bundle) ----
        bun install
        Set-Location $cliPath
        bun run ./script/build.ts --single --skip-web-ui

        # ---- Locate the built binary (don't hardcode platform/arch subfolder) ----
        $built = Get-ChildItem "$cliPath\dist" -Recurse -Filter "opencode.exe" -ErrorAction SilentlyContinue |
                 Select-Object -First 1

        if (-not $built) {
            Write-Host "✗ No opencode.exe found under $cliPath\dist — build failed, check output above." -ForegroundColor Red
            return   # leave dist/ in place for debugging; skip cleanup
        }

        # ---- Install: stage as .tmp, then replace destination explicitly ----
        New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
        Copy-Item $built.FullName "$target.tmp" -Force

        # If opencode.exe is currently running, Windows will have it locked —
        # close it first so neither Remove-Item nor Move-Item silently no-ops.
        Get-Process opencode -ErrorAction SilentlyContinue | Stop-Process -Force

        Remove-Item $target -Force -ErrorAction SilentlyContinue

        try {
            Move-Item "$target.tmp" $target -Force -ErrorAction Stop
            Write-Host "✓ Installed to $target ($(Get-Date -Format 'HH:mm:ss'))" -ForegroundColor Green
        } catch {
            Write-Host "✗ Install failed: $_" -ForegroundColor Red
            Write-Host "  New binary is sitting at $target.tmp — move it manually once nothing has it locked." -ForegroundColor Yellow
            return   # don't run cleanup below — leave dist/ for re-inspection
        }

        # ---- Cleanup ----
        # Always safe: the dist/ tree, once the one binary is copied out
        Remove-Item "$cliPath\dist" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "  - Removed dist\ intermediate build output" -ForegroundColor DarkGray

        # Optional — flip to $true if you don't plan to rebuild soon / are disk-constrained.
        # Keeping node_modules makes the NEXT `bun install` near-instant.
        $wipeNodeModules = $false
        if ($wipeNodeModules) {
            Get-ChildItem $repo -Recurse -Directory -Filter "node_modules" -ErrorAction SilentlyContinue |
                ForEach-Object {
                    Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                    Write-Host "  - Removed $($_.FullName)" -ForegroundColor DarkGray
                }
        }
    } finally {
        Set-Location $origLocation
    }
}

Set-Alias -Name ocb -Value Build-OpenCode