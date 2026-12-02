param (
    [Parameter(Mandatory = $true)]
    [String] $AlFileName
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path -LiteralPath ([System.IO.Path]::Combine($PSScriptRoot, "..", ".."))).Path
$scriptPath = [System.IO.Path]::Combine($repoRoot, "tools", "pos-actions", "minify-inject.mjs")
$resolvedAl = (Resolve-Path -LiteralPath $AlFileName).Path

& node $scriptPath --write --file $resolvedAl
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
