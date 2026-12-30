[CmdletBinding()]
param(
    [string]$SourceRoot = 'f:\git-sources\node-src',
    [string]$InstallRoot = 'D:\Programs\nodejs',
    [string]$ToolchainRoot = 'f:\git-sources\node-src\msvc',
    [string]$ClangRoot = 'D:\Programs\clang',
    [string]$OpenSSLRoot = 'D:\Programs\OpenSSL',
    [string]$SQLiteRoot = 'D:\Programs\sqlite',
    [string]$PythonRoot = 'D:\Programs\Python',
    [string]$CargoRoot = 'D:\Programs\cargo',
    [string]$RustupRoot = 'D:\Programs\rustup',
    [string]$NasmRoot = 'D:\Programs\nasm',
    [string]$DotnetRoot = 'D:\Programs\dotnet',
    [ValidateRange(1, 16)]
    [int]$Jobs = 4,
    [string]$ResumeBuildRoot,
    [switch]$SkipGitPull,
    [switch]$SkipInstall
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

foreach ($mapping in @(
    @{ Parameter = 'ToolchainRoot'; Profile = 'msvcRoot' },
    @{ Parameter = 'ClangRoot'; Profile = 'clangRoot' },
    @{ Parameter = 'OpenSSLRoot'; Profile = 'opensslRoot' },
    @{ Parameter = 'SQLiteRoot'; Profile = 'sqliteRoot' },
    @{ Parameter = 'PythonRoot'; Profile = 'pythonRoot' },
    @{ Parameter = 'CargoRoot'; Profile = 'cargoRoot' },
    @{ Parameter = 'RustupRoot'; Profile = 'rustRoot' },
    @{ Parameter = 'NasmRoot'; Profile = 'nasmRoot' }
)) {
    if (-not $PSBoundParameters.ContainsKey($mapping.Parameter)) {
        $profileValue = Get-Variable -Name $mapping.Profile -Scope Global -ValueOnly -ErrorAction SilentlyContinue
        if ($profileValue) {
            Set-Variable -Name $mapping.Parameter -Value ([string]$profileValue)
        }
    }
}
if (-not $PSBoundParameters.ContainsKey('InstallRoot')) {
    $profileInstallRoot = Get-Variable -Name 'nodejsRoot' -Scope Global -ValueOnly -ErrorAction SilentlyContinue
    if ($profileInstallRoot) {
        $InstallRoot = [string]$profileInstallRoot
    }
}

$SourceRoot = [IO.Path]::GetFullPath($SourceRoot)
$InstallRoot = [IO.Path]::GetFullPath($InstallRoot)
$ToolchainRoot = [IO.Path]::GetFullPath($ToolchainRoot)
$ClangRoot = [IO.Path]::GetFullPath($ClangRoot)
$OpenSSLRoot = [IO.Path]::GetFullPath($OpenSSLRoot)
$SQLiteRoot = [IO.Path]::GetFullPath($SQLiteRoot)

$pythonExe = Join-Path $PythonRoot 'python.exe'
$cargoExe = Join-Path $CargoRoot 'bin\cargo.exe'
$rustupExe = Join-Path $CargoRoot 'bin\rustup.exe'
$nasmExe = Join-Path $NasmRoot 'nasm.exe'
$dotnetExe = Join-Path $DotnetRoot 'dotnet.exe'
$buildRoot = Join-Path $SourceRoot 'out\Release'
$outputRoot = [IO.Path]::GetFullPath((Join-Path $SourceRoot 'out')).TrimEnd('\') + '\'
if ($ResumeBuildRoot) {
    $ResumeBuildRoot = [IO.Path]::GetFullPath($ResumeBuildRoot)
    if (-not $ResumeBuildRoot.StartsWith($outputRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw "ResumeBuildRoot must be inside $outputRoot."
    }
    if ($ResumeBuildRoot.TrimEnd('\').Equals($buildRoot.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'ResumeBuildRoot must be a preserved build directory, not out\Release itself.'
    }
    if (-not (Test-Path -LiteralPath $ResumeBuildRoot -PathType Container) -or
        -not (Test-Path -LiteralPath (Join-Path $ResumeBuildRoot 'obj') -PathType Container)) {
        throw "No preserved build output with an obj directory was found at $ResumeBuildRoot."
    }
}
$nodeExe = Join-Path $buildRoot 'node.exe'
$nodeGypPath = Join-Path $SourceRoot 'node.gyp'
[byte[]]$nodeGypOriginalBytes = $null
$nodeGypPatched = $false
$gypMsvsPath = Join-Path $SourceRoot 'tools\gyp\pylib\gyp\generator\msvs.py'
[byte[]]$gypMsvsOriginalBytes = $null
$gypMsvsPatched = $false
$shimRoot = Join-Path ([IO.Path]::GetTempPath()) ('node-portable-vs-' + [guid]::NewGuid().ToString('N'))
$vswhereShimDir = Join-Path $shimRoot 'Microsoft Visual Studio\Installer'
$pkgConfigDir = Join-Path $shimRoot 'pkgconfig'

$backupRoot = $null
$stageRoot = $null
$promoted = $false
$oldMoved = $false
$legacyBuildBackup = $null
$clangToolsetCreated = $false
$msbuildExeConfigWritten = $false
$cargoConfigDir = Join-Path $SourceRoot '.cargo'
$cargoConfigPath = Join-Path $cargoConfigDir 'config.toml'
$cargoConfigDirCreated = $false
$cargoConfigWritten = $false
$savedEnvironment = @{}
$environmentNames = @(
    'PATH', 'ProgramFiles(x86)', 'CARGO_HOME', 'CARGO_ENCODED_RUSTFLAGS',
    'RUSTUP_HOME', 'RUSTUP_TOOLCHAIN',
    'GIT_SSL_CAINFO', 'PKG_CONFIG', 'PKG_CONFIG_PATH',
    'DOTNET_ROOT', 'DOTNET_NOLOGO', 'DOTNET_CLI_TELEMETRY_OPTOUT',
    'DOTNET_SKIP_FIRST_TIME_EXPERIENCE', 'GYP_MSVS_VERSION',
    'GYP_MSVS_OVERRIDE_PATH', 'npm_config_msvs_version', 'MSBUILD',
    'VSCMD_ARG_HOST_ARCH', 'VSCMD_ARG_TGT_ARCH', 'VCToolsVersion', 'config_flags',
    'VCToolsInstallDir', 'VCINSTALLDIR', 'VSINSTALLDIR',
    'WindowsSDKVersion', 'WindowsSdkDir', 'WindowsSDKDir',
    'WindowsSdkBinPath', 'MSBuildExtensionsPath', 'MSBuildExtensionsPath32',
    'MSBuildSDKsPath', 'VCTargetsPath', 'INCLUDE', 'LIB',
    'VisualStudioVersion', 'VSCMD_VER', 'VS150COMNTOOLS', 'msbuild_args',
    'NODE_WINSDK_VERSION'
)
foreach ($name in $environmentNames) {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

function Assert-Path {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Required path not found: $Path"
    }
}

function Add-GypWindowsLibraryIfMissing {
    param(
        [Parameter(Mandatory)]
        [string]$Content,
        [Parameter(Mandatory)]
        [string]$TargetName,
        [Parameter(Mandatory)]
        [string]$TargetEndComment
    )

    $targetMarker = "'target_name': '$TargetName'"
    $targetStart = $Content.IndexOf($targetMarker, [StringComparison]::Ordinal)
    if ($targetStart -lt 0) {
        throw "Could not locate GYP target $TargetName."
    }

    $endMarker = "}, # $TargetEndComment"
    $targetEnd = $Content.IndexOf($endMarker, $targetStart, [StringComparison]::Ordinal)
    if ($targetEnd -lt 0) {
        throw "Could not locate the end of GYP target $TargetName."
    }
    $targetEnd += $endMarker.Length
    $targetBlock = $Content.Substring($targetStart, $targetEnd - $targetStart)

    $windowsConditionStart = $targetBlock.IndexOf("['OS==""win""', {", [StringComparison]::Ordinal)
    if ($windowsConditionStart -lt 0) {
        throw "Could not locate the Windows condition in GYP target $TargetName."
    }
    $windowsConditionEnd = $targetBlock.IndexOf('}],', $windowsConditionStart, [StringComparison]::Ordinal)
    if ($windowsConditionEnd -lt 0) {
        throw "Could not locate the end of the Windows condition in GYP target $TargetName."
    }
    $windowsConditionEnd += 3
    $windowsBlock = $targetBlock.Substring(
        $windowsConditionStart,
        $windowsConditionEnd - $windowsConditionStart
    )
    if ($windowsBlock -match "(?m)^\s*'crypt32\.lib',\s*$") {
        return $Content
    }

    $dbghelpLine = [regex]::Match($windowsBlock, "(?m)^(\s*)'Dbghelp\.lib',\s*$")
    if (-not $dbghelpLine.Success) {
        throw "Could not find the Windows library list in GYP target $TargetName."
    }

    $lineEnding = if ($Content.Contains("`r`n")) { "`r`n" } else { "`n" }
    $replacement = $dbghelpLine.Groups[1].Value + "'crypt32.lib'," +
        $lineEnding + $dbghelpLine.Value
    $patchedWindowsBlock = $windowsBlock.Remove($dbghelpLine.Index, $dbghelpLine.Length).Insert(
        $dbghelpLine.Index,
        $replacement
    )
    $patchedBlock = $targetBlock.Remove(
        $windowsConditionStart,
        $windowsBlock.Length
    ).Insert($windowsConditionStart, $patchedWindowsBlock)
    return $Content.Substring(0, $targetStart) + $patchedBlock +
        $Content.Substring($targetEnd)
}

function Invoke-Native {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory
    )

    Write-Host "`n> $FilePath $($Arguments -join ' ')" -ForegroundColor Cyan
    Push-Location $WorkingDirectory
    try {
        & $FilePath @Arguments
        $exitCode = $LASTEXITCODE
    }
    finally {
        Pop-Location
    }
    if ($exitCode -ne 0) {
        throw "Command failed with exit code ${exitCode}: $FilePath"
    }
}

function Copy-Directory {
    param(
        [string]$Source,
        [string]$Destination,
        [string[]]$ExcludeDirectories = @()
    )
    if (-not (Test-Path -LiteralPath $Source)) {
        return
    }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $arguments = @(
        $Source, $Destination, '/E', '/COPY:DAT', '/DCOPY:DAT', '/XJ',
        '/R:1', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NC', '/NS'
    )
    if ($ExcludeDirectories.Count -gt 0) {
        $arguments += '/XD'
        $arguments += $ExcludeDirectories
    }
    & robocopy @arguments
    if ($LASTEXITCODE -ge 8) {
        throw "robocopy failed with exit code $LASTEXITCODE copying $Source"
    }
}

function Test-NodeExecutable {
    param([string]$NodePath, [string]$WorkingDirectory)
    Invoke-Native $NodePath @('--version') $WorkingDirectory
    $smokeTest = 'const c=require("node:crypto"),z=require("node:zlib"),s=require("node:sqlite");const b=Buffer.from("node-build-ok");if(z.gunzipSync(z.gzipSync(b)).toString()!==b.toString())throw Error("zlib");const d=new s.DatabaseSync(":memory:");d.exec("CREATE TABLE t(v);INSERT INTO t VALUES(42)");if(d.prepare("SELECT v FROM t").get().v!==42)throw Error("sqlite");c.createHash("sha256").update(b).digest("hex");console.log(JSON.stringify({openssl:process.versions.openssl,zlib:process.versions.zlib,sqlite:process.versions.sqlite,crypto:true}));'
    Invoke-Native $NodePath @('-e', $smokeTest) $WorkingDirectory
}

Assert-Path $SourceRoot
Assert-Path (Join-Path $SourceRoot '.git')
Assert-Path (Join-Path $SourceRoot 'configure.py')
Assert-Path (Join-Path $SourceRoot 'vcbuild.bat')
Assert-Path $ToolchainRoot
Assert-Path $ClangRoot
Assert-Path $pythonExe
Assert-Path $cargoExe
Assert-Path $rustupExe
Assert-Path $nasmExe
Assert-Path $dotnetExe
Assert-Path $InstallRoot

$gitCaBundle = & $pythonExe -c 'import certifi; print(certifi.where())'
if ($LASTEXITCODE -ne 0) {
    throw 'Could not locate the Git CA bundle through Python certifi.'
}
$gitCaBundle = [string]($gitCaBundle | Select-Object -First 1)
if (-not $gitCaBundle) {
    throw 'Python certifi returned an empty Git CA bundle path.'
}
$gitCaBundle = $gitCaBundle.Trim()
Assert-Path $gitCaBundle
$env:GIT_SSL_CAINFO = $gitCaBundle

if ($SkipGitPull) {
    Write-Host 'Skipping Git pull; building the current source tree.' -ForegroundColor Yellow
} else {
    $gitCommand = Get-Command git -CommandType Application -ErrorAction Stop |
        Select-Object -First 1
    $trackedChanges = & $gitCommand.Source -C $SourceRoot status --porcelain --untracked-files=no
    if ($LASTEXITCODE -ne 0) {
        throw "Could not check Git status for $SourceRoot."
    }
    if ($trackedChanges) {
        throw "Refusing to pull because $SourceRoot has tracked local changes. Commit or stash them, then rerun."
    }
    Invoke-Native $gitCommand.Source @(
        '-C', $SourceRoot, 'pull', '--ff-only', 'origin', 'main'
    ) $SourceRoot
}

$msvcVersion = Get-ChildItem -LiteralPath (Join-Path $ToolchainRoot 'VC\Tools\MSVC') -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    Select-Object -First 1 -ExpandProperty Name
if (-not $msvcVersion) {
    throw "No MSVC toolset version was found below $ToolchainRoot."
}

$vsMajor = if (Test-Path -LiteralPath (Join-Path $ToolchainRoot 'MSBuild\Microsoft\VC\v180')) { 18 } else { 17 }
$vsSelector = if ($vsMajor -eq 18) { 'vs2026' } else { 'vs2022' }
$vsYear = if ($vsMajor -eq 18) { '2026' } else { '2022' }
$vsVersion = if ($vsMajor -eq 18) { '18.0' } else { '17.0' }
$vcTargetsVersion = "v$($vsMajor * 10)"
$vcTargets = Join-Path $ToolchainRoot "MSBuild\Microsoft\VC\$vcTargetsVersion"
$clangToolsetDir = Join-Path $vcTargets 'Platforms\x64\PlatformToolsets\ClangCL'
$clangToolsetProps = Join-Path $clangToolsetDir 'Toolset.props'
$clangToolsetTargets = Join-Path $clangToolsetDir 'Toolset.targets'
$msvcTools = Join-Path $ToolchainRoot "VC\Tools\MSVC\$msvcVersion"
$msvcBin = Join-Path $msvcTools 'bin\Hostx64\x64'
$msbuildBin = Join-Path $ToolchainRoot 'MSBuild\Current\Bin'
$msbuildExe = Join-Path $msbuildBin 'MSBuild.exe'
$msbuildExeConfig = "$msbuildExe.config"
$msbuildExeConfigTemplate = "$msbuildExeConfig.template"
$msbuildExeConfigOriginalExists = Test-Path -LiteralPath $msbuildExeConfig
[byte[]]$msbuildExeConfigOriginalBytes = $null
if ($msbuildExeConfigOriginalExists) {
    $msbuildExeConfigOriginalBytes = [IO.File]::ReadAllBytes($msbuildExeConfig)
}

$kitCandidates = foreach ($kitMajor in @('11', '10')) {
    $candidateRoot = Join-Path $ToolchainRoot "Windows Kits\$kitMajor"
    $candidateSdk = Get-ChildItem -LiteralPath (Join-Path $candidateRoot 'bin') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
        Where-Object { -not $env:NODE_WINSDK_VERSION -or $_.Name -eq $env:NODE_WINSDK_VERSION } |
        Sort-Object { [version]$_.Name } -Descending |
        Select-Object -First 1
    if ($candidateSdk) {
        [pscustomobject]@{ Root = $candidateRoot; Version = $candidateSdk.Name }
    }
}
$selectedKits = $kitCandidates |
    Sort-Object { [version]$_.Version } -Descending |
    Select-Object -First 1
if (-not $selectedKits) {
    throw "No matching Windows SDK $env:NODE_WINSDK_VERSION was found below $ToolchainRoot\Windows Kits."
}
$kitsRoot = $selectedKits.Root
$sdkVersion = $selectedKits.Version
$kitBin = Join-Path $kitsRoot "bin\$sdkVersion\x64"
$kitInclude = Join-Path $kitsRoot "Include\$sdkVersion"
$kitLib = Join-Path $kitsRoot "Lib\$sdkVersion"
$msvcIncludePath = @(
    (Join-Path $msvcTools 'include')
    (Join-Path $kitInclude 'ucrt')
    (Join-Path $kitInclude 'shared')
    (Join-Path $kitInclude 'um')
    (Join-Path $kitInclude 'winrt')
    (Join-Path $kitInclude 'cppwinrt')
) -join ';'
$msvcLibraryPath = @(
    (Join-Path $msvcTools 'lib\x64')
    (Join-Path $kitLib 'ucrt\x64')
    (Join-Path $kitLib 'um\x64')
) -join ';'
$kitLibShortOutput = & $env:ComSpec /d /c "for %I in (`"$kitLib`") do @echo %~sI"
if ($LASTEXITCODE -ne 0 -or -not $kitLibShortOutput) {
    throw "Could not resolve a short path for the Windows SDK libraries at $kitLib."
}
$kitLibShort = ([string]($kitLibShortOutput | Select-Object -First 1)).Trim()
if ($kitLibShort -match '\s') {
    throw "The Windows SDK library path has no space-free short path: $kitLib"
}
$clangExe = Join-Path $ClangRoot 'bin\clang.exe'
$clangClExe = Join-Path $ClangRoot 'bin\clang-cl.exe'
$llvmReadObj = Join-Path $ClangRoot 'bin\llvm-readobj.exe'
$llvmRoot = Join-Path $ToolchainRoot 'VC\Tools\Llvm\x64'
$openSslInclude = Join-Path $OpenSSLRoot 'include'
$openSslLib = Join-Path $OpenSSLRoot 'lib'
$openSslVersionHeader = Join-Path $openSslInclude 'openssl\opensslv.h'
$sqliteHeader = Get-ChildItem -LiteralPath $SQLiteRoot -Filter 'sqlite3.h' -File -Recurse |
    Select-Object -First 1
if (-not $sqliteHeader) {
    throw "Could not find sqlite3.h below $SQLiteRoot."
}
$sqliteInclude = $sqliteHeader.DirectoryName
$sqliteLib = $SQLiteRoot
$opensslVersionText = Get-Content -LiteralPath $openSslVersionHeader -Raw
$opensslMajorMatch = [regex]::Match(
    $opensslVersionText,
    '(?m)^\s*#\s*define\s+OPENSSL_VERSION_MAJOR\s+(\d+)'
)
if (-not $opensslMajorMatch.Success) {
    throw "Could not determine the OpenSSL DLL version from $openSslVersionHeader."
}
$opensslMajor = $opensslMajorMatch.Groups[1].Value
$opensslVersionMatch = [regex]::Match(
    $opensslVersionText,
    '(?m)^\s*#\s*define\s+OPENSSL_FULL_VERSION_STR\s+"([^"]+)"'
)
if (-not $opensslVersionMatch.Success) {
    $opensslVersionMatch = [regex]::Match(
        $opensslVersionText,
        '(?m)^\s*#\s*define\s+OPENSSL_VERSION_STR\s+"([^"]+)"'
    )
    if (-not $opensslVersionMatch.Success) {
        throw "Could not determine the OpenSSL package version from $openSslVersionHeader."
    }

    $opensslPreReleaseMatch = [regex]::Match(
        $opensslVersionText,
        '(?m)^\s*#\s*define\s+OPENSSL_VERSION_PRE_RELEASE\s+"([^"]+)"'
    )
    $opensslBuildMetadataMatch = [regex]::Match(
        $opensslVersionText,
        '(?m)^\s*#\s*define\s+OPENSSL_VERSION_BUILD_METADATA\s+"([^"]+)"'
    )
    $opensslVersion = $opensslVersionMatch.Groups[1].Value
    if ($opensslPreReleaseMatch.Success) {
        $opensslVersion += $opensslPreReleaseMatch.Groups[1].Value
    }
    if ($opensslBuildMetadataMatch.Success) {
        $opensslVersion += $opensslBuildMetadataMatch.Groups[1].Value
    }
} else {
    $opensslVersion = $opensslVersionMatch.Groups[1].Value
}
$openSslDlls = @(
    (Join-Path $OpenSSLRoot "bin\libssl-$opensslMajor-x64.dll"),
    (Join-Path $OpenSSLRoot "bin\libcrypto-$opensslMajor-x64.dll")
)
$sqliteVersionText = Get-Content -LiteralPath $sqliteHeader.FullName -Raw
$sqliteVersionMatch = [regex]::Match(
    $sqliteVersionText,
    '(?m)^\s*#\s*define\s+SQLITE_VERSION\s+"([^"]+)"'
)
if (-not $sqliteVersionMatch.Success) {
    throw "Could not determine the SQLite package version from $($sqliteHeader.FullName)."
}
$sqliteVersion = $sqliteVersionMatch.Groups[1].Value
$sqliteDll = Join-Path $SQLiteRoot 'sqlite3.dll'

foreach ($path in @(
    (Join-Path $msvcBin 'cl.exe'),
    (Join-Path $msvcBin 'link.exe'),
    (Join-Path $kitBin 'rc.exe'),
    (Join-Path $kitInclude 'um\Windows.h'),
    (Join-Path $kitInclude 'shared\sdkddkver.h'),
    (Join-Path $kitInclude 'ucrt\stdio.h'),
    (Join-Path $kitLib 'um\x64\kernel32.lib'),
    (Join-Path $kitLib 'um\x64\gdi32.lib'),
    (Join-Path $kitLib 'ucrt\x64\ucrt.lib'),
    $msbuildExe,
    $msbuildExeConfigTemplate,
    (Join-Path $vcTargets 'Microsoft.Cpp.Default.props'),
    (Join-Path $vcTargets 'Microsoft.Cpp.targets'),
    $openSslVersionHeader,
    (Join-Path $openSslLib 'libssl.lib'),
    (Join-Path $openSslLib 'libcrypto.lib'),
    $sqliteHeader.FullName,
    (Join-Path $sqliteLib 'sqlite3.lib'),
    $sqliteDll,
    $openSslDlls[0],
    $openSslDlls[1],
    $clangExe,
    $clangClExe,
    $llvmReadObj
)) {
    Assert-Path $path
}

$nodeVersionHeader = Get-Content -LiteralPath (Join-Path $SourceRoot 'src\node_version.h') -Raw
$nodeMajorMatch = [regex]::Match($nodeVersionHeader, '(?m)^#define NODE_MAJOR_VERSION\s+(\d+)')
if (-not $nodeMajorMatch.Success) {
    throw "Could not determine the Node major version from src\node_version.h."
}
$nodeMajorVersion = [int]$nodeMajorMatch.Groups[1].Value
if ($nodeMajorVersion -ge 24) {
    Write-Host "Node $nodeMajorVersion requires clang-cl; vcbuild.bat will select it from the portable LLVM path." -ForegroundColor Yellow
}

if (Test-Path -LiteralPath $llvmRoot) {
    Assert-Path (Join-Path $llvmRoot 'bin\clang.exe')
    Assert-Path (Join-Path $llvmRoot 'bin\clang-cl.exe')
} else {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $llvmRoot) | Out-Null
    New-Item -ItemType Junction -Path $llvmRoot -Target $ClangRoot | Out-Null
}
Assert-Path (Join-Path $llvmRoot 'bin\lld-link.exe')
Assert-Path (Join-Path $llvmRoot 'bin\llvm-lib.exe')

$clangToolsetPropsExists = Test-Path -LiteralPath $clangToolsetProps
$clangToolsetTargetsExists = Test-Path -LiteralPath $clangToolsetTargets
if ($clangToolsetPropsExists -xor $clangToolsetTargetsExists) {
    throw "The ClangCL MSBuild toolset is incomplete under $clangToolsetDir."
}
$clangToolsetShimNeeded = -not ($clangToolsetPropsExists -and $clangToolsetTargetsExists)
$clangVersionOutput = & (Join-Path $llvmRoot 'bin\clang.exe') --version
$clangVersionExitCode = $LASTEXITCODE
if ($clangVersionExitCode -ne 0) {
    throw "Could not read the portable Clang version (exit code $clangVersionExitCode)."
}
$clangVersionMatch = [regex]::Match(
    ($clangVersionOutput -join "`n"),
    '(?m)^clang version\s+(\d+\.\d+\.\d+)'
)
if (-not $clangVersionMatch.Success) {
    throw 'Could not parse the portable Clang version.'
}
$clangVersion = $clangVersionMatch.Groups[1].Value
$clangToolPath = (Join-Path $llvmRoot 'bin').TrimEnd('\')

$vcvarsallPath = Join-Path $ToolchainRoot 'VC\Auxiliary\Build\vcvarsall.bat'
$vcvarsallDir = Split-Path -Parent $vcvarsallPath
$vcvarsallOriginalExists = Test-Path -LiteralPath $vcvarsallPath
[byte[]]$vcvarsallOriginalBytes = $null
if ($vcvarsallOriginalExists) {
    $vcvarsallOriginalBytes = [IO.File]::ReadAllBytes($vcvarsallPath)
}
$vsInstallDir = $ToolchainRoot.TrimEnd('\') + '\'
$vcInstallDir = Join-Path $ToolchainRoot 'VC\'
$toolsInstallDir = $msvcTools.TrimEnd('\') + '\'
$windowsSdkDir = $kitsRoot.TrimEnd('\') + '\'
$sdkVersionWithSlash = $sdkVersion + '\'
$windowsSdkBinPath = Join-Path $kitsRoot "bin\$sdkVersion\"
$msbuildExtensionsPath = Join-Path $ToolchainRoot 'MSBuild'
$dotnetSdk = Get-ChildItem -LiteralPath (Join-Path $DotnetRoot 'sdk') -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Name } -Descending |
    Select-Object -First 1
if (-not $dotnetSdk) {
    throw "No .NET SDK was found below $DotnetRoot\sdk."
}
$msbuildSdksPath = Join-Path $dotnetSdk.FullName 'Sdks'
Assert-Path (Join-Path $msbuildSdksPath 'Microsoft.NET.Sdk')

$vcvarsall = @"
@echo off
if /I "%~1"=="amd64" goto configure
if /I "%~1"=="amd64_x64" goto configure
if /I "%~1"=="x64" goto configure
echo Unsupported portable vcvarsall target: %~1 1>&2
exit /b 1
:configure
set "VSINSTALLDIR=$vsInstallDir"
set "VCINSTALLDIR=$vcInstallDir"
set "VCToolsVersion=$msvcVersion"
set "VCToolsInstallDir=$toolsInstallDir"
set "WindowsSDKVersion=$sdkVersionWithSlash"
set "WindowsSDKLibVersion=$sdkVersionWithSlash"
set "WindowsSdkVerBinPath=$windowsSdkBinPath"
set "WindowsSdkDir=$windowsSdkDir"
set "WindowsSDKDir=$windowsSdkDir"
set "WindowsSdkBinPath=$windowsSdkBinPath"
set "UniversalCRTSdkDir=$windowsSdkDir"
set "VCTargetsPath=$vcTargets\"
set "MSBuildExtensionsPath=$msbuildExtensionsPath"
set "MSBuildExtensionsPath32=$msbuildExtensionsPath"
set "MSBuildSDKsPath=$msbuildSdksPath"
set "VisualStudioVersion=$vsVersion"
set "VSCMD_VER=$vsVersion"
set "VSCMD_ARG_HOST_ARCH=amd64"
set "VSCMD_ARG_TGT_ARCH=x64"
set "VS150COMNTOOLS=$ToolchainRoot\Common7\Tools\"
set "INCLUDE=$msvcIncludePath"
set "LIB=$msvcLibraryPath"
set "PATH=$shimRoot;$msvcBin;$kitBin;$kitBin\ucrt;$ToolchainRoot\MSBuild\Current\Bin;$DotnetRoot;$ClangRoot\bin;$PythonRoot;$CargoRoot\bin;$NasmRoot;$OpenSSLRoot\bin;$SQLiteRoot;%PATH%"
exit /b 0
"@

$shimCreated = $false
$vcvarsallWritten = $false
try {
    $vswhereShimDir = Join-Path $shimRoot 'Microsoft Visual Studio\Installer'
    New-Item -ItemType Directory -Force -Path $vswhereShimDir | Out-Null
    $shimCreated = $true
    New-Item -ItemType Directory -Force -Path $pkgConfigDir | Out-Null

    $openSslPkgLib = $openSslLib.Replace('\', '/')
    $openSslPkgInclude = $openSslInclude.Replace('\', '/')
    $sqlitePkgLib = $sqliteLib.Replace('\', '/')
    $sqlitePkgInclude = $sqliteInclude.Replace('\', '/')
    $openSslPcText = @"
Name: openssl
Description: OpenSSL shared library
Version: $opensslVersion
Libs: -L$openSslPkgLib -lssl -lcrypto
Cflags: -I$openSslPkgInclude
"@
    $sqlitePcText = @"
Name: sqlite3
Description: SQLite shared library
Version: $sqliteVersion
Libs: -L$sqlitePkgLib -lsqlite3
Cflags: -I$sqlitePkgInclude
"@
    [IO.File]::WriteAllText(
        (Join-Path $pkgConfigDir 'openssl.pc'),
        $openSslPcText,
        [Text.UTF8Encoding]::new($false)
    )
    [IO.File]::WriteAllText(
        (Join-Path $pkgConfigDir 'sqlite3.pc'),
        $sqlitePcText,
        [Text.UTF8Encoding]::new($false)
    )
    $pkgConfigSearchPath = @($pkgConfigDir)
    if ($savedEnvironment['PKG_CONFIG_PATH']) {
        $pkgConfigSearchPath += $savedEnvironment['PKG_CONFIG_PATH']
    }
    $env:PKG_CONFIG_PATH = $pkgConfigSearchPath -join [IO.Path]::PathSeparator
    Write-Host "Using temporary pkg-config metadata at $pkgConfigDir for OpenSSL $opensslVersion and SQLite $sqliteVersion." `
        -ForegroundColor DarkGray

    if (-not $msbuildExeConfigOriginalExists) {
        $msbuildExeConfigWritten = $true
        Copy-Item -LiteralPath $msbuildExeConfigTemplate -Destination $msbuildExeConfig
    }
    New-Item -ItemType Directory -Force -Path $vcvarsallDir | Out-Null
    $vcvarsallWritten = $true
    [IO.File]::WriteAllText($vcvarsallPath, $vcvarsall, [Text.Encoding]::ASCII)
    if ($clangToolsetShimNeeded) {
        New-Item -ItemType Directory -Force -Path $clangToolsetDir | Out-Null
        $clangToolsetCreated = $true
        $clangToolsetPropsText = @'
<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <Import Project="$(VCTargetsPath)\Platforms\$(Platform)\PlatformToolsets\v145\Toolset.props" />
  <PropertyGroup>
    <VCToolsVersion Condition="'$(VCToolsVersion)' == ''">__MSVC_VERSION__</VCToolsVersion>
    <VCToolsInstallDir Condition="'$(VCToolsInstallDir)' == ''">__MSVC_TOOLS_DIR__</VCToolsInstallDir>
            <CLToolPath>$(VCInstallDir)Tools\Llvm\x64\bin\</CLToolPath>
            <CLToolExe>clang-cl.exe</CLToolExe>
  </PropertyGroup>
</Project>
'@
        $clangToolsetPropsText = $clangToolsetPropsText.Replace(
            '__MSVC_VERSION__',
            $msvcVersion
        )
        $clangToolsetPropsText = $clangToolsetPropsText.Replace(
            '__MSVC_TOOLS_DIR__',
            [Security.SecurityElement]::Escape($toolsInstallDir)
        )
        $clangToolsetTargetsText = @'
<Project xmlns="http://schemas.microsoft.com/developer/msbuild/2003">
  <Import Project="$(VCTargetsPath)\Platforms\$(Platform)\PlatformToolsets\v145\Toolset.targets" />
          <PropertyGroup>
            <CLToolPath>$(VCInstallDir)Tools\Llvm\x64\bin\</CLToolPath>
            <CLToolExe>clang-cl.exe</CLToolExe>
          </PropertyGroup>
</Project>
'@
        [IO.File]::WriteAllText(
            $clangToolsetProps,
            $clangToolsetPropsText,
            [Text.Encoding]::ASCII
        )
        [IO.File]::WriteAllText(
            $clangToolsetTargets,
            $clangToolsetTargetsText,
            [Text.Encoding]::ASCII
        )
    }
    $vswhereExe = Join-Path $vswhereShimDir 'vswhere.exe'
    $vswhereSource = Join-Path $shimRoot 'vswhere.c'
    $escapedToolchainRoot = $ToolchainRoot.Replace('\', '\\').Replace('"', '\"')
    $vswhereSourceText = @"
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
  for (int i = 1; i + 1 < argc; ++i) {
    if (strcmp(argv[i], "-property") == 0 &&
        strcmp(argv[i + 1], "installationPath") == 0) {
      puts("$escapedToolchainRoot");
      return 0;
    }
  }
  return 0;
}
"@
    [IO.File]::WriteAllText($vswhereSource, $vswhereSourceText, [Text.Encoding]::ASCII)
    $vswhereCompileRunner = Join-Path $shimRoot 'compile-vswhere.cmd'
    $vswhereCompileRunnerText = @"
@echo off
call "$vcvarsallPath" amd64
if errorlevel 1 exit /b 1
"$clangClExe" /nologo /MT /O2 /Fe:"$vswhereExe" "$vswhereSource" /link /SUBSYSTEM:CONSOLE
exit /b %errorlevel%
"@
    [IO.File]::WriteAllText(
        $vswhereCompileRunner,
        $vswhereCompileRunnerText,
        [Text.Encoding]::ASCII
    )
    $msbuildShim = @"
@echo off
"$msbuildExe" %*
exit /b %errorlevel%
"@
    [IO.File]::WriteAllText(
        (Join-Path $shimRoot 'msbuild.cmd'),
        $msbuildShim,
        [Text.Encoding]::ASCII
    )

    Set-Item -Path 'Env:ProgramFiles(x86)' -Value $shimRoot
    $env:PATH = @(
        $shimRoot, $vswhereShimDir, $msvcBin, $kitBin,
        (Join-Path $kitBin 'ucrt'), (Join-Path $ToolchainRoot 'MSBuild\Current\Bin'),
        $DotnetRoot, (Join-Path $ClangRoot 'bin'), $PythonRoot,
        (Join-Path $CargoRoot 'bin'), $NasmRoot,
        (Join-Path $OpenSSLRoot 'bin'), $SQLiteRoot, $env:PATH
    ) -join ';'
    $pkgConfigProbe = @'
import os
import shlex
import subprocess
import sys

command = shlex.split(os.environ.get("PKG_CONFIG", "pkg-config"))
try:
    for flag in ("--libs-only-l", "--cflags-only-I", "--libs-only-L", "--modversion"):
        result = subprocess.run(
            command + [flag, sys.argv[1]],
            capture_output=True,
            text=True,
        )
        if result.stderr:
            sys.stderr.write(result.stderr)
        if result.returncode:
            raise SystemExit(result.returncode)
        if result.stdout.strip():
            print(result.stdout.strip())
except FileNotFoundError:
    print("pkg-config command not found", file=sys.stderr)
    raise SystemExit(127)
'@
    if ($savedEnvironment['PKG_CONFIG']) {
        $pkgConfigCommands = @([string]$savedEnvironment['PKG_CONFIG'])
    } else {
        $whereExe = Join-Path $env:SystemRoot 'System32\where.exe'
        $pkgConfigCommands = @(
            & $whereExe 'pkg-config.exe' 2>$null |
                ForEach-Object { ([string]$_).Trim() } |
                Where-Object { $_ }
        )
        $pkgConfigCommands = @($pkgConfigCommands | Sort-Object {
            if ($_ -match '(?i)\\ucrt64\\bin\\pkg-config\.exe$') { 0 }
            elseif ($_ -match '(?i)\\mingw(?:32|64)\\bin\\pkg-config\.exe$') { 1 }
            elseif ($_ -match '(?i)\\usr\\bin\\pkg-config\.exe$') { 2 }
            else { 3 }
        })
    }

    if ($pkgConfigCommands.Count -eq 0) {
        Write-Host 'pkg-config is unavailable; configure will use explicit dependency paths.' `
            -ForegroundColor DarkGray
    } else {
        $pkgConfigPathForms = [System.Collections.Generic.List[string]]::new()
        [void]$pkgConfigPathForms.Add($pkgConfigDir.Replace('\', '/'))
        if ($pkgConfigDir -match '^[A-Za-z]:\\') {
            $msysPkgConfigPath = '/' + $pkgConfigDir.Substring(0, 1).ToLowerInvariant() +
                '/' + $pkgConfigDir.Substring(3).Replace('\', '/')
            [void]$pkgConfigPathForms.Add($msysPkgConfigPath)
        }

        $pkgConfigResolved = $false
        $pkgConfigFailures = [System.Collections.Generic.List[string]]::new()
        foreach ($pkgConfigCommand in $pkgConfigCommands) {
            if ($savedEnvironment['PKG_CONFIG']) {
                $env:PKG_CONFIG = $pkgConfigCommand
            } else {
                $env:PKG_CONFIG = '"' + $pkgConfigCommand.Replace('\', '/') + '"'
            }

            foreach ($pkgConfigPathForm in $pkgConfigPathForms) {
                $pkgConfigSearchPath = @($pkgConfigPathForm)
                if ($savedEnvironment['PKG_CONFIG_PATH']) {
                    $pkgConfigSearchPath += $savedEnvironment['PKG_CONFIG_PATH']
                }
                $env:PKG_CONFIG_PATH = $pkgConfigSearchPath -join [IO.Path]::PathSeparator
                $packageResults = [System.Collections.Generic.List[string]]::new()
                $packagesResolved = $true
                foreach ($packageName in @('openssl', 'sqlite3')) {
                    $pkgConfigResult = & $pythonExe -c $pkgConfigProbe $packageName 2>&1
                    $pkgConfigExitCode = $LASTEXITCODE
                    if ($pkgConfigExitCode -ne 0) {
                        $pkgConfigFailures.Add(
                            "command=$pkgConfigCommand; path=$pkgConfigPathForm; package=$packageName; " +
                            "exit=$pkgConfigExitCode; output=$($pkgConfigResult -join ' ')"
                        )
                        $packagesResolved = $false
                        break
                    }
                    $pkgConfigOutputText = ($pkgConfigResult -join ' ').Replace('\', '/').Replace('"', '')
                    if ($packageName -eq 'openssl') {
                        $expectedOptions = @(
                            "-I$openSslPkgInclude"
                            "-L$openSslPkgLib"
                            '-lssl'
                            '-lcrypto'
                            $opensslVersion
                        )
                    } else {
                        $expectedOptions = @(
                            "-I$sqlitePkgInclude"
                            "-L$sqlitePkgLib"
                            '-lsqlite3'
                            $sqliteVersion
                        )
                    }
                    $missingOption = $expectedOptions |
                        Where-Object { -not $pkgConfigOutputText.Contains($_) } |
                        Select-Object -First 1
                    if ($missingOption) {
                        $pkgConfigFailures.Add(
                            "command=$pkgConfigCommand; path=$pkgConfigPathForm; package=$packageName; " +
                            "missing expected metadata '$missingOption'; output=$pkgConfigOutputText"
                        )
                        $packagesResolved = $false
                        break
                    }
                    [void]$packageResults.Add("$packageName $pkgConfigOutputText")
                }
                if ($packagesResolved) {
                    $pkgConfigResolved = $true
                    Write-Host "Using pkg-config command '$env:PKG_CONFIG' with PKG_CONFIG_PATH='$env:PKG_CONFIG_PATH'." `
                        -ForegroundColor DarkGray
                    foreach ($packageResult in $packageResults) {
                        Write-Host "pkg-config resolved $packageResult." -ForegroundColor DarkGray
                    }
                    break
                }
            }
            if ($pkgConfigResolved) {
                break
            }
        }

        if (-not $pkgConfigResolved) {
            throw "No pkg-config command could resolve the temporary OpenSSL and SQLite metadata. $($pkgConfigFailures -join ' | ')"
        }
    }
    $env:CARGO_HOME = $CargoRoot
    $rustLinkerFlags = @(
        '-Clink-arg=/OPT:REF'
        '-Clink-arg=/OPT:ICF'
        "-Clink-arg=/LIBPATH:$msvcTools\lib\x64"
        "-Clink-arg=/LIBPATH:$kitLibShort\ucrt\x64"
        "-Clink-arg=/LIBPATH:$kitLibShort\um\x64"
    )
    $env:CARGO_ENCODED_RUSTFLAGS = $rustLinkerFlags -join [char]31
    $env:RUSTUP_HOME = $RustupRoot
    $env:RUSTUP_TOOLCHAIN = 'nightly-x86_64-pc-windows-msvc'
    $env:DOTNET_ROOT = $DotnetRoot
    $env:DOTNET_NOLOGO = '1'
    $env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
    $env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = '1'
    $env:MSBUILD = Join-Path $shimRoot 'msbuild.cmd'
    $env:GYP_MSVS_VERSION = $vsYear
    $env:GYP_MSVS_OVERRIDE_PATH = $ToolchainRoot
    $env:npm_config_msvs_version = $vsYear
    $env:msbuild_args = @(
        "/m:$Jobs"
        '/nodeReuse:false'
        '/p:WindowsSDKInstalled=true'
        '/p:WindowsSDK_Desktop_Support=true'
        "/p:WindowsTargetPlatformVersion=$sdkVersion"
        "/p:VCToolsVersion=$msvcVersion"
        "/p:IncludePath=`"$msvcIncludePath`""
        "/p:LibraryPath=`"$msvcLibraryPath`""
        "/p:ClangToolPath=`"$clangToolPath`""
        '/p:ClangToolExe=clang-cl.exe'
        "/p:ClangVersion=$clangVersion"
        "/p:LinkToolPath=`"$clangToolPath`""
        '/p:LinkToolExe=lld-link.exe'
        "/p:LIBToolPath=`"$clangToolPath`""
        '/p:LIBToolExe=llvm-lib.exe'
    ) -join ' '
    $env:config_flags = @(
        '--shared-openssl'
        "--shared-openssl-includes=`"$openSslInclude`""
        "--shared-openssl-libpath=`"$openSslLib`""
        '--shared-openssl-libname=libssl,libcrypto'
        '--shared-sqlite'
        "--shared-sqlite-includes=`"$sqliteInclude`""
        "--shared-sqlite-libpath=`"$sqliteLib`""
        '--shared-sqlite-libname=sqlite3'
    ) -join ' '

    if (Test-Path -LiteralPath $cargoConfigPath) {
        throw "Refusing to overwrite the existing Cargo config at $cargoConfigPath."
    }
    if (-not (Test-Path -LiteralPath $cargoConfigDir)) {
        New-Item -ItemType Directory -Force -Path $cargoConfigDir | Out-Null
        $cargoConfigDirCreated = $true
    }
    $cargoConfigText = @"
target-applies-to-host = false

[unstable]
host-config = true
target-applies-to-host = true

[host.x86_64-pc-windows-msvc]
linker = '$ClangRoot\bin\lld-link.exe'
rustflags = [
    '-Clink-arg=/OPT:REF',
    '-Clink-arg=/OPT:ICF',
    '-Clink-arg=/LIBPATH:$msvcTools\lib\x64',
    '-Clink-arg=/LIBPATH:$kitLibShort\ucrt\x64',
    '-Clink-arg=/LIBPATH:$kitLibShort\um\x64',
]
"@
    $cargoConfigWritten = $true
    [IO.File]::WriteAllText($cargoConfigPath, $cargoConfigText, [Text.Encoding]::ASCII)

    Invoke-Native $pythonExe @('--version') $SourceRoot
    Invoke-Native $cargoExe @('+nightly', '--version') $SourceRoot
    Invoke-Native $nasmExe @('-version') $SourceRoot
    Invoke-Native $msbuildExe @('-version', '-nologo') $SourceRoot
    Invoke-Native $env:ComSpec @(
        '/d', '/c', "`"$vswhereCompileRunner`""
    ) $SourceRoot

    $nodeGypText = [IO.File]::ReadAllText($nodeGypPath)
    $patchedNodeGypText = $nodeGypText
    $patchedTargets = [System.Collections.Generic.List[string]]::new()
    foreach ($target in @(
        @{ Name = '<(node_core_target_name)'; EndComment = 'node_core_target_name' }
        @{ Name = 'cctest'; EndComment = 'cctest' }
        @{ Name = 'embedtest'; EndComment = 'embedtest' }
        @{ Name = 'node_mksnapshot'; EndComment = 'node_mksnapshot' }
    )) {
        $updatedNodeGypText = Add-GypWindowsLibraryIfMissing `
            -Content $patchedNodeGypText `
            -TargetName $target.Name `
            -TargetEndComment $target.EndComment
        if ($updatedNodeGypText -cne $patchedNodeGypText) {
            [void]$patchedTargets.Add($target.Name)
        }
        $patchedNodeGypText = $updatedNodeGypText
    }
    if ($patchedTargets.Count -gt 0) {
        $nodeGypOriginalBytes = [IO.File]::ReadAllBytes($nodeGypPath)
        $nodeGypPatched = $true
        [IO.File]::WriteAllText(
            $nodeGypPath,
            $patchedNodeGypText,
            [Text.UTF8Encoding]::new($false)
        )
        Write-Host "Temporarily added crypt32.lib to GYP targets: $($patchedTargets -join ', ')" `
            -ForegroundColor DarkGray
    } else {
        Write-Host 'node.gyp already contains crypt32.lib for all required Windows targets.' `
            -ForegroundColor DarkGray
    }

    # Make gyp use the exact SDK folder name instead of the registry version.
    $gypText = [IO.File]::ReadAllText($gypMsvsPath)
    $gypAnchor = [regex]::Match(
        $gypText,
        'def _ConfigWindowsTargetPlatformVersion\(config_data, version\):\r?\n'
    )
    if (-not $gypAnchor.Success) {
        throw "Could not find the Windows SDK version function in $gypMsvsPath."
    }
    $gypNewline = if ($gypText.Contains("`r`n")) { "`r`n" } else { "`n" }
    $gypInsert = @(
        '    forced_sdk = os.environ.get("NODE_WINSDK_VERSION")'
        '    if forced_sdk:'
        '        return forced_sdk'
        ''
    ) -join $gypNewline
    $gypMsvsOriginalBytes = [IO.File]::ReadAllBytes($gypMsvsPath)
    $gypMsvsPatched = $true
    [IO.File]::WriteAllText(
        $gypMsvsPath,
        $gypText.Insert($gypAnchor.Index + $gypAnchor.Length, $gypInsert),
        [Text.UTF8Encoding]::new($false)
    )
    $env:NODE_WINSDK_VERSION = $sdkVersion
    Write-Host "Temporarily forcing gyp to use Windows SDK $sdkVersion." -ForegroundColor DarkGray

    if ($ResumeBuildRoot) {
        if (Test-Path -LiteralPath $buildRoot) {
            $legacyBuildBackup = "$buildRoot.ninja-backup-$(Get-Date -Format 'yyyyMMddHHmmss')"
            Move-Item -LiteralPath $buildRoot -Destination $legacyBuildBackup
            Write-Host "Preserved the previous output at $legacyBuildBackup" -ForegroundColor Yellow
        }
        Move-Item -LiteralPath $ResumeBuildRoot -Destination $buildRoot
        Write-Host "Resuming the preserved build from $ResumeBuildRoot" -ForegroundColor Green
    } elseif (Test-Path -LiteralPath (Join-Path $buildRoot 'build.ninja')) {
        $legacyBuildBackup = "$buildRoot.ninja-backup-$(Get-Date -Format 'yyyyMMddHHmmss')"
        Move-Item -LiteralPath $buildRoot -Destination $legacyBuildBackup
        Write-Host "Preserved the previous Ninja output at $legacyBuildBackup" -ForegroundColor Yellow
    }

    $buildRunner = Join-Path $shimRoot 'build-node.cmd'
    $buildRunnerText = @"
@echo off
cd /d "$SourceRoot"
if errorlevel 1 exit /b 1
call "$SourceRoot\vcbuild.bat" release $vsSelector
exit /b %errorlevel%
"@
    [IO.File]::WriteAllText($buildRunner, $buildRunnerText, [Text.Encoding]::ASCII)

    Write-Host "`nBuilding Node with vcbuild.bat using Visual Studio $vsMajor..." -ForegroundColor Green
    Write-Host "Using shared OpenSSL and SQLite from $OpenSSLRoot and $SQLiteRoot." -ForegroundColor DarkGray
    try {
        Invoke-Native $env:ComSpec @('/d', '/c', "`"$buildRunner`"") $SourceRoot
        Assert-Path $nodeExe
    }
    catch {
        if ($legacyBuildBackup -and (Test-Path -LiteralPath $legacyBuildBackup)) {
            if (Test-Path -LiteralPath $buildRoot) {
                $failedBuildRoot = "$buildRoot.failed-$(Get-Date -Format 'yyyyMMddHHmmss')"
                Move-Item -LiteralPath $buildRoot -Destination $failedBuildRoot
            }
            Move-Item -LiteralPath $legacyBuildBackup -Destination $buildRoot
            $legacyBuildBackup = $null
        }
        throw
    }
}
finally {
    if ($nodeGypPatched) {
        [IO.File]::WriteAllBytes($nodeGypPath, $nodeGypOriginalBytes)
    }
    if ($gypMsvsPatched) {
        [IO.File]::WriteAllBytes($gypMsvsPath, $gypMsvsOriginalBytes)
    }
    foreach ($name in $environmentNames) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
    if ($vcvarsallWritten) {
        if ($vcvarsallOriginalExists) {
            [IO.File]::WriteAllBytes($vcvarsallPath, $vcvarsallOriginalBytes)
        } else {
            Remove-Item -LiteralPath $vcvarsallPath -Force
        }
    }
    if ($msbuildExeConfigWritten) {
        if ($msbuildExeConfigOriginalExists) {
            [IO.File]::WriteAllBytes($msbuildExeConfig, $msbuildExeConfigOriginalBytes)
        } elseif (Test-Path -LiteralPath $msbuildExeConfig) {
            Remove-Item -LiteralPath $msbuildExeConfig -Force
        }
    }
    if ($cargoConfigWritten -and (Test-Path -LiteralPath $cargoConfigPath)) {
        Remove-Item -LiteralPath $cargoConfigPath -Force
    }
    if ($cargoConfigDirCreated -and (Test-Path -LiteralPath $cargoConfigDir)) {
        $remainingCargoConfigFiles = @(Get-ChildItem -LiteralPath $cargoConfigDir -Force)
        if ($remainingCargoConfigFiles.Count -eq 0) {
            Remove-Item -LiteralPath $cargoConfigDir -Force
        }
    }
    if ($clangToolsetCreated) {
        foreach ($path in @($clangToolsetProps, $clangToolsetTargets)) {
            if (Test-Path -LiteralPath $path) {
                Remove-Item -LiteralPath $path -Force
            }
        }
        if (Test-Path -LiteralPath $clangToolsetDir) {
            $remainingToolsetFiles = @(Get-ChildItem -LiteralPath $clangToolsetDir -Force)
            if ($remainingToolsetFiles.Count -eq 0) {
                Remove-Item -LiteralPath $clangToolsetDir -Force
            }
        }
    }
    if ($shimCreated -and (Test-Path -LiteralPath $shimRoot)) {
        Remove-Item -LiteralPath $shimRoot -Recurse -Force
    }
}

Assert-Path $nodeExe
$configPath = Join-Path $SourceRoot 'config.gypi'
Assert-Path $configPath
$configText = [IO.File]::ReadAllText($configPath)
foreach ($flag in @('node_shared_openssl', 'node_shared_sqlite')) {
    if ($configText -notmatch ('(?m)"' + [regex]::Escape($flag) + '"\s*:\s*"true"')) {
        throw "Node configuration did not enable $flag."
    }
}
$configuredLibraryPaths = @(
    $openSslInclude.Replace('\', '\\'),
    $openSslLib.Replace('\', '\\'),
    $sqliteInclude.Replace('\', '\\'),
    $sqliteLib.Replace('\', '\\')
)
foreach ($libraryPath in $configuredLibraryPaths) {
    if (-not $configText.Contains($libraryPath)) {
        throw "Node configuration does not reference the expected external library path: $libraryPath"
    }
}
$builtNodeDir = Split-Path -Parent $nodeExe
foreach ($dll in $openSslDlls + $sqliteDll) {
    Copy-Item -LiteralPath $dll -Destination $builtNodeDir -Force
}
$imports = (& $llvmReadObj '--coff-imports' $nodeExe) -join "`n"
if ($LASTEXITCODE -ne 0) {
    throw "Could not inspect shared-library imports in $nodeExe."
}
foreach ($dll in $openSslDlls + $sqliteDll) {
    $dllName = [IO.Path]::GetFileName($dll)
    if ($imports -notmatch ('(?im)^\s*Name:\s*' + [regex]::Escape($dllName) + '\s*$')) {
        throw "The built node.exe does not import the expected shared library $dllName."
    }
}
if ($SkipInstall) {
    Write-Host "`nBuild completed. Installation was skipped." -ForegroundColor Green
    return
}

Test-NodeExecutable $nodeExe $SourceRoot
Assert-Path (Join-Path $SourceRoot 'deps\npm\bin\npm-cli.js')

$installParent = Split-Path -Parent $InstallRoot
$stageName = 'nodejs-stage-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' +
    [guid]::NewGuid().ToString('N').Substring(0, 8)
$stageRoot = Join-Path $installParent $stageName
$stageNodeExe = Join-Path $stageRoot 'node.exe'
$runtimeFiles = @(
    @{ Source = $openSslDlls[0]; Name = [IO.Path]::GetFileName($openSslDlls[0]) },
    @{ Source = $openSslDlls[1]; Name = [IO.Path]::GetFileName($openSslDlls[1]) },
    @{ Source = $sqliteDll; Name = [IO.Path]::GetFileName($sqliteDll) }
)
$stageNodeModules = Join-Path $stageRoot 'node_modules'
$npmSource = Join-Path $SourceRoot 'deps\npm'
$npmStage = Join-Path $stageNodeModules 'npm'
Assert-Path $npmSource

try {
    New-Item -ItemType Directory -Force -Path $stageRoot | Out-Null
    Copy-Item -LiteralPath $nodeExe -Destination $stageNodeExe
    foreach ($manifest in @('node.exe.manifest', 'node.exe.assert.manifest', 'node.lib')) {
        $sourceFile = Join-Path $buildRoot $manifest
        if (Test-Path -LiteralPath $sourceFile) {
            Copy-Item -LiteralPath $sourceFile -Destination (Join-Path $stageRoot $manifest)
        }
    }
    foreach ($runtime in $runtimeFiles) {
        Copy-Item -LiteralPath $runtime.Source -Destination (Join-Path $stageRoot $runtime.Name)
    }
    foreach ($document in @('LICENSE', 'README.md', 'CHANGELOG.md')) {
        $documentPath = Join-Path $SourceRoot $document
        if (Test-Path -LiteralPath $documentPath) {
            Copy-Item -LiteralPath $documentPath -Destination (Join-Path $stageRoot $document)
        }
    }
    foreach ($extra in @('nodevars.bat', 'install_tools.bat')) {
        $extraPath = Join-Path $InstallRoot $extra
        if (Test-Path -LiteralPath $extraPath) {
            Copy-Item -LiteralPath $extraPath -Destination (Join-Path $stageRoot $extra)
        }
    }

    New-Item -ItemType Directory -Force -Path $stageNodeModules | Out-Null
    $existingNodeModules = Join-Path $InstallRoot 'node_modules'
    if (Test-Path -LiteralPath $existingNodeModules) {
        Copy-Directory $existingNodeModules $stageNodeModules @(
            (Join-Path $existingNodeModules 'npm')
        )
    }
    Copy-Directory $npmSource $npmStage
    foreach ($shim in @('npm', 'npm.cmd', 'npm.ps1', 'npx', 'npx.cmd', 'npx.ps1')) {
        Copy-Item -LiteralPath (Join-Path $npmSource "bin\$shim") -Destination (Join-Path $stageRoot $shim)
    }

    $savedPath = $env:PATH
    try {
        $env:PATH = @(
            $stageRoot, (Join-Path $OpenSSLRoot 'bin'), $SQLiteRoot,
            (Join-Path $env:SystemRoot 'System32'), $env:SystemRoot
        ) -join ';'
        Test-NodeExecutable $stageNodeExe $stageRoot
        Invoke-Native (Join-Path $stageRoot 'npm.cmd') @('--version') $stageRoot
        Invoke-Native (Join-Path $stageRoot 'npx.cmd') @('--version') $stageRoot
        if (Test-Path -LiteralPath (Join-Path $stageNodeModules 'pdf-lib')) {
            $pdfTest = 'if(!require("pdf-lib").PDFDocument)process.exit(1);console.log("pdf-lib OK");'
            Invoke-Native $stageNodeExe @('-e', $pdfTest) $stageRoot
        }
    }
    finally {
        $env:PATH = $savedPath
    }

    $runningInstalledNode = Get-CimInstance Win32_Process -Filter "Name='node.exe'" |
        Where-Object {
            $_.ExecutablePath -and
            $_.ExecutablePath.StartsWith($InstallRoot + '\', [StringComparison]::OrdinalIgnoreCase)
        }
    if ($runningInstalledNode) {
        throw "A node.exe process is running from $InstallRoot. Stop it and rerun before replacing the installation."
    }

    $backupName = 'nodejs-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    $backupRoot = Join-Path $installParent $backupName
    if (Test-Path -LiteralPath $backupRoot) {
        $backupRoot += '-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    }

    Move-Item -LiteralPath $InstallRoot -Destination $backupRoot
    $oldMoved = $true
    Move-Item -LiteralPath $stageRoot -Destination $InstallRoot
    $promoted = $true

    $savedPath = $env:PATH
    try {
        $env:PATH = @(
            $InstallRoot, (Join-Path $OpenSSLRoot 'bin'), $SQLiteRoot,
            (Join-Path $env:SystemRoot 'System32'), $env:SystemRoot
        ) -join ';'
        Test-NodeExecutable (Join-Path $InstallRoot 'node.exe') $InstallRoot
        Invoke-Native (Join-Path $InstallRoot 'npm.cmd') @('--version') $InstallRoot
        Invoke-Native (Join-Path $InstallRoot 'npx.cmd') @('--version') $InstallRoot
    }
    finally {
        $env:PATH = $savedPath
    }

    Write-Host "`nInstalled Node and shared DLLs at $InstallRoot" -ForegroundColor Green
    Write-Host "Previous installation preserved at $backupRoot" -ForegroundColor Green
}
catch {
    if ($promoted -and (Test-Path -LiteralPath $InstallRoot)) {
        Move-Item -LiteralPath $InstallRoot -Destination $stageRoot
        $promoted = $false
    }
    if ($oldMoved -and (Test-Path -LiteralPath $backupRoot)) {
        Move-Item -LiteralPath $backupRoot -Destination $InstallRoot
        $oldMoved = $false
    }
    throw
}
finally {
    if ($stageRoot -and (Test-Path -LiteralPath $stageRoot)) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force
    }
}