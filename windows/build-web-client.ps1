[CmdletBinding()]
param()

# 构建 Web Gateway 浏览器客户端（web/dist），供 MeshDrop.csproj 打包到 Assets\web-fallback。
# 与 macOS 的 scripts/build-web-gateway.sh 对齐；未安装 Node.js 时保留内置配对页并给出提示。
$ErrorActionPreference = 'Stop'
$web = Join-Path $PSScriptRoot '..\web'
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Write-Warning 'Node.js/npm not found: Web Gateway will serve the built-in pairing page only.'
    return
}
if (-not (Test-Path (Join-Path $web 'node_modules'))) {
    & npm ci --prefix $web --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) { throw "npm ci failed ($LASTEXITCODE)." }
}
& npm run build --prefix $web
if ($LASTEXITCODE -ne 0) { throw "Web client build failed ($LASTEXITCODE)." }
