# =====================================================
# PowerShell Profile - All 4 Toolchains with Explicit Aliases
# =====================================================
# Philosophy:
# 1. Set PATH correctly per toolchain switch (use-msvc, use-gcc, etc.)
# 2. Create explicit aliases so you can call ANY compiler anytime
#    Example: clang-msys, gcc-msys, cl-msvc, clang-win, etc.
# Git source checkouts live at F:\git-sources (moved from D:\dev).
# D:\dev\msvc is the MSVC/Windows Kits install and intentionally stays put.
$MaximumHistoryCount = 10000

# =====================================================
# Claude Code defaults — model + effort (low = min tokens)
# =====================================================
$env:ANTHROPIC_MODEL          = "claude-sonnet-5"
$env:CLAUDE_CODE_EFFORT_LEVEL = "low"

# =====================================================
# Base Path Configuration (Tool Locations)
# =====================================================
$msvcRoot     = "D:\dev\msvc"
# $windowsSDKVersion is auto-detected below (same way as $vcToolsVersion) — no need to set it here
$clangRoot    = "D:\Programs\clang"
$cmakeRoot    = "D:\Programs\cmake"
$ninjaRoot    = "D:\Programs\ninja"
$mesonRoot    = "D:\Programs\meson"
$msys64Root   = "D:\Programs\msys64"
$nodejsRoot   = "D:\Programs\nodejs"
$vsCodeRoot   = "D:\Programs\vscode"
$perlRoot     = "D:\Programs\Perl"
$nasmRoot     = "D:\Programs\nasm"
$opensslRoot  = "D:\Programs\OpenSSL"
$mysqlRoot    = "D:\Programs\mysql"
$postgresRoot = "D:\Programs\postgre"
$sqliteRoot   = "D:\Programs\sqlite"
$bisonRoot    = "D:\Programs\winflexbison"
$jomRoot      = "D:\Programs\jom"
$mingitRoot   = "D:\Programs\MinGit"
$rustRoot     = "D:\Programs\rustup"
$cargoRoot    = "D:\Programs\cargo"
$bzip2Root    = "D:\Programs\bzip2"
$zlibRoot     = "D:\Programs\zlib"
$popplerRoot  = "D:\Programs\poppler"
$pandocRoot   = "D:\Programs\pandoc"
$libarchiveRoot = "D:\Programs\bsdtar"
$goRoot = "D:\Programs\go"
$goPath = "D:\Programs\go\workspace"   # or F:\git-sources\go-workspace if you prefer src separate
$vscoderoot = "D:\Programs\vscode"

# =====================================================
# PATH Configuration
# =====================================================
# Build PATH from scratch using only Machine + clean User PATH
$_machinePath = [System.Environment]::GetEnvironmentVariable("PATH", "Machine")
$_userPath    = [System.Environment]::GetEnvironmentVariable("PATH", "User")

$claudeCodeRoot = "$env:USERPROFILE\.local\bin"

$env:PATH = @(
    "$libarchiveRoot\bin"          # first — wins over everything
    $claudeCodeRoot                # Claude Code CLI (claude.exe)
    $_machinePath
    $_userPath
    "$msys64Root\usr\bin"
    "$msys64Root\ucrt64\bin"
    $clangRoot
    $cmakeRoot
    $ninjaRoot
    $nodejsRoot
    "$perlRoot\bin"
    $nasmRoot
    "$cargoRoot\bin"
    "$mingitRoot\cmd"
    "$mingitRoot\bin"                  # git DLLs (libiconv, libpcre2, zlib, etc.)
    "$mingitRoot\libexec\git-core"     # transport helpers: git-remote-https, git-remote-ftp, etc.
) -join ";"

# =====================================================
# Python - Direct path
# =====================================================
$pythonRoot = "D:\Programs\Python"
$hostArch   = "x64"
$targetArch = "x64"

# =====================================================
# Git SSL - point MinGit to Python's certifi CA bundle
# =====================================================
$_certCacheFile = "$env:TEMP\ps_certifi_path.txt"
if (Test-Path $_certCacheFile) {
    $_certBundle = (Get-Content $_certCacheFile -Raw).Trim()
} else {
    $_certBundle = & "$pythonRoot\python.exe" -c "import certifi; print(certifi.where())" 2>$null
    if ($_certBundle) { $_certBundle | Set-Content $_certCacheFile }
}
if ($_certBundle -and (Test-Path $_certBundle)) {
    $env:GIT_SSL_CAINFO = $_certBundle
}

# =====================================================
# Git exec-path and template dir — point explicitly to
# MinGit install so git-remote-https and friends are
# always found, regardless of what .gitconfig says.
# (Fixes: "git: 'remote-https' is not a git command")
# =====================================================
$env:GIT_EXEC_PATH    = "$mingitRoot\libexec\git-core"
$env:GIT_TEMPLATE_DIR = "$mingitRoot\share\git-core\templates"

# =====================================================
# Rustup mirror - auto-select based on WARP state
# =====================================================
$_warpTrace = & curl.exe -s --max-time 3 https://www.cloudflare.com/cdn-cgi/trace 2>&1
if ($_warpTrace -match "warp=on") {
    $env:RUSTUP_DIST_SERVER = "https://static.rust-lang.org"             # Cloudflare CDN — WARP helps
} else {
    $env:RUSTUP_DIST_SERVER = "https://cloudfront-static.rust-lang.org"  # AWS CloudFront — faster without WARP
}

# =====================================================
# Auto-detect + prune stale MSVC / Windows SDK versions
# =====================================================
# When you refresh MSVC/Windows SDK from an Insiders build, the old
# versioned folder is normally left behind alongside the new one. These
# two helpers pick the newest version folder and then delete every
# sibling folder that doesn't match it, so stale installs never pile up.

function Get-VersionDirsDescending {
    param(
        [Parameter(Mandatory)] [string]$ParentPath,
        [Parameter(Mandatory)] [string]$Pattern
    )
    Get-ChildItem -LiteralPath $ParentPath -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $Pattern } |
        Sort-Object { [version]$_.Name } -Descending
}

function Remove-StaleVersionDirs {
    param(
        [Parameter(Mandatory)] [string]$ParentPath,
        [Parameter(Mandatory)] [string]$Pattern,
        [Parameter(Mandatory)] [string]$KeepVersion,
        [Parameter(Mandatory)] [string]$Label
    )
    if (-not (Test-Path -LiteralPath $ParentPath)) { return }
    Get-ChildItem -LiteralPath $ParentPath -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $Pattern -and $_.Name -ne $KeepVersion } |
        ForEach-Object {
            Write-Host "  - Removing stale $Label folder: $($_.FullName)" -ForegroundColor DarkGray
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
}

# ---- MSVC toolset: auto-detect newest, then delete older ones ----
$_vcPattern      = '^\d+\.\d+\.\d+$'
$_vcVersionDirs  = Get-VersionDirsDescending -ParentPath "$msvcRoot\VC\Tools\MSVC" -Pattern $_vcPattern
$vcToolsVersion  = $_vcVersionDirs | Select-Object -First 1 -ExpandProperty Name
if (-not $vcToolsVersion) {
    throw "No full MSVC toolset version folder was found under $msvcRoot\VC\Tools\MSVC."
}
Remove-StaleVersionDirs -ParentPath "$msvcRoot\VC\Tools\MSVC" -Pattern $_vcPattern `
                         -KeepVersion $vcToolsVersion -Label "MSVC"

# Auto-detect Windows Kits root (11 takes priority over 10)
$windowsKitsRoot = $null
foreach ($kv in @("11","10")) {
    if (Test-Path "$msvcRoot\Windows Kits\$kv\bin") {
        $windowsKitsRoot = "$msvcRoot\Windows Kits\$kv"
        break
    }
}
if (-not $windowsKitsRoot) {
    throw "No Windows Kits bin directory was found under $msvcRoot\Windows Kits."
}

# =====================================================
# Windows Kits Registry Check (required by winres/cargo)
# =====================================================
$kitsRegKey = "HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots"
$kitsRegValue = "KitsRoot10"
$expectedKitsPath = "$windowsKitsRoot\"

$current = (Get-ItemProperty -Path $kitsRegKey -Name $kitsRegValue -ErrorAction SilentlyContinue).$kitsRegValue
if ($current -ne $expectedKitsPath) {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        New-Item -Path $kitsRegKey -Force | Out-Null
        Set-ItemProperty -Path $kitsRegKey -Name $kitsRegValue -Value $expectedKitsPath
        Write-Host "  ✓ Windows Kits registry key auto-fixed" -ForegroundColor Green
    } else {
        Write-Warning "Windows Kits registry missing — winres/cargo builds may fail!"
        Write-Warning "Run PowerShell as admin once to auto-fix, or run:"
        Write-Warning "  reg add `"HKLM\SOFTWARE\Microsoft\Windows Kits\Installed Roots`" /v KitsRoot10 /t REG_SZ /d `"$expectedKitsPath`" /f /reg:32"
    }
}

# ---- Windows SDK: auto-detect newest (from Include\), then delete older ones ----
# Windows SDK folders are 4-part versions (e.g. 10.0.28000.3231), unlike MSVC's 3-part ones.
$_sdkPattern     = '^\d+\.\d+\.\d+\.\d+$'
$_sdkAreas       = "bin", "Include", "Lib"
$_sdkVersionDirs = Get-VersionDirsDescending -ParentPath "$windowsKitsRoot\Include" -Pattern $_sdkPattern
$windowsSDKVersion = $_sdkVersionDirs | Select-Object -First 1 -ExpandProperty Name
if (-not $windowsSDKVersion) {
    throw "No Windows SDK version folder was found under $windowsKitsRoot\Include."
}
foreach ($area in $_sdkAreas) {
    Remove-StaleVersionDirs -ParentPath "$windowsKitsRoot\$area" -Pattern $_sdkPattern `
                             -KeepVersion $windowsSDKVersion -Label "Windows SDK ($area)"
}

# Safety net: confirm the detected SDK version actually exists in every area
# (in case bin/Include/Lib ever end up out of sync with each other)
foreach ($area in $_sdkAreas) {
    if (-not (Test-Path -LiteralPath "$windowsKitsRoot\$area\$windowsSDKVersion")) {
        throw "Windows SDK $windowsSDKVersion not found: $windowsKitsRoot\$area\$windowsSDKVersion"
    }
}

# Child processes (build scripts, gyp) read the SDK version from here
$env:NODE_WINSDK_VERSION = $windowsSDKVersion

# Teach npm's node-gyp to use that exact version (re-applied after npm updates)
function Update-NodeGypSdkPatch {
    $msvs = "$nodejsRoot\node_modules\npm\node_modules\node-gyp\gyp\pylib\gyp\generator\msvs.py"
    if (-not (Test-Path -LiteralPath $msvs)) { return }
    $text = [IO.File]::ReadAllText($msvs)
    if ($text.Contains('NODE_WINSDK_VERSION')) { return }
    $anchor = [regex]::Match($text, 'def _ConfigWindowsTargetPlatformVersion\(config_data, version\):\r?\n')
    if (-not $anchor.Success) {
        Write-Warning "node-gyp SDK patch not applied: function not found in $msvs"
        return
    }
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $patch = @(
        '    forced_sdk = os.environ.get("NODE_WINSDK_VERSION")'
        '    if forced_sdk:'
        '        return forced_sdk'
        ''
    ) -join $nl
    try {
        [IO.File]::WriteAllText($msvs, $text.Insert($anchor.Index + $anchor.Length, $patch),
            [Text.UTF8Encoding]::new($false))
        Write-Host "✓ node-gyp patched for exact Windows SDK version" -ForegroundColor Green
    } catch {
        Write-Warning "node-gyp SDK patch failed: $_"
    }
}
Update-NodeGypSdkPatch

$msvcBinPath = "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\bin\Host$hostArch\$targetArch"

function Update-CargoConfig {
    $config = @"
# =====================================================
# Global Cargo Config — clang-win toolchain
# Auto-generated by PowerShell profile — do not edit manually
# =====================================================

[target.x86_64-pc-windows-msvc]
linker = "$($clangRoot -replace '\\','\\')\\bin\\lld-link.exe"
ar     = "$($clangRoot -replace '\\','\\')\\bin\\llvm-lib.exe"
rustflags = [
    "-Clink-arg=/OPT:REF",
    "-Clink-arg=/OPT:ICF",
    "-Clink-arg=/LIBPATH:$($windowsKitsRoot -replace '\\','\\')\\Lib\\$windowsSDKVersion\\um\\$targetArch",
    "-Clink-arg=/LIBPATH:$($windowsKitsRoot -replace '\\','\\')\\Lib\\$windowsSDKVersion\\ucrt\\$targetArch",
    "-Clink-arg=/LIBPATH:$($msvcRoot -replace '\\','\\')\\VC\\Tools\\MSVC\\$vcToolsVersion\\lib\\$targetArch",
]

[env]
CC                         = "$($clangRoot -replace '\\','\\')\\bin\\clang-cl.exe"
CXX                        = "$($clangRoot -replace '\\','\\')\\bin\\clang-cl.exe"
AR                         = "$($clangRoot -replace '\\','\\')\\bin\\llvm-lib.exe"
CC_x86_64_pc_windows_msvc  = "$($clangRoot -replace '\\','\\')\\bin\\clang-cl.exe"
CXX_x86_64_pc_windows_msvc = "$($clangRoot -replace '\\','\\')\\bin\\clang-cl.exe"

[profile.release]
lto           = "thin"
codegen-units = 1
opt-level     = 3
"@
    $config | Set-Content "$cargoRoot\config.toml" -Encoding UTF8
    Write-Host "✓ Cargo config updated (SDK: $windowsSDKVersion, MSVC: $vcToolsVersion)" -ForegroundColor Green
}
Update-CargoConfig

# =====================================================
# Resolve preferred standalone ninja path for Windows toolchains
# Priority: standalone D:\Programs\ninja > cmake-bundled D:\Programs\cmake\bin
# MSYS2 toolchains always use their own ucrt64\bin\ninja.exe (unchanged)
# =====================================================

function Update-WinNinja {
    $savedPath    = $env:PATH
    $savedCC      = $env:CC
    $savedCXX     = $env:CXX
    $savedINCLUDE = $env:INCLUDE
    $savedLIB     = $env:LIB
    $savedCMakeC  = $env:CMAKE_C_COMPILER
    $savedCMakeCX = $env:CMAKE_CXX_COMPILER
    $savedCMakeG  = $env:CMAKE_GENERATOR
    $savedCMakeMk = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn = $env:CMAKE_LINKER
    $savedLocation = Get-Location

    try {
        use-clang-win

        $ninjaRepo = "F:\git-sources\ninja-src"

        if (Test-Path "$ninjaRepo\.git") {
            Write-Host "==> Updating ninja source..." -ForegroundColor Cyan
            git -C $ninjaRepo pull
            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ git pull failed" -ForegroundColor Red
                return
            }
        } else {
            if (Test-Path $ninjaRepo) {
                Write-Host "==> Removing invalid ninja source directory..." -ForegroundColor Yellow
                Remove-Item $ninjaRepo -Recurse -Force
            }
            Write-Host "==> Cloning ninja source..." -ForegroundColor Cyan
            git clone https://github.com/ninja-build/ninja.git $ninjaRepo
            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ git clone failed" -ForegroundColor Red
                return
            }
        }

        # Clean previous build directory
        if (Test-Path "$ninjaRepo\build") {
            Write-Host "==> Cleaning previous build..." -ForegroundColor Yellow
            Remove-Item "$ninjaRepo\build" -Recurse -Force
        }

        Write-Host "==> Configuring..." -ForegroundColor Cyan
        cmake -B "$ninjaRepo\build" -S $ninjaRepo -G Ninja `
            -DCMAKE_BUILD_TYPE=Release `
            -DCMAKE_C_COMPILER="$clangRoot\bin\clang-cl.exe" `
            -DCMAKE_CXX_COMPILER="$clangRoot\bin\clang-cl.exe" `
            -DCMAKE_LINKER="$clangRoot\bin\lld-link.exe"

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake configure failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Building..." -ForegroundColor Cyan
        cmake --build "$ninjaRepo\build" --config Release

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake build failed" -ForegroundColor Red
            return
        }

        $builtExe = "$ninjaRepo\build\ninja.exe"
        if (Test-Path $builtExe) {
            New-Item -ItemType Directory -Force -Path "$ninjaRoot\bin" | Out-Null
            Copy-Item $builtExe "$ninjaRoot\bin\ninja.exe" -Force
            Write-Host "✓ Ninja $(& "$ninjaRoot\bin\ninja.exe" --version) installed to $ninjaRoot\bin\ninja.exe" -ForegroundColor Green
        } else {
            Write-Host "✗ ninja.exe not found at $builtExe after build" -ForegroundColor Red
        }

    } finally {
        $env:PATH               = $savedPath
        $env:CC                 = $savedCC
        $env:CXX                = $savedCXX
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_C_COMPILER   = $savedCMakeC
        $env:CMAKE_CXX_COMPILER = $savedCMakeCX
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCMakeLn) { $env:CMAKE_LINKER = $savedCMakeLn }
        else { Remove-Item Env:\CMAKE_LINKER -ErrorAction SilentlyContinue }
        Set-Location $savedLocation
    }
}

function Update-SWIG {
    param(
        [switch]$SkipClone,                  # Reuse existing checkout without updating it
        [switch]$SkipClean                   # Keep existing CMake/Ninja build directory
    )

    # ---- Save current environment ----
    $savedPath       = $env:PATH
    $savedCC         = $env:CC
    $savedCXX        = $env:CXX
    $savedINCLUDE    = $env:INCLUDE
    $savedLIB        = $env:LIB
    $savedCMakeC     = $env:CMAKE_C_COMPILER
    $savedCMakeCX    = $env:CMAKE_CXX_COMPILER
    $savedCMakeG     = $env:CMAKE_GENERATOR
    $savedCMakeMk    = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn    = $env:CMAKE_LINKER
    $savedLocation   = Get-Location

    try {
        # ---- Select Windows Clang toolchain ----
        use-clang-win

        # ---- Paths ----
        $swigRepo   = "F:\git-sources\swig-src"
        $buildDir   = "$swigRepo\build"
        $installDir = "D:\Programs\swig"

        $bisonRoot = "D:\Programs\winflexbison"
        $pcreRoot  = "D:\Programs\pcre2-clang-win"

        $cmakeExe   = "$cmakeRoot\bin\cmake.exe"
        $ninjaExe   = "$ninjaRoot\bin\ninja.exe"
        $clangClExe = "$clangRoot\bin\clang-cl.exe"
        $lldLinkExe = "$clangRoot\bin\lld-link.exe"
        $llvmLibExe = "$clangRoot\bin\llvm-lib.exe"
        $llvmRanlib = "$clangRoot\bin\llvm-ranlib.exe"

        $bisonExe = "$bisonRoot\win_bison.exe"

        # ---- Required build tools ----
        $gitCommand = Get-Command git -ErrorAction SilentlyContinue
        $gitExe = if ($gitCommand) { $gitCommand.Source } else { $null }

        $toolChecks = @(
            @{ Name = "Git";       Path = $gitExe }
            @{ Name = "CMake";     Path = $cmakeExe }
            @{ Name = "Ninja";     Path = $ninjaExe }
            @{ Name = "clang-cl"; Path = $clangClExe }
            @{ Name = "lld-link"; Path = $lldLinkExe }
            @{ Name = "llvm-lib"; Path = $llvmLibExe }
        )

        foreach ($tool in $toolChecks) {
            if (-not $tool.Path -or -not (Test-Path $tool.Path)) {
                Write-Host "✗ $($tool.Name) not found: $($tool.Path)" -ForegroundColor Red
                return
            }
        }

        if (Test-Path $llvmRanlib) {
            Write-Host "✓ llvm-ranlib found" -ForegroundColor Green
        }

        Write-Host "✓ Required build tools found" -ForegroundColor Green

        # ---- Dependency checks ----
        if (-not (Test-Path $bisonExe)) {
            Write-Host "✗ Bison not found: $bisonExe" -ForegroundColor Red
            return
        }

        if (-not (Test-Path "$pcreRoot\include\pcre2.h")) {
            Write-Host "✗ PCRE2 header not found: $pcreRoot\include\pcre2.h" -ForegroundColor Red
            return
        }

        $pcreLib = @(
            "$pcreRoot\lib\pcre2-8-static.lib",
            "$pcreRoot\lib\pcre2-8.lib"
        ) | Where-Object { Test-Path $_ } | Select-Object -First 1

        if (-not $pcreLib) {
            Write-Host "✗ PCRE2 library not found under $pcreRoot\lib" -ForegroundColor Red
            return
        }

        Write-Host "✓ Bison: $bisonExe" -ForegroundColor Green
        Write-Host "✓ PCRE2: $pcreLib" -ForegroundColor Green

        # ---- Add build tools to PATH ----
        $env:PATH = "$bisonRoot;$clangRoot\bin;$ninjaRoot\bin;$cmakeRoot\bin;$env:PATH"

        # ---- Clone or update SWIG from repository default branch ----
        if ($SkipClone) {
            if (-not (Test-Path "$swigRepo\.git")) {
                Write-Host "✗ No SWIG Git checkout found at $swigRepo" -ForegroundColor Red
                return
            }

            Write-Host "==> Reusing existing SWIG checkout..." -ForegroundColor Cyan
        }
        elseif (Test-Path "$swigRepo\.git") {
            Write-Host "==> Updating SWIG from its default branch..." -ForegroundColor Cyan

            # Query the remote directly; do not depend on local origin/HEAD.
            $headInfo = @(git -C $swigRepo ls-remote --symref origin HEAD 2>$null)

            if ($LASTEXITCODE -ne 0 -or -not $headInfo) {
                Write-Host "✗ Could not query SWIG remote HEAD" -ForegroundColor Red
                return
            }

            $headLine = $headInfo |
                Where-Object { $_ -match '^ref:\s+refs/heads/([^ \t]+)\s+HEAD$' } |
                Select-Object -First 1

            if (-not $headLine -or $headLine -notmatch '^ref:\s+refs/heads/([^ \t]+)\s+HEAD$') {
                Write-Host "✗ Could not determine SWIG default branch from remote HEAD" -ForegroundColor Red
                return
            }

            $defaultBranch = $Matches[1]

            Write-Host "  Repository default branch: $defaultBranch" -ForegroundColor Cyan

            # Register the branch with the remote so git recognizes origin/<branch>
            # as a proper remote-tracking branch (not just a bare ref under refs/remotes/origin).
            git -C $swigRepo remote set-branches --add origin $defaultBranch

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ Could not register SWIG default branch with origin" -ForegroundColor Red
                return
            }

            # Normal fetch (now that origin knows about this branch) populates
            # refs/remotes/origin/<branch> AND marks it as belonging to origin.
            git -C $swigRepo fetch --prune origin $defaultBranch

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ SWIG fetch failed" -ForegroundColor Red
                return
            }

            # checkout -B from a recognized remote-tracking branch auto-sets upstream,
            # so no separate --set-upstream-to call is needed.
            git -C $swigRepo checkout -B $defaultBranch "origin/$defaultBranch"

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ Could not create/switch to $defaultBranch" -ForegroundColor Red
                return
            }

            Write-Host "✓ SWIG updated from origin/$defaultBranch" -ForegroundColor Green
        }
        else {
            if (Test-Path $swigRepo) {
                Write-Host "  Removing incomplete SWIG checkout..." -ForegroundColor Yellow
                Remove-Item $swigRepo -Recurse -Force
            }

            $parentDir = Split-Path $swigRepo -Parent
            if (-not (Test-Path $parentDir)) {
                New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
            }

            Write-Host "==> Cloning SWIG using repository default branch..." -ForegroundColor Cyan

            # No branch or version hardcoded.
            git clone --depth 1 https://github.com/swig/swig.git $swigRepo

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ SWIG clone failed" -ForegroundColor Red
                return
            }

            $remoteHead = git -C $swigRepo symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>$null

            if ($remoteHead) {
                $defaultBranch = $remoteHead -replace '^origin/', ''
                Write-Host "  Repository default branch: $defaultBranch" -ForegroundColor Cyan
            }
            else {
                Write-Host "  Git checked out the repository's default branch." -ForegroundColor Cyan
            }
        }

        # ---- Record source revision ----
        $sourceCommit = git -C $swigRepo rev-parse --short HEAD

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Could not determine SWIG source revision" -ForegroundColor Red
            return
        }

        Write-Host "✓ SWIG source revision: $sourceCommit" -ForegroundColor Green

        # ---- Clean build directory ----
        if (-not $SkipClean -and (Test-Path $buildDir)) {
            Write-Host "==> Removing previous SWIG build directory..." -ForegroundColor Yellow
            Remove-Item $buildDir -Recurse -Force
        }

        if (-not (Test-Path $buildDir)) {
            New-Item -ItemType Directory -Path $buildDir -Force | Out-Null
        }

        # ---- Configure ----
        Write-Host "==> Configuring SWIG (Git default branch)..." -ForegroundColor Cyan

        $pcreRootFwd   = $pcreRoot -replace '\\', '/'
        $pcreLibFwd    = $pcreLib -replace '\\', '/'
        $installFwd    = $installDir -replace '\\', '/'
        $swigRepoFwd   = $swigRepo -replace '\\', '/'
        $buildDirFwd   = $buildDir -replace '\\', '/'
        $clangClFwd    = $clangClExe -replace '\\', '/'
        $lldLinkFwd    = $lldLinkExe -replace '\\', '/'
        $llvmLibFwd    = $llvmLibExe -replace '\\', '/'
        $llvmRanlibFwd = $llvmRanlib -replace '\\', '/'
        $bisonExeFwd   = $bisonExe -replace '\\', '/'

        $cmakeArgs = @(
            "-S", $swigRepoFwd,
            "-B", $buildDirFwd,
            "-G", "Ninja",

            "-DCMAKE_BUILD_TYPE=Release",
            "-DCMAKE_INSTALL_PREFIX=$installFwd",

            # Clang-cl toolchain
            "-DCMAKE_C_COMPILER=$clangClFwd",
            "-DCMAKE_CXX_COMPILER=$clangClFwd",
            "-DCMAKE_LINKER=$lldLinkFwd",
            "-DCMAKE_AR=$llvmLibFwd",

            # Static MSVC CRT (/MT)
            "-DCMAKE_MSVC_RUNTIME_LIBRARY:STRING=MultiThreaded",

            # Bison
            "-DBISON_EXECUTABLE:FILEPATH=$bisonExeFwd",

            # PCRE2
            "-DPCRE2_ROOT:PATH=$pcreRootFwd",
            "-DPCRE2_INCLUDE_DIR:PATH=$pcreRootFwd/include",
            "-DPCRE2_LIBRARY:FILEPATH=$pcreLibFwd",
            "-DPCRE2_USE_STATIC_LIBS:BOOL=ON",

            # PCRE2 static linking definitions
            "-DCMAKE_C_FLAGS=/DPCRE2_STATIC",
            "-DCMAKE_CXX_FLAGS=/DPCRE2_STATIC"
        )

        if (Test-Path $llvmRanlib) {
            $cmakeArgs += "-DCMAKE_RANLIB=$llvmRanlibFwd"
        }

        if (Test-Path $llvmRanlib) {
            $cmakeArgs += "-DCMAKE_RANLIB=$llvmRanlibFwd"
            $cmakeArgs += "-DCMAKE_C_COMPILER_RANLIB=$llvmRanlibFwd"
            $cmakeArgs += "-DCMAKE_CXX_COMPILER_RANLIB=$llvmRanlibFwd"
        }
        
        & $cmakeExe @cmakeArgs

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ SWIG CMake configuration failed" -ForegroundColor Red
            return
        }

        # ---- Build ----
        Write-Host "==> Building SWIG..." -ForegroundColor Cyan

        #& $cmakeExe --build $buildDir --config Release --parallel 1
        & $ninjaExe -C $buildDir -j1

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ SWIG build failed" -ForegroundColor Red
            return
        }

        # ---- Install ----
        Write-Host "==> Installing SWIG to $installDir..." -ForegroundColor Cyan

        & $cmakeExe --install $buildDir --config Release

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ SWIG installation failed" -ForegroundColor Red
            return
        }

        # ---- Verify installation ----
        $swigExe = "$installDir\bin\swig.exe"

        if (-not (Test-Path $swigExe)) {
            Write-Host "✗ SWIG executable not found after installation: $swigExe" -ForegroundColor Red
            return
        }

        Write-Host "`n✓ SWIG installed successfully" -ForegroundColor Green
        Write-Host "  Executable: $swigExe" -ForegroundColor White
        Write-Host "  Source:     $swigRepo" -ForegroundColor White
        Write-Host "  Revision:   $sourceCommit" -ForegroundColor White

        Write-Host "`n==> SWIG version:" -ForegroundColor Cyan
        & $swigExe -version
    }
    finally {
        # ---- Restore environment and location ----
        $env:PATH               = $savedPath
        $env:CC                 = $savedCC
        $env:CXX                = $savedCXX
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_C_COMPILER   = $savedCMakeC
        $env:CMAKE_CXX_COMPILER = $savedCMakeCX
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        $env:CMAKE_LINKER       = $savedCMakeLn

        Set-Location $savedLocation
    }
}

function Update-LibLZMA {
    param(
        [switch]$SkipClone,
        [switch]$SkipClean
    )

    $repo      = "F:\git-sources\xz-src"
    $buildDir  = "$repo\build"
    $installDir = "D:\Programs\liblzma"

    $cmakeExe = "$cmakeRoot\bin\cmake.exe"
    $ninjaExe = "$ninjaRoot\bin\ninja.exe"

    $requiredTools = @(
        @{ Name = "CMake";     Path = $cmakeExe },
        @{ Name = "Ninja";     Path = $ninjaExe },
        @{ Name = "clang-cl"; Path = "$clangRoot\bin\clang-cl.exe" },
        @{ Name = "lld-link"; Path = "$clangRoot\bin\lld-link.exe" },
        @{ Name = "llvm-lib"; Path = "$clangRoot\bin\llvm-lib.exe" }
    )

    foreach ($tool in $requiredTools) {
        if (-not (Test-Path $tool.Path)) {
            throw "$($tool.Name) not found: $($tool.Path)"
        }
    }

    $envNames = @(
        "PATH",
        "INCLUDE",
        "LIB",
        "CC",
        "CXX",
        "CMAKE_C_COMPILER",
        "CMAKE_CXX_COMPILER",
        "CMAKE_GENERATOR",
        "CMAKE_MAKE_PROGRAM",
        "CMAKE_LINKER"
    )

    $savedEnv = @{}
    foreach ($name in $envNames) {
        $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name, "Process")
    }

    $oldLocation = Get-Location

    try {
        use-clang-win

        if (-not $SkipClone) {
            if (-not (Test-Path "$repo\.git")) {
                git clone https://github.com/tukaani-project/xz.git $repo
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to clone XZ Utils."
                }
            }
            else {
                Push-Location $repo
                try {
                    git fetch origin
                    if ($LASTEXITCODE -ne 0) {
                        throw "Failed to fetch XZ Utils."
                    }
                }
                finally {
                    Pop-Location
                }
            }
        }

        if (-not (Test-Path "$repo\.git")) {
            throw "XZ source checkout not found: $repo"
        }

        Push-Location $repo
        try {
            if (-not $SkipClone) {
                git checkout master
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to checkout XZ master."
                }

                git pull --ff-only origin master
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to update XZ master."
                }
            }

            if (-not $SkipClean -and (Test-Path $buildDir)) {
                Remove-Item $buildDir -Recurse -Force
            }

            New-Item -ItemType Directory -Force -Path $buildDir | Out-Null
            New-Item -ItemType Directory -Force -Path $installDir | Out-Null

            $installDirFwd = $installDir -replace '\\', '/'

            Write-Host "==> Configuring LibLZMA..." -ForegroundColor Cyan

            $cmakeArgs = @(
                "-S", $repo,
                "-B", $buildDir,
                "-G", "Ninja",

                "-DCMAKE_BUILD_TYPE=Release",
                "-DCMAKE_INSTALL_PREFIX:PATH=$installDirFwd",
                "-DCMAKE_INSTALL_BINDIR:STRING=bin",
                "-DCMAKE_INSTALL_LIBDIR:STRING=lib",
                "-DCMAKE_INSTALL_INCLUDEDIR:STRING=include",

                "-DCMAKE_C_COMPILER:FILEPATH=$clangRoot/bin/clang-cl.exe",
                "-DCMAKE_LINKER:FILEPATH=$clangRoot/bin/lld-link.exe",
                "-DCMAKE_AR:FILEPATH=$clangRoot/bin/llvm-lib.exe",

                "-DCMAKE_MSVC_RUNTIME_LIBRARY:STRING=MultiThreadedDLL",

                "-DBUILD_SHARED_LIBS:BOOL=ON",
                "-DXZ_NLS:BOOL=OFF"
            )

            & $cmakeExe @cmakeArgs
            if ($LASTEXITCODE -ne 0) {
                throw "LibLZMA CMake configuration failed."
            }

            Write-Host "==> Building LibLZMA..." -ForegroundColor Cyan

            & $cmakeExe --build $buildDir --config Release --target liblzma --parallel 2
            if ($LASTEXITCODE -ne 0) {
                throw "LibLZMA build failed."
            }

            Write-Host "==> Installing LibLZMA runtime..." -ForegroundColor Cyan

            & $cmakeExe --install $buildDir --config Release --component liblzma_Runtime
            if ($LASTEXITCODE -ne 0) {
                throw "LibLZMA runtime installation failed."
            }

            Write-Host "==> Installing LibLZMA development files..." -ForegroundColor Cyan

            & $cmakeExe --install $buildDir --config Release --component liblzma_Development
            if ($LASTEXITCODE -ne 0) {
                throw "LibLZMA development installation failed."
            }

            $header = "$installDir\include\lzma.h"
            $libs = @(
                "$installDir\lib\liblzma.lib",
                "$installDir\lib\lzma.lib"
            ) | Where-Object { Test-Path $_ }

            $dlls = @(
                Get-ChildItem "$installDir\bin" -Filter "*lzma*.dll" -ErrorAction SilentlyContinue
            )

            if (-not (Test-Path $header)) {
                throw "LibLZMA header not found: $header"
            }

            if ($libs.Count -eq 0) {
                throw "LibLZMA import library not found under $installDir\lib"
            }

            if ($dlls.Count -eq 0) {
                throw "LibLZMA DLL not found under $installDir\bin"
            }

            Write-Host "`nLibLZMA installation verified:" -ForegroundColor Green
            Write-Host "  Header: $header"
            Write-Host "  Library: $($libs[0])"
            foreach ($dll in $dlls) {
                Write-Host "  DLL: $($dll.FullName)"
            }
        }
        finally {
            Pop-Location
        }
    }
    finally {
        Set-Location $oldLocation

        foreach ($name in $envNames) {
            [Environment]::SetEnvironmentVariable(
                $name,
                $savedEnv[$name],
                "Process"
            )
        }
    }
}


# =====================================================
# Build LLVM/Clang from source (clang-win toolchain) and
# install into $clangRoot — mirrors the official LLVM
# Windows release script (llvm/utils/release/build_llvm_release.bat)
# at the given tag, single-stage (bootstraps from your
# existing clang-win install instead of stage0 MSVC).
# =====================================================

