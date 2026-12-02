param (
    [Parameter(Mandatory = $true)]
    [string] $BaseFolder,
    [Parameter(Mandatory = $true)]
    [String] $JsFileName
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path -LiteralPath ([System.IO.Path]::Combine($PSScriptRoot, "..", ".."))).Path
$scriptPath = [System.IO.Path]::Combine($repoRoot, "tools", "pos-actions", "minify-inject.mjs")
$resolvedJs = (Resolve-Path -LiteralPath (Join-Path $BaseFolder $JsFileName)).Path

& node $scriptPath --write --js $resolvedJs
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
