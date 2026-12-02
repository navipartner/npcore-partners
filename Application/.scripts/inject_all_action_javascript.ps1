$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path ([System.IO.Path]::Combine($PSScriptRoot, "..", ".."))).Path
$scriptPath = [System.IO.Path]::Combine($repoRoot, "tools", "pos-actions", "minify-inject.mjs")

& node $scriptPath --write --all
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