function Update-LlvmClang {
    param(
        [switch]$Full,                       # also build lldb;flang;mlir (needs Python311 + SWIG + Perl)
        [switch]$SkipClone,                  # reuse existing checkout at $llvmRepo, just reconfigure/rebuild
        [switch]$SkipClean,                  # don't wipe the ninja build dir before configuring
        [switch]$VerboseBuild,                # show every compile/link command as ninja runs it
        [int]$Jobs = 4,                       # ninja -j: parallel build workers (tuned for 4-core/7GB RAM host)
        [switch]$UseMsvc                      # build the host toolchain with cl.exe/link.exe/lib.exe instead of clang-cl/lld-link/llvm-lib, in a separate build-msvc dir
    )

    $savedPath     = $env:PATH
    $savedCC       = $env:CC
    $savedCXX      = $env:CXX
    $savedINCLUDE  = $env:INCLUDE
    $savedLIB      = $env:LIB
    $savedCMakeC   = $env:CMAKE_C_COMPILER
    $savedCMakeCX  = $env:CMAKE_CXX_COMPILER
    $savedCMakeG   = $env:CMAKE_GENERATOR
    $savedCMakeMk  = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn  = $env:CMAKE_LINKER
    $savedZlibRootEnv    = $env:ZLIB_ROOT
    $savedZstdRootEnv    = $env:ZSTD_ROOT
    $savedLibxml2RootEnv = $env:LIBXML2_ROOT
    $savedLocation = Get-Location

    try {
        if ($UseMsvc) {
            use-msvc

            # ---- Required build tools (MSVC host toolchain) ----
            $toolChecks = @(
                @{ Name = "CMake";  Path = "$cmakeRoot\bin\cmake.exe" }
                @{ Name = "Ninja";  Path = "$ninjaRoot\bin\ninja.exe" }
                @{ Name = "cl.exe";   Path = "$msvcBinPath\cl.exe" }
                @{ Name = "link.exe"; Path = "$msvcBinPath\link.exe" }
                @{ Name = "lib.exe";  Path = "$msvcBinPath\lib.exe" }
            )
        } else {
            use-clang-win

            # ---- Required build tools (clang-cl host toolchain) ----
            $toolChecks = @(
                @{ Name = "CMake";       Path = "$cmakeRoot\bin\cmake.exe" }
                @{ Name = "Ninja";       Path = "$ninjaRoot\bin\ninja.exe" }
                @{ Name = "clang-cl";   Path = "$clangRoot\bin\clang-cl.exe" }
                @{ Name = "lld-link";   Path = "$clangRoot\bin\lld-link.exe" }
                @{ Name = "llvm-lib";   Path = "$clangRoot\bin\llvm-lib.exe" }
            )
        }

        foreach ($tool in $toolChecks) {
            if (-not (Test-Path $tool.Path)) {
                Write-Host "✗ $($tool.Name) not found: $($tool.Path)" -ForegroundColor Red
                return
            }
        }

        Write-Host "✓ Required build tools found" -ForegroundColor Green

        $branch     = "main"
        $llvmRepo   = "F:\git-sources\llvm-project-src"
        # Separate build dir for the MSVC-toolchain experiment so it can't
        # clobber or be clobbered by the normal clang-cl build's progress.
        $buildDir   = if ($UseMsvc) { "$llvmRepo\build-msvc" } else { "$llvmRepo\build" }
        $installDir = $clangRoot

        # Defined explicitly here (not inherited from elsewhere in the profile)
        # so this function can't silently break if $zlibRoot/$zstdRoot/$libxml2Root
        # aren't set as persistent script-scope variables in a fresh session.
        if (-not $zlibRoot)    { $zlibRoot    = "D:\Programs\zlib" }
        if (-not $zstdRoot)    { $zstdRoot    = "D:\Programs\zstd" }
        if (-not $libxml2Root) { $libxml2Root = "D:\Programs\libxml2" }

        $depChecks = @(
            @{ Name = "zlib include";    Path = "$zlibRoot\include" }
            @{ Name = "zlib lib";        Path = "$zlibRoot\lib\z.lib" }
            @{ Name = "zstd include";    Path = "$zstdRoot\include" }
            @{ Name = "zstd lib";        Path = "$zstdRoot\lib\zstd.lib" }
            @{ Name = "libxml2 include"; Path = "$libxml2Root\include\libxml2" }
            @{ Name = "libxml2 lib";     Path = "$libxml2Root\lib\libxml2.lib" }
        )
        $depsOk = $true
        foreach ($d in $depChecks) {
            if (-not (Test-Path $d.Path)) {
                Write-Host "✗ $($d.Name) not found at $($d.Path)" -ForegroundColor Red
                $depsOk = $false
            }
        }
        if (-not $depsOk) { return }

        # CMake re-embeds these dependency-root paths as literal strings inside
        # LLVMConfig.cmake, which downstream nested configures (compiler-rt,
        # openmp runtimes) later re-parse. Backslashes there get misread as
        # escape sequences (e.g. \P), so use forward slashes for any path
        # that gets passed to find_package()-style -D flags.
        $zlibRootFwd    = $zlibRoot    -replace '\\', '/'
        $zstdRootFwd    = $zstdRoot    -replace '\\', '/'
        $libxml2RootFwd = $libxml2Root -replace '\\', '/'

        # find_package(ZLIB/zstd/LibXml2) can internally re-derive and cache a
        # backslash-form root (from the native-normalized _INCLUDE_DIR/_LIBRARY
        # values) regardless of the forward-slash -D flags below, and that's
        # what leaks into the generated LLVMConfig.cmake and breaks the nested
        # compiler-rt/openmp configure. Setting these env vars gives find_package
        # a forward-slash root to use directly instead of re-deriving one.
        $env:ZLIB_ROOT    = $zlibRootFwd
        $env:ZSTD_ROOT    = $zstdRootFwd
        $env:LIBXML2_ROOT = $libxml2RootFwd
        $env:MSVC_DIA_SDK_DIR = 'D:\dev\msvc\DIA SDK'

        # ---- 1. Clone or update source, tracking upstream main ----
        if ($SkipClone) {
            if (-not (Test-Path "$llvmRepo\.git")) {
                Write-Host "✗ -SkipClone given but no checkout found at $llvmRepo" -ForegroundColor Red
                return
            }
            Write-Host "==> Reusing existing checkout at $llvmRepo (skipping update)..." -ForegroundColor Cyan
        }
        elseif (Test-Path "$llvmRepo\.git") {
            Write-Host "==> Fetching latest upstream LLVM main..." -ForegroundColor Cyan

            # Ensure origin fetches the main branch, not an old release tag.
            git -C $llvmRepo config remote.origin.fetch `
                "+refs/heads/main:refs/remotes/origin/main"

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ Failed to configure origin fetch refspec" -ForegroundColor Red
                return
            }

            # Fetch the latest upstream main commit.
            git -C $llvmRepo fetch --depth 1 origin `
                +refs/heads/main:refs/remotes/origin/main

            if ($LASTEXITCODE -ne 0) {
                throw "Failed to fetch upstream LLVM main."
            }

            git -C $llvmRepo checkout --force -B main refs/remotes/origin/main

            if ($LASTEXITCODE -ne 0) {
                throw "Failed to switch to upstream LLVM main."
            }
            # Establish upstream tracking.
            git -C $llvmRepo branch --set-upstream-to=origin/main main

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ Failed to set main upstream tracking" -ForegroundColor Red
                return
            }

            Write-Host "✓ Local main synchronized with upstream origin/main" -ForegroundColor Green
        }
        else {
            if (Test-Path $llvmRepo) {
                Write-Host "==> Removing invalid llvm-project source directory..." -ForegroundColor Yellow
                Remove-Item $llvmRepo -Recurse -Force
            }

            Write-Host "==> Cloning latest llvm-project main (shallow)..." -ForegroundColor Cyan

            git clone --depth 1 --single-branch --branch main `
                https://github.com/llvm/llvm-project.git $llvmRepo

            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ git clone failed" -ForegroundColor Red
                return
            }
        }

        $sourceCommit = git -C $llvmRepo rev-parse --short HEAD
        Write-Host "✓ LLVM source revision: $sourceCommit" -ForegroundColor Green


        # ---- 3. Clean previous build directory ----
        if ((-not $SkipClean) -and (Test-Path $buildDir)) {
            Write-Host "==> Cleaning previous build directory..." -ForegroundColor Yellow
            Remove-Item $buildDir -Recurse -Force
        }

        # ---- 4. Configure ----
        $projects = if ($Full) {
            "clang;clang-tools-extra;lld;lldb;flang;mlir;polly"
        } else {
            "clang;clang-tools-extra;lld;lldb;flang;polly"
        }

        Write-Host "==> Configuring LLVM/Clang from upstream $branch ($sourceCommit) (projects: $projects)..." -ForegroundColor Cyan
        $cmakeArgs = @(
            "-S", "$llvmRepo\llvm", "-B", $buildDir, "-G", "Ninja",
            "-DCMAKE_MAKE_PROGRAM=$ninjaRoot\bin\ninja.exe",
            "-DCMAKE_BUILD_TYPE=Release",

            # ============================================================
            # Toolchain: Windows x64, clang-cl+LLD normally, or plain MSVC
            # (cl.exe/link.exe/lib.exe) under -UseMsvc for isolating
            # whether a crash is specific to the clang-cl host toolchain.
            # ============================================================
            $(if ($UseMsvc) {
                "-DCMAKE_C_COMPILER=$msvcBinPath\cl.exe"
                "-DCMAKE_CXX_COMPILER=$msvcBinPath\cl.exe"
                # No -DCMAKE_LINKER/-DCMAKE_AR override: CMake finds
                # link.exe/lib.exe itself once cl.exe is the compiler.
            } else {
                "-DCMAKE_C_COMPILER=$clangRoot\bin\clang-cl.exe"
                "-DCMAKE_CXX_COMPILER=$clangRoot\bin\clang-cl.exe"
                "-DCMAKE_LINKER=$clangRoot\bin\lld-link.exe"
                "-DCMAKE_AR=$clangRoot\bin\llvm-lib.exe"
            }),

            # Static MSVC CRT (/MT), required by integrated CRT allocator
            "-DCMAKE_MSVC_RUNTIME_LIBRARY:STRING=MultiThreaded",

            "-DPython3_FIND_REGISTRY=NEVER",

            # ============================================================
            # Windows DIA SDK
            # ============================================================
            "-DMSVC_DIA_SDK_DIR:PATH=D:/dev/msvc/DIA SDK",

            "-DRUNTIMES_CMAKE_ARGS:STRING=-DMSVC_DIA_SDK_DIR:PATH=D:/dev/msvc/DIA SDK;-DLIBLZMA_INCLUDE_DIR:PATH=D:/Programs/liblzma/include;-DLIBLZMA_LIBRARY_RELEASE:FILEPATH=D:/Programs/liblzma/lib/lzma.lib;-DLIBLZMA_LIBRARY_DEBUG:FILEPATH=D:/Programs/liblzma/lib/lzma.lib",

            "-DBUILTINS_CMAKE_ARGS:STRING=-DMSVC_DIA_SDK_DIR:PATH=D:/dev/msvc/DIA SDK;-DLIBLZMA_INCLUDE_DIR:PATH=D:/Programs/liblzma/include;-DLIBLZMA_LIBRARY_RELEASE:FILEPATH=D:/Programs/liblzma/lib/lzma.lib;-DLIBLZMA_LIBRARY_DEBUG:FILEPATH=D:/Programs/liblzma/lib/lzma.lib",

            # ============================================================
            # LLVM configuration
            # ============================================================
            "-DLLVM_ENABLE_ASSERTIONS:BOOL=OFF",
            "-DLLVM_ENABLE_RTTI:BOOL=OFF",
            "-DLLVM_ENABLE_EH:BOOL=OFF",
            "-DLLVM_ENABLE_FFI:BOOL=OFF",
            "-DLLVM_ENABLE_LIBEDIT:BOOL=OFF",
            "-DLLVM_ENABLE_LIBPFM:BOOL=OFF",
            "-DLLVM_ENABLE_EXPENSIVE_CHECKS:BOOL=OFF",

            "-DLLVM_ENABLE_WARNINGS:BOOL=ON",
            "-DLLVM_ENABLE_WARNING_SUPPRESSIONS:BOOL=ON",
            "-DLLVM_ENABLE_THREADS:BOOL=ON",
            "-DLLVM_ENABLE_UNWIND_TABLES:BOOL=ON",

            "-DLLVM_INSTALL_TOOLCHAIN_ONLY:BOOL=OFF",

            # ============================================================
            # Static LLVM component libraries + shared LLVM DLL
            # ============================================================

            # Windows MSVC toolchain requires this OFF.
            # LLVM component libraries are built as static .lib files.
            "-DBUILD_SHARED_LIBS:BOOL=OFF",

            # Enable the monolithic LLVM shared library.
            # LLVM_BUILD_LLVM_DYLIB_VIS enables the Windows visibility
            # configuration needed to build the DLL with MSVC-compatible tools.
            "-DLLVM_BUILD_LLVM_DYLIB:BOOL=ON",
            "-DLLVM_BUILD_LLVM_DYLIB_VIS:BOOL=ON",
            "-DLLVM_DYLIB_EXPORT_INLINES:BOOL=ON",

            # Link supported LLVM tools against the shared LLVM library.
            "-DLLVM_LINK_LLVM_DYLIB:BOOL=ON",

            # Include all LLVM components in the monolithic DLL.
            "-DLLVM_DYLIB_COMPONENTS:STRING=all",

            # Windows LLVM C API DLL.
            "-DLLVM_BUILD_LLVM_C_DYLIB:BOOL=ON",

            # ============================================================
            # Clang static component libraries + clang-cpp DLL
            # ============================================================
            # Static .lib component libraries are still built regardless;
            # this only switches what clang.exe/tools link against, giving
            # us a clang-cpp.dll alongside the existing static libs.
            "-DCLANG_LINK_CLANG_DYLIB:BOOL=ON",

            # libclang C API: shared libclang.dll (LLVM's Windows CMake logic
            # can't produce both a static libclang.lib and shared libclang.dll
            # at once, so LIBCLANG_BUILD_STATIC is left at its default OFF).

            # ============================================================
            # Installation
            # ============================================================
            "-DCMAKE_INSTALL_PREFIX=$installDir",

            # ============================================================
            # LLVM targets
            # ============================================================
            "-DLLVM_TARGETS_TO_BUILD=AArch64;ARM;X86;BPF;WebAssembly;RISCV;NVPTX",

            # ============================================================
            # XML
            # ============================================================
            "-DLLVM_ENABLE_LIBXML2=FORCE_ON",
            "-DLIBXML2_INCLUDE_DIR=$libxml2RootFwd/include/libxml2",
            "-DLIBXML2_LIBRARY=$libxml2RootFwd/lib/libxml2.lib",
            #"-DLibXml2_DIR=$libxml2RootFwd/lib/cmake/libxml2",

            # ============================================================
            # ZLIB
            # ============================================================
            "-DLLVM_ENABLE_ZLIB=FORCE_ON",
            "-DZLIB_ROOT:PATH=$zlibRootFwd",
            "-DZLIB_INCLUDE_DIR:PATH=$zlibRootFwd/include",
            "-DZLIB_LIBRARY:FILEPATH=$zlibRootFwd/lib/z.lib",

            # ============================================================
            # ZSTD
            # ============================================================
            "-DLLVM_ENABLE_ZSTD=FORCE_ON",
            "-Dzstd_DIR=$zstdRootFwd/lib/cmake/zstd",
            "-Dzstd_INCLUDE_DIR=$zstdRootFwd/include",
            "-Dzstd_LIBRARY=$zstdRootFwd/lib/zstd.lib",

            # ============================================================
            # Other LLVM options
            # ============================================================
            "-DLLVM_ENABLE_TELEMETRY:BOOL=ON",

            # ON: testing whether mlir-linalg-ods-yaml-gen.exe's
            # STATUS_HEAP_CORRUPTION (0xC0000374) is specific to the
            # clang-cl host toolchain by rebuilding under -UseMsvc
            # (cl.exe/link.exe) instead. If it still crashes under plain
            # MSVC too, rpmalloc itself is implicated, not clang-cl.
            "-DLLVM_ENABLE_RPMALLOC:BOOL=ON",

            "-DLLVM_ENABLE_PROJECTS=$projects",
            "-DLLVM_ENABLE_RUNTIMES=compiler-rt;openmp",
            "-DCOMPILER_RT_DEFAULT_TARGET_ONLY:BOOL=ON",

            "-DCLANG_DEFAULT_LINKER=lld"
        )

        if ($VerboseBuild) {
            $cmakeArgs += "-DCMAKE_VERBOSE_MAKEFILE:BOOL=ON"
        }


        # ---- Optional dependencies: SWIG and LibLZMA ----

        $swigExe = "D:/Programs/swig/bin/swig.exe"
        if (Test-Path $swigExe) {
            $cmakeArgs += "-DSWIG_EXECUTABLE:FILEPATH=$swigExe"
            $cmakeArgs += "-DLLDB_ENABLE_PYTHON:BOOL=ON"
            Write-Host "  SWIG found: $swigExe" -ForegroundColor Cyan
        } else {
            Write-Host "  SWIG not found — LLDB scripting bindings unavailable" -ForegroundColor Yellow
        }

        $lzmaRoot = "D:/Programs/liblzma"
        $lzmaLib = @(
            "$lzmaRoot/lib/lzma.lib",
            "$lzmaRoot/lib/liblzma.lib"
        ) | Where-Object { Test-Path $_ } | Select-Object -First 1

        if ((Test-Path "$lzmaRoot/include/lzma.h") -and $lzmaLib) {
            $cmakeArgs += "-DLLVM_ENABLE_LZMA:STRING=FORCE_ON"
            $cmakeArgs += "-DLIBLZMA_INCLUDE_DIR:PATH=$lzmaRoot/include"
            $cmakeArgs += "-DLIBLZMA_LIBRARY:FILEPATH=$lzmaLib"
            Write-Host "  LibLZMA found: $lzmaLib" -ForegroundColor Cyan
        } else {
            Write-Host "  LibLZMA not found — LZMA support unavailable" -ForegroundColor Yellow
        }


        if ($Full) {
            $cmakeArgs += @(
                "-DLLDB_RELOCATABLE_PYTHON=1",
                "-DLLDB_EMBED_PYTHON_HOME=OFF",
                "-DPYTHON_HOME=$pythonRoot"
            )
        }

        # DIA SDK (needed for llvm-pdbutil / PDB debug-info support via lldb/DebugInfoPDB).
        # DIASupport.h pulls in <atlbase.h>, which lives in a separate MSVC
        # component (atlmfc) not on the INCLUDE path that use-clang-win builds —
        # so both paths must be added together or the build fails on PDB.cpp.
        $diaSdkDir = ("$msvcRoot\DIA SDK") -replace '\\', '/'
        if (Test-Path "$msvcRoot\DIA SDK") {
            $atlIncludeDir = "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\atlmfc\include"
            $atlLibDir     = "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\atlmfc\lib\$targetArch"
            if (Test-Path $atlIncludeDir) {
                $env:INCLUDE += ";$atlIncludeDir"
                $env:LIB     += ";$atlLibDir"
                $cmakeArgs += "-DMSVC_DIA_SDK_DIR=$diaSdkDir"
                Write-Host "  DIA SDK found at $diaSdkDir (ATL headers added)" -ForegroundColor Cyan
            } else {
                Write-Host "  ⚠ DIA SDK found but ATL/MFC component not installed — skipping DIA support" -ForegroundColor Yellow
                Write-Host "    Install via VS Installer: 'C++ ATL for latest v143 build tools'" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  DIA SDK not found at $diaSdkDir — LLVM_ENABLE_DIA_SDK will stay unavailable" -ForegroundColor Yellow
        }

        cmake @cmakeArgs
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake configure failed" -ForegroundColor Red
            return
        }

        # ---- 5. Build ----
        # Up to 3 attempts: with LLVM_ENABLE_RPMALLOC on, build-time generator
        # tools (e.g. mlir-tblgen) have occasionally hit transient
        # STATUS_HEAP_CORRUPTION (0xC0000374) crashes under memory pressure.
        # ninja -k 0 keeps going past a failed edge instead of stopping the
        # whole build, and a plain re-run only re-executes the edges that
        # didn't finish, so a transient crash is usually resolved by retrying.
        Write-Host "==> Building with $Jobs parallel ninja workers (this takes a while)..." -ForegroundColor Cyan
        $buildAttempt = 0
        $buildOk = $false
        do {
            $buildAttempt++
            if ($VerboseBuild) {
                cmake --build $buildDir --config Release --parallel $Jobs -- -k 0 -v
            } else {
                cmake --build $buildDir --config Release --parallel $Jobs -- -k 0
            }
            if ($LASTEXITCODE -eq 0) {
                $buildOk = $true
            } else {
                Write-Host "  ⚠ Build attempt $buildAttempt failed (exit $LASTEXITCODE) — retrying..." -ForegroundColor Yellow
            }
        } while (-not $buildOk -and $buildAttempt -lt 3)

        if (-not $buildOk) {
            Write-Host "✗ Build failed after $buildAttempt attempts" -ForegroundColor Red
            return
        }

        # ---- 6. Back up the current install, now that build has succeeded ----
        # IMPORTANT: this must happen AFTER the build, not before — the build
        # itself runs clang-cl.exe/lld-link.exe out of $installDir\bin on every
        # compile/link step, so renaming it away earlier would break the build.
        if (Test-Path $installDir) {
            $backupDir = "$installDir-backup-$(Get-Date -Format yyyyMMdd-HHmmss)"
            Write-Host "==> Backing up current install to $backupDir..." -ForegroundColor Yellow
            Rename-Item $installDir $backupDir -Force
        }

        # ---- 7. Install into $clangRoot ----
        Write-Host "==> Installing to $installDir..." -ForegroundColor Cyan
        cmake --install $buildDir
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Install failed" -ForegroundColor Red
            return
        }

        # ---- 8. Sanity check, same as the official release script ----
        $llvmConfigExe = "$installDir\bin\llvm-config.exe"
        if (Test-Path $llvmConfigExe) {
            $bindir = & $llvmConfigExe --bindir
            $mode   = & $llvmConfigExe --assertion-mode --build-mode --targets-built
            $installedVersion = & "$installDir\bin\clang.exe" --version |
                Select-Object -First 1
            Write-Host "✓ $installedVersion installed to $installDir" -ForegroundColor Green
            Write-Host "  bindir: $bindir" -ForegroundColor White
            Write-Host "  $mode" -ForegroundColor White
        } else {
            Write-Host "✗ llvm-config.exe not found at $llvmConfigExe after install" -ForegroundColor Red
        }

    } finally {
        $env:PATH               = $savedPath
        $env:CC                 = $savedCC
        $env:CXX                = $savedCXX
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_C_COMPILER   = $savedCMakeC
        $env:CMAKE_CXX_COMPILER = $savedCMakeCX
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCMakeLn) { $env:CMAKE_LINKER = $savedCMakeLn }
        else { Remove-Item Env:\CMAKE_LINKER -ErrorAction SilentlyContinue }
        if ($savedZlibRootEnv)    { $env:ZLIB_ROOT    = $savedZlibRootEnv }    else { Remove-Item Env:\ZLIB_ROOT -ErrorAction SilentlyContinue }
        if ($savedZstdRootEnv)    { $env:ZSTD_ROOT    = $savedZstdRootEnv }    else { Remove-Item Env:\ZSTD_ROOT -ErrorAction SilentlyContinue }
        if ($savedLibxml2RootEnv) { $env:LIBXML2_ROOT = $savedLibxml2RootEnv } else { Remove-Item Env:\LIBXML2_ROOT -ErrorAction SilentlyContinue }
        Set-Location $savedLocation
    }
}
Set-Alias -Name update-llvm -Value Update-LlvmClang

# Resolve preferred meson path
# Priority: standalone D:\Programs\meson > pip D:\Programs\Python\Scripts

function Update-WinMeson {
    param([switch]$Update)
    if ($Update) {
        # Point git to Python's certifi CA bundle to fix TLS on MinGit
        $certBundle = & "$pythonRoot\python.exe" -c "import certifi; print(certifi.where())" 2>$null
        if ($certBundle -and (Test-Path $certBundle)) { $env:GIT_SSL_CAINFO = $certBundle }

        $mesonSrc = "F:\git-sources\meson-src"
        if (Test-Path "$mesonSrc\.git") {
            Write-Host "==> Updating meson source..." -ForegroundColor Cyan
            git -C $mesonSrc pull
        } else {
            if (Test-Path $mesonSrc) {
                Write-Host "==> Removing incomplete meson source directory..." -ForegroundColor Yellow
                Remove-Item $mesonSrc -Recurse -Force
            }
            Write-Host "==> Cloning meson source..." -ForegroundColor Cyan
            git clone https://github.com/mesonbuild/meson.git $mesonSrc
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "git pull/clone failed (exit $LASTEXITCODE) — meson.pyz will NOT be updated"
            Set-Location D:\
            return
        }
        Set-Location $mesonSrc
        & "$pythonRoot\python.exe" packaging\create_zipapp.py --outfile "$mesonRoot\meson.pyz" --compress
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "create_zipapp.py failed — meson.pyz NOT updated"
            Set-Location D:\
            return
        }
        Write-Host "✓ Meson updated to $(& "$pythonRoot\python.exe" "$mesonRoot\meson.pyz" --version)" -ForegroundColor Green
        Set-Location D:\

        # Rebuild shim exe after update so it stays in sync
        Remove-Item "$mesonRoot\meson.exe" -Force -ErrorAction SilentlyContinue
        if (Test-Path "$mesonRoot\meson.exe") {
            Write-Warning "meson.exe is in use and could not be replaced — close any running meson/pip and retry"
        }
    }

    # Create meson.exe shim if it doesn't exist.
    # The shim runs meson.pyz but tells Meson that *meson.exe* is the launcher, so build.ninja
    # records a real Windows executable (a .pyz cannot be started by CreateProcess).
    if (-not (Test-Path "$mesonRoot\meson.exe")) {
        $shimScript = "$env:TEMP\meson_shim.py"
        Set-Content $shimScript @"
import sys, subprocess

SELF = r'$mesonRoot\meson.exe'
PYZ  = r'$mesonRoot\meson.pyz'
PY   = r'$pythonRoot\python.exe'

code = (
    "import sys; sys.path.insert(0, sys.argv[1]); "
    "from mesonbuild import mesonmain; "
    "sys.exit(mesonmain.run(sys.argv[3:], sys.argv[2]))"
)
result = subprocess.run([PY, '-c', code, PYZ, SELF] + sys.argv[1:], check=False)
sys.exit(result.returncode)
"@
        $shimLog = "$env:TEMP\meson_shim_build.log"
        & "$pythonRoot\python.exe" -m PyInstaller --onefile --name meson_git $shimScript `
            --distpath "$mesonRoot" --workpath "$env:TEMP\meson_shim_build" --specpath "$env:TEMP" -y *> $shimLog

        if (Test-Path "$mesonRoot\meson_git.exe") {
            Rename-Item "$mesonRoot\meson_git.exe" "$mesonRoot\meson.exe" -Force
            $ver = & "$mesonRoot\meson.exe" --version 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host "✓ meson.exe shim created (reports $ver)" -ForegroundColor Green
            } else {
                Write-Warning "meson.exe shim built but '--version' failed: $ver"
            }
        } else {
            Write-Warning "PyInstaller failed — meson.exe NOT created. See $shimLog"
        }
    }

    if (Test-Path "$mesonRoot\meson.exe") { return "$mesonRoot\meson.exe" }
    if (Test-Path "$mesonRoot\meson.cmd") { return "$mesonRoot\meson.cmd" }
    if (Test-Path "$mesonRoot\meson.pyz") { return "$mesonRoot\meson.pyz" }
    if (Test-Path "$pythonRoot\Scripts\meson.exe") { return "$pythonRoot\Scripts\meson.exe" }
    return $null
}

# =====================================================
# Added: Update-WinCmake function to build cmake from source via clang-win
# Added: cmake-src expected at F:\git-sources\cmake-src (git clone https://gitlab.kitware.com/cmake/cmake)
# Changed: cmake --install targets $cmakeRoot (D:\Programs\cmake) — overwrites in place
# =====================================================

function Update-WinCmake {
    $warpCli = "C:\Program Files\Cloudflare\Cloudflare WARP\warp-cli.exe"
    $warpWasConnected = $false
    if (Test-Path $warpCli) {
        $trace = & curl.exe -s --max-time 3 https://www.cloudflare.com/cdn-cgi/trace 2>&1
        if ($trace -match "warp=on") {
            $warpWasConnected = $true
            Write-Host "  WARP already active (confirmed warp=on)" -ForegroundColor Cyan
        } else {
            & $warpCli disconnect | Out-Null
            Start-Sleep -Seconds 1
            & $warpCli connect | Out-Null
            Write-Host "  WARP connecting..." -ForegroundColor Cyan
            $elapsed = 0
            do {
                Start-Sleep -Seconds 1
                $elapsed++
                $trace = & curl.exe -s --max-time 3 https://www.cloudflare.com/cdn-cgi/trace 2>&1
            } until (($trace -match "warp=on") -or ($elapsed -ge 15))
            if ($trace -match "warp=on") {
                Write-Host "  ✓ WARP tunnel confirmed (warp=on)" -ForegroundColor Green
            } else {
                Write-Warning "WARP tunnel not confirmed after 15s — proceeding anyway"
            }
        }
    } else {
        Write-Warning "warp-cli not found at $warpCli"
    }

    $savedPath    = $env:PATH
    $savedCC      = $env:CC
    $savedCXX     = $env:CXX
    $savedINCLUDE = $env:INCLUDE
    $savedLIB     = $env:LIB
    $savedCMakeG  = $env:CMAKE_GENERATOR
    $savedCMakeMk = $env:CMAKE_MAKE_PROGRAM

    try {
        if (-not (Test-Path F:\git-sources\cmake-src)) {
            Write-Host "  No existing repo found — cloning fresh..." -ForegroundColor Cyan
            git clone https://gitlab.kitware.com/cmake/cmake F:\git-sources\cmake-src
        } else {
            $isValidRepo = & git -C F:\git-sources\cmake-src rev-parse --git-dir 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Host "  Incomplete clone detected — removing and re-cloning..." -ForegroundColor Yellow
                Remove-Item F:\git-sources\cmake-src -Recurse -Force
                git clone https://gitlab.kitware.com/cmake/cmake F:\git-sources\cmake-src
            } else {
                Write-Host "  Existing repo found — pulling latest..." -ForegroundColor Cyan
                git -C F:\git-sources\cmake-src fetch --all --tags --prune
                git -C F:\git-sources\cmake-src checkout master
                git -C F:\git-sources\cmake-src reset --hard origin/master
                if ($LASTEXITCODE -ne 0) {
                    Write-Warning "Failed to update cmake-src to latest master — build will use existing (possibly stale) source!"
                } else {
                    Write-Host "  ✓ Updated to $(git -C F:\git-sources\cmake-src rev-parse --short HEAD)" -ForegroundColor Green
                }
            }
        }

        use-clang-win
        Set-Location F:\git-sources\cmake-src

        # Wipe any existing build dir so a stale CMakeCache/compiler-detection
        # cache (e.g. an old Windows SDK path) can never silently survive a
        # reconfigure — this is a from-scratch build every run, not iterative
        # local development, so there's no benefit to reusing it.
        if (Test-Path build) {
            Write-Host "  Removing stale build directory to force full reconfigure..." -ForegroundColor Yellow
            Remove-Item build -Recurse -Force
        }

        cmake -B build -G Ninja `
          -DCMAKE_BUILD_TYPE=Release `
          -DCMAKE_C_COMPILER="$clangRoot\bin\clang-cl.exe" `
          -DCMAKE_CXX_COMPILER="$clangRoot\bin\clang-cl.exe" `
          -DCMAKE_LINKER="$clangRoot\bin\lld-link.exe" `
          -DCMAKE_INSTALL_PREFIX="D:\Programs\cmake" 2>&1 |
          Tee-Object -FilePath "F:\git-sources\cmake-src\configure.log"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "`n--- CONFIGURE FAILED. Errors found: ---" -ForegroundColor Red
            Select-String -Path "F:\git-sources\cmake-src\configure.log" -Pattern "error" -CaseSensitive:$false |
                ForEach-Object { $_.Line }
            throw "cmake configure failed with exit code $LASTEXITCODE"
        }

        cmake --build build --config Release --parallel 2>&1 |
          Tee-Object -FilePath "F:\git-sources\cmake-src\build.log"
        if ($LASTEXITCODE -ne 0) {
            Write-Host "`n--- BUILD FAILED. Errors found: ---" -ForegroundColor Red
            Select-String -Path "F:\git-sources\cmake-src\build.log" -Pattern "error" -CaseSensitive:$false |
                ForEach-Object { $_.Line }
            throw "cmake --build failed with exit code $LASTEXITCODE"
        }

        # Only now that the build is known-good do we touch the live install —
        # rename old binaries to avoid lock conflicts during install
        foreach ($exe in @("cmake.exe", "ctest.exe", "cpack.exe", "cmake-gui.exe")) {
            $target = "$cmakeRoot\bin\$exe"
            if (Test-Path $target) {
                Rename-Item $target "$target.bak" -Force -ErrorAction SilentlyContinue
            }
        }

        cmake --install build
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ cmake --install failed — restoring previous binaries from .bak" -ForegroundColor Red
            foreach ($exe in @("cmake.exe", "ctest.exe", "cpack.exe", "cmake-gui.exe")) {
                $bak = "$cmakeRoot\bin\$exe.bak"
                if (Test-Path $bak) {
                    Move-Item $bak "$cmakeRoot\bin\$exe" -Force -ErrorAction SilentlyContinue
                }
            }
            throw "cmake --install failed with exit code $LASTEXITCODE"
        }

        # Remove backups only after a confirmed-successful install
        foreach ($exe in @("cmake.exe", "ctest.exe", "cpack.exe", "cmake-gui.exe")) {
            $bak = "$cmakeRoot\bin\$exe.bak"
            if (Test-Path $bak) { Remove-Item $bak -Force -ErrorAction SilentlyContinue }
        }

        Write-Host "✓ CMake built and installed to $cmakeRoot" -ForegroundColor Green
        Write-Host "  Version: $(& "$cmakeRoot\bin\cmake.exe" --version | Select-Object -First 1)" -ForegroundColor Green
    } finally {
        $env:PATH               = $savedPath
        $env:CC                 = $savedCC
        $env:CXX                = $savedCXX
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk

        if ((Test-Path $warpCli) -and -not $warpWasConnected) {
            & $warpCli disconnect | Out-Null
            Write-Host "  WARP disconnected." -ForegroundColor Cyan
        }

        Set-Location D:\
    }
}


#=====================================================
#Building busybox-w32 from source and planting sh.exe into MinGit\libexec\git-core
#======================================================
function Update-BusyboxWin {
    $src      = "F:\git-sources\busybox-w32"
    $dest     = "D:\Programs\busybox\busybox64.exe"
    $gitShDir = "$mingitRoot\libexec\git-core"

    if (Test-Path "$src\.git") { git -C $src pull }
    else { git clone https://github.com/rmyorston/busybox-w32.git $src }
    if ($LASTEXITCODE -ne 0) { Write-Warning "git clone/pull failed"; return }

    # Same MSYS2 launch pattern as Update-WinGit-Msys.
    # Swap CC=gcc for CC=clang to try clang.
    & "$msys64Root\usr\bin\env.exe" MSYSTEM=UCRT64 MSYS2_PATH_TYPE=minimal `
        "$msys64Root\usr\bin\bash.exe" -c `
        "unset MAKEFLAGS MFLAGS MAKELEVEL CARGO_MAKEFLAGS; source /etc/profile; cd /f/git-sources/busybox-w32 && make mingw64_defconfig && make -j`$(nproc) CROSS_COMPILE='' CC=gcc"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path "$src\busybox.exe")) {
        Write-Warning "busybox build failed"; return
    }

    # Keep a copy of the built binary
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    Copy-Item "$src\busybox.exe" $dest -Force
    Write-Host "✓ Built: $dest" -ForegroundColor Green

    # Plant as sh.exe where git looks (GIT_EXEC_PATH is prepended to PATH by git itself)
    if (Test-Path $gitShDir) {
        Copy-Item "$src\busybox.exe" "$gitShDir\sh.exe" -Force
        Write-Host "✓ Planted sh.exe into $gitShDir" -ForegroundColor Green
    } else {
        Write-Warning "$gitShDir not found - MinGit not installed?"
        return
    }

    # Smoke test: runs a shell alias the same way a credential helper would
    $out = git -c "alias.shtest=!echo sh works" shtest 2>&1
    if ($out -match 'sh works') { Write-Host "✓ git can find sh" -ForegroundColor Green }
    else { Write-Warning "git still can't run sh: $out" }
}

#======================================================
#Mingit Building From Source
#======================================================
function Update-WinGit {
    param([switch]$Update)
    if ($Update) {
        $release = Invoke-RestMethod "https://api.github.com/repos/git-for-windows/git/releases/latest"
        $asset = $release.assets | Where-Object { $_.name -like "*MinGit*64-bit*" } | Select-Object -First 1
        if ($asset) {
            $zip     = "$env:TEMP\mingit.zip"
            $tempDir = "$env:TEMP\mingit-extract"
            $destDir = "D:\Programs\MinGit"

            Get-Process -Name "git", "git-remote-https" -ErrorAction SilentlyContinue | Stop-Process -Force

            Invoke-WebRequest $asset.browser_download_url -OutFile $zip

            if (Test-Path $tempDir) { Remove-Item $tempDir -Recurse -Force }
            Expand-Archive $zip -DestinationPath $tempDir -Force
            Remove-Item $zip

            robocopy $tempDir $destDir /E /IS /IT /IM /MOVE /NP /NFL /NDL /NJH /NJS | Out-Null

            # Replant libpcre2-8-0.dll which MinGit zip does not include
            $pcre2Usr  = "D:\Programs\msys64\usr\bin\libpcre2-8-0.dll"
            $pcre2Ucrt = "D:\Programs\msys64\ucrt64\bin\libpcre2-8-0.dll"
            if (Test-Path $pcre2Usr) {
                Copy-Item $pcre2Usr "$destDir\bin\libpcre2-8-0.dll" -Force
                Write-Host "  ✓ Planted libpcre2-8-0.dll into MinGit\bin" -ForegroundColor Green
            }
            if (Test-Path $pcre2Ucrt) {
                Copy-Item $pcre2Ucrt "$destDir\libexec\git-core\libpcre2-8-0.dll" -Force
                Write-Host "  ✓ Planted libpcre2-8-0.dll into MinGit\libexec\git-core" -ForegroundColor Green
            }

            Write-Host "✓ MinGit updated to $(& "$destDir\cmd\git.exe" --version)" -ForegroundColor Green
        } else {
            Write-Host "⚠ No MinGit asset found in latest release" -ForegroundColor Red
        }
    }
    if (Test-Path "D:\Programs\MinGit\cmd\git.exe") { return "D:\Programs\MinGit\cmd\git.exe" }
    if (Get-Command git -ErrorAction SilentlyContinue) { return (Get-Command git).Source }
    return $null
}

