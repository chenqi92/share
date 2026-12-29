[CmdletBinding()]
param(
    [switch]$CleanInstall
)

# 构建 Web Gateway 浏览器客户端（web/dist），供 MeshDrop.csproj 打包到 Assets\web-fallback。
# 与 macOS 的 scripts/build-web-gateway.sh 对齐；未安装 Node.js 时保留内置配对页并给出提示。
$ErrorActionPreference = 'Stop'
$web = Join-Path $PSScriptRoot '..\web'
$npmCmd = Get-Command npm.cmd -ErrorAction SilentlyContinue
if (-not $npmCmd) {
    $npmCmd = Get-Command npm -ErrorAction SilentlyContinue
}
if (-not $npmCmd) {
    Write-Warning 'Node.js/npm not found: Web Gateway will serve the built-in pairing page only.'
    return
}
$npmExe = $npmCmd.Source
if ($CleanInstall -or -not (Test-Path (Join-Path $web 'node_modules'))) {
    & $npmExe ci --prefix $web --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) { throw "npm ci failed ($LASTEXITCODE)." }
}
& $npmExe run build --prefix $web
if ($LASTEXITCODE -ne 0) { throw "Web client build failed ($LASTEXITCODE)." }
