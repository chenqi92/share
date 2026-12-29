[CmdletBinding()]
param(
    [ValidateSet('x64', 'ARM64')][string]$Architecture,
    [Parameter(Mandatory = $true)][string]$Tag,
    [string]$SodiumSource
)
$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
$webDist = Join-Path $root 'web/dist'
$hasWebBundle = (Test-Path (Join-Path $webDist 'index.html')) -and (@(Get-ChildItem (Join-Path $webDist 'assets') -Filter '*.js' -ErrorAction SilentlyContinue).Count -gt 0)
if (-not $hasWebBundle) {
    & (Join-Path $root 'windows/build-web-client.ps1') -CleanInstall
    $hasWebBundle = (Test-Path (Join-Path $webDist 'index.html')) -and (@(Get-ChildItem (Join-Path $webDist 'assets') -Filter '*.js' -ErrorAction SilentlyContinue).Count -gt 0)
    if (-not $hasWebBundle) {
        throw 'Missing built Web Gateway client in web/dist; refusing to package fallback v0.1 page.'
    }
}
$project = Join-Path $root 'windows/MeshDrop/MeshDrop.csproj'
$rid = 'win-' + $Architecture.ToLowerInvariant()
$publish = Join-Path $root "windows/artifacts/portable/$rid"
$release = Join-Path $root 'release-assets'
$extra = @()
if ($Architecture -eq 'ARM64') {
    if (!(Test-Path "$SodiumSource/builds/msvc/vs2022/libsodium/libsodium.vcxproj")) { throw 'Missing pinned libsodium 1.0.19 source.' }
    $native = Join-Path $root 'windows/artifacts/sodium-arm64'
    New-Item -ItemType Directory -Force $native | Out-Null
    & msbuild "$SodiumSource/builds/msvc/vs2022/libsodium/libsodium.vcxproj" `
        -p:Configuration=ReleaseDLL -p:Platform=ARM64 "-p:OutDir=$native\" -v:minimal
    if ($LASTEXITCODE -ne 0) { throw 'libsodium ARM64 build failed.' }
    Copy-Item "$SodiumSource/LICENSE" "$native/libsodium-LICENSE.txt"
    $extra = @("-p:CustomAfterMicrosoftCommonTargets=$PSScriptRoot/windows-arm64-runtime.targets", "-p:MeshDropSodiumDir=$native")
}
& msbuild $project -restore -t:Publish -p:Configuration=Release "-p:Platform=$Architecture" `
    "-p:RuntimeIdentifier=$rid" -p:WindowsPackageType=None -p:SelfContained=true `
    -p:WindowsAppSDKSelfContained=true -p:PublishTrimmed=false "-p:PublishDir=$publish\" @extra -v:minimal
if ($LASTEXITCODE -ne 0) { throw 'Windows portable build failed.' }
& msbuild $project -restore -t:Build -p:Configuration=Release "-p:Platform=$Architecture" `
    "-p:RuntimeIdentifier=$rid" -p:StorePackage=true @extra -v:minimal
if ($LASTEXITCODE -ne 0) { throw 'Windows Store build failed.' }
$packages = @(Get-ChildItem windows/artifacts/store -Recurse -Filter '*.msix')
if ($packages.Count -ne 1) { throw 'Expected one Store package.' }

# SettingsViewModel displays the managed assembly version in both distributions.
$expected = [version]($Tag.Substring(1).Split('-')[0] + '.0')
function Test-MeshDropVersion([string]$AssemblyPath) {
    $actual = [Reflection.AssemblyName]::GetAssemblyName($AssemblyPath).Version
    if ($actual -ne $expected) {
        throw "Unexpected MeshDrop version in ${AssemblyPath}: $actual (expected $expected)"
    }
    Write-Host "Verified $AssemblyPath version $actual"
}
Test-MeshDropVersion (Join-Path $publish 'MeshDrop.dll')
$storeAssembly = Join-Path $root "windows/artifacts/$rid-store-MeshDrop.dll"
$archive = [IO.Compression.ZipFile]::OpenRead($packages[0].FullName)
try {
    $entry = $archive.GetEntry('MeshDrop.dll')
    if (!$entry) { throw 'Missing MeshDrop.dll in Store package.' }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $storeAssembly, $true)
    Test-MeshDropVersion $storeAssembly
} finally {
    $archive.Dispose()
}
New-Item -ItemType Directory -Force $release | Out-Null
Copy-Item $packages[0].FullName "$release/MeshDrop-$Tag-windows-$($Architecture.ToLowerInvariant())-store.msix"
$priTarget = Join-Path $publish 'resources.pri'
if (!(Test-Path $priTarget)) {
    $priCandidates = @(Get-ChildItem (Join-Path $root 'windows/MeshDrop') -Recurse -Include 'resources.pri', 'MeshDrop.pri' -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match ([regex]::Escape($Architecture)) -or $_.FullName -match ([regex]::Escape($rid)) } |
        Sort-Object LastWriteTimeUtc -Descending)
    if ($priCandidates.Count -gt 0) {
        Copy-Item $priCandidates[0].FullName $priTarget -Force
    } else {
        $msixExtract = Join-Path $root "windows/artifacts/msix-pri-$rid"
        Remove-Item -Recurse -Force $msixExtract -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Force $msixExtract | Out-Null
        $msixZip = Join-Path $msixExtract 'store.zip'
        Copy-Item $packages[0].FullName $msixZip
        Expand-Archive -Path $msixZip -DestinationPath $msixExtract -Force
        $extractedPri = Join-Path $msixExtract 'resources.pri'
        if (!(Test-Path $extractedPri)) {
            throw 'Missing resources.pri in both build outputs and Store MSIX.'
        }
        Copy-Item $extractedPri $priTarget -Force
        Remove-Item -Recurse -Force $msixExtract -ErrorAction SilentlyContinue
    }
}
Copy-Item (Join-Path $root 'LICENSE') $publish -Force
Compress-Archive -Path "$publish/*" -DestinationPath "$release/MeshDrop-$Tag-windows-$($Architecture.ToLowerInvariant()).zip" -Force