function Update-WinGit-Msys {
    # NOTE: source tree moved to F:\git-sources — build-git.sh must now live at
    #       F:\git-sources\build-git.sh and stage into F:\git-sources\git-stage.
    $log      = "F:\git-sources\build-git.log"
    $stageDir = "F:\git-sources\git-stage"

    Write-Host "Building git via MSYS2 ucrt64 (clang)..." -ForegroundColor Cyan

    # Backup existing install — bin\* AND libexec\git-core\*
    $backupDir     = "$mingitRoot-backup"
    $backupVersion = $null
    if (Test-Path "$mingitRoot\bin\git.exe") {
        New-Item -ItemType Directory -Force $backupDir | Out-Null
        New-Item -ItemType Directory -Force "$backupDir\libexec\git-core" | Out-Null
        Copy-Item "$mingitRoot\bin\*"              "$backupDir\"                  -Force
        Copy-Item "$mingitRoot\cmd\git.exe"        "$backupDir\git-cmd.exe"       -Force
        Copy-Item "$mingitRoot\libexec\git-core\*" "$backupDir\libexec\git-core\" -Force -ErrorAction SilentlyContinue
        try   { $backupVersion = & "$backupDir\git.exe" --version 2>$null }
        catch { $backupVersion = "(could not read version)" }
        $backupCommit = & "$backupDir\git.exe" -c core.longpaths=true `
            --exec-path 2>$null
        # git.exe itself reports its commit via --build-options
        $backupCommitRaw = & "$backupDir\git.exe" version --build-options 2>$null |
            Select-String "commit:" | ForEach-Object { ($_ -split "commit:\s*")[1].Trim().Substring(0,10) }
        if ($backupCommitRaw) { $backupCommit = $backupCommitRaw }
        else { $backupCommit = "(unknown)" }
        Write-Host "  Backed up: $backupVersion" -ForegroundColor Yellow
    }

    # Kill git processes that would lock files
    Get-Process -Name "git","git-remote-https" -ErrorAction SilentlyContinue | Stop-Process -Force

    # Save and wipe env vars that could poison MSYS2
    $savedVars = @{}
    foreach ($v in @("MAKEFLAGS","MFLAGS","MAKELEVEL","CARGO_MAKEFLAGS",
                     "MSYS","MSYS2_PATH_TYPE","CC","CXX","CFLAGS","CXXFLAGS")) {
        $savedVars[$v] = [System.Environment]::GetEnvironmentVariable($v)
        [System.Environment]::SetEnvironmentVariable($v, $null)
    }

    # Launch bash and tee output to both console and log file in real time
    Write-Host "  Running build-git.sh..." -ForegroundColor Cyan
    & "$msys64Root\usr\bin\env.exe" MSYSTEM=UCRT64 MSYS2_PATH_TYPE=minimal `
        "$msys64Root\usr\bin\bash.exe" -c `
        "unset MAKEFLAGS MFLAGS MAKELEVEL CARGO_MAKEFLAGS; source /etc/profile; exec bash /f/git-sources/build-git.sh" `
        2>&1 | Tee-Object -FilePath $log
    $buildExit = $LASTEXITCODE

    # Restore env vars
    foreach ($v in $savedVars.Keys) {
        if ($savedVars[$v]) { [System.Environment]::SetEnvironmentVariable($v, $savedVars[$v]) }
        else                 { [System.Environment]::SetEnvironmentVariable($v, $null) }
    }

    if ($buildExit -eq 0) {
        $ucrt64Root    = "$msys64Root\ucrt64"
        $ucrt64BinPath = "$ucrt64Root\bin"   # local, always set, used with -LiteralPath
        Write-Host "  Staging to $mingitRoot..." -ForegroundColor Cyan

        foreach ($d in @("bin","cmd","libexec\git-core","share\git-core\templates","share\git")) {
            New-Item -ItemType Directory -Force "$mingitRoot\$d" | Out-Null
        }

        # Copy stage tree first — DLL planting always happens after so robocopy
        # can never clobber what we plant
        robocopy "$stageDir\bin"     "$mingitRoot\bin"     /E /IS /IT /IM /NP /NFL /NDL /NJH /NJS | Out-Null
        robocopy "$stageDir\cmd"     "$mingitRoot\cmd"     /E /IS /IT /IM /NP /NFL /NDL /NJH /NJS | Out-Null
        robocopy "$stageDir\libexec" "$mingitRoot\libexec" /E /IS /IT /IM /NP /NFL /NDL /NJH /NJS | Out-Null
        robocopy "$stageDir\share"   "$mingitRoot\share"   /E /IS /IT /IM /NP /NFL /NDL /NJH /NJS | Out-Null

        # Build a single deduplicated DLL set from two sources:
        #   A) ldd import-table scan across every stage exe
        #   B) hardcoded list of DLLs loaded at runtime via LoadLibraryExW
        #      (invisible to ldd — libcurl and its full dep chain)
        # Everything goes into BOTH bin\ and libexec\git-core\.

        $dllNames = [System.Collections.Generic.HashSet[string]]::new(
            [System.StringComparer]::OrdinalIgnoreCase)

        # A) ldd scan — all stage exes
        # FIX: use single-quoted string so PowerShell does not interpret $PATH or $3.
        # '' inside a single-quoted PS string is an escaped literal single-quote,
        # which produces the surrounding quotes awk needs around the pattern.
        Write-Host "  Discovering import-table DLLs via ldd..." -ForegroundColor Cyan
        $lddLines = & "$msys64Root\usr\bin\env.exe" MSYSTEM=UCRT64 `
            "$msys64Root\usr\bin\bash.exe" -c `
            'export PATH=/ucrt64/bin:$PATH; find /f/git-sources/git-stage -name "*.exe" -print0 | xargs -0 ldd 2>/dev/null | awk ''/\/ucrt64\//{print $3}'' | sort -u'

        foreach ($msysPath in ($lddLines -split "`n" | Where-Object { $_ -match '\.dll$' })) {
            $dllNames.Add((Split-Path $msysPath.Trim() -Leaf)) | Out-Null
        }

        # B) Runtime-loaded (LoadLibraryExW) DLLs — libcurl and its full transitive dep
        #    chain. These are invisible to ldd. Both ngtcp2 crypto variants are included;
        #    whichever is absent on disk is skipped silently by the -LiteralPath Test-Path.
        $runtimeDlls = @(
            "libcurl-4.dll",
            "libcrypto-3-x64.dll",
            "libssl-3-x64.dll",
            "libnghttp2-14.dll",
            "libnghttp3-9.dll",
            "libngtcp2-16.dll",
            "libngtcp2_crypto_ossl-0.dll",   # OpenSSL variant — present on this system
            "libngtcp2_crypto_gnutls-8.dll", # GnuTLS variant  — included for completeness
            "libssh2-1.dll",
            "libbrotlidec.dll",
            "libbrotlicommon.dll",
            "libzstd.dll",
            "libidn2-0.dll",
            "libpsl-5.dll",
            "libunistring-5.dll",
            "zlib1.dll",
            "libiconv-2.dll",
            "libintl-8.dll"
        )
        foreach ($name in $runtimeDlls) { $dllNames.Add($name) | Out-Null }

        # Plant every DLL from ucrt64\bin into BOTH bin\ and libexec\git-core\.
        # -LiteralPath prevents PowerShell from misinterpreting special characters
        # (hyphens, underscores) in DLL names as wildcard/range operators.
        $planted = 0; $missing = @()
        Write-Host "  Planting $($dllNames.Count) DLLs (ucrt64\bin → bin\ + libexec\git-core\)..." -ForegroundColor Cyan
        foreach ($name in ($dllNames | Sort-Object)) {
            $src = Join-Path $ucrt64BinPath $name
            if (Test-Path -LiteralPath $src) {
                Copy-Item -LiteralPath $src "$mingitRoot\bin\$name"              -Force
                Copy-Item -LiteralPath $src "$mingitRoot\libexec\git-core\$name" -Force
                Write-Host "    $name" -ForegroundColor DarkGray
                $planted++
            } else {
                $missing += $name
            }
        }
        Write-Host "  Planted: $planted  Skipped (not in ucrt64\bin): $($missing.Count)" -ForegroundColor Cyan
        if ($missing.Count) {
            Write-Host "  Skipped: $($missing -join ', ')" -ForegroundColor DarkGray
        }

        # Read version after exe AND DLLs are both in place
        $builtVersion = & "$mingitRoot\bin\git.exe" --version 2>$null
        if (-not $builtVersion) {
            $builtVersion = & "$mingitRoot\cmd\git.exe" --version 2>$null
        }
        $builtCommit = & "$msys64Root\usr\bin\env.exe" MSYSTEM=UCRT64 `
        "$msys64Root\usr\bin\bash.exe" -c `
            "git -C /f/git-sources/git-src rev-parse --short HEAD 2>/dev/null" `
            2>$null | Select-Object -Last 1
        Write-Host "✓ Git built and installed to $mingitRoot" -ForegroundColor Green
        Write-Host "  Version:  $builtVersion ($builtCommit)" -ForegroundColor Green
        Write-Host "  Compiler: clang (MSYS2 ucrt64, -march=native)" -ForegroundColor Green
        if ($backupVersion) {
            Write-Host "  Previous: $backupVersion ($backupCommit) (at $backupDir)" -ForegroundColor Yellow
        } else {
            Write-Host "  Previous: (no backup — install dir was already absent)" -ForegroundColor DarkGray
        }

        # Smoke-test HTTPS transport — catches any remaining missing DLL immediately
        Write-Host "  Smoke-testing HTTPS transport..." -ForegroundColor Cyan
        $smokeOut = & "$mingitRoot\bin\git.exe" ls-remote --exit-code `
            https://github.com/git-for-windows/git.git HEAD 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  ✓ HTTPS transport OK" -ForegroundColor Green
        } else {
            Write-Warning "HTTPS smoke-test failed — git pull in other functions may break"
            Write-Host   "  $smokeOut" -ForegroundColor Red
        }

        $env:PATH = "$mingitRoot\cmd;$mingitRoot\bin;" + `
            ($env:PATH `
                -replace [regex]::Escape("$mingitRoot\cmd;"), '' `
                -replace [regex]::Escape("$mingitRoot\bin;"), '')
        Write-Host "  ✓ MinGit promoted to front of PATH for this session" -ForegroundColor Green

    } else {
        Write-Host "✗ Build failed (exit $buildExit) — restoring backup..." -ForegroundColor Red
        if (Test-Path "$backupDir\git.exe") {
            Copy-Item "$backupDir\*.exe"        "$mingitRoot\bin\"              -Force
            Copy-Item "$backupDir\*.dll"        "$mingitRoot\bin\"              -Force -ErrorAction SilentlyContinue
            Copy-Item "$backupDir\git-cmd.exe"  "$mingitRoot\cmd\git.exe"       -Force
            if (Test-Path "$backupDir\libexec\git-core") {
                Copy-Item "$backupDir\libexec\git-core\*" "$mingitRoot\libexec\git-core\" -Force -ErrorAction SilentlyContinue
            }
            Write-Host "  Restored: $(& "$mingitRoot\cmd\git.exe" --version)" -ForegroundColor Yellow
        }
        Write-Host "  Check $log for details" -ForegroundColor Red
    }
}



#======================================================
#NASM Building From Source
#======================================================

function Update-WinNasm-Clang {
    $nasmMode = "dev"   # "stable" | "dev"

    $savedPath    = $env:PATH
    $savedCC      = $env:CC
    $savedCXX     = $env:CXX
    $savedINCLUDE = $env:INCLUDE
    $savedLIB     = $env:LIB
    $savedCMakeC  = $env:CMAKE_C_COMPILER
    $savedCMakeCX = $env:CMAKE_CXX_COMPILER
    $savedCMakeG  = $env:CMAKE_GENERATOR
    $savedCMakeMk = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn = $env:CMAKE_LINKER

    try {
        if (-not (Test-Path F:\git-sources\nasm-src)) {
            git clone https://github.com/netwide-assembler/nasm F:\git-sources\nasm-src
        }

        if ($nasmMode -eq "stable") {
            git -C F:\git-sources\nasm-src fetch origin
            git -C F:\git-sources\nasm-src fetch --tags
            git -C F:\git-sources\nasm-src reset --hard
            git -C F:\git-sources\nasm-src checkout 4a56d66
            git -C F:\git-sources\nasm-src clean -fdx
        } else {
            git -C F:\git-sources\nasm-src fetch origin
            git -C F:\git-sources\nasm-src fetch --tags
            git -C F:\git-sources\nasm-src reset --hard origin/master
            git -C F:\git-sources\nasm-src clean -fdx
        }

        $gitDesc = (git -C F:\git-sources\nasm-src describe --tags --long --dirty 2>$null)
        if ($gitDesc) {
            $verStr  = $gitDesc -replace '^nasm-', ''
            $verFile = "F:\git-sources\nasm-src\version"
            [System.IO.File]::WriteAllText($verFile, "$verStr`n")
            Write-Host "  version file patched: $verStr" -ForegroundColor Cyan
        } else {
            Write-Host "  version file not patched: git describe returned nothing" -ForegroundColor Yellow
        }

        use-clang-win
        Set-Location F:\git-sources\nasm-src

        nmake-msvc /f Mkfiles\msvc.mak clean

        # clang-cl defines _MSC_VER; force NASM's correct Clang builtin because
        # its MSVC _BitScanReverse path returns the input instead of the bit index.
        nmake-msvc /f Mkfiles\msvc.mak `
            CC="$clangRoot\bin\clang-cl.exe" `
            AR="$clangRoot\bin\llvm-lib.exe" `
            OPTFLAGS="/O2 /DHAVE___BUILTIN_CLZ=1" `
            LDFLAGS="/opt:ref /opt:icf"

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ NASM build failed (exit $LASTEXITCODE)" -ForegroundColor Red
            return
        }

        Copy-Item F:\git-sources\nasm-src\nasm.exe    D:\Programs\nasm\nasm.exe    -Force
        Copy-Item F:\git-sources\nasm-src\ndisasm.exe D:\Programs\nasm\ndisasm.exe -Force
        Write-Host "✓ NASM: $(& "$nasmRoot\nasm.exe" --version)" -ForegroundColor Green

    } finally {
        $env:PATH               = $savedPath
        $env:CC                 = $savedCC
        $env:CXX                = $savedCXX
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_C_COMPILER   = $savedCMakeC
        $env:CMAKE_CXX_COMPILER = $savedCMakeCX
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCMakeLn) { $env:CMAKE_LINKER = $savedCMakeLn }
        else { Remove-Item Env:\CMAKE_LINKER -ErrorAction SilentlyContinue }
        Set-Location D:\
    }
}

function Update-WinNasm-MSVC {
    # Builds NASM from source using MSVC toolchain (cl.exe/nmake).
    # $nasmMode = "stable" : pins to commit 4a56d66 (nasm-3.02 release)
    # $nasmMode = "dev"    : tracks master; applies two patches required for
    #                        OpenSSL compatibility (file.c + outcoff.c).
    $nasmMode = "stable"   # "stable" | "dev"

    $savedPath    = $env:PATH
    $savedCC      = $env:CC
    $savedCXX     = $env:CXX
    $savedINCLUDE = $env:INCLUDE
    $savedLIB     = $env:LIB
    $savedCMakeC  = $env:CMAKE_C_COMPILER
    $savedCMakeCX = $env:CMAKE_CXX_COMPILER
    $savedCMakeG  = $env:CMAKE_GENERATOR
    $savedCMakeMk = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn = $env:CMAKE_LINKER

    try {
        if (-not (Test-Path F:\git-sources\nasm-src)) {
            git clone https://github.com/netwide-assembler/nasm F:\git-sources\nasm-src
        }

        if ($nasmMode -eq "stable") {
            git -C F:\git-sources\nasm-src fetch --tags
            git -C F:\git-sources\nasm-src reset --hard
            git -C F:\git-sources\nasm-src checkout 720a326 #4a56d66
            git -C F:\git-sources\nasm-src clean -fdx
        } else {
            git -C F:\git-sources\nasm-src fetch --tags
            git -C F:\git-sources\nasm-src reset --hard
            git -C F:\git-sources\nasm-src checkout master
            git -C F:\git-sources\nasm-src pull
            git -C F:\git-sources\nasm-src clean -fdx
        }

        # Embed git commit hash into the 'version' plain text file that version.pl reads.
        # msvc.mak generates version.h via: perl version.pl h < version > version.h
        # Patching version.h directly is useless — nmake regenerates it from 'version'.
        # stable produces: "3.02-0-g4a56d66"
        # dev produces:    "3.02-50-gfbdc88565-dirty"
        $gitDesc = (git -C F:\git-sources\nasm-src describe --tags --long --dirty 2>$null)
        if ($gitDesc) {
            $verStr  = $gitDesc -replace '^nasm-', ''
            $verFile = "F:\git-sources\nasm-src\version"
            [System.IO.File]::WriteAllText($verFile, "$verStr`n")
            Write-Host "  version file patched: $verStr" -ForegroundColor Cyan
        } else {
            Write-Host "  version file not patched: git describe returned nothing" -ForegroundColor Yellow
        }

        use-msvc
        Set-Location F:\git-sources\nasm-src

        nmake-msvc /f Mkfiles\msvc.mak clean

        nmake-msvc /f Mkfiles\msvc.mak `
            OPTFLAGS="/O2" `
            LDFLAGS="/opt:ref /opt:icf"

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ NASM build failed (exit $LASTEXITCODE)" -ForegroundColor Red
            return
        }

        Copy-Item F:\git-sources\nasm-src\nasm.exe    D:\Programs\nasm\nasm.exe    -Force
        Copy-Item F:\git-sources\nasm-src\ndisasm.exe D:\Programs\nasm\ndisasm.exe -Force
        Write-Host "✓ NASM: $(& "$nasmRoot\nasm.exe" --version)" -ForegroundColor Green

    } finally {
        $env:PATH               = $savedPath
        $env:CC                 = $savedCC
        $env:CXX                = $savedCXX
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_C_COMPILER   = $savedCMakeC
        $env:CMAKE_CXX_COMPILER = $savedCMakeCX
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCMakeLn) { $env:CMAKE_LINKER = $savedCMakeLn }
        else { Remove-Item Env:\CMAKE_LINKER -ErrorAction SilentlyContinue }
        Set-Location D:\
    }
}

#======================================================
# OpenSSL — Build from source (MSVC tool chain - use-msvc alias)
#======================================================

function Update-WinOpenSSL-MSVC {
    $savedPath    = $env:PATH
    $savedCC      = $env:CC
    $savedCXX     = $env:CXX
    $savedINCLUDE = $env:INCLUDE
    $savedLIB     = $env:LIB
    $savedCL      = $env:CL

    $env:PATH = "$perlRoot\perl\bin;$nasmRoot;$env:PATH"

    use-msvc

    $opensslSrc = "F:\git-sources\openssl-src"
    if (Test-Path "$opensslSrc\.git") {
        Write-Host "==> Updating OpenSSL source..." -ForegroundColor Cyan
        git -C $opensslSrc pull
    } else {
        if (Test-Path $opensslSrc) {
            Write-Host "==> Removing incomplete OpenSSL source directory..." -ForegroundColor Yellow
            Remove-Item $opensslSrc -Recurse -Force
        }
        Write-Host "==> Cloning OpenSSL source..." -ForegroundColor Cyan
        git clone https://github.com/openssl/openssl.git $opensslSrc
    }
    Set-Location $opensslSrc
    nmake-msvc distclean 2>$null   # suppress errors if no Makefile yet

    perl Configure VC-WIN64A no-makedepend `
        --prefix="D:\Programs\OpenSSL" `
        --openssldir="D:\Programs\OpenSSL"

    $jobs = (Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
    & "$jomRoot\jom.exe" /J $jobs

    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ Build failed (exit $LASTEXITCODE)" -ForegroundColor Red
    } else {
        # 20-test_app_ecparam.t has a known CRLF false-failure on Windows
        # (PEM line endings, not a real bug). Skip it and run everything else.
        & "$jomRoot\jom.exe" TESTS="-test_app_ecparam" test

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Tests failed (exit $LASTEXITCODE)" -ForegroundColor Red
        } else {
            & "$jomRoot\jom.exe" install_sw
            $ver = (Get-Content "D:\Programs\OpenSSL\include\openssl\opensslv.h" -ErrorAction SilentlyContinue |
                    Select-String 'OPENSSL_VERSION_STR') -replace '.*"(.*)".*', '$1'
            Write-Host "✓ OpenSSL $ver installed to D:\Programs\OpenSSL" -ForegroundColor Green
        }
    }
    $env:PATH    = $savedPath
    $env:CC      = $savedCC
    $env:CXX     = $savedCXX
    $env:INCLUDE = $savedINCLUDE
    $env:LIB     = $savedLIB
    if ($savedCL) { $env:CL = $savedCL }
    else { Remove-Item Env:\CL -ErrorAction SilentlyContinue }
    Set-Location D:\
}

function Update-WinOpenSSL-Clang {
    # Builds OpenSSL from source using clang-win toolchain.
    # OpenSSL has no VC-CLANG-WIN64A target for x86-64 — clang-cl is passed
    # via CC/LD env vars on top of VC-WIN64A, same pattern as the MSVC build
    # but with clang-cl.exe as compiler and lld-link.exe as linker.
    # nmake distclean runs unconditionally — stale MSVC obj/lib files from a
    # previous build silently block recompilation (same lesson as NASM).
    # jom is used for parallel build identical to the MSVC function.

    $savedPath    = $env:PATH
    $savedCC      = $env:CC
    $savedCXX     = $env:CXX
    $savedINCLUDE = $env:INCLUDE
    $savedLIB     = $env:LIB
    $savedCL      = $env:CL

    try {
        # Perl and NASM must be ahead of everything — OpenSSL Configure needs both
        $env:PATH = "$perlRoot\perl\bin;$nasmRoot;$env:PATH"

        use-clang-win

        # Point OpenSSL's Configure at clang-cl and lld-link via env vars.
        # VC-WIN64A uses CC for the compiler and LD for the linker — these
        # override cl.exe/link.exe without needing a shim directory.
        $env:CC  = "$clangRoot\bin\clang-cl.exe"
        $env:CXX = "$clangRoot\bin\clang-cl.exe"
        $env:LD  = "$clangRoot\bin\lld-link.exe"

        $opensslSrc = "F:\git-sources\openssl-src"
        if (Test-Path "$opensslSrc\.git") {
            Write-Host "==> Updating OpenSSL source..." -ForegroundColor Cyan
            git -C $opensslSrc pull
        } else {
            if (Test-Path $opensslSrc) {
                Write-Host "==> Removing incomplete OpenSSL source directory..." -ForegroundColor Yellow
                Remove-Item $opensslSrc -Recurse -Force
            }
            Write-Host "==> Cloning OpenSSL source..." -ForegroundColor Cyan
            git clone https://github.com/openssl/openssl.git $opensslSrc
        }
        Set-Location $opensslSrc

        # distclean unconditionally — nmake tracks timestamps not compiler
        # identity; stale MSVC objects silently prevent recompilation
        nmake-msvc distclean 2>$null   # suppress errors if no Makefile yet

        perl Configure VC-WIN64A no-makedepend `
            --prefix="D:\Programs\OpenSSL" `
            --openssldir="D:\Programs\OpenSSL"

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Configure failed (exit $LASTEXITCODE)" -ForegroundColor Red
            return
        }
        # Replace lib.exe with llvm-lib.exe in generated Makefile
        (Get-Content "F:\git-sources\openssl-src\Makefile") `
            -replace '^AR="lib"', "AR=`"$clangRoot\bin\llvm-lib.exe`"" |
            Set-Content "F:\git-sources\openssl-src\Makefile"

        $jobs = (Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
        & "$jomRoot\jom.exe" /J $jobs

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Build failed (exit $LASTEXITCODE)" -ForegroundColor Red
            return
        }

        # Skip 20-test_app_ecparam.t — known CRLF false-failure on Windows
        & "$jomRoot\jom.exe" TESTS="-test_app_ecparam" test

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Tests failed (exit $LASTEXITCODE)" -ForegroundColor Red
            return
       }

        & "$jomRoot\jom.exe" install_sw

        $ver = (Get-Content "D:\Programs\OpenSSL\include\openssl\opensslv.h" -ErrorAction SilentlyContinue |
                Select-String 'OPENSSL_VERSION_STR') -replace '.*"(.*)".*', '$1'
        Write-Host "✓ OpenSSL $ver installed to D:\Programs\OpenSSL" -ForegroundColor Green

    } finally {
        $env:PATH    = $savedPath
        $env:CC      = $savedCC
        $env:CXX     = $savedCXX
        $env:INCLUDE = $savedINCLUDE
        $env:LIB     = $savedLIB
        Remove-Item Env:\LD -ErrorAction SilentlyContinue
        if ($savedCL) { $env:CL = $savedCL }
        else { Remove-Item Env:\CL -ErrorAction SilentlyContinue }
        Set-Location D:\
    }
}

#====================================================
# Building BZip2 from source (clang-win)
# Source: https://github.com/libarchive/bzip2  (cmake fork)
# Output: D:\Programs\bzip2\lib\bzip2.lib (static)
#         D:\Programs\bzip2\lib\bzip2dll.lib (import)
#         D:\Programs\bzip2\bin\bzip2.dll
#         D:\Programs\bzip2\include\bzlib.h
#====================================================
function Update-WinBzip2 {
    $srcDir  = "F:\git-sources\bzip2-src"
    $instDir = $bzip2Root   # D:\Programs\bzip2

    # Git work before toolchain switch
    if (Test-Path "$srcDir\.git") {
        Write-Host "==> Updating bzip2 source..." -ForegroundColor Cyan
        git -C $srcDir pull
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git pull failed" -ForegroundColor Red
            return
        }
    } else {
        if (Test-Path $srcDir) {
            Write-Host "==> Removing incomplete bzip2 source directory..." -ForegroundColor Yellow
            Remove-Item $srcDir -Recurse -Force
        }
        Write-Host "==> Cloning bzip2 source (libarchive cmake fork)..." -ForegroundColor Cyan
        git clone https://github.com/libarchive/bzip2.git $srcDir
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git clone failed" -ForegroundColor Red
            return
        }
    }

    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir
    $savedLocation  = Get-Location

    try {
        use-clang-win

        $cmakeExe = "$cmakeRoot\bin\cmake.exe"
        if (-not (Test-Path $cmakeExe)) {
            Write-Host "✗ Standalone cmake not found at $cmakeExe — run Update-WinCmake first" -ForegroundColor Red
            return
        }

        Set-Location $srcDir

        # Clean previous build dir so cmake cache does not carry stale paths
        if (Test-Path "$srcDir\build") {
            Remove-Item "$srcDir\build" -Recurse -Force
        }

        Write-Host "==> Configuring BZip2..." -ForegroundColor Cyan
        & $cmakeExe -B build -G Ninja `
            -DCMAKE_BUILD_TYPE=Release `
            -DCMAKE_INSTALL_PREFIX="$instDir" `
            -DCMAKE_C_COMPILER="$clangRoot\bin\clang-cl.exe" `
            -DCMAKE_LINKER="$clangRoot\bin\lld-link.exe" `
            -DENABLE_STATIC_LIB=ON `
            -DENABLE_SHARED_LIB=ON `
            -DENABLE_TESTS=OFF `
            -DENABLE_DOCS=OFF

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake configure failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Building BZip2..." -ForegroundColor Cyan
        & $cmakeExe --build build --config Release
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake build failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Installing BZip2 to $instDir..." -ForegroundColor Cyan
        & $cmakeExe --install build
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake install failed" -ForegroundColor Red
            return
        }

        # The libarchive fork installs the static lib as bz2_static.lib —
        # rename to bzip2.lib so Update-Pcre2Win's *.lib glob finds it predictably
        $staticSrc = "$instDir\lib\bz2_static.lib"
        $staticDst = "$instDir\lib\bzip2.lib"
        if ((Test-Path $staticSrc) -and (-not (Test-Path $staticDst))) {
            Rename-Item $staticSrc $staticDst
            Write-Host "  Renamed bz2_static.lib → bzip2.lib" -ForegroundColor DarkGray
        }

        # Verify
        $cutoff = (Get-Date).AddMinutes(-5)
        $hdr    = "$instDir\include\bzlib.h"
        $lib    = "$instDir\lib\bzip2.lib"
        $dll    = "$instDir\bin\bzip2.dll"

        if ((Test-Path $hdr) -and (Test-Path $lib)) {
            $ver = (Get-Content $hdr -ErrorAction SilentlyContinue |
                    Select-String 'BZ_VERSION') -replace '.*"(.*)".*', '$1'
            Write-Host "✓ BZip2 $ver installed to $instDir" -ForegroundColor Green
            Write-Host "  Static:  $lib" -ForegroundColor White
            if (Test-Path $dll) {
                Write-Host "  DLL:     $dll" -ForegroundColor White
            }
        } else {
            Write-Host "✗ BZip2 install verification failed — check output above" -ForegroundColor Red
        }

    } finally {
        $env:PATH               = $savedPath
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
        if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
        if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
        if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
        if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
        if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
        if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
        Set-Location $savedLocation
    }
}

#====================================================
# Building zstd from source (clang-win)
# Source: https://github.com/facebook/zstd
# Note: zstd's CMakeLists.txt lives under build/cmake, not repo root.
# Output: D:\Programs\zstd\lib\zstd.lib / zstd_static.lib
#         D:\Programs\zstd\bin\zstd.dll
#         D:\Programs\zstd\include\zstd.h
#====================================================
function Update-WinZstd {
    $srcDir  = "F:\git-sources\zstd-src"
    if (-not $zstdRoot) { $zstdRoot = "D:\Programs\zstd" }
    $instDir = $zstdRoot   # D:\Programs\zstd

    # Git work before toolchain switch
    if (Test-Path "$srcDir\.git") {
        Write-Host "==> Updating zstd source..." -ForegroundColor Cyan
        # zstd uses tags for releases and is typically in detached HEAD —
        # fetch all tags then checkout the latest vX.Y.Z release tag.
        git -C $srcDir fetch --tags origin
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git fetch failed" -ForegroundColor Red
            return
        }
        $latestTag = git -C $srcDir tag -l "v*" |
                     Where-Object { $_ -match '^v\d+\.\d+(\.\d+)?$' } |
                     Sort-Object { [version]($_ -replace '^v','') } |
                     Select-Object -Last 1
        if ($latestTag) {
            Write-Host "  Checking out $latestTag" -ForegroundColor Cyan
            git -C $srcDir checkout $latestTag --quiet
        } else {
            Write-Host "  No versioned tag found — staying on current commit" -ForegroundColor Yellow
        }
    } else {
        if (Test-Path $srcDir) {
            Write-Host "==> Removing incomplete zstd source directory..." -ForegroundColor Yellow
            Remove-Item $srcDir -Recurse -Force
        }
        Write-Host "==> Cloning zstd source..." -ForegroundColor Cyan
        git clone https://github.com/facebook/zstd.git $srcDir
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git clone failed" -ForegroundColor Red
            return
        }
        $latestTag = git -C $srcDir tag -l "v*" |
                     Where-Object { $_ -match '^v\d+\.\d+(\.\d+)?$' } |
                     Sort-Object { [version]($_ -replace '^v','') } |
                     Select-Object -Last 1
        if ($latestTag) {
            Write-Host "  Checking out $latestTag" -ForegroundColor Cyan
            git -C $srcDir checkout $latestTag --quiet
        }
    }

    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir
    $savedLocation  = Get-Location

    try {
        use-clang-win

        $cmakeExe = "$cmakeRoot\bin\cmake.exe"
        if (-not (Test-Path $cmakeExe)) {
            Write-Host "✗ Standalone cmake not found at $cmakeExe — run Update-WinCmake first" -ForegroundColor Red
            return
        }

        Set-Location $srcDir

        # Clean previous build dir
        if (Test-Path "$srcDir\build\cmake\build") {
            Remove-Item "$srcDir\build\cmake\build" -Recurse -Force
        }

        Write-Host "==> Configuring zstd..." -ForegroundColor Cyan
        & $cmakeExe -S build\cmake -B build\cmake\build -G Ninja `
            -DCMAKE_BUILD_TYPE=Release `
            -DCMAKE_INSTALL_PREFIX="$instDir" `
            -DCMAKE_C_COMPILER="$clangRoot\bin\clang-cl.exe" `
            -DCMAKE_LINKER="$clangRoot\bin\lld-link.exe" `
            -DZSTD_BUILD_STATIC=ON `
            -DZSTD_BUILD_SHARED=ON `
            -DZSTD_BUILD_PROGRAMS=OFF `
            -DZSTD_BUILD_TESTS=OFF `
            -DZSTD_BUILD_CONTRIB=OFF

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake configure failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Building zstd..." -ForegroundColor Cyan
        & $cmakeExe --build build\cmake\build --config Release
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake build failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Installing zstd to $instDir..." -ForegroundColor Cyan
        & $cmakeExe --install build\cmake\build
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake install failed" -ForegroundColor Red
            return
        }

        # Verify — probe actual filenames the zstd cmake produces
        $hdr       = "$instDir\include\zstd.h"
        $staticLib = if (Test-Path "$instDir\lib\zstd_static.lib") { "$instDir\lib\zstd_static.lib" }
                     elseif (Test-Path "$instDir\lib\zstd.lib")    { "$instDir\lib\zstd.lib"         }
                     else { $null }
        $importLib = if (Test-Path "$instDir\lib\zstd.lib")        { "$instDir\lib\zstd.lib"         }
                     else { $null }
        $dll       = if (Test-Path "$instDir\bin\zstd.dll")        { "$instDir\bin\zstd.dll"         }
                     else { $null }

        if ((Test-Path $hdr) -and ($staticLib -or $importLib)) {
            $ver = (Get-Content $hdr -ErrorAction SilentlyContinue |
                    Select-String 'ZSTD_VERSION_(MAJOR|MINOR|RELEASE)\s+(\d+)') |
                    ForEach-Object { ($_ -replace '.*?(\d+)\s*$', '$1') }
            $verStr = if ($ver -and $ver.Count -eq 3) { $ver -join '.' } else { '' }
            Write-Host "✓ zstd $verStr installed to $instDir" -ForegroundColor Green
            if ($staticLib) { Write-Host "  Static:  $staticLib" -ForegroundColor White }
            if ($importLib) { Write-Host "  Import:  $importLib" -ForegroundColor White }
            if ($dll)       { Write-Host "  DLL:     $dll" -ForegroundColor White }
        } else {
            Write-Host "✗ zstd install verification failed — check output above" -ForegroundColor Red
        }

    } finally {
        $env:PATH               = $savedPath
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
        if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
        if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
        if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
        if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
        if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
        if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
        Set-Location $savedLocation
    }
}


#====================================================
# Building ZLib from source (clang-win)
# Source: https://github.com/madler/zlib
# Output: D:\Programs\zlib\lib\zs.lib (static)
#         D:\Programs\zlib\lib\z.lib (import)
#         D:\Programs\zlib\bin\z.dll
#         D:\Programs\zlib\include\zlib.h
#====================================================
function Update-WinZlib {
    $srcDir  = "F:\git-sources\zlib-src"
    $instDir = $zlibRoot   # D:\Programs\zlib

    # Git work before toolchain switch
    if (Test-Path "$srcDir\.git") {
        Write-Host "==> Updating zlib source..." -ForegroundColor Cyan
        # zlib uses tags for releases and is typically in detached HEAD —
        # fetch all tags then checkout the latest vX.Y.Z release tag.
        git -C $srcDir fetch --tags origin
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git fetch failed" -ForegroundColor Red
            return
        }
        $latestTag = git -C $srcDir tag -l "v*" |
                     Where-Object { $_ -match '^v\d+\.\d+(\.\d+)?$' } |
                     Sort-Object { [version]($_ -replace '^v','') } |
                     Select-Object -Last 1
        if ($latestTag) {
            Write-Host "  Checking out $latestTag" -ForegroundColor Cyan
            git -C $srcDir checkout $latestTag --quiet
        } else {
            Write-Host "  No versioned tag found — staying on current commit" -ForegroundColor Yellow
        }
    } else {
        if (Test-Path $srcDir) {
            Write-Host "==> Removing incomplete zlib source directory..." -ForegroundColor Yellow
            Remove-Item $srcDir -Recurse -Force
        }
        Write-Host "==> Cloning zlib source..." -ForegroundColor Cyan
        git clone https://github.com/madler/zlib.git $srcDir
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git clone failed" -ForegroundColor Red
            return
        }
        $latestTag = git -C $srcDir tag -l "v*" |
                     Where-Object { $_ -match '^v\d+\.\d+(\.\d+)?$' } |
                     Sort-Object { [version]($_ -replace '^v','') } |
                     Select-Object -Last 1
        if ($latestTag) {
            Write-Host "  Checking out $latestTag" -ForegroundColor Cyan
            git -C $srcDir checkout $latestTag --quiet
        }
    }

    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir
    $savedLocation  = Get-Location

    try {
        use-clang-win

        $cmakeExe = "$cmakeRoot\bin\cmake.exe"
        if (-not (Test-Path $cmakeExe)) {
            Write-Host "✗ Standalone cmake not found at $cmakeExe — run Update-WinCmake first" -ForegroundColor Red
            return
        }

        Set-Location $srcDir

        # Clean previous build dir
        if (Test-Path "$srcDir\build") {
            Remove-Item "$srcDir\build" -Recurse -Force
        }

        Write-Host "==> Configuring ZLib..." -ForegroundColor Cyan
        & $cmakeExe -B build -G Ninja `
            -DCMAKE_BUILD_TYPE=Release `
            -DCMAKE_INSTALL_PREFIX="$instDir" `
            -DCMAKE_C_COMPILER="$clangRoot\bin\clang-cl.exe" `
            -DCMAKE_LINKER="$clangRoot\bin\lld-link.exe" `
            -DZLIB_BUILD_EXAMPLES=OFF `
            -DZLIB_BUILD_TESTING=OFF `
            -DBUILD_TESTING=OFF

        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake configure failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Building ZLib..." -ForegroundColor Cyan
        & $cmakeExe --build build --config Release
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake build failed" -ForegroundColor Red
            return
        }

        Write-Host "==> Installing ZLib to $instDir..." -ForegroundColor Cyan
        & $cmakeExe --install build
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ CMake install failed" -ForegroundColor Red
            return
        }

        # zlib's cmake (madler/zlib, newer) installs:
        #   z.lib  (shared import), zs.lib (static), z.dll — under bin/lib as above.

        # Verify — probe actual filenames the new cmake produces
        $hdr       = "$instDir\include\zlib.h"
        $staticLib = if (Test-Path "$instDir\lib\zs.lib")        { "$instDir\lib\zs.lib"        }
                     elseif (Test-Path "$instDir\lib\zlibstatic.lib") { "$instDir\lib\zlibstatic.lib" }
                     else { $null }
        $importLib = if (Test-Path "$instDir\lib\z.lib")         { "$instDir\lib\z.lib"         }
                     elseif (Test-Path "$instDir\lib\zlib.lib")  { "$instDir\lib\zlib.lib"      }
                     else { $null }
        $dll       = if (Test-Path "$instDir\bin\z.dll")         { "$instDir\bin\z.dll"         }
                     elseif (Test-Path "$instDir\bin\zlib1.dll") { "$instDir\bin\zlib1.dll"     }
                     else { $null }

        if ((Test-Path $hdr) -and ($staticLib -or $importLib)) {
            $ver = (Get-Content $hdr -ErrorAction SilentlyContinue |
                    Select-String '#define ZLIB_VERSION') -replace '.*"(.*)".*', '$1'
            Write-Host "✓ ZLib $ver installed to $instDir" -ForegroundColor Green
            if ($staticLib) { Write-Host "  Static:  $staticLib" -ForegroundColor White }
            if ($importLib) { Write-Host "  Import:  $importLib" -ForegroundColor White }
            if ($dll)       { Write-Host "  DLL:     $dll"       -ForegroundColor White }
        } else {
            Write-Host "✗ ZLib install verification failed — check output above" -ForegroundColor Red
        }

    } finally {
        $env:PATH               = $savedPath
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
        if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
        if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
        if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
        if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
        if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
        if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
        Set-Location $savedLocation
    }
}

