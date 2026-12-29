[CmdletBinding()]
param(
    [ValidateSet('x64', 'ARM64', 'x86')]
    [string]$Architecture = 'x64',
    [switch]$RegenerateAssets
)

$ErrorActionPreference = 'Stop'
if ($RegenerateAssets) {
    & (Join-Path $PSScriptRoot 'generate-app-icon.ps1')
    & (Join-Path $PSScriptRoot 'generate-store-assets.ps1')
}
& (Join-Path $PSScriptRoot 'build-web-client.ps1')
$rid = 'win-' + $Architecture.ToLowerInvariant()
$project = Join-Path $PSScriptRoot 'MeshDrop\MeshDrop.csproj'
$extra = @()
if ($Architecture -eq 'ARM64') {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $sodiumDir = Join-Path $PSScriptRoot 'artifacts\sodium-arm64'
    $sodiumDll = Join-Path $sodiumDir 'libsodium.dll'
    $sodiumLic = Join-Path $sodiumDir 'libsodium-LICENSE.txt'
    if (-not (Test-Path $sodiumDll) -or -not (Test-Path $sodiumLic)) {
        New-Item -ItemType Directory -Force $sodiumDir | Out-Null
        $nupkg = Join-Path $sodiumDir 'libsodium.1.0.19.2.nupkg'
        if (-not (Test-Path $nupkg)) {
            Invoke-WebRequest -Uri 'https://api.nuget.org/v3-flatcontainer/libsodium/1.0.19.2/libsodium.1.0.19.2.nupkg' -OutFile $nupkg
        }
        $archive = [IO.Compression.ZipFile]::OpenRead($nupkg)
        try {
            $dllEntry = $archive.Entries | Where-Object { $_.FullName -ieq 'runtimes/win-arm64/native/libsodium.dll' } | Select-Object -First 1
            $licEntry = $archive.Entries | Where-Object { $_.FullName -ieq 'LICENSE' } | Select-Object -First 1
            if (-not $dllEntry -or -not $licEntry) { throw 'libsodium 1.0.19.2 package missing win-arm64 runtime or LICENSE.' }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($dllEntry, $sodiumDll, $true)
            [IO.Compression.ZipFileExtensions]::ExtractToFile($licEntry, $sodiumLic, $true)
        } finally {
            $archive.Dispose()
        }
    }
    $targets = Resolve-Path (Join-Path $PSScriptRoot '..\scripts\windows-arm64-runtime.targets')
    $resolvedSodium = (Resolve-Path $sodiumDir).Path
    $extra = @(
        "-p:CustomAfterMicrosoftCommonTargets=$targets",
        "-p:MeshDropSodiumDir=$resolvedSodium"
    )
}
& dotnet build $project -c Release --nologo -v:minimal `
    "-p:Platform=$Architecture" -r $rid -p:StorePackage=true `
    -p:UapAppxPackageBuildMode=SideloadOnly -p:AppxSymbolPackageEnabled=false @extra
if ($LASTEXITCODE -ne 0) { throw "Store package build failed ($LASTEXITCODE)." }

Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'artifacts\store') -Recurse -File |
    Where-Object Extension -in '.msixupload', '.appxupload', '.msix', '.appx' |
    Select-Object FullName, Length
