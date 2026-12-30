
[CmdletBinding()]
param(
    [switch]$Apply
)

$ErrorActionPreference = 'Stop'

# Microsoft Visual Studio 18 Insiders Installer channel
$InstallerUrl = 'https://aka.ms/vs/18/insiders/installer'

# Permanent destination, independent of the MSVC toolset
$TargetDir = 'D:\Programs\vswhere'
$Target = Join-Path $TargetDir 'vswhere.exe'

# Portable 7-Zip
$SevenZip = 'D:\Programs\7-zip\7z.exe'

# Download and extraction workspace
$WorkDir = Join-Path $env:TEMP 'vswhere-insiders-update'

New-Item -ItemType Directory -Path $TargetDir -Force | Out-Null
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null

$Archive = Join-Path $WorkDir 'vs_installer.opc'
$ExtractDir = Join-Path $WorkDir 'extracted'
$Candidate = Join-Path $ExtractDir 'vswhere.exe'

try {
    if (-not (Test-Path $SevenZip)) {
        throw "7-Zip not found: $SevenZip"
    }

    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        throw 'curl.exe not found.'
    }

    Remove-Item $Archive, $ExtractDir -Recurse -Force `
        -ErrorAction SilentlyContinue

    New-Item -ItemType Directory -Path $ExtractDir -Force | Out-Null

    Write-Host "`nDownloading current Insiders Installer..."

    & curl.exe -fL --retry 3 --connect-timeout 30 --max-time 900 `
        --silent --show-error `
        $InstallerUrl -o $Archive

    if ($LASTEXITCODE -ne 0) {
        throw "Download failed. curl exit code: $LASTEXITCODE"
    }

    $archiveInfo = Get-Item $Archive

    Write-Host "Downloaded: $($archiveInfo.Length) bytes"

    Write-Host "`nTesting Installer archive..."

    & $SevenZip t $Archive

    if ($LASTEXITCODE -ne 0) {
        throw '7-Zip archive test failed.'
    }

    Write-Host "`nExtracting Contents\vswhere.exe..."

    & $SevenZip e $Archive 'Contents\vswhere.exe' `
        "-o$ExtractDir" -y

    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Candidate)) {
        throw 'Could not extract Contents\vswhere.exe.'
    }

    # Validate the executable's identity and signature.
    $version = (Get-Item $Candidate).VersionInfo

    if ($version.ProductName -ne 'Visual Studio Setup' -or
        $version.FileDescription -ne 'Visual Studio Locator') {
        throw 'Extracted executable does not identify as Visual Studio Locator.'
    }

    $signature = Get-AuthenticodeSignature $Candidate

    if ($signature.Status -ne 'Valid') {
        throw "Microsoft executable signature is not valid: $($signature.Status)"
    }

    if ($signature.SignerCertificate.Subject -notmatch 'Microsoft Corporation') {
        throw "Unexpected signer: $($signature.SignerCertificate.Subject)"
    }

    $newHash = (Get-FileHash $Candidate -Algorithm SHA256).Hash

    Write-Host "`n========== INSIDERS CANDIDATE =========="

    [PSCustomObject]@{
        FileVersion    = $version.FileVersion
        ProductVersion = $version.ProductVersion
        Length         = (Get-Item $Candidate).Length
        SHA256         = $newHash
        Signature      = $signature.Status
        Signer         = $signature.SignerCertificate.Subject
    } | Format-List

    # Inspect currently installed copy.
    $oldHash = $null

    if (Test-Path $Target) {
        $oldHash = (Get-FileHash $Target -Algorithm SHA256).Hash
        $oldVersion = (Get-Item $Target).VersionInfo

        Write-Host '========== CURRENT COPY =========='

        [PSCustomObject]@{
            FileVersion    = $oldVersion.FileVersion
            ProductVersion = $oldVersion.ProductVersion
            SHA256         = $oldHash
        } | Format-List
    }
    else {
        Write-Host "No existing executable at $Target"
    }

    if ($oldHash -eq $newHash) {
        Write-Host 'Already up to date. No replacement necessary.' `
            -ForegroundColor Green
        return
    }

    Write-Host 'A different executable is available.' `
        -ForegroundColor Yellow

    if (-not $Apply) {
        Write-Host "`nCHECK ONLY: Nothing has been changed."
        Write-Host 'To install this copy, run the script with -Apply.'
        return
    }

    # Stage the candidate in the destination directory.
    $Staged = Join-Path $TargetDir 'vswhere.exe.new'
    Copy-Item $Candidate $Staged -Force

    if (Test-Path $Target) {
        $Backup = Join-Path $TargetDir (
            'vswhere.exe.backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
        )

        # Atomic replacement, retaining the old executable as backup.
        [System.IO.File]::Replace($Staged, $Target, $Backup)

        Write-Host "`nPrevious executable backed up to:"
        Write-Host $Backup
    }
    else {
        Move-Item $Staged $Target
    }

    $installedHash = (Get-FileHash $Target -Algorithm SHA256).Hash

    if ($installedHash -ne $newHash) {
        throw 'Post-install SHA256 verification failed.'
    }

    Write-Host "`nSuccessfully updated vswhere.exe." `
        -ForegroundColor Green

    Get-Item $Target |
        Select-Object FullName, Length, LastWriteTime

    (Get-Item $Target).VersionInfo |
        Format-List FileVersion, ProductVersion

    Get-FileHash $Target -Algorithm SHA256
}
finally {
    Remove-Item $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
}