# =====================================================
# BASE PATH - Universal tools always in PATH
# =====================================================
$basePaths = @()

if (Test-Path "$nasmRoot\nasm.exe") {
    $basePaths += $nasmRoot
}

if (Test-Path "$bisonRoot\win_bison.exe") {
    $basePaths += $bisonRoot
}

if (Test-Path "D:\Programs\swig\bin\swig.exe") {
    $basePaths += "D:\Programs\swig\bin"
}

if (Test-Path "$jomRoot\jom.exe") {
    $basePaths += $jomRoot
}

# Standalone ninja always in PATH (both Windows and MSYS2 toolchains benefit from having it visible)
if (Test-Path "$ninjaRoot\bin\ninja.exe") {
    $basePaths += "$ninjaRoot\bin"
}

# cmake always in PATH — before Python Scripts to avoid pip cmake shadowing
if (Test-Path "$cmakeRoot\bin\cmake.exe") {
    $basePaths += "$cmakeRoot\bin"
}

# Standalone meson always in PATH
if (Test-Path "$mesonRoot\meson.exe") {
    $basePaths += $mesonRoot
}

# Make nmake always available for cargo build scripts (e.g. openssl-src)
if (Test-Path "$msvcBinPath\nmake.exe") {
    $env:NMAKE = "$msvcBinPath\nmake.exe"
    $basePaths += $msvcBinPath
}

if (Test-Path "$nodejsRoot\node.exe") {
    $basePaths += $nodejsRoot
    Get-ChildItem "$nodejsRoot\*.ps1" -ErrorAction SilentlyContinue | ForEach-Object {
        Unblock-File $_.FullName -ErrorAction SilentlyContinue
    }
}

# VSCode — bin\ holds code.cmd which is what 'code .' in terminals uses
if (Test-Path "$vsCodeRoot\bin") {
    $basePaths += "$vsCodeRoot\bin"
}

# --- VSCode Insiders alias ---
# Set-Alias cannot target .cmd files; use a function wrapper instead.
# Also re-checks the rg.exe wire-in before every launch so a mid-session
# VSCode update (new versioned hash folder) is healed automatically —
# without waiting for the next PowerShell session.
function code {
    $_rgDir = Get-ChildItem "$vsCodeRoot" -Recurse -Filter "rg.exe" -ErrorAction SilentlyContinue |
              Where-Object { $_.FullName -like "*ripgrep-universal*" } |
              Select-Object -First 1
    if ($_rgDir) {
        $_vsRg    = $_rgDir.FullName
        $_cargoRg = "$cargoRoot\bin\rg.exe"
        $_vsHash    = (Get-FileHash $_vsRg    -Algorithm MD5).Hash
        $_cargoHash = (Get-FileHash $_cargoRg -Algorithm MD5).Hash
        if ($_vsHash -ne $_cargoHash) {
            Write-Host "  rg wire-in stale (VSCode updated?) — re-wiring..." -ForegroundColor Yellow
            Set-VSCodeRgWire
        }
    }
    Start-Process -FilePath "$vsCodeRoot\Code - Insiders.exe" -ArgumentList (@("--reuse-window") + $args)
}

if ($pythonRoot) {
    $basePaths += @(
        $pythonRoot,
        "$pythonRoot\Scripts"
    )
}

# OpenSSL
if (Test-Path "$opensslRoot\include\openssl\ssl.h") {
    $env:OPENSSL_DIR         = $opensslRoot
    $env:OPENSSL_NO_VENDOR   = "1"
    $env:OPENSSL_INCLUDE_DIR = "$opensslRoot\include"
    $env:OPENSSL_LIB_DIR     = "$opensslRoot\lib"
    $env:WITH_SSL            = $opensslRoot
    $env:CMAKE_PREFIX_PATH   = $opensslRoot
    # CMake 4.x compatibility for legacy vendored CMakeLists.txt (e.g. audiopus_sys/opus)
    $env:CMAKE_POLICY_VERSION_MINIMUM = "3.5"

    # SSE4.1 globally for clang-cl — Opus per-file GCC flags are silently dropped in MSVC mode
    $env:CFLAGS = "-msse4.1"

    # Python 3.15 forward compatibility for pyo3 — suppresses "version newer than max supported"
    # check and builds using the stable ABI. Required until pyo3 0.28+ ships with native 3.15 support.
    $env:PYO3_USE_ABI3_FORWARD_COMPATIBILITY = "1"
    $basePaths += "$opensslRoot\bin"
}

if (Test-Path "$perlRoot\perl\bin\perl.exe") {
    $basePaths += @(
        "$perlRoot\perl\bin",
        "$perlRoot\c\bin"
    )
}

# MySQL - official Oracle connector
if (Test-Path "$mysqlRoot\lib\libmysql.lib") {
    $basePaths += @("$mysqlRoot\bin", "$mysqlRoot\lib")
    $env:MYSQLCLIENT_LIB_DIR       = "$mysqlRoot\lib"
    $env:MYSQLCLIENT_LIBNAME       = "libmysql"
    $env:MYSQLCLIENT_NO_PKG_CONFIG = "1"
    $env:MYSQL_INCLUDE_DIR         = "$mysqlRoot\include"

    # Auto-detect version — primary source: mysql_version.h header
    $mysqlVersionHeader = "$mysqlRoot\include\mysql_version.h"
    $detectedVersion = $null

    if (Test-Path $mysqlVersionHeader) {
        $verLine = Select-String -Path $mysqlVersionHeader -Pattern 'MYSQL_SERVER_VERSION\s+"([\d.][\d.\-\w]*)"'
        if ($verLine) {
            $detectedVersion = $verLine.Matches[0].Groups[1].Value
        }
    }

    # Fallback: ask mysql.exe directly if the header didn't give us a version
    if (-not $detectedVersion -and (Test-Path "$mysqlRoot\bin\mysql.exe")) {
        $verOutput = & "$mysqlRoot\bin\mysql.exe" --version 2>$null
        if ($verOutput -match '(\d+\.\d+\.\d+)') {
            $detectedVersion = $Matches[1]
        }
    }

    if ($detectedVersion) {
        $env:MYSQLCLIENT_VERSION = $detectedVersion
    } else {
        Write-Warning "Could not auto-detect MySQL version from header or mysql.exe — MYSQLCLIENT_VERSION not set"
    }
}

# PostgreSQL
if (Test-Path "$postgresRoot\lib\libpq.lib") {
    $basePaths += "$postgresRoot\bin"
    $env:PQ_LIB_DIR    = "$postgresRoot\lib"
    $env:PQ_LIB_STATIC = "0"
}

# SqLite
if (Test-Path "$sqliteRoot\sqlite3.lib") {
    $env:SQLITE3_LIB_DIR     = $sqliteRoot
    $env:SQLITE3_LIB_NAME    = "sqlite3"
    $env:SQLITE3_INCLUDE_DIR = Get-ChildItem "$sqliteRoot" -Recurse -Filter sqlite3.h |
                               Select-Object -First 1 -ExpandProperty DirectoryName
    $basePaths += $sqliteRoot
}

# BZip2 — DLL on PATH for runtime consumers (e.g. pcre2grep when enabled)
if (Test-Path "$bzip2Root\bin") {
    $basePaths += "$bzip2Root\bin"
}

# ZLib — DLL on PATH
if (Test-Path "$zlibRoot\bin") {
    $basePaths += "$zlibRoot\bin"
}

# Rust/Cargo — always in PATH
if (Test-Path "$cargoRoot\bin") {
    $basePaths += "$cargoRoot\bin"
}


if (Test-Path "$rustRoot\bin") {
    $basePaths += "$rustRoot\bin"
}

if (Test-Path "$clangRoot\bin\lld-link.exe") {
    $env:CARGO_HOME  = $cargoRoot
    $env:RUSTUP_HOME = $rustRoot
}

# PCRE2 custom build - DLL needed at runtime by PyPcre and ripgrep
if (Test-Path "D:\Programs\pcre2-clang-win\bin\pcre2-8.dll") {
    $basePaths += "D:\Programs\pcre2-clang-win\bin"
}

# MinGit - prefer over MSYS2 git which gets dragged in via usr\bin below
if (Test-Path "$mingitRoot\cmd\git.exe") {
    $basePaths += "$mingitRoot\bin"    # ← DLLs (libpcre2, libiconv, zlib) findable in PATH
    $basePaths += "$mingitRoot\cmd"
}

# Go
if (Test-Path "$goRoot\bin\go.exe") {
    $env:GOROOT = $goRoot
    $env:GOPATH = $goPath
    $basePaths += "$goRoot\bin"
    $basePaths += "$goPath\bin"    # go install puts binaries here (e.g. gokiteconnect tools)
}

# libclang for bindgen (required by libsqlite3-sys, librocksdb-sys, etc.)
if (Test-Path "$clangRoot\bin\libclang.dll") {
    $env:LIBCLANG_PATH = "$clangRoot\bin"
} elseif (Test-Path "$msys64Root\ucrt64\bin\libclang.dll") {
    $env:LIBCLANG_PATH = "$msys64Root\ucrt64\bin"
}

# bsdtar — our built version wins over msys64\usr\bin\bsdtar.exe
if (Test-Path "$libarchiveRoot\bin\bsdtar.exe") {
    $basePaths += "$libarchiveRoot\bin"
}

# MSYS2 bash only - needed for packages that require bash to build from source (e.g. pythonmonkey/SpiderMonkey)
# WARNING: usr\bin contains GNU coreutils that may shadow Windows commands (e.g. find, sort, link)
# link.exe conflict is mitigated by $msvcBinPath being prepended earlier in $basePaths
if (Test-Path "$msys64Root\usr\bin\bash.exe") {
    $basePaths += "$msys64Root\usr\bin"
}

$env:PATH = ($basePaths -join ";") + ";$env:PATH"

# Poppler (pdftotext etc.) — appended so its bundled DLLs don't shadow your custom builds
if (Test-Path "$popplerRoot\Library\bin\pdftotext.exe") {
    $env:PATH = "$env:PATH;$popplerRoot\Library\bin"
}

# Pandoc — single static exe, used by rga for docx/odt/epub
if (Test-Path "$pandocRoot\pandoc.exe") {
    $env:PATH = "$env:PATH;$pandocRoot"
}

# Force MinGit ahead of any MSYS2 git already in PATH (usr\bin was just appended above)
if (Test-Path "$mingitRoot\cmd\git.exe") {
    $env:PATH = "$mingitRoot\cmd;$mingitRoot\bin;" + $env:PATH
}

# Force standalone meson ahead of Python Scripts meson.exe
# (.cmd loses to .exe in PATH resolution even when listed first)
if (Test-Path "$mesonRoot\meson.cmd") {
    $env:PATH = "$mesonRoot;" + $env:PATH
}

# Force cmake ahead of Python Scripts cmake.exe
if (Test-Path "$cmakeRoot\bin\cmake.exe") {
    if (Test-Path "$ninjaRoot\bin\ninja.exe") {
        $env:PATH = "$ninjaRoot\bin;$cmakeRoot\bin;" + $env:PATH
    } else {
        $env:PATH = "$cmakeRoot\bin;" + $env:PATH
    }
}


# Unicode fix for Python on Windows cp1252 terminals
$env:PYTHONUTF8 = "1"

# =====================================================
# EXPLICIT TOOL ALIASES - All 4 Toolchains
# =====================================================

# --- MSVC Toolchain Aliases ---
if (Test-Path "$msvcBinPath\cl.exe") {
    Set-Alias -Name cl-msvc    -Value "$msvcBinPath\cl.exe"    -Force
    Set-Alias -Name link-msvc  -Value "$msvcBinPath\link.exe"  -Force
    Set-Alias -Name lib-msvc   -Value "$msvcBinPath\lib.exe"   -Force
    Set-Alias -Name nmake-msvc -Value "$msvcBinPath\nmake.exe" -Force
}

# --- MSYS2 GCC Toolchain Aliases ---
if (Test-Path "$msys64Root\ucrt64\bin\gcc.exe") {
    Set-Alias -Name gcc-msys -Value "$msys64Root\ucrt64\bin\gcc.exe"  -Force
    Set-Alias -Name g++-msys -Value "$msys64Root\ucrt64\bin\g++.exe"  -Force
    Set-Alias -Name ld-msys  -Value "$msys64Root\ucrt64\bin\ld.exe"   -Force
    Set-Alias -Name ar-msys  -Value "$msys64Root\ucrt64\bin\ar.exe"   -Force
}

# --- MSYS2 Clang Toolchain Aliases ---
if (Test-Path "$msys64Root\ucrt64\bin\clang.exe") {
    Set-Alias -Name clang-msys   -Value "$msys64Root\ucrt64\bin\clang.exe"   -Force
    Set-Alias -Name clang++-msys -Value "$msys64Root\ucrt64\bin\clang++.exe" -Force
    Set-Alias -Name lld-msys     -Value "$msys64Root\ucrt64\bin\lld.exe"     -Force
}

# --- Windows Clang Toolchain Aliases ---
if (Test-Path "$clangRoot\bin\clang.exe") {
    Set-Alias -Name clang-win     -Value "$clangRoot\bin\clang.exe"    -Force
    Set-Alias -Name clang++-win   -Value "$clangRoot\bin\clang++.exe"  -Force
    Set-Alias -Name clang-cl-win  -Value "$clangRoot\bin\clang-cl.exe" -Force
    Set-Alias -Name lld-link-win  -Value "$clangRoot\bin\lld-link.exe" -Force
}

# --- Source Build Aliases ---
#Set-Alias -Name update-winnasm-clang    -Value Update-WinNasm-Clang    -Force
#Set-Alias -Name update-winopenssl-clang -Value Update-WinOpenSSL-Clang -Force

# --- Go Alias ---
if (Test-Path "$goRoot\bin\go.exe") {
    Set-Alias -Name go-win -Value "$goRoot\bin\go.exe" -Force
}

# --- CMake Aliases ---
if (Test-Path "$cmakeRoot\bin\cmake.exe") {
    Set-Alias -Name cmake-win -Value "$cmakeRoot\bin\cmake.exe" -Force
}
if (Test-Path "$msys64Root\ucrt64\bin\cmake.exe") {
    Set-Alias -Name cmake-msys -Value "$msys64Root\ucrt64\bin\cmake.exe" -Force
}

# --- Ninja Aliases ---
# ninja-win  → standalone ninja (D:\Programs\ninja), preferred for Windows toolchains
# ninja-cmake → cmake-bundled ninja (D:\Programs\cmake\bin), explicit fallback alias
# ninja-msys  → MSYS2 ucrt64 ninja, unchanged
if (Test-Path "$ninjaRoot\bin\ninja.exe") {
    Set-Alias -Name ninja-win -Value "$ninjaRoot\bin\ninja.exe" -Force
} elseif (Test-Path "$cmakeRoot\bin\ninja.exe") {
    Set-Alias -Name ninja-win -Value "$cmakeRoot\bin\ninja.exe" -Force
}
if (Test-Path "$cmakeRoot\bin\ninja.exe") {
    Set-Alias -Name ninja-cmake -Value "$cmakeRoot\bin\ninja.exe" -Force
}
if (Test-Path "$msys64Root\ucrt64\bin\ninja.exe") {
    Set-Alias -Name ninja-msys -Value "$msys64Root\ucrt64\bin\ninja.exe" -Force
}

# --- Meson function (wraps .pyz or .exe transparently) ---
# meson-win  → preferred: D:\Programs\meson\meson.pyz (git zipapp) or meson.exe
# meson-pip  → pip-installed meson (D:\Programs\Python\Scripts), explicit fallback
$_mesonExe = Update-WinMeson
if ($_mesonExe) {
    $script:_mesonExePath = $_mesonExe
    function meson-win {
        if ($script:_mesonExePath -like "*.pyz") {
            & "$pythonRoot\python.exe" $script:_mesonExePath @args
        } else {
            & $script:_mesonExePath @args
        }
    }
    if (Test-Path "$mesonRoot\meson.pyz") {
        Set-Alias -Name meson-standalone -Value "$mesonRoot\meson.pyz" -Force -ErrorAction SilentlyContinue
    }
}
if (Test-Path "$pythonRoot\Scripts\meson.exe") {
    Set-Alias -Name meson-pip -Value "$pythonRoot\Scripts\meson.exe" -Force
}

# ~line 1146 area - after meson-win and ninja-win aliases
# ── pip build helper ──────────────────────────────────────────────────────────
# Uses pip meson.exe temporarily so ninja can spawn it as a direct process,
# then restores PATH. Git-built meson stays at priority for everything else.
function Invoke-PipBuild {
    $savedPath = $env:PATH
    $env:PATH = "$pythonRoot\Scripts;" + $env:PATH
    try {
        & pip install . --no-build-isolation @args
    } finally {
        $env:PATH = $savedPath
    }
}
Set-Alias pipbuild Invoke-PipBuild

# --- Make Aliases ---
if (Test-Path "$msys64Root\ucrt64\bin\make.exe") {
    Set-Alias -Name make-msys -Value "$msys64Root\ucrt64\bin\make.exe" -Force
}

# --- Python Aliases ---
if (Test-Path "$pythonRoot\python.exe") {
    Set-Alias -Name python    -Value "$pythonRoot\python.exe"      -Force
    Set-Alias -Name python3   -Value "$pythonRoot\python.exe"      -Force
    Set-Alias -Name python314 -Value "$pythonRoot\python.exe"      -Force
    Set-Alias -Name py        -Value "$pythonRoot\python.exe"      -Force
    Set-Alias -Name py314     -Value "$pythonRoot\python.exe"      -Force
    Set-Alias -Name pip       -Value "$pythonRoot\Scripts\pip.exe" -Force
    Set-Alias -Name pip3      -Value "$pythonRoot\Scripts\pip.exe" -Force
    Set-Alias -Name pip314    -Value "$pythonRoot\Scripts\pip.exe" -Force
}

# --- Perl Alias ---
if (Test-Path "$perlRoot\perl\bin\perl.exe") {
    Set-Alias -Name perl-win -Value "$perlRoot\perl\bin\perl.exe" -Force
}

# --- Perl PCRE2 function (re::engine::PCRE2 10.47) ---
if (Test-Path "$perlRoot\perl\bin\perl.exe") {
    function perl-pcre2 {
        & "$perlRoot\perl\bin\perl.exe" -Mre::engine::PCRE2 @args
    }
}

# --- NASM Alias ---
if (Test-Path "$nasmRoot\nasm.exe") {
    Set-Alias -Name nasm-win -Value "$nasmRoot\nasm.exe" -Force
}

# --- Bison/Flex Aliases ---
if (Test-Path "$bisonRoot\win_bison.exe") {
    Set-Alias -Name bison-win -Value "$bisonRoot\win_bison.exe" -Force
    Set-Alias -Name flex-win  -Value "$bisonRoot\win_flex.exe"  -Force
}

# =====================================================
# Helper Function: Clean Toolchain Paths
# =====================================================
function Remove-ToolchainPaths {
    $pathsToRemove = @(
        "*\cmake\bin*",
        "*\clang\bin*",
        "*\msvc\*\bin*",
        "*\msys64\ucrt64\bin*",
        "*\msys64\usr\bin*",
        "*Windows Kits*\bin*",
        "*\ninja*"           # covers standalone D:\Programs\ninja prepended by toolchain switches
    )
    $currentPath = $env:PATH -split ';'
    $cleanPath = $currentPath | Where-Object {
        $item = $_
        $shouldRemove = $false
        foreach ($pattern in $pathsToRemove) {
            if ($item -like $pattern) {
                $shouldRemove = $true
                break
            }
        }
        -not $shouldRemove
    }
    $env:PATH = $cleanPath -join ';'
}

# Reset-Toolchain is defined at end of profile after full env snapshot is taken
# Alias registered there too

# =====================================================
# Toolchain 1: Windows MSVC
# =====================================================
function Use-WindowsMSVC {
    Write-Host "`n==> Switching to Windows MSVC toolchain..." -ForegroundColor Cyan
    Write-Host "  MSVC: $vcToolsVersion  SDK: $windowsSDKVersion" -ForegroundColor Gray
    Remove-ToolchainPaths
    # Portable MSBuild + vswhere — only active with MSVC toolchain
    if (Test-Path "D:\Programs\dotnet\MSBuild.exe") {
        $env:MSBUILD                           = "D:\Programs\dotnet\MSBuild.exe"
        $env:DOTNET_ROOT                       = "D:\Programs\dotnet"
        $env:DOTNET_NOLOGO                     = "1"
        $env:DOTNET_TELEMETRY_OPTOUT           = "1"
        $env:DOTNET_CLI_TELEMETRY_OPTOUT       = "1"
        $env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = "1"
        $env:PATH = "D:\Programs\dotnet;$msvcRoot;" + $env:PATH
    }

    # node-gyp / MSBuild VS detection override
    $env:GYP_MSVS_VERSION        = "2022"
    $env:GYP_MSVS_OVERRIDE_PATH  = $msvcRoot
    $env:npm_config_msvs_version = "2022"
    
    $msvcPaths = @(
        "$cmakeRoot\bin",
        "$msvcBinPath",
        "$windowsKitsRoot\bin\$windowsSDKVersion\$targetArch"
    )
    foreach ($path in $msvcPaths) {
        if (Test-Path $path) { $env:PATH = "$path;$env:PATH" }
    }
    # Prepend standalone ninja on top so it wins over cmake-bundled ninja
    if (Test-Path "$ninjaRoot\ninja.exe") {
        $env:PATH = "$ninjaRoot;$env:PATH"
    }
    $env:VSCMD_ARG_HOST_ARCH  = $hostArch
    $env:VSCMD_ARG_TGT_ARCH   = $targetArch
    $env:VCToolsVersion       = $vcToolsVersion
    $env:WindowsSDKVersion    = "$windowsSDKVersion\"
    $env:VCToolsInstallDir    = "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\"
    $env:VCINSTALLDIR         = "$msvcRoot\VC\"
    $env:WindowsSdkBinPath    = "$windowsKitsRoot\bin\"
    $env:WindowsSDKDir        = $windowsKitsRoot
    $env:INCLUDE = @(
        "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\include",
        "$windowsKitsRoot\Include\$windowsSDKVersion\ucrt",
        "$windowsKitsRoot\Include\$windowsSDKVersion\shared",
        "$windowsKitsRoot\Include\$windowsSDKVersion\um",
        "$windowsKitsRoot\Include\$windowsSDKVersion\winrt"
    ) -join ";"
    $env:LIB = @(
        "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\lib\$targetArch",
        "$windowsKitsRoot\Lib\$windowsSDKVersion\ucrt\$targetArch",
        "$windowsKitsRoot\Lib\$windowsSDKVersion\um\$targetArch"
    ) -join ";"
    $env:CMAKE_GENERATOR = "Ninja"
    $env:CMAKE_BUILD_TYPE = "Release"
    if (Test-Path "$ninjaRoot\bin\ninja.exe") {
        $env:CMAKE_MAKE_PROGRAM = "$ninjaRoot\bin\ninja.exe"
    } elseif (Test-Path "$cmakeRoot\bin\ninja.exe") {
        $env:CMAKE_MAKE_PROGRAM = "$cmakeRoot\bin\ninja.exe"
    } else {
        $env:CMAKE_GENERATOR    = "NMake Makefiles"
        $env:CMAKE_MAKE_PROGRAM = "$msvcBinPath\nmake.exe"
    }
    $env:CC                  = "$msvcBinPath\cl.exe"
    $env:CXX                 = "$msvcBinPath\cl.exe"
    $env:CMAKE_C_COMPILER    = "$msvcBinPath\cl.exe"
    $env:CMAKE_CXX_COMPILER  = "$msvcBinPath\cl.exe"
    $env:DISTUTILS_USE_SDK = "1"
    $env:MSSdk             = "1"
    Remove-Item Env:\CMAKE_LINKER -ErrorAction SilentlyContinue
    Write-Host "✓ MSVC toolchain active" -ForegroundColor Green
    Write-Host "  Compiler:  $msvcBinPath\cl.exe" -ForegroundColor White
    Write-Host "  Linker:    $msvcBinPath\link.exe" -ForegroundColor White
    Write-Host "  CMake:     $cmakeRoot\bin\cmake.exe" -ForegroundColor White
    Write-Host "  Ninja:     $($env:CMAKE_MAKE_PROGRAM)" -ForegroundColor White
}

# =====================================================
# Toolchain 2: MSYS2 GCC
# =====================================================
function Use-MSYS2GCC {
    Write-Host "`n==> Switching to MSYS2 GCC toolchain..." -ForegroundColor Cyan
    Remove-ToolchainPaths
    $msys2Paths = @(
        "$msys64Root\usr\bin",       # <-- sed, awk, grep, perl, find, bash, etc.
        "$msys64Root\usr\local\bin", # <-- optional: locally-installed MSYS2 tools
        "$msys64Root\ucrt64\bin"     # gcc, g++, ninja, cmake, pkg-config, etc.
    )
    foreach ($path in $msys2Paths) {
        if (Test-Path $path) { $env:PATH = "$path;$env:PATH" }
    }
    $env:INCLUDE = "$msys64Root\ucrt64\include"
    $env:LIB     = "$msys64Root\ucrt64\lib"
    $env:CMAKE_GENERATOR    = "Ninja"
    $env:CMAKE_MAKE_PROGRAM = "$msys64Root\ucrt64\bin\ninja.exe"
    $env:CC                 = "$msys64Root\ucrt64\bin\gcc.exe"
    $env:CXX                = "$msys64Root\ucrt64\bin\g++.exe"
    $env:CMAKE_C_COMPILER   = "$msys64Root\ucrt64\bin\gcc.exe"
    $env:CMAKE_CXX_COMPILER = "$msys64Root\ucrt64\bin\g++.exe"
    Remove-Item Env:\LINKER            -ErrorAction SilentlyContinue
    Remove-Item Env:\LINK              -ErrorAction SilentlyContinue
    Remove-Item Env:\CMAKE_LINKER      -ErrorAction SilentlyContinue
    Remove-Item Env:\VCToolsInstallDir -ErrorAction SilentlyContinue
    Remove-Item Env:\WindowsSDKDir     -ErrorAction SilentlyContinue
    Write-Host "✓ MSYS2 GCC toolchain active" -ForegroundColor Green
    Write-Host "  Compiler:  $msys64Root\ucrt64\bin\gcc.exe" -ForegroundColor White
    Write-Host "  Linker:    $msys64Root\ucrt64\bin\ld.exe (GNU ld)" -ForegroundColor White
    Write-Host "  CMake:     $msys64Root\ucrt64\bin\cmake.exe" -ForegroundColor White
    Write-Host "  Ninja:     $msys64Root\ucrt64\bin\ninja.exe" -ForegroundColor White
}

# =====================================================
# Toolchain 3: MSYS2 Clang
# =====================================================
function Use-MSYS2Clang {
    Write-Host "`n==> Switching to MSYS2 Clang toolchain..." -ForegroundColor Cyan
    Remove-ToolchainPaths
    $msys2Paths = @( "$msys64Root\ucrt64\bin" )
    foreach ($path in $msys2Paths) {
        if (Test-Path $path) { $env:PATH = "$path;$env:PATH" }
    }
    $env:INCLUDE = "$msys64Root\ucrt64\include"
    $env:LIB     = "$msys64Root\ucrt64\lib"
    $env:CMAKE_GENERATOR    = "Ninja"
    $env:CMAKE_MAKE_PROGRAM = "$msys64Root\ucrt64\bin\ninja.exe"
    $env:CC                 = "$msys64Root\ucrt64\bin\clang.exe"
    $env:CXX                = "$msys64Root\ucrt64\bin\clang++.exe"
    $env:CMAKE_C_COMPILER   = "$msys64Root\ucrt64\bin\clang.exe"
    $env:CMAKE_CXX_COMPILER = "$msys64Root\ucrt64\bin\clang++.exe"
    Remove-Item Env:\LINKER            -ErrorAction SilentlyContinue
    Remove-Item Env:\LINK              -ErrorAction SilentlyContinue
    Remove-Item Env:\CMAKE_LINKER      -ErrorAction SilentlyContinue
    Remove-Item Env:\VCToolsInstallDir -ErrorAction SilentlyContinue
    Remove-Item Env:\WindowsSDKDir     -ErrorAction SilentlyContinue
    Write-Host "✓ MSYS2 Clang toolchain active" -ForegroundColor Green
    Write-Host "  Compiler:  $msys64Root\ucrt64\bin\clang++.exe" -ForegroundColor White
    Write-Host "  Linker:    $msys64Root\ucrt64\bin\lld.exe (LLVM lld)" -ForegroundColor White
    Write-Host "  CMake:     $msys64Root\ucrt64\bin\cmake.exe" -ForegroundColor White
    Write-Host "  Ninja:     $msys64Root\ucrt64\bin\ninja.exe" -ForegroundColor White
}

# =====================================================
# Toolchain 4: Windows Clang (clang-cl)
# =====================================================
function Use-WindowsClang {
    Write-Host "`n==> Switching to Windows Clang-cl toolchain..." -ForegroundColor Cyan
    Remove-ToolchainPaths
    $clangPaths = @(
        "$cmakeRoot\bin",
        "$clangRoot\bin",
        "$msvcBinPath",
        "$windowsKitsRoot\bin\$windowsSDKVersion\$targetArch",
        "$windowsKitsRoot\bin\$windowsSDKVersion\$targetArch\ucrt"
    )
    foreach ($path in $clangPaths) {
        if (Test-Path $path) { $env:PATH = "$path;$env:PATH" }
    }
    # Prepend standalone ninja — fixed path to bin\ninja.exe
    if (Test-Path "$ninjaRoot\bin\ninja.exe") {
        $env:PATH = "$ninjaRoot\bin;$env:PATH"
    }
    $env:WindowsSDKVersion = "$windowsSDKVersion\"
    $env:WindowsSDKDir     = $windowsKitsRoot
    $env:INCLUDE = @(
        "$clangRoot\include",
        "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\include",
        "$windowsKitsRoot\Include\$windowsSDKVersion\ucrt",
        "$windowsKitsRoot\Include\$windowsSDKVersion\shared",
        "$windowsKitsRoot\Include\$windowsSDKVersion\um"
    ) -join ";"
    $env:LIB = @(
        "$clangRoot\lib",
        "$msvcRoot\VC\Tools\MSVC\$vcToolsVersion\lib\$targetArch",
        "$windowsKitsRoot\Lib\$windowsSDKVersion\ucrt\$targetArch",
        "$windowsKitsRoot\Lib\$windowsSDKVersion\um\$targetArch"
    ) -join ";"
    $env:CMAKE_GENERATOR = "Ninja"
    $env:CMAKE_BUILD_TYPE = "Release"

    # Resolve ninja directly — avoids circular call back into Update-WinNinja
    # which would trigger a second Use-WindowsClang call
    if (Test-Path "$ninjaRoot\bin\ninja.exe") {
        $env:CMAKE_MAKE_PROGRAM = "$ninjaRoot\bin\ninja.exe"
    } elseif (Test-Path "$cmakeRoot\bin\ninja.exe") {
        $env:CMAKE_MAKE_PROGRAM = "$cmakeRoot\bin\ninja.exe"
    } else {
        $env:CMAKE_GENERATOR    = "NMake Makefiles"
        $env:CMAKE_MAKE_PROGRAM = "$msvcBinPath\nmake.exe"
    }

    $env:CC                  = "$clangRoot\bin\clang-cl.exe"
    $env:CLANG_WIN_PATH      = "$clangRoot\bin"
    $env:CXX                 = "$clangRoot\bin\clang-cl.exe"
    $env:CMAKE_C_COMPILER    = "$clangRoot\bin\clang-cl.exe"
    $env:CMAKE_CXX_COMPILER  = "$clangRoot\bin\clang-cl.exe"
    $env:CMAKE_LINKER        = "$clangRoot\bin\lld-link.exe"
    $env:DISTUTILS_USE_SDK   = "1"
    $env:MSSdk               = "1"
    Remove-Item Env:\LINKER            -ErrorAction SilentlyContinue
    Remove-Item Env:\LINK              -ErrorAction SilentlyContinue
    Remove-Item Env:\VCToolsInstallDir -ErrorAction SilentlyContinue
    Write-Host "✓ Windows Clang-cl toolchain active" -ForegroundColor Green
    Write-Host "  Compiler:  $clangRoot\bin\clang-cl.exe" -ForegroundColor White
    Write-Host "  Linker:    $clangRoot\bin\lld-link.exe" -ForegroundColor White
    Write-Host "  CMake:     $cmakeRoot\bin\cmake.exe" -ForegroundColor White
    Write-Host "  Ninja:     $($env:CMAKE_MAKE_PROGRAM)" -ForegroundColor White
}

# =====================================================
# Update-RandomgenWin: build randomgen from the PyPI sdist with clang-cl
# Requires (from your profile): $pythonRoot, $mesonRoot, use-clang-win, Update-WinMeson
#   (Update-WinMeson must be the version that builds the meson.exe shim passing its
#    own path to mesonmain.run, so Ninja records meson.exe instead of meson.pyz)
# Usage:
#   Update-RandomgenWin                    # latest on PyPI, skips if already installed
#   Update-RandomgenWin -Version 2.3.0     # specific version
#   Update-RandomgenWin -Force             # rebuild even if the version is installed
# =====================================================
function Update-RandomgenWin {
    param(
        [string]$Version,     # default: latest on PyPI
        [switch]$Force        # rebuild even if this version is already installed
    )

    $py       = "$pythonRoot\python.exe"
    $workDir  = "F:\git-sources\randomgen-src"
    $buildDir = "F:\git-sources\randomgen-build"
    $logFile  = "D:\temp\randomgen_build.log"
    New-Item -ItemType Directory (Split-Path $logFile) -Force | Out-Null

    # ── Resolve version + sdist from PyPI ────────────────────────────
    $url = if ($Version) { "https://pypi.org/pypi/randomgen/$Version/json" }
           else          { "https://pypi.org/pypi/randomgen/json" }
    try   { $meta = Invoke-RestMethod $url -ErrorAction Stop }
    catch { Write-Host "✗ Could not query PyPI: $_" -ForegroundColor Red; return }

    $target = $meta.info.version
    $sdist  = $meta.urls | Where-Object packagetype -eq 'sdist' | Select-Object -First 1
    if (-not $sdist) { Write-Host "✗ No sdist for randomgen $target" -ForegroundColor Red; return }

    $installed = & $py -c "import importlib.metadata as m; print(m.version('randomgen'))" 2>$null
    if ($installed -eq $target -and -not $Force) {
        Write-Host "✓ randomgen $target already installed (use -Force to rebuild)" -ForegroundColor Green
        return
    }
    Write-Host "==> Building randomgen $target (installed: $(if ($installed) { $installed } else { 'none' }))" -ForegroundColor Cyan

    # ── Make sure the meson.exe shim exists (Ninja must be able to launch it) ──
    $null = Update-WinMeson
    if (-not (Test-Path "$mesonRoot\meson.exe")) {
        Write-Host "✗ meson.exe shim missing — run Update-WinMeson -Update" -ForegroundColor Red; return
    }

    # ── Build prerequisites for --no-build-isolation ─────────────────
    & $py -c "import mesonpy, numpy, Cython" 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  Installing build prerequisites..." -ForegroundColor Gray
        & $py -m pip install meson-python numpy cython
        if ($LASTEXITCODE -ne 0) { Write-Host "✗ Prerequisite install failed" -ForegroundColor Red; return }
    }

    # ── Download, verify, extract ────────────────────────────────────
    Remove-Item $workDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory $workDir -Force | Out-Null
    $tgz = Join-Path $workDir $sdist.filename
    Invoke-WebRequest $sdist.url -OutFile $tgz
    if ((Get-FileHash $tgz -Algorithm SHA256).Hash.ToLower() -ne $sdist.digests.sha256) {
        Write-Host "✗ SHA256 mismatch for $($sdist.filename)" -ForegroundColor Red; return
    }
    & $py -c "import sys,tarfile; tarfile.open(sys.argv[1]).extractall(sys.argv[2], filter='data')" $tgz $workDir
    $src = Get-ChildItem $workDir -Directory | Select-Object -First 1 -ExpandProperty FullName
    if (-not $src) { Write-Host "✗ Extraction failed" -ForegroundColor Red; return }

    # ── Patch: clang-cl defines both __clang__ and _MSC_VER ──────────
    $f   = Join-Path $src "randomgen\src\common\cpu_features.c"
    $old = '#if defined(__clang__) || defined(__GNUC__)'
    $new = '#if (defined(__clang__) || defined(__GNUC__)) && !defined(_MSC_VER)'
    $c   = [System.IO.File]::ReadAllText($f)
    if     ($c.Contains($new)) { Write-Host "✓ cpu_features.c already patched" -ForegroundColor Green }
    elseif ($c.Contains($old)) {
        [System.IO.File]::WriteAllText($f, $c.Replace($old, $new))
        Write-Host "✓ cpu_features.c patched for clang-cl" -ForegroundColor Green
    }
    else { Write-Host "⚠ cpu_features.c pattern not found — upstream may have changed; building unpatched" -ForegroundColor Yellow }

    # ── Snapshot env (restored in finally) ───────────────────────────
    $envNames = 'PATH','CC','CXX','CC_LD','CXX_LD','CCACHE_DISABLE','CFLAGS','CXXFLAGS','INCLUDE','LIB',
                'CMAKE_C_COMPILER','CMAKE_CXX_COMPILER','CMAKE_GENERATOR','CMAKE_MAKE_PROGRAM',
                'CMAKE_LINKER','WindowsSDKVersion','WindowsSDKDir','VCToolsInstallDir','LINKER','LINK'
    $saved = @{}
    foreach ($n in $envNames) { $saved[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }

    $ok = $false
    try {
        use-clang-win
        $env:CC  = "clang-cl";   $env:CXX  = "clang-cl"
        $env:CC_LD = "lld-link"; $env:CXX_LD = "lld-link"
        $env:CCACHE_DISABLE = "1"                          # avoid Strawberry Perl's ccache
        $env:CFLAGS   = "-msse4.1 -maes -mpclmul"          # clang needs explicit AES-NI / PCLMUL
        $env:CXXFLAGS = $env:CFLAGS

        Remove-Item $buildDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "  Compiling (full log: $logFile)..." -ForegroundColor Gray
        & $py -m pip install $src --no-build-isolation --no-deps --force-reinstall -v `
            "--config-settings=build-dir=$($buildDir -replace '\\','/')" *> $logFile
        $ok = ($LASTEXITCODE -eq 0)
    }
    finally {
        foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n, $saved[$n], 'Process') }
        Set-Location D:\
    }

    if (-not $ok) {
        Write-Host "✗ randomgen build failed — first errors:" -ForegroundColor Red
        Select-String -Path $logFile -Pattern 'FAILED:|\): error:|lld-link: error|ninja: fatal|fatal error' -Context 0,6 |
            Select-Object -First 3
        return
    }

    # ── Verify ───────────────────────────────────────────────────────
    & $py -c "import randomgen as r; from randomgen import AESCounter; print('randomgen', r.__version__, '| AESCounter:', AESCounter(1234).random_raw(2))"
    if ($LASTEXITCODE -eq 0) { Write-Host "✓ randomgen $target built with clang-cl and installed" -ForegroundColor Green }
    else { Write-Host "⚠ Built, but the import test failed" -ForegroundColor Yellow }
}

# =====================================================
# Convenient Aliases
# =====================================================
Set-Alias -Name use-msvc       -Value Use-WindowsMSVC
Set-Alias -Name use-gcc        -Value Use-MSYS2GCC
Set-Alias -Name use-clang-msys -Value Use-MSYS2Clang
Set-Alias -Name use-clang-win  -Value Use-WindowsClang

# =====================================================
# Rust/Cargo Update Function
# =====================================================

function Update-Cargo {
    $customPackages = @{
        'ripgrep' = @{ flags = '-C target-cpu=native'; features = '--all-features' }
        'xh'      = @{ flags = '--cfg reqwest_unstable'; features = '--all-features' }
    }

    # ── Snapshot env ──
    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir

    use-clang-win

    try {
        Write-Host "`nChecking cargo-binstall..." -ForegroundColor Cyan
        cargo install cargo-binstall

        Write-Host "`nUpdating custom-compiled packages..." -ForegroundColor Cyan
        foreach ($pkg in $customPackages.Keys) {
            Write-Host "  Updating $pkg with custom flags..." -ForegroundColor Yellow
            $flags       = $customPackages[$pkg].flags
            $featuresArg = $customPackages[$pkg].features
            $oldRustFlags = $env:RUSTFLAGS
            $env:RUSTFLAGS = if ($oldRustFlags) { "$oldRustFlags $flags" } else { $flags }
            if ($featuresArg) {
                & cargo install $pkg $featuresArg.Split(' ')
            } else {
                & cargo install $pkg
            }
            if ($oldRustFlags) {
                $env:RUSTFLAGS = $oldRustFlags
            } else {
                Remove-Item Env:\RUSTFLAGS -ErrorAction SilentlyContinue
            }
        }

        Write-Host "`nUpdating remaining cargo packages..." -ForegroundColor Cyan
        cargo install-update -a

        Write-Host "`nAll Cargo updates complete!" -ForegroundColor Green

    } finally {
        # ── Restore env ──
        $env:PATH               = $savedPath
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCC)       { $env:CC                 = $savedCC       } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
        if ($savedCXX)      { $env:CXX                = $savedCXX      } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
        if ($savedCMakeC)   { $env:CMAKE_C_COMPILER   = $savedCMakeC   } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
        if ($savedCMakeCX)  { $env:CMAKE_CXX_COMPILER = $savedCMakeCX  } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
        if ($savedCMakeLn)  { $env:CMAKE_LINKER       = $savedCMakeLn  } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
        if ($savedWinSDKVer){ $env:WindowsSDKVersion  = $savedWinSDKVer} else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
        if ($savedWinSDKDir){ $env:WindowsSDKDir      = $savedWinSDKDir} else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
    }
}

# =====================================================
# Rust Toolchain Switching
# =====================================================

function Use-RustNightly {
    Remove-Item Env:\RUSTUP_TOOLCHAIN -ErrorAction SilentlyContinue
    rustup default nightly-x86_64-pc-windows-msvc
    Write-Host "✓ Rust toolchain → nightly (default)" -ForegroundColor Green
}

function Use-RustStable {
    Remove-Item Env:\RUSTUP_TOOLCHAIN -ErrorAction SilentlyContinue
    rustup default stable-x86_64-pc-windows-msvc
    Write-Host "✓ Rust toolchain → stable (default)" -ForegroundColor Green
}

function Get-RustToolchain {
    $active = rustup show active-toolchain 2>$null
    Write-Host "  Active: $active" -ForegroundColor Cyan
    Write-Host "  Installed:" -ForegroundColor Cyan
    rustup toolchain list
}

Set-Alias -Name use-rust-stable   -Value Use-RustStable
Set-Alias -Name use-rust-nightly  -Value Use-RustNightly
Set-Alias -Name rust-toolchain    -Value Get-RustToolchain


# =====================================================
# MysqlclientSrc Patch Function
# =====================================================
function Patch-MysqlclientSrc {
    # ── Patch 1: build.rs (Release folder path fix) ──────────────────
    $buildRs = Get-ChildItem "D:\Programs\cargo\registry\src" -Recurse -Filter "build.rs" |
        Where-Object { $_.FullName -like "*mysqlclient-src*" } |
        Select-Object -First 1

    if (-not $buildRs) {
        Write-Host "mysqlclient-src build.rs not found - may not be downloaded yet" -ForegroundColor Red
        Write-Host "Run: cargo install diesel_cli --all-features (let it fail once first)" -ForegroundColor Yellow
    } else {
        $content = Get-Content $buildRs.FullName -Raw
        if ($content -match 'dst\.push\("Release"\);') {
            $old = "    // on windows the library is in a different folder`n    if std::env::var(""CARGO_CFG_TARGET_ENV"").as_deref() == Ok(""msvc"") {`n        dst.push(""Release"");`n    }"
            $new = "    // on windows the library is in a different folder`n    // NOTE: patched - mysqlclient.lib lands directly in archive_output_directory`n    // if std::env::var(""CARGO_CFG_TARGET_ENV"").as_deref() == Ok(""msvc"") {`n    //     dst.push(""Release"");`n    // }"
            $content = $content.Replace($old, $new)
            [System.IO.File]::WriteAllText($buildRs.FullName, $content, [System.Text.Encoding]::UTF8)
            Write-Host "✓ Patched build.rs: $($buildRs.FullName)" -ForegroundColor Green
        } else {
            Write-Host "✓ Already patched build.rs: $($buildRs.FullName)" -ForegroundColor Cyan
        }
    }

    # ── Patch 2: ssl.cmake (OpenSSL 4.x support) ─────────────────────
    $sslCmake = Get-ChildItem "D:\Programs\cargo\registry\src" -Recurse -Filter "ssl.cmake" |
        Where-Object { $_.FullName -like "*mysqlclient-src*" } |
        Select-Object -First 1

    if (-not $sslCmake) {
        Write-Host "ssl.cmake not found - may not be downloaded yet" -ForegroundColor Red
        Write-Host "Run: cargo install diesel_cli --all-features (let it fail once first)" -ForegroundColor Yellow
        return
    }

    attrib -r $sslCmake.FullName
    $content = Get-Content $sslCmake.FullName -Raw

    if ($content -match 'VERSION_EQUAL 4') {
        Write-Host "✓ Already patched ssl.cmake: $($sslCmake.FullName)" -ForegroundColor Cyan
        return
    }

    # Patch 2a: Version detection in FIND_OPENSSL_VERSION macro
    $old2a = 'IF(OPENSSL_VERSION_MAJOR VERSION_EQUAL 3)'
    $new2a = 'IF(OPENSSL_VERSION_MAJOR VERSION_EQUAL 3 OR OPENSSL_VERSION_MAJOR VERSION_EQUAL 4)'
    $content = $content.Replace($old2a, $new2a)

    # Patch 2b: DLL naming in MYSQL_CHECK_SSL_DLLS macro
    $old2b = '      IF(OPENSSL_VERSION_MAJOR VERSION_EQUAL 3)
        SET(SSL_MSVC_VERSION_SUFFIX "-3")
        SET(SSL_MSVC_ARCH_SUFFIX "-x64")
      ENDIF()'
    $new2b = '      IF(OPENSSL_VERSION_MAJOR VERSION_EQUAL 3)
        SET(SSL_MSVC_VERSION_SUFFIX "-3")
        SET(SSL_MSVC_ARCH_SUFFIX "-x64")
      ENDIF()
      IF(OPENSSL_VERSION_MAJOR VERSION_EQUAL 4)
        SET(SSL_MSVC_VERSION_SUFFIX "-4")
        SET(SSL_MSVC_ARCH_SUFFIX "-x64")
      ENDIF()'
    $content = $content.Replace($old2b, $new2b)

    # Patch 2c: Fix OPENSSL_FIX_VERSION extraction for OpenSSL 3.x/4.x+
    # (OPENSSL_VERSION_PATCH macro no longer exists; parse from OPENSSL_VERSION_STR instead)
    $oldFix = 'SET(OPENSSL_FIX_VERSION "${OPENSSL_VERSION_PATCH}")'
    $newFix = 'FILE(STRINGS "${OPENSSL_INCLUDE_DIR}/openssl/opensslv.h" OPENSSL_VERSION_STR_LINE REGEX "^#[\t ]*define[\t ]+OPENSSL_VERSION_STR[\t ]+\"[0-9]+\.[0-9]+\.[0-9]+\"")
    STRING(REGEX REPLACE "^.*OPENSSL_VERSION_STR[\t ]+\"[0-9]+\.[0-9]+\.([0-9]+)\".*$" "\\1" OPENSSL_FIX_VERSION "${OPENSSL_VERSION_STR_LINE}")'
    $content = $content.Replace($oldFix, $newFix)

    [System.IO.File]::WriteAllText($sslCmake.FullName, $content, [System.Text.Encoding]::UTF8)
    Write-Host "✓ Patched ssl.cmake: $($sslCmake.FullName)" -ForegroundColor Green
}

# =====================================================
# Patch-MysqlclientSysVersionCheck Patch Function
# =====================================================
function Patch-MysqlclientSysVersionCheck {
    $buildRs = Get-ChildItem "D:\Programs\cargo\registry\src" -Recurse -Filter "build.rs" |
        Where-Object { $_.FullName -like "*mysqlclient-sys-*" } |
        Select-Object -First 1

    if (-not $buildRs) {
        Write-Host "mysqlclient-sys build.rs not found - may not be downloaded yet" -ForegroundColor Red
        Write-Host "Run: cargo install diesel_cli --features mysql (let it fail once first)" -ForegroundColor Yellow
        return
    }

    $content = Get-Content $buildRs.FullName -Raw
    $changed = $false

    # --- Patch A: strip pre-release/build suffixes (-er, -rc1, +build, ...) before matching ---
    if ($content -notmatch 'PATCHED: strip pre-release/build suffix') {
        $oldA = '        if version.starts_with("5.7") || version.starts_with("20.") || version == "20" {'
        $newA = @'
        // PATCHED: strip pre-release/build suffix (e.g. "-er", "-rc1", "+debug")
        // so unmatched MySQL/MariaDB pre-release tags don't block version matching.
        let version = version.split(|c| c == '-' || c == '+').next().unwrap_or(version);
        if version.starts_with("5.7") || version.starts_with("20.") || version == "20" {
'@
        if ($content -match [regex]::Escape($oldA)) {
            $content = $content.Replace($oldA, $newA)
            Write-Host "✓ Applied patch A (strip pre-release suffix)" -ForegroundColor Green
            $changed = $true
        } else {
            Write-Host "⚠ Anchor for patch A not found — skipping (may already differ)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "✓ Patch A already applied" -ForegroundColor Cyan
    }

    # --- Patch B: fall back to the newest known non-MariaDB variant instead of panicking ---
    if ($content -notmatch 'PATCHED: unrecognized version') {
        $oldB = @'
        } else if version.starts_with("3.4")
            || version.starts_with("11")
            || version.starts_with("12")
            || version.starts_with("13")
        {
            Some(Self::MariaDb34)
        } else {
            None
        }
    }
'@
        $newB = @'
        } else if version.starts_with("3.4")
            || version.starts_with("11")
            || version.starts_with("12")
            || version.starts_with("13")
        {
            Some(Self::MariaDb34)
        } else {
            // PATCHED: unrecognized version - fall back to the newest MySQL (non-MariaDB)
            // variant this crate ships, read from its own ALL list / ismariadb() at build
            // time, rather than a version number hardcoded in this patch. This survives
            // future mysqlclient-sys releases adding newer variants without edits here.
            Self::ALL.iter().rev().find(|v| !v.ismariadb()).copied()
        }
    }
'@
        if ($content -match [regex]::Escape($oldB)) {
            $content = $content.Replace($oldB, $newB)
            Write-Host "✓ Applied patch B (dynamic newest-version fallback)" -ForegroundColor Green
            $changed = $true
        } else {
            Write-Host "⚠ Anchor for patch B not found — skipping (may already differ)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "✓ Patch B already applied" -ForegroundColor Cyan
    }

    if ($changed) {
        [System.IO.File]::WriteAllText($buildRs.FullName, $content, [System.Text.Encoding]::UTF8)
        Write-Host "`n✓ build.rs updated: $($buildRs.FullName)" -ForegroundColor Green
    } else {
        Write-Host "`nNo changes made — already patched or anchors not found." -ForegroundColor Gray
    }
}
Set-Alias -Name patch-mysqlsys -Value Patch-MysqlclientSysVersionCheck

# =====================================================
# npm Global Package Update Function
# =====================================================

# Packages with install scripts that are safe to auto-approve
$npmSafeScriptPackages = @("yarn", "node-gyp", "esbuild", "pnpm")

function Update-GlobalNpm {
    # 1. Pre-flight: Unblock npm/npx PowerShell wrappers only
    if (Test-Path $nodejsRoot) {
        Write-Host "Checking for blocked scripts in $nodejsRoot..." -ForegroundColor Gray
        Get-ChildItem -Path $nodejsRoot -Filter "*.ps1" -ErrorAction SilentlyContinue | Unblock-File
        Get-ChildItem -Path $nodejsRoot -Filter "*.cmd" -ErrorAction SilentlyContinue | Unblock-File
    }

    if (Get-Command npm -ErrorAction SilentlyContinue) {
        Write-Host "`nUpdating global npm packages..." -ForegroundColor Cyan
        try {
            npm config set prefix $nodejsRoot
            $json = npm list -g --depth=0 --json 2>$null | ConvertFrom-Json
            if ($json.dependencies) {
                $pkgs = $json.dependencies.PSObject.Properties.Name
            } elseif ($json.node_modules) {
                $pkgs = $json.node_modules.PSObject.Properties.Name
            } else {
                $pkgs = Get-ChildItem "$nodejsRoot\node_modules" -Directory -ErrorAction SilentlyContinue |
                         Where-Object { $_.Name -notmatch '^.npm$' -and $_.Name -notlike '.bin*' } |
                         ForEach-Object {
                             if ($_.Name.StartsWith("@")) {
                                 Get-ChildItem $_.FullName -Directory | ForEach-Object { "$($_.Parent.Name)/$($_.Name)" }
                             } else { $_.Name }
                         }
            }
            if (-not $pkgs) {
                Write-Host "No global npm packages found under $nodejsRoot." -ForegroundColor Yellow
                return
            }
            $pkgs | Out-File "$env:USERPROFILE\npm-global-packages.txt" -Force
            Write-Host "  Package list saved to npm-global-packages.txt" -ForegroundColor Gray
            foreach ($pkg in $pkgs) {
                if ($pkg -in @("npm", "npx", "corepack")) {
                    Write-Host "  Skipping $pkg (managed by Node.js installer)" -ForegroundColor Gray
                    continue
                }
                Write-Host "  Updating $pkg..." -ForegroundColor Yellow
                npm install -g "$pkg@latest"
            }

            # 2. Post-install: auto-approve install scripts for known-safe packages
            Write-Host "`nChecking for pending install scripts..." -ForegroundColor Gray
            $pendingRaw = npm approve-scripts --allow-scripts-pending 2>&1
            $pendingPkgs = $pendingRaw | Select-String '^\s+(\S+@\S+)' | ForEach-Object {
                $_.Matches[0].Groups[1].Value -replace '@[\d.]+.*$', ''
            } | Sort-Object -Unique

            foreach ($pending in $pendingPkgs) {
                # Strip version suffix for comparison (e.g. "yarn" from "yarn@1.22.22")
                $baseName = $pending -replace '@.*$', ''
                if ($baseName -in $npmSafeScriptPackages) {
                    Write-Host "  Auto-approving install script for: $pending" -ForegroundColor Yellow
                    npm approve-scripts $baseName
                    Write-Host "  ✓ Approved: $pending" -ForegroundColor Green
                } else {
                    Write-Host "  ⚠ Skipped (not in safe list): $pending" -ForegroundColor DarkYellow
                    Write-Host "    Run manually: npm approve-scripts $baseName" -ForegroundColor Gray
                }
            }

            Write-Host "`nAll npm global packages updated!" -ForegroundColor Green
        } catch {
            Write-Host "Failed to list npm packages: $_" -ForegroundColor Red
        }
    } else {
        Write-Host "npm not found in PATH" -ForegroundColor Red
    }
}
Set-Alias -Name npmupdate -Value Update-GlobalNpm

#======================================================
# Update-Pcre from source: https://github.com/ModelCloud/PyPcre (using meson build system)
#======================================================

function Update-PyPcre {
    $originalLocation = Get-Location
    $repoDir = "F:\git-sources\PyPcre"
    
    # ── Clone if missing, otherwise fetch upstream ──
    if (-not (Test-Path "$repoDir\.git")) {
        if (Test-Path $repoDir) {
            Write-Host "==> Removing incomplete PyPcre directory..." -ForegroundColor Yellow
            Remove-Item $repoDir -Recurse -Force
        }
        Write-Host "==> Cloning PyPcre (your fork)..." -ForegroundColor Cyan
        git clone https://github.com/jdb130496/PyPcre.git $repoDir
        if ($LASTEXITCODE -ne 0) { Write-Warning "git clone failed"; return }

        Set-Location $repoDir

        # Add upstream so future runs can fetch it
        git remote add upstream https://github.com/ModelCloud/PyPcre.git
        if ($LASTEXITCODE -ne 0) { Write-Warning "git remote add upstream failed"; Set-Location $originalLocation; return }

        Write-Host "  ✓ Cloned and upstream remote added" -ForegroundColor Green
    } else {
        Set-Location $repoDir
    }

    # ── Files that are YOURS — never overwritten by upstream ──
    $forkFiles = @(
        "README.md",
        "meson.build",
        "meson.options",
        "pyproject.toml"
        # add setup.py, setup.cfg etc. if upstream ever ships them
    )

    # ── 1. Fetch upstream ──
    Write-Host "Fetching upstream (ModelCloud/PyPcre)..." -ForegroundColor Cyan
    git fetch upstream
    if ($LASTEXITCODE -ne 0) { Write-Warning "git fetch upstream failed"; Set-Location $originalLocation; return }

    # ── 2. Stash your fork files to a temp folder ──
    $tmpDir = Join-Path $env:TEMP "pypcre_fork_files"
    Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item $tmpDir -ItemType Directory | Out-Null

    foreach ($f in $forkFiles) {
        if (Test-Path $f) {
            Copy-Item $f (Join-Path $tmpDir $f)
            Write-Host "  Saved: $f" -ForegroundColor DarkGray
        }
    }

    # ── 3. Hard reset local to upstream/main (becomes identical to ModelCloud) ──
    git reset --hard upstream/main
    if ($LASTEXITCODE -ne 0) { Write-Warning "git reset --hard upstream/main failed"; Set-Location $originalLocation; return }
    Write-Host "  ✓ Local reset to upstream/main" -ForegroundColor Green

    # ── 4. Restore your fork files on top ──
    $restored = @()
    foreach ($f in $forkFiles) {
        $saved = Join-Path $tmpDir $f
        if (Test-Path $saved) {
            Copy-Item $saved $f -Force
            git add $f
            $restored += $f
        }
    }

    if ($restored.Count -gt 0) {
        $msg = "chore: sync upstream/main, retain fork files [$(($restored) -join ', ')]"
        git diff --cached --quiet
        if ($LASTEXITCODE -ne 0) {
            git commit -m $msg
            Write-Host "  ✓ Fork files restored and committed" -ForegroundColor Green
        } else {
            Write-Host "  ✓ Fork files unchanged vs upstream — no commit needed" -ForegroundColor Green
        }
    }

    # ── 5. Push to your fork ──
    git push origin main --force
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "git push to your fork failed (exit code $LASTEXITCODE)"
        Set-Location $originalLocation; return
    }
    Write-Host "  ✓ Your fork (jdb130496/PyPcre) synced" -ForegroundColor Green

    # ── Snapshot env ──
    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir

    use-clang-win

    # ── 6. Build & install ──
    pip install . --no-build-isolation --no-cache-dir --force-reinstall `
      --config-settings=setup-args="-Dpcre2_include_dir=D:\Programs\pcre2-clang-win\include" `
      --config-settings=setup-args="-Dpcre2_library=D:\Programs\pcre2-clang-win\lib\pcre2-8.lib"

    # ── Restore env ──
    $env:PATH               = $savedPath
    $env:INCLUDE            = $savedINCLUDE
    $env:LIB                = $savedLIB
    $env:CMAKE_GENERATOR    = $savedCMakeG
    $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
    if ($savedCC)        { $env:CC                 = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
    if ($savedCXX)       { $env:CXX                = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
    if ($savedCMakeC)    { $env:CMAKE_C_COMPILER   = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
    if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
    if ($savedCMakeLn)   { $env:CMAKE_LINKER       = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
    if ($savedWinSDKVer) { $env:WindowsSDKVersion  = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
    if ($savedWinSDKDir) { $env:WindowsSDKDir      = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }

    Set-Location $originalLocation

    $pth = "D:\Programs\Python\Lib\site-packages\pcre2-clang-win.pth"
    if (-not (Test-Path $pth)) {
        @"
import os; os.add_dll_directory(r'D:\Programs\pcre2-clang-win\bin')
"@ | Set-Content $pth -Encoding UTF8
        Write-Host "✓ Created DLL search path: $pth" -ForegroundColor Green
    }
    python -c "import pcre_ext_c; import pcre; print('PyPcre Python:', pcre.__version__, '| PCRE2 C:', pcre_ext_c.get_library_version())"
}

#====================================================
# Build ripgrep from source, linked against custom
# PCRE2 at D:\Programs\pcre2-clang-win
# Output: F:\git-sources\ripgrep\target\release\rg.exe
#          D:\Programs\cargo\bin\rg.exe (system-wide)
# Requires: Update-Pcre2Win to have run first
#====================================================
function Update-RipgrepWin {
    # All git work BEFORE toolchain switch
    $repoDir = "F:\git-sources\ripgrep"
    if (Test-Path "$repoDir\.git") {
        Write-Host "==> Updating ripgrep source..." -ForegroundColor Cyan
        Set-Location $repoDir
        # Discard local patch so git pull doesn't abort
        # (config.toml is re-patched unconditionally below)
        git checkout -- .cargo/config.toml 2>$null
        git pull
    } else {
        if (Test-Path $repoDir) {
            Write-Host "==> Removing incomplete ripgrep source directory..." -ForegroundColor Yellow
            Remove-Item $repoDir -Recurse -Force
        }
        Write-Host "==> Cloning ripgrep source..." -ForegroundColor Cyan
        git clone https://github.com/BurntSushi/ripgrep.git $repoDir
        Set-Location $repoDir
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ git pull/clone failed" -ForegroundColor Red
        return
    }

    git submodule update --init --recursive

    # Dynamically find whichever pcre2-sys version is in the registry
    $pcre2SysDir = Get-ChildItem "D:\Programs\cargo\registry\src\index.crates.io-1949cf8c6b5b557f" `
        -Directory | Where-Object { $_.Name -like "pcre2-sys-*" } |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $pcre2SysDir) {
        Write-Host "✗ pcre2-sys not found in registry — run: cargo build --features pcre2 once to download it" -ForegroundColor Red
        return
    }
    $buildRs = "$($pcre2SysDir.FullName)\build.rs"
    Write-Host "  pcre2-sys: $($pcre2SysDir.Name)" -ForegroundColor Gray

    attrib -r $buildRs

    # Patch build.rs to link against our custom PCRE2 instead of bundled upstream
    $content = Get-Content $buildRs -Raw
    if ($content -notmatch 'PATCHED') {
        $old = 'fn main() {
    println!("cargo:rerun-if-env-changed=PCRE2_SYS_STATIC");'
        $new = 'fn main() {
    // PATCHED: link against custom clang-win PCRE2 build instead of bundled
    println!("cargo:rerun-if-env-changed=PCRE2_SYS_STATIC");
    println!("cargo:rustc-link-search=native=D:\\Programs\\pcre2-clang-win\\lib");
    println!("cargo:rustc-link-lib=static=pcre2-8-static");
    return;'
        $content = $content.Replace($old, $new)
        [System.IO.File]::WriteAllText($buildRs, $content, [System.Text.Encoding]::UTF8)
        Write-Host "✓ Patched pcre2-sys build.rs" -ForegroundColor Green
    } else {
        Write-Host "✓ pcre2-sys build.rs already patched" -ForegroundColor Cyan
    }

    # Ensure .cargo\config.toml has lld-link as linker
    # Re-applied after every git pull in case upstream overwrites it
    $cargoConfig = "F:\git-sources\ripgrep\.cargo\config.toml"
    $configContent = Get-Content $cargoConfig -Raw
    if ($configContent -notmatch 'lld-link') {
        $old = '[target.x86_64-pc-windows-msvc]
rustflags = ["-C", "target-feature=+crt-static"]'
        $new = '[target.x86_64-pc-windows-msvc]
linker = "D:\\Programs\\clang\\bin\\lld-link.exe"
rustflags = ["-C", "target-feature=+crt-static"]'
        $configContent = $configContent.Replace($old, $new)
        [System.IO.File]::WriteAllText($cargoConfig, $configContent, [System.Text.Encoding]::UTF8)
        Write-Host "✓ Patched .cargo\config.toml with lld-link" -ForegroundColor Green
    } else {
        Write-Host "✓ .cargo\config.toml already has lld-link" -ForegroundColor Cyan
    }

    # Read actual PCRE2 version from source so verification is always current
    $pcre2Version = $null
    $configAc = "F:\git-sources\pcre2\configure.ac"
    if (Test-Path $configAc) {
        $major = (Select-String 'pcre2_major,\s*\[(\d+)\]' $configAc).Matches[0].Groups[1].Value
        $minor = (Select-String 'pcre2_minor,\s*\[(\d+)\]' $configAc).Matches[0].Groups[1].Value
        $pcre2Version = "$major\.$minor"
    }

    # Snapshot env
    $savedPath       = $env:PATH
    $savedCC         = $env:CC
    $savedCXX        = $env:CXX
    $savedINCLUDE    = $env:INCLUDE
    $savedLIB        = $env:LIB
    $savedCMakeC     = $env:CMAKE_C_COMPILER
    $savedCMakeCX    = $env:CMAKE_CXX_COMPILER
    $savedCMakeG     = $env:CMAKE_GENERATOR
    $savedCMakeMk    = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn    = $env:CMAKE_LINKER
    $savedWinSDKVer  = $env:WindowsSDKVersion
    $savedWinSDKDir  = $env:WindowsSDKDir
    $savedCargoHome  = $env:CARGO_HOME
    $savedRustupHome = $env:RUSTUP_HOME

    use-clang-win

    $env:CARGO_HOME  = "D:\Programs\cargo"
    $env:RUSTUP_HOME = "D:\Programs\rustup"

    # Clean previous artifacts so patched build.rs is guaranteed to re-run
    cargo clean

    cargo build --release --features pcre2

    # Restore env
    $env:PATH               = $savedPath
    $env:INCLUDE            = $savedINCLUDE
    $env:LIB                = $savedLIB
    $env:CMAKE_GENERATOR    = $savedCMakeG
    $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
    if ($savedCC)         { $env:CC                  = $savedCC         } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
    if ($savedCXX)        { $env:CXX                 = $savedCXX        } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
    if ($savedCMakeC)     { $env:CMAKE_C_COMPILER    = $savedCMakeC     } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
    if ($savedCMakeCX)    { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX    } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
    if ($savedCMakeLn)    { $env:CMAKE_LINKER        = $savedCMakeLn    } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
    if ($savedWinSDKVer)  { $env:WindowsSDKVersion   = $savedWinSDKVer  } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
    if ($savedWinSDKDir)  { $env:WindowsSDKDir       = $savedWinSDKDir  } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
    if ($savedCargoHome)  { $env:CARGO_HOME          = $savedCargoHome  } else { Remove-Item Env:\CARGO_HOME          -ErrorAction SilentlyContinue }
    if ($savedRustupHome) { $env:RUSTUP_HOME         = $savedRustupHome } else { Remove-Item Env:\RUSTUP_HOME         -ErrorAction SilentlyContinue }

    Set-Location D:\Dev

    # Confirm binary is fresh, install system-wide, verify PCRE2 version
    $rg     = "F:\git-sources\ripgrep\target\release\rg.exe"
    $dest   = "D:\Programs\cargo\bin\rg.exe"
    $cutoff = (Get-Date).AddMinutes(-5)

    if ((Test-Path $rg) -and ((Get-Item $rg).LastWriteTime -gt $cutoff)) {
        Write-Host "✓ ripgrep built: $rg" -ForegroundColor Green

        # Install to cargo bin so rg is available system-wide in PATH
        Copy-Item $rg $dest -Force
        if (Test-Path $dest) {
            Write-Host "✓ Installed to: $dest" -ForegroundColor Green
        } else {
            Write-Host "✗ Failed to copy to $dest" -ForegroundColor Red
        }

        & $dest --version

        # Confirm our custom PCRE2 is baked in using dynamic version from source
        if ($pcre2Version) {
            $bytes = [System.IO.File]::ReadAllBytes($dest)
            $text  = [System.Text.Encoding]::ASCII.GetString($bytes)
            $match = [regex]::Match($text, "$pcre2Version[\x20-\x7E]{0,15}")
            if ($match.Success) {
                Write-Host "✓ PCRE2 $($major).$($minor)-DEV confirmed inside rg.exe: $($match.Value)" -ForegroundColor Green
            } else {
                Write-Host "⚠ PCRE2 $($major).$($minor)-DEV string not found in binary — check patch" -ForegroundColor Yellow
            }
        }
    } else {
        Write-Host "✗ Build failed — rg.exe not found or not updated" -ForegroundColor Red
    }
}

function Update-RgaWin {
    $rgaDir  = "F:\git-sources\ripgrep-all"
    $destDir = "D:\Programs\cargo\bin"

    # ── Clone if missing, then update ────────────────────────────────
    if (-not (Test-Path $rgaDir)) {
        Write-Host "  Cloning ripgrep-all..." -ForegroundColor Gray
        git clone https://github.com/phiresky/ripgrep-all $rgaDir
        if (-not (Test-Path "$rgaDir\Cargo.toml")) {
            Write-Host "✗ Clone failed — aborting" -ForegroundColor Red
            return
        }
    }

    try { Set-Location $rgaDir -ErrorAction Stop }
    catch { Write-Host "✗ Could not cd to $rgaDir — aborting" -ForegroundColor Red; return }

    # Discard local patches so git pull doesn't abort
    # (Cargo.toml is re-patched unconditionally below)
    git checkout -- Cargo.toml 2>$null

    git pull
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ git pull failed" -ForegroundColor Red
        return
    }
    git submodule update --init --recursive

    # ── Patch rusqlite: drop "bundled" so it links D:\Programs\sqlite ─
    $cargoToml = "$rgaDir\Cargo.toml"
    if (rg -q 'bundled' $cargoToml) {
        Write-Host "  Patching Cargo.toml: removing rusqlite 'bundled' feature..." -ForegroundColor Gray
        sd ',\s*"bundled"' '' $cargoToml
        sd '"bundled"\s*,' '' $cargoToml
        sd '"bundled"'     '' $cargoToml
        Write-Host "  ✓ Patched — rusqlite will now link $env:SQLITE3_LIB_DIR\$env:SQLITE3_LIB_NAME.lib" -ForegroundColor Green
    } else {
        Write-Host "  ✓ rusqlite already unbundled" -ForegroundColor Gray
    }

    # ── Patch Cargo.toml: remove redundant homepage warning ──────────
    $cargoToml = "$rgaDir\Cargo.toml"
    if (Test-Path $cargoToml) {
        $content = Get-Content $cargoToml -Raw
        if ($content -match '(?m)^\s*homepage\s*=') {
            Write-Host "  Patching Cargo.toml: removing redundant homepage field..." -ForegroundColor Gray
            $newContent = $content -replace '(?m)^\s*homepage\s*=.*\r?\n?', ''
            Set-Content -Path $cargoToml -Value $newContent -NoNewline
            Write-Host "  ✓ Patched — redundant homepage removed" -ForegroundColor Green
        } else {
            Write-Host "  ✓ No redundant homepage found" -ForegroundColor Gray
        }
    }

    # ── Patch Cargo.toml: silence unused_dependencies warnings ───────
    $cargoToml = "$rgaDir\Cargo.toml"
    if (Test-Path $cargoToml) {
        $content = Get-Content $cargoToml -Raw

        if ($content -match 'unused-dependencies') {
            Write-Host "  Patching Cargo.toml: fixing hyphenated lint name..." -ForegroundColor Gray
            $content = $content -replace 'unused-dependencies', 'unused_dependencies'
            Set-Content -Path $cargoToml -Value $content -NoNewline
            Write-Host "  ✓ Fixed — unused_dependencies (underscore)" -ForegroundColor Green
        }
        elseif ($content -notmatch '(?m)^\[lints\.cargo\]') {
            Write-Host "  Patching Cargo.toml: suppressing unused_dependencies warnings..." -ForegroundColor Gray
            $content += "`n[lints.cargo]`nunused_dependencies = `"allow`"`n"
            Set-Content -Path $cargoToml -Value $content -NoNewline
            Write-Host "  ✓ Patched — unused_dependencies lint silenced" -ForegroundColor Green
        }
        else {
            Write-Host "  ✓ lint table already correct" -ForegroundColor Gray
        }
    }

    # ── Snapshot env (restored in finally) ───────────────────────────
    $envNames = 'PATH','CC','CXX','INCLUDE','LIB','CMAKE_C_COMPILER','CMAKE_CXX_COMPILER',
                'CMAKE_GENERATOR','CMAKE_MAKE_PROGRAM','CMAKE_LINKER','WindowsSDKVersion',
                'WindowsSDKDir','CARGO_HOME','RUSTUP_HOME','DISTUTILS_USE_SDK','MSSdk',
                'LINKER','LINK','VCToolsInstallDir'
    $saved = @{}
    foreach ($n in $envNames) { $saved[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }

    $buildOk = $false
    try {
        use-clang-win
        $env:CARGO_HOME  = "D:\Programs\cargo"
        $env:RUSTUP_HOME = "D:\Programs\rustup"

        cargo clean
        cargo build --release
        $buildOk = ($LASTEXITCODE -eq 0)
    }
    finally {
        foreach ($n in $envNames) {
            [Environment]::SetEnvironmentVariable($n, $saved[$n], 'Process')
        }
        Set-Location D:\
    }

    if (-not $buildOk) {
        Write-Host "✗ cargo build failed — see output above" -ForegroundColor Red
        return
    }

    # ── Install binaries ─────────────────────────────────────────────
    foreach ($name in @("rga", "rga-fzf")) {
        $src  = "$rgaDir\target\release\$name.exe"
        $dest = "$destDir\$name.exe"
        if (Test-Path $src) {
            Copy-Item $src $dest -Force
            Write-Host "✓ $name installed: $dest" -ForegroundColor Green
        } else {
            Write-Host "⚠ $name.exe not produced by this build" -ForegroundColor Yellow
        }
    }

    & "$destDir\rga.exe" --version

    # ── Confirm the rg that rga will call has your custom PCRE2 ──────
    $rgCmd = Get-Command rg -ErrorAction SilentlyContinue
    if ($rgCmd) {
        Write-Host "  rga will use: $($rgCmd.Source)" -ForegroundColor Gray
        & rg --pcre2-version
    } else {
        Write-Host "⚠ rg not found in PATH — rga needs it at runtime" -ForegroundColor Yellow
    }
}

function Update-GitDeltaWin {
    $repoPath = "F:\git-sources\delta"
    $repoUrl  = "https://github.com/dandavison/delta"

    # Clone if not present, otherwise pull
    if (-not (Test-Path "$repoPath\.git")) {
        Write-Host "-> Cloning git-delta..." -ForegroundColor Cyan
        git clone $repoUrl $repoPath
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git clone failed" -ForegroundColor Red
            return
        }
    } else {
        Write-Host "-> Repo already exists, pulling latest..." -ForegroundColor Cyan
        Set-Location $repoPath
                git checkout -- Cargo.toml Cargo.lock
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Failed to reset Cargo.toml/Cargo.lock before pull" -ForegroundColor Red
            return
        }
        git pull
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ git pull failed" -ForegroundColor Red
            return
        }
    }

    Set-Location $repoPath

    # Only run submodule update if .gitmodules exists
    if (Test-Path "$repoPath\.gitmodules") {
        git submodule update --init --recursive
        if ($LASTEXITCODE -ne 0) {
            Write-Host "⚠ submodule update failed (non-fatal)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "-> No submodules, skipping." -ForegroundColor Gray
    }
    
    # Patch Cargo.toml to remove redundant homepage field
    $cargoToml = "$repoPath\Cargo.toml"
    $tomlContent = Get-Content $cargoToml -Raw
    if ($tomlContent -match 'homepage\s*=\s*"[^"]*"') {
        $tomlContent = $tomlContent -replace '\nhomepage\s*=\s*"[^"]*"', ''
        [System.IO.File]::WriteAllText($cargoToml, $tomlContent, [System.Text.Encoding]::UTF8)
        Write-Host "✓ Patched Cargo.toml: removed redundant homepage field" -ForegroundColor Green
    } else {
        Write-Host "✓ Cargo.toml already clean" -ForegroundColor Cyan
    }
    
        # Patch Cargo.toml to remove unused xdg dependency (Windows-only build)
    $tomlContent = Get-Content $cargoToml -Raw
    if ($tomlContent -match 'xdg\s*=\s*"[^"]*"') {
        $tomlContent = $tomlContent -replace '\nxdg\s*=\s*"[^"]*"', ''
        [System.IO.File]::WriteAllText($cargoToml, $tomlContent, [System.Text.Encoding]::UTF8)
        Write-Host "✓ Patched Cargo.toml: removed unused xdg dependency" -ForegroundColor Green
    } else {
        Write-Host "✓ Cargo.toml: xdg already removed" -ForegroundColor Cyan
    }
    
    # Ensure .cargo\config.toml has lld-link as linker (re-applied after every pull)
    $cargoConfig = "$repoPath\.cargo\config.toml"
    if (Test-Path $cargoConfig) {
        $configContent = Get-Content $cargoConfig -Raw
        if ($configContent -notmatch 'lld-link') {
            $old = '[target.x86_64-pc-windows-msvc]'
            $new = '[target.x86_64-pc-windows-msvc]
linker = "D:\\Programs\\clang\\bin\\lld-link.exe"'
            $configContent = $configContent.Replace($old, $new)
            [System.IO.File]::WriteAllText($cargoConfig, $configContent, [System.Text.Encoding]::UTF8)
            Write-Host "✓ Patched .cargo\config.toml with lld-link" -ForegroundColor Green
        } else {
            Write-Host "✓ .cargo\config.toml already has lld-link" -ForegroundColor Cyan
        }
    } else {
        # Create minimal config.toml if upstream doesn't ship one
        $dir = "$repoPath\.cargo"
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        @"
[target.x86_64-pc-windows-msvc]
linker = "D:\\Programs\\clang\\bin\\lld-link.exe"
rustflags = ["-C", "target-feature=+crt-static"]
"@ | Set-Content $cargoConfig -Encoding UTF8
        Write-Host "✓ Created .cargo\config.toml with lld-link" -ForegroundColor Green
    }

    # Snapshot env
    $savedPath       = $env:PATH
    $savedCC         = $env:CC
    $savedCXX        = $env:CXX
    $savedINCLUDE    = $env:INCLUDE
    $savedLIB        = $env:LIB
    $savedCMakeC     = $env:CMAKE_C_COMPILER
    $savedCMakeCX    = $env:CMAKE_CXX_COMPILER
    $savedCMakeG     = $env:CMAKE_GENERATOR
    $savedCMakeMk    = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn    = $env:CMAKE_LINKER
    $savedWinSDKVer  = $env:WindowsSDKVersion
    $savedWinSDKDir  = $env:WindowsSDKDir
    $savedCargoHome  = $env:CARGO_HOME
    $savedRustupHome = $env:RUSTUP_HOME

    use-clang-win

    $env:CARGO_HOME  = "D:\Programs\cargo"
    $env:RUSTUP_HOME = "D:\Programs\rustup"

    # Clean previous artifacts
    cargo clean

    cargo build --release
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ cargo build failed" -ForegroundColor Red
    }

    # Restore env
    $env:PATH               = $savedPath
    $env:INCLUDE            = $savedINCLUDE
    $env:LIB                = $savedLIB
    $env:CMAKE_GENERATOR    = $savedCMakeG
    $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
    if ($savedCC)         { $env:CC                  = $savedCC         } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
    if ($savedCXX)        { $env:CXX                 = $savedCXX        } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
    if ($savedCMakeC)     { $env:CMAKE_C_COMPILER    = $savedCMakeC     } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
    if ($savedCMakeCX)    { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX    } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
    if ($savedCMakeLn)    { $env:CMAKE_LINKER        = $savedCMakeLn    } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
    if ($savedWinSDKVer)  { $env:WindowsSDKVersion   = $savedWinSDKVer  } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
    if ($savedWinSDKDir)  { $env:WindowsSDKDir       = $savedWinSDKDir  } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
    if ($savedCargoHome)  { $env:CARGO_HOME          = $savedCargoHome  } else { Remove-Item Env:\CARGO_HOME          -ErrorAction SilentlyContinue }
    if ($savedRustupHome) { $env:RUSTUP_HOME         = $savedRustupHome } else { Remove-Item Env:\RUSTUP_HOME         -ErrorAction SilentlyContinue }

    Set-Location D:\

    # Confirm binary is fresh and install system-wide
    $delta  = "$repoPath\target\release\delta.exe"
    $dest   = "D:\Programs\cargo\bin\delta.exe"
    $cutoff = (Get-Date).AddMinutes(-5)

    if ((Test-Path $delta) -and ((Get-Item $delta).LastWriteTime -gt $cutoff)) {
        Write-Host "✓ delta built: $delta" -ForegroundColor Green

        Copy-Item $delta $dest -Force
        if (Test-Path $dest) {
            Write-Host "✓ Installed to: $dest" -ForegroundColor Green
        } else {
            Write-Host "✗ Failed to copy to $dest" -ForegroundColor Red
        }

        & $dest --version
    } else {
        Write-Host "✗ Build failed — delta.exe not found or not updated" -ForegroundColor Red
    }
}

#====================================================
# Building PCRE2 C static lnd dll lib from source (clang-win)
# Output: D:\Programs\pcre2-clang-win\lib\pcre2-8-static.lib
#====================================================
function Update-Pcre2Win {
    # All git work BEFORE toolchain switch
    $repoDir = "F:\git-sources\pcre2"
    if (Test-Path "$repoDir\.git") {
        Write-Host "==> Updating PCRE2 source..." -ForegroundColor Cyan
        Set-Location $repoDir
        git checkout main
        git pull
    } else {
        if (Test-Path $repoDir) {
            Write-Host "==> Removing incomplete PCRE2 source directory..." -ForegroundColor Yellow
            Remove-Item $repoDir -Recurse -Force
        }
        Write-Host "==> Cloning PCRE2 source..." -ForegroundColor Cyan
        git clone https://github.com/PCRE2Project/pcre2.git $repoDir
        Set-Location $repoDir
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ git pull/clone failed" -ForegroundColor Red
        return
    }
    git submodule update --init --recursive

    # Snapshot env
    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir

    use-clang-win

    # Use standalone cmake explicitly — prevents pip-installed cmake (Python\Scripts) from
    # shadowing the profile's $cmakeRoot\bin\cmake.exe via PATH ordering.
    $cmakeExe = "$cmakeRoot\bin\cmake.exe"
    if (-not (Test-Path $cmakeExe)) {
        Write-Host "✗ Standalone cmake not found at $cmakeExe — run Update-WinCmake first" -ForegroundColor Red
        $env:PATH               = $savedPath
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
        if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
        if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
        if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
        if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
        if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
        if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
        Set-Location D:\
        return
    }

    # Probe optional dependencies.
    # Readline and Editline are permanently OFF — pcre2test is disabled.
    # BZip2 and ZLIB are linked in when installed at their profile roots.
    $useBzip2 = $false
    $useZlib  = $false

    if ((Test-Path "$bzip2Root\include\bzlib.h") -and (Test-Path "$bzip2Root\lib")) {
        $useBzip2 = $true
        Write-Host "  BZip2 found at $bzip2Root — enabling" -ForegroundColor Cyan
    } else {
        Write-Host "  BZip2 not found at $bzip2Root — building without" -ForegroundColor DarkGray
    }
    if ((Test-Path "$zlibRoot\include\zlib.h") -and (Test-Path "$zlibRoot\lib")) {
        $useZlib = $true
        Write-Host "  ZLIB found at $zlibRoot — enabling" -ForegroundColor Cyan
    } else {
        Write-Host "  ZLIB not found at $zlibRoot — building without" -ForegroundColor DarkGray
    }

    # Build cmake argument list dynamically
    $cmakeArgs = @(
        "-B", "build",
        "-G", "Ninja",
        "-DCMAKE_BUILD_TYPE=Release",
        "-DCMAKE_INSTALL_PREFIX=D:\Programs\pcre2-clang-win",
        "-DCMAKE_C_COMPILER=$clangRoot\bin\clang-cl.exe",
        "-DCMAKE_CXX_COMPILER=$clangRoot\bin\clang-cl.exe",
        "-DCMAKE_LINKER=$clangRoot\bin\lld-link.exe",
        "-DBUILD_SHARED_LIBS=ON",
        "-DBUILD_STATIC_LIBS=ON",
        "-DPCRE2_BUILD_PCRE2_8=ON",
        "-DPCRE2_BUILD_PCRE2_16=OFF",
        "-DPCRE2_BUILD_PCRE2_32=OFF",
        "-DPCRE2_SUPPORT_JIT=ON",
        "-DPCRE2_SUPPORT_UNICODE=ON",
        "-DPCRE2_BUILD_TESTS=OFF",
        "-DPCRE2_BUILD_PCRE2GREP=OFF",
        "-DPCRE2_BUILD_PCRE2TEST=OFF",
        # Suppress searches for optional deps only used by disabled components
        "-DPCRE2_SUPPORT_LIBREADLINE=OFF",
        "-DPCRE2_SUPPORT_LIBEDIT=OFF"
    )

    if ($useBzip2) {
        $bzip2LibFile = Get-ChildItem "$bzip2Root\lib\*.lib" |
                        Where-Object { $_.Name -notmatch 'static|dll' } |
                        Select-Object -First 1
        if (-not $bzip2LibFile) {
            $bzip2LibFile = Get-ChildItem "$bzip2Root\lib\*.lib" | Select-Object -First 1
        }
        $cmakeArgs += "-DPCRE2_SUPPORT_LIBBZ2=ON"
        $cmakeArgs += "-DBZIP2_INCLUDE_DIR=$bzip2Root\include"
        if ($bzip2LibFile) { $cmakeArgs += "-DBZIP2_LIBRARIES=$($bzip2LibFile.FullName)" }
    } else {
        $cmakeArgs += "-DPCRE2_SUPPORT_LIBBZ2=OFF"
    }

    if ($useZlib) {
        # zlib cmake installs: z.lib (import), zs.lib (static), z.dll (newer naming)
        # or zlib.lib / zlibstatic.lib / zlib1.dll (older naming) — probe both
        # Resolve to a full path string — prefer import lib (z.lib/zlib.lib) for linking
        $zlibLibPath = @("$zlibRoot\lib\z.lib","$zlibRoot\lib\zlib.lib") |
                       Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $zlibLibPath) {
            $zlibLibPath = (Get-ChildItem "$zlibRoot\lib\*.lib" | Select-Object -First 1).FullName
        }
        $cmakeArgs += "-DPCRE2_SUPPORT_LIBZ=ON"
        $cmakeArgs += "-DZLIB_INCLUDE_DIR=$zlibRoot\include"
        if ($zlibLibPath) { $cmakeArgs += "-DZLIB_LIBRARY=$zlibLibPath" }
    } else {
        $cmakeArgs += "-DPCRE2_SUPPORT_LIBZ=OFF"
    }

    # Configure
    Write-Host "==> Configuring PCRE2..." -ForegroundColor Cyan
    & $cmakeExe @cmakeArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ CMake configure failed" -ForegroundColor Red
        $env:PATH               = $savedPath
        $env:INCLUDE            = $savedINCLUDE
        $env:LIB                = $savedLIB
        $env:CMAKE_GENERATOR    = $savedCMakeG
        $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
        if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
        if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
        if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
        if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
        if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
        if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
        if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }
        Set-Location D:\
        return
    }

    # Build
    Write-Host "==> Building PCRE2..." -ForegroundColor Cyan
    & $cmakeExe --build build --config Release
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ CMake build failed" -ForegroundColor Red
    } else {
        Write-Host "==> Installing PCRE2..." -ForegroundColor Cyan
        & $cmakeExe --install build
    }

    # Restore env
    $env:PATH               = $savedPath
    $env:INCLUDE            = $savedINCLUDE
    $env:LIB                = $savedLIB
    $env:CMAKE_GENERATOR    = $savedCMakeG
    $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
    if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
    if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
    if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
    if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
    if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
    if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
    if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }

    Set-Location D:\

    # Confirm outputs freshly written
    $cutoff    = (Get-Date).AddMinutes(-5)
    $staticLib = "D:\Programs\pcre2-clang-win\lib\pcre2-8-static.lib"
    $dll       = "D:\Programs\pcre2-clang-win\bin\pcre2-8.dll"
    $importLib = "D:\Programs\pcre2-clang-win\lib\pcre2-8.lib"

    if ((Test-Path $staticLib) -and ((Get-Item $staticLib).LastWriteTime -gt $cutoff)) {
        Write-Host "✓ Static lib: $staticLib" -ForegroundColor Green
    } else {
        Write-Host "✗ Static lib missing or stale" -ForegroundColor Red
    }
    if ((Test-Path $dll) -and ((Get-Item $dll).LastWriteTime -gt $cutoff)) {
        Write-Host "✓ DLL:        $dll" -ForegroundColor Green
    } else {
        Write-Host "✗ DLL missing or stale" -ForegroundColor Red
    }
    if ((Test-Path $importLib) -and ((Get-Item $importLib).LastWriteTime -gt $cutoff)) {
        Write-Host "✓ Import lib: $importLib" -ForegroundColor Green
    } else {
        Write-Host "✗ Import lib missing or stale" -ForegroundColor Red
    }
}
#====================================================
# Building pcre2 from github source
# ===================================================

function Update-Pcre2 {
    # All git work BEFORE toolchain switch so MinGit never runs with polluted PATH
    $repoDir = "F:\git-sources\pcre2.py"
    if (Test-Path "$repoDir\.git") {
        Write-Host "==> Updating pcre2.py source..." -ForegroundColor Cyan
        Set-Location $repoDir
        git pull
    } else {
        if (Test-Path $repoDir) {
            Write-Host "==> Removing incomplete pcre2.py source directory..." -ForegroundColor Yellow
            Remove-Item $repoDir -Recurse -Force
        }
        Write-Host "==> Cloning pcre2.py source..." -ForegroundColor Cyan
        git clone --recurse-submodules https://github.com/grtetrault/pcre2.py.git $repoDir
        Set-Location $repoDir
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ git pull/clone failed" -ForegroundColor Red
        return
    }

    git config --global --add safe.directory F:/git-sources/pcre2.py/src/libpcre2
    Set-Location src\libpcre2
    git fetch origin
    git fetch --tags origin

    # Read version from installed pcre2-clang-win header — reliable, no ctypes needed
    $headerPath   = "D:\Programs\pcre2-clang-win\include\pcre2.h"
    $installedVer = $null
    if (Test-Path $headerPath) {
        $major = (Select-String '#define PCRE2_MAJOR\s+(\d+)' $headerPath).Matches[0].Groups[1].Value
        $minor = (Select-String '#define PCRE2_MINOR\s+(\d+)' $headerPath).Matches[0].Groups[1].Value
        if ($major -and $minor) { $installedVer = "$major.$minor" }
    }

    if ($installedVer) {
        Write-Host "  Installed pcre2-clang-win reports: $installedVer" -ForegroundColor Cyan
        $tag       = "pcre2-$installedVer"
        $tagExists = git tag -l $tag
        if ($tagExists) {
            git checkout $tag
            Write-Host "  ✓ Submodule pinned to $tag" -ForegroundColor Green
        } else {
            git checkout origin/main
            $configureAc = "F:\git-sources\pcre2.py\src\libpcre2\configure.ac"
            $subVer = $null
            if (Test-Path $configureAc) {
                $maj = (Select-String "m4_define\(pcre2_major,\s*\[(\d+)\]\)" $configureAc -ErrorAction SilentlyContinue)
                $min = (Select-String "m4_define\(pcre2_minor,\s*\[(\d+)\]\)" $configureAc -ErrorAction SilentlyContinue)
                if ($maj -and $min) {
                    $subVer = "$($maj.Matches[0].Groups[1].Value).$($min.Matches[0].Groups[1].Value)"
                }
            }
            if ($subVer -eq $installedVer) {
                Write-Host "  ✓ Submodule origin/main ($subVer) matches installed — no release tag yet" -ForegroundColor Green
            } else {
                Write-Host "  ⚠ Tag $tag not found — using origin/main ($subVer vs installed $installedVer)" -ForegroundColor Yellow
            }
        }
    } else {
        git checkout origin/main
        Write-Host "  ⚠ Could not read installed header version — using origin/main" -ForegroundColor Yellow
    }

    Set-Location F:\git-sources\pcre2.py

    # Snapshot env
    $savedPath      = $env:PATH
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedINCLUDE   = $env:INCLUDE
    $savedLIB       = $env:LIB
    $savedCMakeC    = $env:CMAKE_C_COMPILER
    $savedCMakeCX   = $env:CMAKE_CXX_COMPILER
    $savedCMakeG    = $env:CMAKE_GENERATOR
    $savedCMakeMk   = $env:CMAKE_MAKE_PROGRAM
    $savedCMakeLn   = $env:CMAKE_LINKER
    $savedWinSDKVer = $env:WindowsSDKVersion
    $savedWinSDKDir = $env:WindowsSDKDir

    use-clang-win
    pip cache purge 2>&1 | Out-Null
    pip install . --no-build-isolation --no-cache-dir --force-reinstall `
      --config-settings=setup-args="-Dpcre2_include_dir=D:\Programs\pcre2-clang-win\include" `
      --config-settings=setup-args="-Dpcre2_library=D:\Programs\pcre2-clang-win\lib\pcre2-8.lib"

    # Restore env
    $env:PATH               = $savedPath
    $env:INCLUDE            = $savedINCLUDE
    $env:LIB                = $savedLIB
    $env:CMAKE_GENERATOR    = $savedCMakeG
    $env:CMAKE_MAKE_PROGRAM = $savedCMakeMk
    if ($savedCC)        { $env:CC                  = $savedCC        } else { Remove-Item Env:\CC                  -ErrorAction SilentlyContinue }
    if ($savedCXX)       { $env:CXX                 = $savedCXX       } else { Remove-Item Env:\CXX                 -ErrorAction SilentlyContinue }
    if ($savedCMakeC)    { $env:CMAKE_C_COMPILER    = $savedCMakeC    } else { Remove-Item Env:\CMAKE_C_COMPILER    -ErrorAction SilentlyContinue }
    if ($savedCMakeCX)   { $env:CMAKE_CXX_COMPILER  = $savedCMakeCX   } else { Remove-Item Env:\CMAKE_CXX_COMPILER  -ErrorAction SilentlyContinue }
    if ($savedCMakeLn)   { $env:CMAKE_LINKER        = $savedCMakeLn   } else { Remove-Item Env:\CMAKE_LINKER        -ErrorAction SilentlyContinue }
    if ($savedWinSDKVer) { $env:WindowsSDKVersion   = $savedWinSDKVer } else { Remove-Item Env:\WindowsSDKVersion   -ErrorAction SilentlyContinue }
    if ($savedWinSDKDir) { $env:WindowsSDKDir       = $savedWinSDKDir } else { Remove-Item Env:\WindowsSDKDir       -ErrorAction SilentlyContinue }

    Set-Location D:\
    python -c "import pcre2; print('pcre2 Python:', pcre2.__version__, '| PCRE2 C:', pcre2.__libpcre2_version__)"
}

#======================================================
# Go - Build from source (self-hosted, no toolchain needed)
# Source: https://github.com/golang/go
# Bootstrap: D:\Programs\go-bootstrap-extract\go
# Output: D:\Programs\go
#======================================================

function Update-WinGo {
    param(
        [string]$Tag = "go1.23.4",
        [switch]$Latest
    )

    $srcDir        = "F:\git-sources\go-src"
    $bootstrapDir  = "D:\Programs\go-bootstrap-extract\go"
    $installDir    = "D:\Programs\go"
    $savedLocation = Get-Location
    $savedBootstrap = $env:GOROOT_BOOTSTRAP
    $savedFinal     = $env:GOROOT_FINAL

    try {
        # ── 1. Clone or pull source ──────────────────────────────────────
        if (Test-Path "$srcDir\.git") {
            Write-Host "==> Updating Go source..." -ForegroundColor Cyan
            git -C $srcDir fetch --tags origin
            if ($LASTEXITCODE -ne 0) { Write-Host "✗ git fetch failed" -ForegroundColor Red; return }
        } else {
            if (Test-Path $srcDir) { Remove-Item $srcDir -Recurse -Force }
            Write-Host "==> Cloning Go source..." -ForegroundColor Cyan
            git clone https://github.com/golang/go $srcDir
            if ($LASTEXITCODE -ne 0) { Write-Host "✗ git clone failed" -ForegroundColor Red; return }
        }

        # ── 2. Resolve tag ───────────────────────────────────────────────
        # ... existing resolve logic ...

        Write-Host "==> Checking out $Tag..." -ForegroundColor Cyan
        git -C $srcDir checkout $Tag --quiet
        if ($LASTEXITCODE -ne 0) { Write-Host "✗ git checkout $Tag failed" -ForegroundColor Red; return }

        $commitHash = (git -C $srcDir rev-parse HEAD).Trim()
        $commitShort = $commitHash.Substring(0,12)
        Write-Host "  Tag $Tag -> commit $commitShort" -ForegroundColor DarkGray

        # ── 3. Bootstrap check ───────────────────────────────────────────
        if (-not (Test-Path "$bootstrapDir\bin\go.exe")) {
            Write-Host "✗ Bootstrap Go not found at $bootstrapDir" -ForegroundColor Red
            Write-Host "  Invoke-WebRequest https://go.dev/dl/go1.24.6.windows-amd64.zip -OutFile F:\git-sources\go-bootstrap.zip" -ForegroundColor Yellow
            Write-Host "  Expand-Archive F:\git-sources\go-bootstrap.zip -DestinationPath D:\Programs\go-bootstrap-extract" -ForegroundColor Yellow
            return
        }

        # ── 3b. Bootstrap version check ──────────────────────────────────
        $bootstrapVersion = & "$bootstrapDir\bin\go.exe" version
        if ($bootstrapVersion -match 'go(\d+\.\d+(?:\.\d+)?)') {
            $bvParts = $Matches[1] -split '\.'
            $bvMajor = [int]$bvParts[0]
            $bvMinor = [int]$bvParts[1]
            $bvPatch = if ($bvParts.Count -ge 3) { [int]$bvParts[2] } else { 0 }

            # Read the minimum required version from notgo*.go in cmd/dist
            $notgoFile = Get-ChildItem "$srcDir\src\cmd\dist" -Filter "notgo*.go" | Select-Object -First 1
            if ($notgoFile -and $notgoFile.Name -match 'notgo(\d+)(\d{2})(\d*)\.go') {
                $reqMajor = [int]$Matches[1]
                $reqMinor = [int]$Matches[2]
                $reqPatch = if ($Matches[3]) { [int]$Matches[3] } else { 0 }
            } else {
                # fallback: assume a safe minimum
                $reqMajor = 1; $reqMinor = 24; $reqPatch = 0
            }

            $bvTuple  = "{0:D6}{1:D6}{2:D6}" -f $bvMajor, $bvMinor, $bvPatch
            $reqTuple = "{0:D6}{1:D6}{2:D6}" -f $reqMajor, $reqMinor, $reqPatch

            if ($bvTuple -lt $reqTuple) {
                Write-Host "✗ Bootstrap Go too old: found go$bvMajor.$bvMinor.$bvPatch, need go$reqMajor.$reqMinor or later" -ForegroundColor Red
                Write-Host "  Invoke-WebRequest https://go.dev/dl/go$reqMajor.$reqMinor.$reqPatch.windows-amd64.zip -OutFile F:\git-sources\go-bootstrap.zip" -ForegroundColor Yellow
                Write-Host "  Expand-Archive F:\git-sources\go-bootstrap.zip -DestinationPath D:\Programs\go-bootstrap-extract" -ForegroundColor Yellow
                return
            }

            Write-Host "  Bootstrap: $bootstrapVersion" -ForegroundColor DarkGray
        }

        # ── 4. Build ─────────────────────────────────────────────────────
        $env:GOROOT_BOOTSTRAP = $bootstrapDir
        $env:GOROOT_FINAL     = $installDir
        Set-Location "$srcDir\src"

        Write-Host "==> Building Go $Tag -> $installDir ..." -ForegroundColor Cyan
        .\make.bat

        if ($LASTEXITCODE -ne 0) { Write-Host "✗ make.bat failed (exit $LASTEXITCODE)" -ForegroundColor Red; return }

        # ── 5. Copy to install dir ───────────────────────────────────────
        Write-Host "==> Copying to $installDir ..." -ForegroundColor Cyan
        if (Test-Path $installDir) { Remove-Item $installDir -Recurse -Force }
        Copy-Item $srcDir $installDir -Recurse -Force

    # ── 6. Verify ────────────────────────────────────────────────────
    $goExe = "$installDir\bin\go.exe"
    if (Test-Path $goExe) {
        Write-Host "✓ $(& $goExe version)" -ForegroundColor Green
        Write-Host "  Source commit: $commitHash" -ForegroundColor White
        Write-Host "  Installed to: $installDir" -ForegroundColor White
    } else {
        Write-Host "✗ go.exe not found at $goExe after copy" -ForegroundColor Red
    }

    } finally {
        if ($savedBootstrap) { $env:GOROOT_BOOTSTRAP = $savedBootstrap }
        else { Remove-Item Env:\GOROOT_BOOTSTRAP -ErrorAction SilentlyContinue }
        if ($savedFinal)     { $env:GOROOT_FINAL     = $savedFinal }
        else { Remove-Item Env:\GOROOT_FINAL     -ErrorAction SilentlyContinue }
        Set-Location $savedLocation
    }
}

#====================================================
# Update-Jom
# Pulls latest from F:\git-sources\jom-src, downloads the latest Qt 6 MSVC kit,
# and rebuilds with Clang + Ninja, installs to D:\Programs\jom
#====================================================

function Update-Jom {
    $srcDir     = "F:\git-sources\jom-src"
    $buildDir   = "F:\git-sources\jom-build"
    $qtRoot     = "D:\Programs\QT"
    $aqtSrcDir  = "F:\git-sources\aqtinstall-src"
    $pythonExe  = "$pythonRoot\python.exe"
    $savedLocation = Get-Location
    $savedPythonPath = $env:PYTHONPATH
    $toolchainEnvNames = @(
        'PATH','INCLUDE','LIB','CC','CXX','CMAKE_C_COMPILER','CMAKE_CXX_COMPILER',
        'CMAKE_GENERATOR','CMAKE_MAKE_PROGRAM','CMAKE_LINKER','WindowsSDKVersion',
        'WindowsSDKDir','CLANG_WIN_PATH','DISTUTILS_USE_SDK','MSSdk','LINKER','LINK',
        'VCToolsInstallDir'
    )
    $savedToolchainEnv = @{}
    foreach ($name in $toolchainEnvNames) {
        $savedToolchainEnv[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    $aqtVersionFileCreated = $false

    try {
        # ── 1. Clone or pull source ──────────────────────────────────────
        if (Test-Path "$srcDir\.git") {
            Write-Host "==> Pulling latest jom source..." -ForegroundColor Cyan
            git -C $srcDir pull --ff-only
            if ($LASTEXITCODE -ne 0) { Write-Host "✗ git pull failed" -ForegroundColor Red; return }
        } else {
            Write-Host "==> Cloning jom source..." -ForegroundColor Cyan
            git clone https://github.com/qt-labs/jom.git $srcDir
            if ($LASTEXITCODE -ne 0) { Write-Host "✗ git clone failed" -ForegroundColor Red; return }
        }

        # ── 2. Prerequisite checks and Qt 6 resolution/download ──────────
        $clangCl = "$clangRoot\bin\clang-cl.exe"
        if (-not (Test-Path $clangCl)) {
            Write-Host "✗ clang-cl not found at $clangCl" -ForegroundColor Red; return
        }
        if (-not (Test-Path $pythonExe)) {
            Write-Host "✗ Python not found at $pythonExe" -ForegroundColor Red
            return
        }

        # Released aqt 3.3.0 predates Qt's per-architecture repository layout.
        # Run current aqt source with existing Python dependencies; do not install it globally.
        if (Test-Path "$aqtSrcDir\.git") {
            Write-Host "==> Updating aqt source for the current Qt repository..." -ForegroundColor Cyan
            git -C $aqtSrcDir pull --ff-only
            if ($LASTEXITCODE -ne 0) { Write-Host "✗ aqt source update failed" -ForegroundColor Red; return }
        } elseif (Test-Path $aqtSrcDir) {
            Write-Host "✗ aqt source path exists but is not a Git checkout: $aqtSrcDir" -ForegroundColor Red
            return
        } else {
            Write-Host "==> Cloning current aqt source..." -ForegroundColor Cyan
            git clone --depth 1 https://github.com/miurahr/aqtinstall.git $aqtSrcDir
            if ($LASTEXITCODE -ne 0) { Write-Host "✗ aqt source clone failed" -ForegroundColor Red; return }
        }
        if (-not (Test-Path "$aqtSrcDir\aqt\__main__.py")) {
            Write-Host "✗ aqt Python module not found under $aqtSrcDir" -ForegroundColor Red
            return
        }

        # version.py is normally generated by the package build, so create it
        # only for this run and remove it again in finally.
        $aqtVersionFile = "$aqtSrcDir\aqt\version.py"
        if (-not (Test-Path $aqtVersionFile)) {
            [System.IO.File]::WriteAllText($aqtVersionFile, "__version__ = 'source-checkout'`n")
            $aqtVersionFileCreated = $true
        }
        $env:PYTHONPATH = if ($savedPythonPath) { "$aqtSrcDir;$savedPythonPath" } else { $aqtSrcDir }

        # Walk Qt 6 versions newest-first and use the first one whose
        # required modules actually download successfully. A version can be
        # listed in Qt's metadata before its archives finish publishing on
        # all mirrors (seen firsthand with 6.13.0's qt5compat archive), so
        # blindly trusting --latest-version can block the whole build on a
        # transient Qt-side publishing gap. This keeps "always track latest"
        # behavior while self-healing around that gap.
        Write-Host "==> Finding usable Qt 6 release..." -ForegroundColor Cyan
        $versionListOutput = & $pythonExe -m aqt list-qt windows desktop --spec '>=6.0'
        if ($LASTEXITCODE -ne 0) { Write-Host "✗ Could not query Qt releases with aqtinstall" -ForegroundColor Red; return }
        $candidateVersions = $versionListOutput |
            ForEach-Object { "$_" -split '\s+' } |
            Where-Object { $_ -match '^\d+\.\d+\.\d+$' } |
            Select-Object -Unique |
            Sort-Object { [version]$_ } -Descending |
            Select-Object -First 5

        if (-not $candidateVersions) {
            Write-Host "✗ aqtinstall did not return any valid Qt 6 versions" -ForegroundColor Red
            return
        }

        $qtVersion      = $null
        $qtArch         = $null
        $qtKitDir       = $null
        $qtCoreConfig   = $null
        $qtCompatConfig = $null

        foreach ($candidate in $candidateVersions) {
            Write-Host "==> Trying Qt $candidate..." -ForegroundColor Cyan

            $archOutput = & $pythonExe -m aqt list-qt windows desktop --arch $candidate
            if ($LASTEXITCODE -ne 0) {
                Write-Host "  ✗ Could not query architectures for Qt $candidate" -ForegroundColor Yellow
                continue
            }
            $arch = $archOutput |
                ForEach-Object {
                    if ("$_" -match '\b(win64_msvc(\d+)_64)\b') {
                        [PSCustomObject]@{ Name = $Matches[1]; MsvcVersion = [int]$Matches[2] }
                    }
                } |
                Sort-Object MsvcVersion -Descending |
                Select-Object -First 1 -ExpandProperty Name
            if (-not $arch) {
                Write-Host "  ✗ No 64-bit MSVC Qt kit found for Qt $candidate" -ForegroundColor Yellow
                continue
            }

            $kitDir       = Join-Path $qtRoot (Join-Path $candidate ($arch -replace '^win64_', ''))
            $coreConfig   = Join-Path $kitDir "lib\cmake\Qt6Core\Qt6CoreConfig.cmake"
            $compatConfig = Join-Path $kitDir "lib\cmake\Qt6Core5Compat\Qt6Core5CompatConfig.cmake"

            if ((Test-Path $coreConfig) -and (Test-Path $compatConfig)) {
                # already downloaded previously — use it without re-attempting network
                $qtVersion = $candidate; $qtArch = $arch; $qtKitDir = $kitDir
                $qtCoreConfig = $coreConfig; $qtCompatConfig = $compatConfig
                Write-Host "  ✓ Qt $candidate ($arch) already present locally" -ForegroundColor Green
                break
            }

            Write-Host "  ==> Downloading Qt $candidate Core and Core5Compat to $qtRoot..." -ForegroundColor Cyan
            & $pythonExe -m aqt install-qt windows desktop $candidate $arch --modules qt5compat --archives qtbase --outputdir $qtRoot
            if ($LASTEXITCODE -eq 0 -and (Test-Path $coreConfig) -and (Test-Path $compatConfig)) {
                $qtVersion = $candidate; $qtArch = $arch; $qtKitDir = $kitDir
                $qtCoreConfig = $coreConfig; $qtCompatConfig = $compatConfig
                Write-Host "  ✓ Qt $candidate ($arch) downloaded successfully" -ForegroundColor Green
                break
            }

            Write-Host "  ✗ Qt $candidate unavailable or incomplete on mirrors, trying next older version..." -ForegroundColor Yellow
        }

        if (-not $qtVersion) {
            Write-Host "✗ No usable Qt 6 version found (tried $($candidateVersions.Count) versions: $($candidateVersions -join ', '))" -ForegroundColor Red
            return
        }
        Write-Host "✓ Using Qt $qtVersion ($qtArch)" -ForegroundColor Green

        # ── 3. Stage source and apply Qt 6 CMake compatibility ────────────
        Remove-Item $buildDir -Recurse -Force -ErrorAction SilentlyContinue
        $qt6SrcDir = Join-Path $buildDir "source"
        New-Item -ItemType Directory $qt6SrcDir -Force | Out-Null
        Get-ChildItem -LiteralPath $srcDir -Force |
            Where-Object { $_.Name -ne ".git" } |
            Copy-Item -Destination $qt6SrcDir -Recurse -Force

        $rootCMake = Join-Path $qt6SrcDir "CMakeLists.txt"
        $rootCMakeText = [System.IO.File]::ReadAllText($rootCMake)
        $qt5CorePattern = 'find_package\(Qt5 5\.2\.0 REQUIRED COMPONENTS Core\)'
        if ($rootCMakeText -notmatch $qt5CorePattern) {
            Write-Host "✗ Unexpected jom CMakeLists.txt; Qt 6 compatibility update is not applicable" -ForegroundColor Red
            return
        }
        $rootCMakeText = [regex]::Replace(
            $rootCMakeText,
            $qt5CorePattern,
            'find_package(Qt6 6.0 REQUIRED COMPONENTS Core Core5Compat)'
        )
        [System.IO.File]::WriteAllText($rootCMake, $rootCMakeText)

        $libCMake = Join-Path $qt6SrcDir "src\jomlib\CMakeLists.txt"
        $libCMakeText = [System.IO.File]::ReadAllText($libCMake)
        if ($libCMakeText -notmatch 'Qt5::Core') {
            Write-Host "✗ Unexpected jom library CMakeLists.txt; Qt 6 compatibility update is not applicable" -ForegroundColor Red
            return
        }
        $libCMakeText = $libCMakeText.Replace("Qt5::Core", "Qt6::Core")
        $libCMakeText = $libCMakeText.Replace(
            "target_link_libraries(jomlib PUBLIC Qt6::Core)",
            "target_link_libraries(jomlib PUBLIC Qt6::Core Qt6::Core5Compat)"
        )
        [System.IO.File]::WriteAllText($libCMake, $libCMakeText)

        $testCMake = Join-Path $qt6SrcDir "tests\CMakeLists.txt"
        $testCMakeText = [System.IO.File]::ReadAllText($testCMake)
        $qt5TestPattern = 'find_package\(Qt5 5\.2\.0 REQUIRED COMPONENTS Test\)'
        if ($testCMakeText -notmatch $qt5TestPattern) {
            Write-Host "✗ Unexpected jom test CMakeLists.txt; Qt 6 compatibility update is not applicable" -ForegroundColor Red
            return
        }
        $testCMakeText = [regex]::Replace(
            $testCMakeText,
            $qt5TestPattern,
            'find_package(Qt6 6.0 REQUIRED COMPONENTS Test)'
        )
        $testCMakeText = $testCMakeText.Replace("Qt5::Test", "Qt6::Test")
        [System.IO.File]::WriteAllText($testCMake, $testCMakeText)

        $commandHeader = Join-Path $qt6SrcDir "src\jomlib\commandexecutor.h"
        $commandHeaderText = [System.IO.File]::ReadAllText($commandHeader)
        if ($commandHeaderText.Contains("class QStringList;")) {
            $forwardDeclPattern = '(?m)^\s*QT_BEGIN_NAMESPACE\s*\r?\n\s*class QStringList;\s*\r?\n\s*QT_END_NAMESPACE\s*\r?\n?'
            if ($commandHeaderText -notmatch $forwardDeclPattern) {
                Write-Host "✗ Unexpected QStringList forward declaration in commandexecutor.h" -ForegroundColor Red
                return
            }
            $commandHeaderText = [regex]::Replace($commandHeaderText, $forwardDeclPattern, '')
            [System.IO.File]::WriteAllText($commandHeader, $commandHeaderText)
        }

        $commandSource = Join-Path $qt6SrcDir "src\jomlib\commandexecutor.cpp"
        $commandSourceText = [System.IO.File]::ReadAllText($commandSource)
        $oldRegExpInclude = '#include <QtCore/QRegExp>'
        if ($commandSourceText.Contains($oldRegExpInclude)) {
            $commandSourceText = $commandSourceText.Replace($oldRegExpInclude, '#include <QRegExp>')
            [System.IO.File]::WriteAllText($commandSource, $commandSourceText)
        }

        $latin1CompatFiles = Get-ChildItem -LiteralPath (Join-Path $qt6SrcDir "src\jomlib") -Recurse -File |
            Where-Object { $_.Extension -in '.cpp','.h' }
        foreach ($file in $latin1CompatFiles) {
            $sourceText = [System.IO.File]::ReadAllText($file.FullName)
            if ($sourceText.Contains('QLatin1Literal(')) {
                [System.IO.File]::WriteAllText(
                    $file.FullName,
                    $sourceText.Replace('QLatin1Literal(', 'QLatin1String(')
                )
            }
        }

        $makefileHeader = Join-Path $qt6SrcDir "src\jomlib\makefile.h"
        $makefileHeaderText = [System.IO.File]::ReadAllText($makefileHeader)
        $makefileHeaderText = $makefileHeaderText.Replace(
            'const QStringRef& str',
            'const QString& str'
        )
        [System.IO.File]::WriteAllText($makefileHeader, $makefileHeaderText)

        $makefileSource = Join-Path $qt6SrcDir "src\jomlib\makefile.cpp"
        $makefileSourceText = [System.IO.File]::ReadAllText($makefileSource)
        $makefileSourceText = $makefileSourceText.Replace(
            'const QCharRef firstChar = m_commandLine[0];',
            'const QChar firstChar = m_commandLine.at(0);'
        ).Replace('str.midRef(idx+1)', 'str.mid(idx+1)')
        $makefileSourceText = $makefileSourceText.Replace('str.midRef(idx)', 'str.mid(idx)')
        $makefileSourceText = $makefileSourceText.Replace(
            'const QStringRef& str',
            'const QString& str'
        )
        [System.IO.File]::WriteAllText($makefileSource, $makefileSourceText)

        $lineReaderSource = Join-Path $qt6SrcDir "src\jomlib\makefilelinereader.cpp"
        $lineReaderText = [System.IO.File]::ReadAllText($lineReaderSource)
        $lineReaderText = $lineReaderText.Replace('#include <QTextCodec>', '#include <QStringConverter>')
        $lineReaderText = $lineReaderText.Replace(
            'm_textStream.setCodec(fileEncoding == FCUTF8 ? "UTF-8" : "UTF-16");',
            'm_textStream.setEncoding(fileEncoding == FCUTF8 ? QStringConverter::Utf8 : QStringConverter::Utf16);'
        )
        [System.IO.File]::WriteAllText($lineReaderSource, $lineReaderText)

        $parserHeader = Join-Path $qt6SrcDir "src\jomlib\parser.h"
        $parserHeaderText = [System.IO.File]::ReadAllText($parserHeader)
        $parserHeaderText = $parserHeaderText.Replace(
            '#include <QRegExp>',
            "#include <QRegExp>`n#include <QRegularExpression>"
        ).Replace('QRegExp                     m_rexSingleWhiteSpace;',
                  'QRegularExpression          m_rexSingleWhiteSpace;')
        [System.IO.File]::WriteAllText($parserHeader, $parserHeaderText)

        foreach ($file in @(
            (Join-Path $qt6SrcDir "src\jomlib\parser.cpp"),
            (Join-Path $qt6SrcDir "src\jomlib\preprocessor.cpp")
        )) {
            $sourceText = [System.IO.File]::ReadAllText($file)
            [System.IO.File]::WriteAllText(
                $file,
                $sourceText.Replace('QString::SkipEmptyParts', 'Qt::SkipEmptyParts')
            )
        }

        # ── 4. CMake configure (Release) ─────────────────────────────────
        # clang-cl needs the MSVC and Windows SDK headers/libraries from this environment.
        Use-WindowsClang
        New-Item -ItemType Directory $buildDir -Force | Out-Null
        Set-Location $buildDir
        Write-Host "==> Configuring..." -ForegroundColor Cyan
        cmake $qt6SrcDir -G Ninja `
            -DCMAKE_BUILD_TYPE=Release `
            -DCMAKE_C_COMPILER="$clangCl" `
            -DCMAKE_CXX_COMPILER="$clangCl" `
            -DCMAKE_PREFIX_PATH="$qtKitDir" `
            -DCMAKE_INSTALL_PREFIX="$jomRoot"
        if ($LASTEXITCODE -ne 0) { Write-Host "✗ cmake failed" -ForegroundColor Red; return }

        # ── 4b. Clean old install, build & install ────────────────────────
        Write-Host "==> Cleaning old install..." -ForegroundColor Cyan
        Remove-Item "$jomRoot\bin" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item "$jomRoot\jom.exe" -Force -ErrorAction SilentlyContinue
        Remove-Item "$jomRoot\*.dll" -Force -ErrorAction SilentlyContinue
        Remove-Item "$jomRoot\*.bat" -Force -ErrorAction SilentlyContinue

        # ── 5. Build & install ───────────────────────────────────────────
        Write-Host "==> Building..." -ForegroundColor Cyan
        ninja
        if ($LASTEXITCODE -ne 0) { Write-Host "✗ build failed" -ForegroundColor Red; return }

        Write-Host "==> Installing to $jomRoot..." -ForegroundColor Cyan
        ninja install
        if ($LASTEXITCODE -ne 0) { Write-Host "✗ install failed" -ForegroundColor Red; return }

        # ── 6. Flatten bin\ and copy Qt runtime DLLs ─────────────────────
        if (Test-Path "$jomRoot\bin\jom.exe") {
            Copy-Item "$jomRoot\bin\jom.exe" "$jomRoot\jom.exe" -Force
            Write-Host "  Flattened bin\jom.exe -> $jomRoot\jom.exe" -ForegroundColor DarkGray
        }
        Copy-Item "$qtKitDir\bin\Qt6Core.dll" "$jomRoot\" -Force
        Copy-Item "$qtKitDir\bin\Qt6Core5Compat.dll" "$jomRoot\" -Force
        Get-ChildItem -LiteralPath "$qtKitDir\bin" -Filter "icu*.dll" -ErrorAction SilentlyContinue |
            Copy-Item -Destination $jomRoot -Force
        Write-Host "  Copied Qt6Core/Qt6Core5Compat runtime DLLs -> $jomRoot" -ForegroundColor DarkGray

        # ── 7. Verify ────────────────────────────────────────────────────
        if (Test-Path "$jomRoot\jom.exe") {
            & "$jomRoot\jom.exe" /VERSION
            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ Installed jom failed its version check" -ForegroundColor Red
                return
            }
            Write-Host "✓ jom built with Qt $qtVersion ($qtArch) and installed to $jomRoot" -ForegroundColor Green
        } else {
            Write-Host "✗ jom.exe not found at $jomRoot\jom.exe" -ForegroundColor Red
        }

    } finally {
        if ($aqtVersionFileCreated -and (Test-Path $aqtVersionFile)) {
            Remove-Item -LiteralPath $aqtVersionFile -Force
        }
        if ($savedPythonPath) { $env:PYTHONPATH = $savedPythonPath }
        else { Remove-Item Env:\PYTHONPATH -ErrorAction SilentlyContinue }
        foreach ($name in $toolchainEnvNames) {
            $value = $savedToolchainEnv[$name]
            if ($null -eq $value) {
                [Environment]::SetEnvironmentVariable($name, $null, 'Process')
            } else {
                [Environment]::SetEnvironmentVariable($name, $value, 'Process')
            }
        }
        Set-Location $savedLocation
    }
}

#====================================================
# Set-VSCodeRgWire
# Replaces VSCode Insiders' bundled rg.exe with the
# custom build at D:\Programs\cargo\bin\rg.exe
# Run once after Update-NodeWin or Update-RipgrepWin
#====================================================

function Set-VSCodeRgWire {
    $customRg = "$cargoRoot\bin\rg.exe"

    if (-not (Test-Path $customRg)) {
        Write-Host "✗ Custom rg.exe not found at $customRg — run Update-RipgrepWin first" -ForegroundColor Red
        return
    }

    $targets = Get-ChildItem "$vsCodeRoot" -Recurse -Filter "rg.exe" -ErrorAction SilentlyContinue |
               Where-Object { $_.FullName -notlike "*copilot*" }  # skip Copilot's own rg

    if (-not $targets) {
        Write-Host "✗ VSCode bundled rg.exe not found under $vsCodeRoot" -ForegroundColor Red
        return
    }

    foreach ($t in $targets) {
        $vsCodeRg = $t.FullName
        Remove-Item $vsCodeRg -Force
        New-Item -ItemType SymbolicLink -Path $vsCodeRg -Target $customRg -ErrorAction SilentlyContinue | Out-Null

        if ((Get-Item $vsCodeRg -ErrorAction SilentlyContinue).LinkType -eq 'SymbolicLink') {
            Write-Host "✓ $vsCodeRg → $customRg (symlink)" -ForegroundColor Green
        } else {
            Copy-Item $customRg $vsCodeRg -Force
            Write-Host "✓ $vsCodeRg replaced with copy" -ForegroundColor Green
            Write-Host "  (Enable Developer Mode or run as admin for symlink)" -ForegroundColor DarkGray
        }
    }

    $customVer = & $customRg --version 2>&1 | Select-Object -First 1
    Write-Host "  cargo\bin\rg version: $customVer" -ForegroundColor DarkGray
}

# =====================================================
# NASM / OpenSSL Bisect Regression Automation
# =====================================================

function Find-NasmOpenSSLRegression {
    [CmdletBinding()]
    param(
        [string]$StartCommit = "18c778c",
        [string]$EndCommit   = "b2734a9",
        [string]$OpenSSLDir  = "F:\git-sources\openssl-src"
    )

    $nasmSrc = "F:\git-sources\nasm-src"
    if (-not (Test-Path $nasmSrc)) {
        throw "NASM source directory not found at $nasmSrc"
    }

    # ASM targets to probe: [perl generator script, output asm path, symbol to verify]
    $asmTargets = @(
        @{
            Pl     = "$OpenSSLDir\crypto\sm3\asm\sm3-x86_64.pl"
            Asm    = "$OpenSSLDir\crypto\sm3\sm3-x86_64.asm"
            Obj    = "$OpenSSLDir\crypto\sm3\sm3-x86_64.obj"
            Symbol = "ossl_hwsm3_block_data_order"
        },
        @{
            Pl     = "$OpenSSLDir\crypto\aes\asm\aesni-x86_64.pl"
            Asm    = "$OpenSSLDir\crypto\aes\aesni-x86_64.asm"
            Obj    = "$OpenSSLDir\crypto\aes\aesni-x86_64.obj"
            Symbol = "aesni_encrypt"
        }
    )

    # Pre-generate .asm files once (they don't change between NASM versions)
    Write-Host "=== Pre-generating ASM files ===" -ForegroundColor Cyan
    $savedPath = $env:PATH
    $env:PATH  = "$perlRoot\perl\bin;D:\Programs\nasm;$env:PATH"
    foreach ($t in $asmTargets) {
        if (-not (Test-Path $t.Asm)) {
            Write-Host "  Generating $($t.Asm)..." -ForegroundColor DarkCyan
            perl $t.Pl win64 $t.Asm
            if ($LASTEXITCODE -ne 0) { throw "Failed to generate $($t.Asm)" }
        } else {
            Write-Host "  Reusing existing $($t.Asm)" -ForegroundColor DarkGray
        }
    }
    $env:PATH = $savedPath

    # --- Bisect setup ---
    git -C "$nasmSrc" bisect reset 2>$null
    git -C "$nasmSrc" checkout "$StartCommit" --force
    git -C "$nasmSrc" reset --hard
    git -C "$nasmSrc" clean -fdx

    Write-Host "`n=== Initializing Git Bisect for NASM ===" -ForegroundColor Cyan
    Write-Host "  Good: $StartCommit" -ForegroundColor Green
    Write-Host "  Bad:  $EndCommit"   -ForegroundColor Red

    git -C "$nasmSrc" bisect start
    git -C "$nasmSrc" bisect bad  "$EndCommit"
    git -C "$nasmSrc" bisect good "$StartCommit"

    try {
        while ($true) {

            $currentCommit  = (git -C "$nasmSrc" rev-parse --short HEAD).Trim()
            $currentSubject = (git -C "$nasmSrc" log --no-walk --format="%s" HEAD).Trim()
            Write-Host "`n--------------------------------------------------" -ForegroundColor Yellow
            Write-Host "Testing NASM commit: $currentCommit  $currentSubject" -ForegroundColor Yellow
            Write-Host "--------------------------------------------------" -ForegroundColor Yellow

            # --- Patch 1: file.c windows.h (clang-cl compat) ---
            $fileC = "$nasmSrc\nasmlib\file.c"
            if (Test-Path $fileC) {
                $content = Get-Content $fileC -Raw
                if ($content -match '#include <stringapiset\.h>' -and
                    $content -notmatch '#include <windows\.h>') {
                    $content = $content -replace '#include <stringapiset\.h>',
                        "#include <windows.h>`r`n#include <stringapiset.h>"
                    [System.IO.File]::WriteAllText($fileC, $content)
                    Write-Host "  -> Patch 1 applied: file.c windows.h" -ForegroundColor Cyan
                } else {
                    Write-Host "  -> Patch 1 skipped" -ForegroundColor DarkGray
                }
            }

            # --- Patch version file ---
            $gitDesc = (git -C "$nasmSrc" describe --tags --long --dirty 2>$null)
            if ($gitDesc) {
                $verStr = $gitDesc -replace '^nasm-', ''
                [System.IO.File]::WriteAllText("$nasmSrc\version", "$verStr`n")
            }

            # --- Build NASM ---
            Write-Host "  Building NASM..." -ForegroundColor DarkCyan
            use-clang-win
            Push-Location $nasmSrc
            nmake-msvc /f Mkfiles\msvc.mak clean 2>$null
            nmake-msvc /f Mkfiles\msvc.mak `
                CC="$clangRoot\bin\clang-cl.exe" `
                AR="$clangRoot\bin\llvm-lib.exe" `
                OPTFLAGS="/O2 /DHAVE___BUILTIN_CLZ=1" `
                LDFLAGS="/opt:ref /opt:icf"
            $nasmBuildExit = $LASTEXITCODE
            Pop-Location

            if ($nasmBuildExit -ne 0) {
                Write-Host "  ✗ NASM build failed — skipping" -ForegroundColor Red
                git -C "$nasmSrc" reset --hard
                git -C "$nasmSrc" clean -fdx
                git -C "$nasmSrc" bisect skip
                continue
            }

            Copy-Item "$nasmSrc\nasm.exe"    "D:\Programs\nasm\nasm.exe"    -Force
            Copy-Item "$nasmSrc\ndisasm.exe" "D:\Programs\nasm\ndisasm.exe" -Force
            Write-Host "  ✓ NASM built: $(& D:\Programs\nasm\nasm.exe --version)" -ForegroundColor Cyan

            # --- Fast test: assemble + symbol check ---
            Write-Host "  Assembling probe targets..." -ForegroundColor DarkCyan
            $assemblyOK = $true

            foreach ($t in $asmTargets) {
                # Remove stale obj
                if (Test-Path $t.Obj) { Remove-Item $t.Obj -Force }

                & "D:\Programs\nasm\nasm.exe" -f win64 $t.Asm -o $t.Obj 2>&1 |
                    ForEach-Object { Write-Host "    nasm: $_" -ForegroundColor DarkGray }

                if (-not (Test-Path $t.Obj)) {
                    Write-Host "  ✗ Assembly failed — no .obj produced for $($t.Asm)" -ForegroundColor Red
                    $assemblyOK = $false
                    break
                }

                $syms = & "$clangRoot\bin\llvm-nm.exe" $t.Obj 2>&1
                if ($syms -match [regex]::Escape($t.Symbol)) {
                    Write-Host "  ✓ Symbol found: $($t.Symbol)" -ForegroundColor Green
                } else {
                    Write-Host "  ✗ Symbol MISSING: $($t.Symbol)" -ForegroundColor Red
                    $assemblyOK = $false
                    break
                }
            }

            # --- Clean tree before bisect step ---
            git -C "$nasmSrc" reset --hard
            git -C "$nasmSrc" clean -fdx

            if ($assemblyOK) {
                Write-Host "  → GOOD: $currentCommit  $currentSubject" -ForegroundColor Green
                $bisectOut = git -C "$nasmSrc" bisect good 2>&1
            } else {
                Write-Host "  → BAD:  $currentCommit  $currentSubject" -ForegroundColor Red
                $bisectOut = git -C "$nasmSrc" bisect bad 2>&1
            }

            Write-Host "  bisect: $bisectOut" -ForegroundColor Gray

            if ($bisectOut -match 'is the first bad commit' -or
                $bisectOut -match 'first bad commit'        -or
                $bisectOut -match 'There are only') {
                Write-Host "`n=== BISECT COMPLETE ===" -ForegroundColor Magenta
                Write-Host $bisectOut -ForegroundColor Magenta
                break
            }
        }
    } finally {
        git -C "$nasmSrc" bisect reset
        Set-Location D:\
    }
}

function Find-NasmOpenSSLRegression-New {
    [CmdletBinding()]
    param(
        [string]$StartCommit = "4a56d66", # Stable 3.02 release commit
        [string]$EndCommit = "HEAD",       # Latest broken commit
        [string]$OpenSSLDir = "F:\git-sources\openssl-src"
    )

    $nasmSrc = "F:\git-sources\nasm-src"
    if (-not (Test-Path $nasmSrc)) {
        throw "NASM source directory not found at $nasmSrc"
    }

    Write-Host "=== Initializing Git Bisect for NASM ===" -ForegroundColor Cyan
    git -C "$nasmSrc" reset --hard > $null 2>&1
    git -C "$nasmSrc" clean -fdx > $null 2>&1
    git -C "$nasmSrc" bisect start > $null 2>&1
    git -C "$nasmSrc" bisect bad "$EndCommit" > $null 2>&1
    git -C "$nasmSrc" bisect good "$StartCommit" > $null 2>&1

    # --- ONE-TIME OPENSSL CONFIGURATION ---
    Write-Host "==> Performing initial OpenSSL configuration..." -ForegroundColor Cyan
    $savedPath =$env:PATH
    $savedCC =$env:CC
    $savedCXX =$env:CXX
    $savedLD =$env:LD

    try {
        $env:PATH = "$perlRoot\perl\bin;D:\Programs\nasm;$env:PATH"
        use-clang-win > $null 2>&1
        $env:CC = "$clangRoot\bin\clang-cl.exe"
        $env:CXX = "$clangRoot\bin\clang-cl.exe"
        $env:LD = "$clangRoot\bin\lld-link.exe"

        Set-Location $OpenSSLDir
        nmake-msvc distclean > $null 2>&1
        if (Test-Path "$OpenSSLDir\Makefile") { Remove-Item "$OpenSSLDir\Makefile" -Force }

        perl Configure VC-WIN64A no-makedepend --prefix="D:\Programs\OpenSSL" --openssldir="D:\Programs\OpenSSL" > $null 2>&1
        if ($LASTEXITCODE -ne 0) { throw "OpenSSL initial Configure failed" }

        (Get-Content "$OpenSSLDir\Makefile") -replace '^AR="lib"', "AR=`"$clangRoot\bin\llvm-lib.exe`"" | Set-Content "$OpenSSLDir\Makefile"
    }
    finally {
        $env:PATH =$savedPath
        if ($savedCC) { $env:CC =$savedCC } else { Remove-Item Env:\CC -ErrorAction SilentlyContinue }
        if ($savedCXX) { $env:CXX =$savedCXX } else { Remove-Item Env:\CXX -ErrorAction SilentlyContinue }
        if ($savedLD) { $env:LD =$savedLD } else { Remove-Item Env:\LD -ErrorAction SilentlyContinue }
        Set-Location D:\
    }

    try {
        while ($true) {
            $currentCommit = (git -C "$nasmSrc" rev-parse --short HEAD).Trim()
            Write-Host "`n--------------------------------------------------" -ForegroundColor Yellow
            Write-Host "Testing NASM commit: $currentCommit" -ForegroundColor Yellow
            Write-Host "--------------------------------------------------" -ForegroundColor Yellow

            # 1. Clean and prepare NASM working tree
            git -C "$nasmSrc" reset --hard > $null 2>&1
            git -C "$nasmSrc" clean -fdx > $null 2>&1

            # 2. Apply Patch 1 (file.c windows.h fix)
            $fileC = "$nasmSrc\nasmlib\file.c"
            if (Test-Path $fileC) {
                $content = Get-Content $fileC -Raw
                if ($content -notmatch '#include <windows\.h>') {
                    $content = $content -replace '#include <stringapiset\.h>', "#include <windows.h>`r`n#include <stringapiset.h>"
                    [System.IO.File]::WriteAllText($fileC, $content)
                }
            }

            # 3. Patch version file for correct embedding via git describe
            $gitDesc = (git -C "$nasmSrc" describe --tags --long --dirty 2>$null)
            if ($gitDesc) {
                $verStr = $gitDesc -replace '^nasm-', ''
                [System.IO.File]::WriteAllText("$nasmSrc\version", "$verStr`n")
            }

            # 4. Build NASM
            Write-Host "Building NASM..." -ForegroundColor DarkCyan
            use-clang-win > $null 2>&1
            Push-Location $nasmSrc
            nmake-msvc /f Mkfiles\msvc.mak clean > $null 2>&1
            nmake-msvc /f Mkfiles\msvc.mak `
                CC="$clangRoot\bin\clang-cl.exe" `
                AR="$clangRoot\bin\llvm-lib.exe" `
                OPTFLAGS="/O2 /DHAVE___BUILTIN_CLZ=1" `
                LDFLAGS="/opt:ref /opt:icf" > $null 2>&1

            if ($LASTEXITCODE -ne 0) {
                Pop-Location
                Write-Host "✗ NASM build failed at this commit. Skipping..." -ForegroundColor Red
                git -C "$nasmSrc" bisect skip > $null 2>&1
                continue
            }

            if (-not (Test-Path "D:\Programs\nasm")) { New-Item -ItemType Directory -Path "D:\Programs\nasm" | Out-Null }
            Copy-Item "$nasmSrc\nasm.exe" D:\Programs\nasm\nasm.exe -Force
            Copy-Item "$nasmSrc\ndisasm.exe" D:\Programs\nasm\ndisasm.exe -Force
            Pop-Location

            # 5. Build OpenSSL
            Write-Host "Building OpenSSL with NASM $currentCommit..." -ForegroundColor DarkCyan
            $savedPath =$env:PATH
            $savedCC =$env:CC
            $savedCXX =$env:CXX
            $savedLD =$env:LD

            try {
                $env:PATH = "$perlRoot\perl\bin;D:\Programs\nasm;$env:PATH"
                use-clang-win > $null 2>&1
                $env:CC = "$clangRoot\bin\clang-cl.exe"
                $env:CXX = "$clangRoot\bin\clang-cl.exe"
                $env:LD = "$clangRoot\bin\lld-link.exe"

                Set-Location $OpenSSLDir
                
                & "$jomRoot\jom.exe" clean > $null 2>&1

                $jobs = (Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
                & "$jomRoot\jom.exe" /J $jobs >$null 2>&1

                if ($LASTEXITCODE -ne 0) {
                    throw "OpenSSL build failed"
                }

                Write-Host "✓ Build succeeded for NASM $currentCommit" -ForegroundColor Green
                git -C "$nasmSrc" bisect good > $null 2>&1
            }
            catch {
                Write-Host "✗ OpenSSL build/link failed with NASM $currentCommit" -ForegroundColor Red
                git -C "$nasmSrc" bisect bad > $null 2>&1
            }
            finally {
                $env:PATH =$savedPath
                if ($savedCC) { $env:CC =$savedCC } else { Remove-Item Env:\CC -ErrorAction SilentlyContinue }
                if ($savedCXX) { $env:CXX =$savedCXX } else { Remove-Item Env:\CXX -ErrorAction SilentlyContinue }
                if ($savedLD) { $env:LD =$savedLD } else { Remove-Item Env:\LD -ErrorAction SilentlyContinue }
                Set-Location D:\
            }
        }
    }
    finally {
        git -C "$nasmSrc" bisect reset > $null 2>&1
        Set-Location D:\
    }
}

# =====================================================
# Update-DieselCli — full automated flow
# =====================================================
function Update-DieselCli {
    param(
        [string]$Version       = "",          # e.g. "2.4.0" or "" for latest
        [string[]]$Features    = @("postgres","mysql","sqlite"),
        [switch]$NoClean                      # skip clearing temp dirs
    )

    $crate = if ($Version) { "diesel_cli@$Version" } else { "diesel_cli" }

    Write-Host "`n==> Install-DieselCli: $crate" -ForegroundColor Cyan
    Write-Host "    Features: $($Features -join ',')" -ForegroundColor DarkGray

    # --- 1. Snapshot current env so we can restore after ---
    $savedToolchain = $env:RUSTUP_TOOLCHAIN
    $savedCC        = $env:CC
    $savedCXX       = $env:CXX
    $savedAR        = $env:AR
    $savedCFLAGS    = $env:CFLAGS
    $savedCXXFLAGS  = $env:CXXFLAGS

    try {
        # --- 2. Clear any leaked toolchain state ---
        Write-Host "==> Resetting environment..." -ForegroundColor Cyan
        use-none
        Remove-Item Env:AR       -ErrorAction SilentlyContinue
        Remove-Item Env:CC       -ErrorAction SilentlyContinue
        Remove-Item Env:CXX      -ErrorAction SilentlyContinue
        Remove-Item Env:CFLAGS   -ErrorAction SilentlyContinue
        Remove-Item Env:CXXFLAGS -ErrorAction SilentlyContinue

        # --- 3. Set MSVC toolchain ---
        use-clang-win
        $env:RUSTUP_TOOLCHAIN = "nightly-x86_64-pc-windows-msvc"

        # Confirm
        $activeToolchain = rustup show active-toolchain 2>&1
        $activeHost      = rustc -vV 2>&1 | Select-String "host"
        Write-Host "    Toolchain : $activeToolchain" -ForegroundColor DarkGray
        Write-Host "    Host      : $activeHost"      -ForegroundColor DarkGray

        if ($activeToolchain -notmatch "msvc") {
            Write-Host "✗ Wrong toolchain active — expected msvc, got: $activeToolchain" -ForegroundColor Red
            return
        }

        # --- 4. Clear old temp dirs ---
        if (-not $NoClean) {
            Write-Host "==> Clearing stale cargo-install temp dirs..." -ForegroundColor Cyan
            Get-ChildItem "$env:TEMP" -Directory -Filter "cargo-install*" -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            # Clear cached source for mysqlclient-sys so patch applies fresh
            Remove-Item "$env:CARGO_HOME\registry\src\*\mysqlclient-sys-*" -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "  ✓ Done" -ForegroundColor Green
        }

        # --- 5. Build cargo install args ---
        $cargoArgs = @(
            "install", $crate,
            "--force",
            "--no-default-features",
            "--features", ($Features -join ",")
        )

        # --- 6. First attempt — expected to fail on mysqlclient-sys if unpatched ---
        Write-Host "`n==> First build attempt (may fail on mysqlclient-sys — that is expected)..." -ForegroundColor Cyan
        $logFile1 = "$env:TEMP\diesel_install_attempt1.log"
        cargo @cargoArgs -vv 2>&1 | Tee-Object $logFile1
        $attempt1Exit = $LASTEXITCODE

        if ($attempt1Exit -eq 0) {
            Write-Host "`n✓ diesel_cli installed successfully on first attempt!" -ForegroundColor Green
            return
        }

        # --- 7. Check if failure was specifically mysqlclient-sys ---
        $logContent = Get-Content $logFile1 -Raw -ErrorAction SilentlyContinue
        if ($logContent -notmatch "mysqlclient-sys") {
            Write-Host "`n✗ Build failed but NOT due to mysqlclient-sys — check log: $logFile1" -ForegroundColor Red
            Write-Host "  Hint: run 'Get-Content $logFile1 | Select-String error'" -ForegroundColor Yellow
            return
        }

        Write-Host "`n  → mysqlclient-sys version check failure detected — patching..." -ForegroundColor Yellow

        # --- 8. Patch ---
        $patchResult = Patch-MysqlclientSysVersionCheck
        # Don't check $LASTEXITCODE here — the function doesn't set it.
        # Instead verify the build.rs was actually modified by looking for
        # our patch marker in the file.
        $patchedFile = Get-ChildItem "$env:CARGO_HOME\registry\src" -Recurse -Filter "build.rs" -ErrorAction SilentlyContinue |
                       Where-Object { $_.FullName -like "*mysqlclient-sys-*" } |
                       Select-Object -First 1
        if (-not $patchedFile) {
            Write-Host "✗ Could not find mysqlclient-sys build.rs to verify patch" -ForegroundColor Red
            return
        }
        $patchedContent = Get-Content $patchedFile.FullName -Raw
        if ($patchedContent -notmatch "PATCHED") {
            Write-Host "✗ Patch does not appear to have applied — check Patch-MysqlclientSysVersionCheck" -ForegroundColor Red
            return
        }
        Write-Host "  ✓ Patch verified in $($patchedFile.FullName)" -ForegroundColor Green
        
        # --- 9. Second attempt ---
        Write-Host "`n==> Second build attempt (with patch applied)..." -ForegroundColor Cyan
        Write-Host "    Note: LTO release build — expect 5-10 minutes at link step" -ForegroundColor DarkGray
        $logFile2 = "$env:TEMP\diesel_install_attempt2.log"
        cargo @cargoArgs -vv 2>&1 | Tee-Object $logFile2
        $attempt2Exit = $LASTEXITCODE

        if ($attempt2Exit -eq 0) {
            Write-Host "`n✓ diesel_cli installed successfully!" -ForegroundColor Green
            diesel --version 2>&1
        } else {
            Write-Host "`n✗ Second attempt also failed — check log: $logFile2" -ForegroundColor Red
            Write-Host "  Hint: run 'Get-Content $logFile2 | Select-String error'" -ForegroundColor Yellow
        }

    } finally {
        # --- 10. Restore original env ---
        if ($savedToolchain) { $env:RUSTUP_TOOLCHAIN = $savedToolchain }
        else { Remove-Item Env:RUSTUP_TOOLCHAIN -ErrorAction SilentlyContinue }
        if ($savedCC)       { $env:CC       = $savedCC       } else { Remove-Item Env:CC       -ErrorAction SilentlyContinue }
        if ($savedCXX)      { $env:CXX      = $savedCXX      } else { Remove-Item Env:CXX      -ErrorAction SilentlyContinue }
        if ($savedAR)       { $env:AR       = $savedAR       } else { Remove-Item Env:AR       -ErrorAction SilentlyContinue }
        if ($savedCFLAGS)   { $env:CFLAGS   = $savedCFLAGS   } else { Remove-Item Env:CFLAGS   -ErrorAction SilentlyContinue }
        if ($savedCXXFLAGS) { $env:CXXFLAGS = $savedCXXFLAGS } else { Remove-Item Env:CXXFLAGS -ErrorAction SilentlyContinue }
        Write-Host "`n==> Environment restored to pre-install state" -ForegroundColor DarkGray
    }
}

Set-Alias -Name update-diesel -Value Update-DieselCli

# =====================================================
# Profile Load Message
# =====================================================
function Show-ProfileInfo {
Write-Host "`n=====================================================" -ForegroundColor Cyan
Write-Host "  PowerShell Profile - 4 Toolchains with Aliases" -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

Write-Host "`nUniversal Tools:" -ForegroundColor Yellow
if (Test-Path "$nodejsRoot\node.exe") {
    $nodeVer = & node --version 2>&1
    Write-Host "  ✓ Node.js:    $nodeVer" -ForegroundColor Green
}
if ($pythonRoot) {
    $pythonVer = & python --version 2>&1
    Write-Host "  ✓ Python:     $pythonVer" -ForegroundColor Green
}
if (Test-Path "$perlRoot\perl\bin\perl.exe") {
    $perlVer = & "$perlRoot\perl\bin\perl.exe" --version 2>&1 | Select-String "v\d+\.\d+\.\d+"
    Write-Host "  ✓ Perl:       $perlVer" -ForegroundColor Green
} else {
    Write-Host "  ⚠ Perl:       not found at $perlRoot" -ForegroundColor Red
}
if (Test-Path "$nasmRoot\nasm.exe") {
    $nasmVer = & "$nasmRoot\nasm.exe" --version 2>&1
    Write-Host "  ✓ NASM:       $nasmVer" -ForegroundColor Green
} else {
    Write-Host "  ⚠ NASM:       not found at $nasmRoot" -ForegroundColor Red
}
if (Test-Path "$bisonRoot\win_bison.exe") {
    $bisonVer = & "$bisonRoot\win_bison.exe" --version 2>&1 | Select-Object -First 1
    Write-Host "  ✓ Bison:      $bisonVer" -ForegroundColor Green
} else {
    Write-Host "  ⚠ Bison:      not found at $bisonRoot" -ForegroundColor Red
}
if (Test-Path "$jomRoot\jom.exe") {
    Write-Host "  ✓ jom:        found at $jomRoot" -ForegroundColor Green
} else {
    Write-Host "  ⚠ jom:        not found at $jomRoot" -ForegroundColor Red
}

if (Test-Path "$vscodeRoot\bin\code-insiders.cmd") {
    Write-Host "  ✓ vscode:        found at $vscodeRoot" -ForegroundColor Green
} else {
    Write-Host "  ⚠ vscode:        not found at $vscodeRoot" -ForegroundColor Red
}

# Ninja status: show which binary is the active one for Windows toolchains
#$_ninjaResolved = Update-WinNinja
if (Test-Path "$ninjaRoot\bin\ninja.exe") {
    $ninjaVer = & "$ninjaRoot\bin\ninja.exe" --version 2>&1
    Write-Host "  ✓ Ninja:      $ninjaVer (standalone at $ninjaRoot)" -ForegroundColor Green
    if (Test-Path "$cmakeRoot\bin\ninja.exe") {
        $ninjaCmakeVer = & "$cmakeRoot\bin\ninja.exe" --version 2>&1
        Write-Host "    cmake-bundled also available: $ninjaCmakeVer (ninja-cmake alias)" -ForegroundColor Gray
    }
} elseif (Test-Path "$cmakeRoot\bin\ninja.exe") {
    $ninjaVer = & "$cmakeRoot\bin\ninja.exe" --version 2>&1
    Write-Host "  ✓ Ninja:      $ninjaVer (cmake-bundled — install standalone to $ninjaRoot for upgrade)" -ForegroundColor Yellow
} else {
    Write-Host "  ⚠ Ninja:      not found (install to $ninjaRoot or $cmakeRoot\bin)" -ForegroundColor Red
}

# Meson status: show which binary is active
#$_mesonResolved = Update-WinMeson
if (Test-Path "$mesonRoot\meson.cmd") {
    $mesonVer = & "$mesonRoot\meson.cmd" --version 2>&1
    Write-Host "  ✓ Meson:      $mesonVer (standalone cmd at $mesonRoot)" -ForegroundColor Green
    if (Test-Path "$pythonRoot\Scripts\meson.exe") {
        $mesonPipVer = & "$pythonRoot\Scripts\meson.exe" --version 2>&1
        Write-Host "    pip meson also available: $mesonPipVer (meson-pip alias)" -ForegroundColor Gray
    }
} elseif (Test-Path "$mesonRoot\meson.pyz") {
    $mesonVer = & "$pythonRoot\python.exe" "$mesonRoot\meson.pyz" --version 2>&1
    Write-Host "  ✓ Meson:      $mesonVer (standalone pyz at $mesonRoot)" -ForegroundColor Green
    if (Test-Path "$pythonRoot\Scripts\meson.exe") {
        $mesonPipVer = & "$pythonRoot\Scripts\meson.exe" --version 2>&1
        Write-Host "    pip meson also available: $mesonPipVer (meson-pip alias)" -ForegroundColor Gray
    }
} elseif (Test-Path "$mesonRoot\meson.exe") {
    $mesonVer = & "$mesonRoot\meson.exe" --version 2>&1
    Write-Host "  ✓ Meson:      $mesonVer (standalone at $mesonRoot)" -ForegroundColor Green
    if (Test-Path "$pythonRoot\Scripts\meson.exe") {
        $mesonPipVer = & "$pythonRoot\Scripts\meson.exe" --version 2>&1
        Write-Host "    pip meson also available: $mesonPipVer (meson-pip alias)" -ForegroundColor Gray
    }
} elseif (Test-Path "$pythonRoot\Scripts\meson.exe") {
    $mesonVer = & "$pythonRoot\Scripts\meson.exe" --version 2>&1
    Write-Host "  ✓ Meson:      $mesonVer (pip — install standalone to $mesonRoot for upgrade)" -ForegroundColor Yellow
} else {
    Write-Host "  ⚠ Meson:      not found (pip install meson or install standalone to $mesonRoot)" -ForegroundColor Red
}

# Set MESON env var so meson-python always uses standalone meson explicitly
# This bypasses PATH lookup in subprocess calls (pip, meson-python builds)


if (Test-Path "$opensslRoot\include\openssl\ssl.h") {
    $opensslVer = (Get-Content "$opensslRoot\include\openssl\opensslv.h" -ErrorAction SilentlyContinue |
                   Select-String 'OPENSSL_VERSION_STR') -replace '.*"(.*)".*', '$1'
    Write-Host "  ✓ OpenSSL:    $opensslVer" -ForegroundColor Green
} else {
    Write-Host "  ⚠ OpenSSL:    not found at $opensslRoot" -ForegroundColor Red
}
if (Test-Path "$mysqlRoot\lib\libmysql.lib") {
    Write-Host "  ✓ MySQL:      client at $mysqlRoot" -ForegroundColor Green
} else {
    Write-Host "  ⚠ MySQL:      not found at $mysqlRoot" -ForegroundColor Red
}
if (Test-Path "$postgresRoot\lib\libpq.lib") {
    Write-Host "  ✓ PostgreSQL: client at $postgresRoot" -ForegroundColor Green
} else {
    Write-Host "  ⚠ PostgreSQL: not found at $postgresRoot" -ForegroundColor Red
}

if (Test-Path "$bzip2Root\lib\bzip2.lib") {
    $bzip2Ver = (Get-Content "$bzip2Root\include\bzlib.h" -ErrorAction SilentlyContinue |
                 Select-String 'BZ_VERSION') -replace '.*"(.*)".*', '$1'
    Write-Host "  ✓ BZip2:      $bzip2Ver at $bzip2Root" -ForegroundColor Green
} else {
    Write-Host "  ⚠ BZip2:      not found at $bzip2Root — run Update-WinBzip2" -ForegroundColor DarkGray
}
$_zlibLib = @("$zlibRoot\lib\zs.lib","$zlibRoot\lib\zlibstatic.lib","$zlibRoot\lib\z.lib","$zlibRoot\lib\zlib.lib") |
            Where-Object { Test-Path $_ } | Select-Object -First 1
if ($_zlibLib) {
    $zlibVer = (Get-Content "$zlibRoot\include\zlib.h" -ErrorAction SilentlyContinue |
                Select-String '#define ZLIB_VERSION') -replace '.*"(.*)".*', '$1'
    Write-Host "  ✓ ZLib:       $zlibVer at $zlibRoot" -ForegroundColor Green
} else {
    Write-Host "  ⚠ ZLib:       not found at $zlibRoot — run Update-WinZlib" -ForegroundColor DarkGray
}

if (Test-Path "$libarchiveRoot\bin\bsdtar.exe") {
    $bsdtarVer = & "$libarchiveRoot\bin\bsdtar.exe" --version 2>&1 | Select-Object -First 1
    Write-Host "  ✓ bsdtar:     $bsdtarVer" -ForegroundColor Green
} else {
    Write-Host "  ⚠ bsdtar:     not found at $libarchiveRoot — run build-bsdtar.sh" -ForegroundColor DarkGray
}

Write-Host "`nToolchain Switching (sets PATH + environment):" -ForegroundColor Yellow
Write-Host "  use-msvc         → MSVC ($msvcRoot\...)" -ForegroundColor White
Write-Host "  use-gcc          → MSYS2 GCC (D:\Programs\msys64\ucrt64\...)" -ForegroundColor White
Write-Host "  use-clang-msys   → MSYS2 Clang (D:\Programs\msys64\ucrt64\...)" -ForegroundColor White
Write-Host "  use-clang-win    → Windows Clang (D:\Programs\clang\... + D:\Programs\cmake\...)" -ForegroundColor White
Write-Host "  use-none         → Reset (no toolchain active)" -ForegroundColor White

Write-Host "`nUpdate Commands:" -ForegroundColor Yellow
Write-Host "  Update-Cargo          → Update Rust/Cargo packages" -ForegroundColor White
Write-Host "  Patch-MysqlclientSrc  → Patch mysqlclient-src build.rs for Windows MSVC" -ForegroundColor White
Write-Host "  npmupdate             → Update all global npm packages to @latest" -ForegroundColor White

Write-Host "`nExplicit Aliases (always available):" -ForegroundColor Yellow
Write-Host "  Compilers:" -ForegroundColor Cyan
Write-Host "    cl-msvc, link-msvc, lib-msvc, nmake-msvc" -ForegroundColor White
Write-Host "    gcc-msys, g++-msys, ld-msys, ar-msys" -ForegroundColor White
Write-Host "    clang-msys, clang++-msys, lld-msys" -ForegroundColor White
Write-Host "    clang-win, clang++-win, clang-cl-win, lld-link-win" -ForegroundColor White
Write-Host "  Build Tools:" -ForegroundColor Cyan
Write-Host "    cmake-win, cmake-msys" -ForegroundColor White
Write-Host "    ninja-win (standalone), ninja-cmake (cmake-bundled), ninja-msys" -ForegroundColor White
Write-Host "    meson-win (preferred), meson-pip (pip fallback), meson-standalone" -ForegroundColor White
Write-Host "    make-msys" -ForegroundColor White
Write-Host "  Python:" -ForegroundColor Cyan
Write-Host "    python314, py314, pip314" -ForegroundColor White
Write-Host "    python-msys, pip-msys" -ForegroundColor White
Write-Host "  Perl:" -ForegroundColor Cyan
Write-Host "    perl-win, perl-pcre2 (PCRE2 10.47)" -ForegroundColor White
Write-Host "  Source Builds:" -ForegroundColor Cyan
Write-Host "    nasm-clang, openssl-clang (build with Clang; OpenSSL is tested and installed)" -ForegroundColor White
Write-Host "  NASM:" -ForegroundColor Cyan
Write-Host "    nasm-win" -ForegroundColor White
Write-Host "  Bison/Flex:" -ForegroundColor Cyan
Write-Host "    bison-win, flex-win" -ForegroundColor White
Write-Host "`nUsage Examples:" -ForegroundColor Yellow
Write-Host "  # Switch toolchain then build normally" -ForegroundColor Cyan
Write-Host "  use-msvc" -ForegroundColor White
Write-Host "  cmake -B build && cmake --build build" -ForegroundColor White
Write-Host ""
Write-Host "  # Or use explicit alias without switching" -ForegroundColor Cyan
Write-Host "  clang-msys++ -o test test.cpp" -ForegroundColor White
Write-Host "  use-rust-stable       → Switch to stable rustc (session only, nightly stays default)" -ForegroundColor White
Write-Host "  use-rust-nightly      → Restore nightly rustc (unsets RUSTUP_TOOLCHAIN)" -ForegroundColor White
Write-Host "  rust-toolchain        → Show active and installed Rust toolchains" -ForegroundColor White
Write-Host "`n=====================================================" -ForegroundColor Cyan
Write-Host ""
} # end Show-ProfileInfo

$_mesonExe = Update-WinMeson
if ($_mesonExe) {
    $script:_mesonGitExe = $_mesonExe
}
# Set $env:MESON so meson-python/ninja subprocess spawning gets a directly-execable .exe.
# Prefer the self-built meson.exe from Update-WinMeson; fall back to pip only if absent.
if (Test-Path "$mesonRoot\meson.exe") {
    $env:MESON = "$mesonRoot\meson.exe"
} elseif (Test-Path "$pythonRoot\Scripts\meson.exe") {
    $env:MESON = "$pythonRoot\Scripts\meson.exe"
}

# Auto-wire custom rg.exe into VSCode Insiders on every session
$_rgTargets = Get-ChildItem "$vsCodeRoot" -Recurse -Filter "rg.exe" -ErrorAction SilentlyContinue |
              Where-Object { $_.FullName -notlike "*copilot*" }
$_rgNeedsWire = $_rgTargets | Where-Object {
    (Get-Item $_.FullName -ErrorAction SilentlyContinue).Target -ne "$cargoRoot\bin\rg.exe"
}
if ($_rgNeedsWire) {
    Set-VSCodeRgWire
} else {
    $__rgVer = & "$cargoRoot\bin\rg.exe" --version 2>&1 | Select-Object -First 1
    Write-Host "  rg: $__rgVer (all VSCode rg.exe wired OK)" -ForegroundColor DarkGray
}

#======================================================
# Update-NpmWin: Build npm from git source (latest main)
# Source: https://github.com/npm/cli
# Output: F:\git-sources\npm-src (in-place, no copy needed)
# Activation: redirector in nodejs\node_modules\npm\bin\npm-cli.js
#======================================================
function Update-NpmWin {
    param([switch]$Update)

    $npmSrc  = "F:\git-sources\npm-src"
    $nodeExe = "$nodejsRoot\node.exe"
    $linkDir = "$nodejsRoot\node_modules\npm\bin"

    function Activate-NpmSrc {
        # Back up original bundled npm-cli.js if not already done
        if (-not (Test-Path "$linkDir\npm-cli.js.bundled")) {
            Copy-Item "$linkDir\npm-cli.js" "$linkDir\npm-cli.js.bundled" -Force
            Write-Host "  ✓ Bundled npm-cli.js backed up" -ForegroundColor DarkGray
        }

        # Overwrite npm-cli.js with redirector to git version
        # Use forward slashes in require() for Node.js compatibility
        $gitCliJs = ($npmSrc -replace '\\', '/') + '/bin/npm-cli.js'
        @"
// Redirector — points to git npm at F:\git-sources\npm-src
// Restore-NpmBundled to revert to bundled version
require('$gitCliJs');
"@ | Set-Content "$linkDir\npm-cli.js" -Encoding UTF8

        $env:npm_execpath      = "$npmSrc\bin\npm-cli.js"
        $env:NPM_CONFIG_PREFIX = $nodejsRoot

        # Verify
        $ver = & $nodeExe "$linkDir\npm-cli.js" --version 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✓ npm (git) $ver active" -ForegroundColor Green
            Write-Host "  Redirector: $linkDir\npm-cli.js → $npmSrc\bin\npm-cli.js" -ForegroundColor DarkGray
        } else {
            Write-Host "✗ npm activation failed: $ver" -ForegroundColor Red
        }
    }

    if (-not $Update) {
        if (Test-Path "$npmSrc\bin\npm-cli.js") {
            $current = git -C $npmSrc rev-parse --short HEAD 2>$null
            Write-Host "  Current git commit: $current (use -Update to pull latest)" -ForegroundColor DarkGray
            Activate-NpmSrc
            return
        }
        Write-Host "npm-src not found — cloning first..." -ForegroundColor Yellow
    }

    $savedLocation = Get-Location
    try {
        # ── 1. Clone or pull ───────────────────────────────────────────
        if (Test-Path "$npmSrc\.git") {
            Write-Host "==> Pulling latest npm..." -ForegroundColor Cyan
            git -C $npmSrc pull
            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ git pull failed" -ForegroundColor Red
                return
            }
        } else {
            if (Test-Path $npmSrc) { Remove-Item $npmSrc -Recurse -Force }
            Write-Host "==> Cloning npm..." -ForegroundColor Cyan
            git clone https://github.com/npm/cli $npmSrc
            if ($LASTEXITCODE -ne 0) {
                Write-Host "✗ git clone failed" -ForegroundColor Red
                return
            }
        }

        Set-Location $npmSrc

        # ── 2. Install npm's own internal deps ─────────────────────────
        # Use bundled npm for bootstrap to avoid chicken-and-egg problem
        $bootstrapNpm = if (Test-Path "$linkDir\npm-cli.js.bundled") {
            "$linkDir\npm-cli.js.bundled"
        } else {
            "$linkDir\npm-cli.js"
        }
        Write-Host "==> Installing deps (npm's own internals)..." -ForegroundColor Cyan
        & $nodeExe $bootstrapNpm install --ignore-scripts
        if ($LASTEXITCODE -ne 0) {
            Write-Host "✗ Install failed" -ForegroundColor Red
            return
        }

        # ── 3. Verify bin exists ───────────────────────────────────────
        if (-not (Test-Path "$npmSrc\bin\npm-cli.js")) {
            Write-Host "✗ bin\npm-cli.js not found after install" -ForegroundColor Red
            return
        }

        # ── 4. Activate ────────────────────────────────────────────────
        Activate-NpmSrc

        $commit = git -C $npmSrc rev-parse --short HEAD 2>$null
        Write-Host "  git commit: $commit" -ForegroundColor DarkGray

    } finally {
        Set-Location $savedLocation
    }
}

# ── Restore bundled npm ─────────────────────────────────────────────────
function Restore-NpmBundled {
    $linkDir = "$nodejsRoot\node_modules\npm\bin"
    $backup  = "$linkDir\npm-cli.js.bundled"
    if (Test-Path $backup) {
        Copy-Item $backup "$linkDir\npm-cli.js" -Force
        Remove-Item Env:\npm_execpath      -ErrorAction SilentlyContinue
        Remove-Item Env:\NPM_CONFIG_PREFIX -ErrorAction SilentlyContinue
        $ver = & "$nodejsRoot\node.exe" "$linkDir\npm-cli.js" --version 2>&1
        Write-Host "✓ Restored bundled npm $ver" -ForegroundColor Green
    } else {
        Write-Host "✗ No backup found at $backup" -ForegroundColor Red
    }
}

# ── Auto-activate on profile load if git npm is present ────────────────
if (Test-Path "F:\git-sources\npm-src\bin\npm-cli.js") {
    $env:npm_execpath      = "F:\git-sources\npm-src\bin\npm-cli.js"
    $env:NPM_CONFIG_PREFIX = $nodejsRoot
    # Ensure redirector is in place
    $_npmLinkDir = "$nodejsRoot\node_modules\npm\bin"
    if (Test-Path "$_npmLinkDir\npm-cli.js.bundled") {
        $_gitCliJs = "F:/git-sources/npm-src/bin/npm-cli.js"
        @"
// Redirector — points to git npm at F:\git-sources\npm-src
// Restore-NpmBundled to revert to bundled version
require('$_gitCliJs');
"@ | Set-Content "$_npmLinkDir\npm-cli.js" -Encoding UTF8
    }
}

# ── Helper: Windows balloon/toast notification ────────────────────────
function Show-VSCodeNotification {
    param([string]$Title, [string]$Message, [string]$Icon = "Info")
    Add-Type -AssemblyName System.Windows.Forms
    $notify = New-Object System.Windows.Forms.NotifyIcon
    $notify.Icon = [System.Drawing.SystemIcons]::$Icon
    $notify.BalloonTipTitle = $Title
    $notify.BalloonTipText  = $Message
    $notify.Visible = $true
    $notify.ShowBalloonTip(5000)
    Start-Sleep -Milliseconds 500
    $notify.Dispose()
}

#======================================================
# Update-VSCodeInsiders: Update VS Code Insiders from
# official zip (portable) release
# Source: https://update.code.visualstudio.com
# Output: D:\Programs\vscode (overwrites in place)
#======================================================

function Show-VSCodeNotification {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet("Info", "Warning", "Error")][string]$Level = "Info",
        [int]$HoldSeconds = 7
    )

    try {
        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

        $escapedTitle = [System.Security.SecurityElement]::Escape($Title)
        $escapedMsg   = [System.Security.SecurityElement]::Escape($Message)
        $xml = @"
<toast>
  <visual>
    <binding template="ToastGeneric">
      <text>$escapedTitle</text>
      <text>$escapedMsg</text>
    </binding>
  </visual>
</toast>
"@
        $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
        $doc.LoadXml($xml)
        $toast    = [Windows.UI.Notifications.ToastNotification]::new($doc)
        $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('pwsh.exe')
        $notifier.Show($toast)
        Start-Sleep -Seconds 2
        return
    }
    catch {
        # Fallback to WinForms balloon tip if WinRT toast is unavailable
    }

    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $iconType = switch ($Level) {
        "Warning" { [System.Windows.Forms.ToolTipIcon]::Warning }
        "Error"   { [System.Windows.Forms.ToolTipIcon]::Error }
        default   { [System.Windows.Forms.ToolTipIcon]::Info }
    }
    $sysIcon = switch ($Level) {
        "Warning" { [System.Drawing.SystemIcons]::Warning }
        "Error"   { [System.Drawing.SystemIcons]::Error }
        default   { [System.Drawing.SystemIcons]::Information }
    }

    $notify = New-Object System.Windows.Forms.NotifyIcon
    $notify.Icon            = $sysIcon
    $notify.BalloonTipTitle = $Title
    $notify.BalloonTipText  = $Message
    $notify.BalloonTipIcon  = $iconType
    $notify.Visible         = $true
    $notify.ShowBalloonTip($HoldSeconds * 1000)
    Start-Sleep -Seconds $HoldSeconds
    $notify.Visible = $false
    $notify.Dispose()
}

function Update-VSCodeInsiders {
    [CmdletBinding()]
    param(
        [string]$InstallRoot = $(if ($script:vsCodeRoot) { $script:vsCodeRoot } elseif ($env:VSCODE_ROOT) { $env:VSCODE_ROOT } else { "D:\Programs\vscode" }),
        [string]$CustomRipgrepPath = "D:\Programs\cargo\bin\rg.exe"
    )

    $zipPath     = Join-Path $env:TEMP "vscode-insiders.zip"
    $tempExtract = Join-Path $env:TEMP "vscode_extract"
    $dataDir     = Join-Path $InstallRoot "data"
    $dataDirTemp = Join-Path $env:TEMP "vscode_data_backup"
    $scriptPath  = Join-Path $env:TEMP "vscode-install-step.ps1"
    $logFile     = Join-Path $env:TEMP "vscode-update.log"
    $codeExe     = Join-Path $InstallRoot "bin\code-insiders.cmd"

    # ── 1. Current version ──────────────────────────────────────────────
    $currentVer = ""
    if (Test-Path $codeExe) {
        $verLines = & $codeExe --version 2>&1
        if ($verLines.Count -ge 2) {
            $currentVer = ($verLines | Select-Object -Index 1).ToString().Trim()
        }
    }
    Write-Host "  Current: $(if ($currentVer) { $currentVer } else { 'not installed' })" -ForegroundColor DarkGray

    # ── 2. Resolve latest build via update API ──────────────────────────
    Write-Host "==> Resolving latest build..." -ForegroundColor Cyan
    $apiUrl = "https://update.code.visualstudio.com/api/update/win32-x64-archive/insider/latest"
    try {
        $buildInfo = Invoke-RestMethod -Uri $apiUrl -Method Get -ErrorAction Stop
    }
    catch {
        Write-Host "✗ Failed to query VS Code update API: $_" -ForegroundColor Red
        Show-VSCodeNotification -Title "VS Code Update FAILED" -Message "Could not reach update API." -Level "Error"
        return
    }

    $zipUrl = $buildInfo.url
    Write-Host "  Latest: $($buildInfo.name)  ($($buildInfo.version))" -ForegroundColor DarkGray

    if ($currentVer -and ($currentVer -eq $buildInfo.version)) {
        Write-Host "✓ Already up to date ($currentVer)" -ForegroundColor Green
        return
    }

    # ── 3. Download with aria2c ─────────────────────────────────────────
    Write-Host "==> Downloading VS Code Insiders (zip)..." -ForegroundColor Cyan
    Remove-Item -Path $zipPath -Force -ErrorAction SilentlyContinue

    & aria2c $zipUrl `
        --out="vscode-insiders.zip" `
        --dir="$env:TEMP" `
        --max-connection-per-server=16 `
        --split=16 `
        --min-split-size=5M `
        --console-log-level=notice

    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $zipPath)) {
        Write-Host "✗ aria2c failed (exit $LASTEXITCODE)" -ForegroundColor Red
        Show-VSCodeNotification -Title "VS Code Update FAILED" -Message "aria2c download failed (exit $LASTEXITCODE)." -Level "Error"
        return
    }

    $sizeMb = [math]::Round(((Get-Item $zipPath).Length / 1MB), 1)
    Write-Host "  ✓ Download complete: $sizeMb MB" -ForegroundColor DarkGray

    # ── 4. Verify SHA256 ────────────────────────────────────────────────
    $actualHash   = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLower()
    $expectedHash = $buildInfo.sha256hash.ToLower()
    if ($actualHash -ne $expectedHash) {
        Write-Host "✗ SHA256 mismatch — download corrupted, aborting" -ForegroundColor Red
        Remove-Item -Path $zipPath -Force -ErrorAction SilentlyContinue
        Show-VSCodeNotification -Title "VS Code Update FAILED" -Message "SHA256 checksum mismatch." -Level "Error"
        return
    }
    Write-Host "  ✓ SHA256 verified" -ForegroundColor DarkGray

    # ── 5. Extract archive ──────────────────────────────────────────────
    Write-Host "==> Extracting..." -ForegroundColor Cyan
    Remove-Item -Path $tempExtract -Recurse -Force -ErrorAction SilentlyContinue
    Expand-Archive -Path $zipPath -DestinationPath $tempExtract -Force
    Write-Host "  ✓ Extracted" -ForegroundColor DarkGray

    # ── 6. Backup portable data folder contents ────────────────────────
    Remove-Item -Path $dataDirTemp -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path $dataDir) {
        Write-Host "  Preserving portable data folder..." -ForegroundColor DarkGray
        New-Item -ItemType Directory -Path $dataDirTemp -Force | Out-Null
        Copy-Item -Path "$dataDir\*" -Destination $dataDirTemp -Recurse -Force
    }
# ── 7. Write worker script (direct file logging, no Start-Transcript) ─
    $cleanInstallRoot = $InstallRoot.TrimEnd('\')
    $cleanCustomRg    = if ($CustomRipgrepPath) { $CustomRipgrepPath.TrimEnd('\') } else { "" }

    $installScript = @'
param(
    [Parameter(Mandatory)][string]$InstallDir,
    [Parameter(Mandatory)][string]$TempExtract,
    [Parameter(Mandatory)][string]$ZipPath,
    [Parameter(Mandatory)][string]$DataDir,
    [Parameter(Mandatory)][string]$DataDirTemp,
    [Parameter(Mandatory)][string]$LogFile,
    [string]$CustomRg = ""
)

function Write-Log {
    param([string]$Text)
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Text
    Add-Content -Path $LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
}

function Notify-Done {
    param(
        [string]$Title,
        [string]$Message,
        [string]$Level = 'Info'
    )
    try {
        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

        $escTitle = [System.Security.SecurityElement]::Escape($Title)
        $escMsg   = [System.Security.SecurityElement]::Escape($Message)
        $xml = @"
<toast>
  <visual>
    <binding template="ToastGeneric">
      <text>$escTitle</text>
      <text>$escMsg</text>
    </binding>
  </visual>
</toast>
"@
        $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
        $doc.LoadXml($xml)
        $toast    = [Windows.UI.Notifications.ToastNotification]::new($doc)
        $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('Microsoft.WindowsTerminal_8wekyb3d8bbwe!App')
        $notifier.Show($toast)
    }
    catch {}

    Add-Type -AssemblyName System.Windows.Forms
    $icon = switch ($Level) {
        'Warning' { [System.Windows.Forms.MessageBoxIcon]::Warning }
        'Error'   { [System.Windows.Forms.MessageBoxIcon]::Error }
        default   { [System.Windows.Forms.MessageBoxIcon]::Information }
    }
    [void][System.Windows.Forms.MessageBox]::Show($Message, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, $icon)
}

Write-Log "Worker started. PID=$PID InstallDir='$InstallDir'"

try {
    $deadline = (Get-Date).AddSeconds(25)
    $forceAt  = (Get-Date).AddSeconds(3)
    while ((Get-Date) -lt $deadline) {
        $procs = Get-Process | Where-Object { $_.Path -and ($_.Path -like "$InstallDir*") }
        if (-not $procs) { break }
        Write-Log "Waiting for $($procs.Count) VS Code process(es) under '$InstallDir'..."
        if ((Get-Date) -ge $forceAt) {
            Write-Log "Forcing exit of remaining VS Code process(es)..."
            $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Milliseconds 400
    }
    Write-Log "All VS Code processes under '$InstallDir' exited."

    $extractedRoot = $TempExtract
    $subDirs = Get-ChildItem -Path $extractedRoot -Directory
    if ($subDirs.Count -eq 1 -and -not (Test-Path (Join-Path $extractedRoot 'Code - Insiders.exe'))) {
        $extractedRoot = $subDirs[0].FullName
    }

    # Remove all old install files/folders EXCEPT the portable data folder,
    # so stale versioned folders (hash-named, old resources, etc.) don't accumulate.
    Write-Log "Cleaning old install root '$InstallDir' (preserving data folder)..."
    Get-ChildItem -Path $InstallDir -Force | Where-Object { $_.Name -ne 'data' } | ForEach-Object {
        Remove-Item -Path $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log "  Removed: $($_.Name)"
    }
    Write-Log "Old install cleaned."

    Write-Log "Copying from '$extractedRoot' to '$InstallDir'..."
    Copy-Item -Path "$extractedRoot\*" -Destination $InstallDir -Recurse -Force -ErrorAction Stop
    Write-Log "Core files copied."

    if (Test-Path "$DataDirTemp\*") {
        Write-Log "Restoring portable data folder to '$DataDir'..."
        New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
        Copy-Item -Path "$DataDirTemp\*" -Destination $DataDir -Recurse -Force -ErrorAction Stop
        Write-Log "Portable data restored."
    }

    if ($CustomRg -and (Test-Path $CustomRg)) {
        $vsRg = Join-Path $InstallDir 'resources\app\node_modules\@vscode\ripgrep\bin\rg.exe'
        Write-Log "Copying custom rg.exe to '$vsRg'..."
        New-Item -ItemType Directory -Path (Split-Path $vsRg) -Force | Out-Null
        Copy-Item -Path $CustomRg -Destination $vsRg -Force -ErrorAction Stop
        Write-Log "Custom rg.exe copied."
    }

    Remove-Item -Path $ZipPath     -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $TempExtract -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $DataDirTemp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Log "Cleanup complete. Update succeeded."

    Notify-Done -Title 'VS Code Insiders Updated' -Message "Updated $InstallDir. Safe to open VS Code." -Level 'Info'
}
catch {
    Write-Log "ERROR: $($_.Exception.ToString())"
    Notify-Done -Title 'VS Code Update FAILED' -Message "Check $LogFile`n$($_.Exception.Message)" -Level 'Error'
}
'@

    $installScript | Set-Content -Path $scriptPath -Encoding UTF8

# ── 8. Launch detached via Win32_Process with SW_HIDE (0) ─────────
    $pwshExe = (Get-Command pwsh.exe -ErrorAction Stop).Source
    $cmdLine = "`"$pwshExe`" -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" " +
               "-InstallDir `"$cleanInstallRoot`" " +
               "-TempExtract `"$tempExtract`" " +
               "-ZipPath `"$zipPath`" " +
               "-DataDir `"$dataDir`" " +
               "-DataDirTemp `"$dataDirTemp`" " +
               "-LogFile `"$logFile`" " +
               "-CustomRg `"$cleanCustomRg`""

    $startupInfo = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{
        ShowWindow = [uint16]0
    }

    $procResult = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
        CommandLine                = $cmdLine
        CurrentDirectory           = $env:TEMP
        ProcessStartupInformation  = $startupInfo
    }
    
    Write-Host "  Win32_Process ReturnValue=$($procResult.ReturnValue), PID=$($procResult.ProcessId)" -ForegroundColor DarkGray
    if ($procResult.ReturnValue -ne 0) {
        Write-Host "✗ Failed to spawn detached updater (ReturnValue=$($procResult.ReturnValue))" -ForegroundColor Red
        return
    }

    Write-Host "✓ Detached updater started — closing VS Code now..." -ForegroundColor Green
    Start-Sleep -Milliseconds 600
    Get-Process | Where-Object {
        $_.Path -and ($_.Path -like "$cleanInstallRoot*")
    } | Stop-Process -Force -ErrorAction SilentlyContinue
}

Set-Alias -Name update-vscode -Value Update-VSCodeInsiders

# =====================================================
# Clean environment snapshot — taken AFTER all profile
# setup is complete (PATH, env vars, meson, everything)
# =====================================================
$script:_cleanEnvSnapshot = @{}
foreach ($entry in [System.Environment]::GetEnvironmentVariables().GetEnumerator()) {
    $script:_cleanEnvSnapshot[$entry.Key] = $entry.Value
}

# Set AFTER snapshot so use-none clears it cleanly
#$env:GIT_CONFIG_GLOBAL = "D:\Programs\msys64\home\juhi\.gitconfig"
#$env:GIT_CONFIG_GLOBAL = "D:\Programs\msys64\home\juhi\.gitconfig"
$env:GIT_CONFIG_GLOBAL = "C:\Users\juhi\.gitconfig"
$env:DELTA_FEATURES    = "side-by-side"

# =====================================================
# Reset-Toolchain (use-none) — defined here so snapshot
# is complete before the function is registered
# =====================================================
function Reset-Toolchain {
    Write-Host "`n==> Resetting to default (no toolchain active)..." -ForegroundColor Cyan

    Remove-ToolchainPaths

    # Remove any env var that didn't exist at profile load time
    foreach ($key in @([System.Environment]::GetEnvironmentVariables().Keys)) {
        if (-not $script:_cleanEnvSnapshot.ContainsKey($key)) {
            Remove-Item "Env:\$key" -ErrorAction SilentlyContinue
            Write-Host "  - Cleared: $key" -ForegroundColor DarkGray
        }
    }

    # Restore any env var that was modified after profile load
    foreach ($key in $script:_cleanEnvSnapshot.Keys) {
        $original = $script:_cleanEnvSnapshot[$key]
        $current  = [System.Environment]::GetEnvironmentVariable($key)
        if ($current -ne $original) {
            [System.Environment]::SetEnvironmentVariable($key, $original)
            Write-Host "  ~ Restored: $key" -ForegroundColor DarkGray
        }
    }

    Write-Host "✓ No toolchain active — restored to profile-load state" -ForegroundColor Green
}

Set-Alias -Name use-none -Value Reset-Toolchain

# Battery Limiter — detached, survives terminal restarts, no duplicates
if ($env:TERM_PROGRAM -eq 'vscode') {
    $alreadyRunning = Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" |
                      Where-Object { $_.CommandLine -like '*battery-limiter-new.ps1*' }
    if (-not $alreadyRunning) {
        Start-Process -FilePath "D:\Programs\Powershell\pwsh.exe" `
                      -ArgumentList "-NoProfile", "-WindowStyle", "Hidden", "-File", "D:\battery-limiter-new.ps1" `
                      -WindowStyle Hidden
    }
}

# Shell integration — dynamically finds correct script after every VS Code update
if ($env:TERM_PROGRAM -eq 'vscode') {
    $si = Get-ChildItem "$vsCodeRoot" -Recurse -Filter "shellIntegration.ps1" `
          -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
    if ($si) { . $si }
}

# Default working directory
if ($env:TERM_PROGRAM -eq 'vscode') {
    Set-Location D:\dev
}

# =====================================================
# Startup message (fast — no subprocess calls)
# =====================================================
Write-Host "PS Profile loaded. Run Show-ProfileInfo for tool versions." -ForegroundColor Cyan