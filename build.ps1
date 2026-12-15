# Builds aqua_wellplay into a distribution folder (the aqua package, or any folder):
#   <Output>/aqua_wellplay(.exe)        the server, a standalone executable of this machine's target
#   <Output>/wellplay/site/             the frontend, exported for the web
#   <Output>/wellplay/kernel/           the display module every cell program starts with
#   <Output>/wellplay/examples/         the example gallery (File › Examples)
#   ./build.ps1 -Aqua path/to/aqua -Output path/to/folder
# AquariusLangTW's scripts/publish-cli.ps1 runs it with the freshly published aqua. The libraries (submodules) build from
# a Bottle cache of their own (in the output's temporary folder), so they never meet other copies of the same versions.
param([string]$Aqua = 'aqua', [Parameter(Mandatory = $true)][string]$Output)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -eq 'Desktop') { $IsWindows = $true }
$root = $PSScriptRoot
# The libraries are submodules (libraries/README.md): fetch them when a clone has not.
foreach ($library in @('Aqua_Embedded_LSP_Editor', 'Aqua_JSON-RPC')) {
    if (-not (Test-Path -LiteralPath (Join-Path $root "libraries/$library/aqua.toml"))) {
        & git -C $root submodule update --init --recursive
        if ($LASTEXITCODE -ne 0) { throw 'Fetching the library submodules failed (git submodule update --init --recursive).' }
        break
    }
}
$aquaPath = (Get-Command $Aqua -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$Output = [IO.Path]::GetFullPath($Output)
$work = Join-Path ([IO.Path]::GetTempPath()) "aqua-wellplay-build-$([Guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $work | Out-Null
$savedBottles = $env:AQUA_BOTTLE_HOME
$env:AQUA_BOTTLE_HOME = Join-Path $work 'bottles'
function Invoke-Aqua([string[]]$Arguments) {
    & $aquaPath @Arguments
    if ($LASTEXITCODE -ne 0) { throw "aqua $($Arguments -join ' ') failed (exit $LASTEXITCODE)." }
}
try {
    # Locks are machine-specific (the Bottle cache holds the sources); build from the sources every time. Only this
    # repository's own locks: the library submodules keep theirs.
    $locks = @((Join-Path $root 'aqua.lock.json'), (Join-Path $root 'frontend/aqua.lock.json'))
    $locks | Where-Object { Test-Path -LiteralPath $_ } | Remove-Item -Force
    $wellplay = Join-Path $Output 'wellplay'
    if (Test-Path -LiteralPath $wellplay) { Remove-Item -LiteralPath $wellplay -Recurse -Force }
    New-Item -ItemType Directory -Path $wellplay | Out-Null

    Write-Host 'aqua_wellplay: frontend (web)'
    Invoke-Aqua @('build', (Join-Path $root 'frontend'), '--target', 'web', '-o', (Join-Path $wellplay 'site'))
    Copy-Item -LiteralPath (Join-Path $root 'kernel') -Destination (Join-Path $wellplay 'kernel') -Recurse
    Copy-Item -LiteralPath (Join-Path $root 'examples') -Destination (Join-Path $wellplay 'examples') -Recurse

    Write-Host 'aqua_wellplay: server (standalone executable)'
    $target = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'macos' } else { 'linux' }
    # macOS executables are signed .app bundles; aqua finds aqua_wellplay.app/Contents/MacOS/aqua_wellplay beside it.
    $name = if ($IsWindows) { 'aqua_wellplay.exe' } elseif ($IsMacOS) { 'aqua_wellplay.app' } else { 'aqua_wellplay' }
    # The export puts the runtime's optional DLLs beside the executable; the server needs none of them, so only the
    # executable (on macOS the bundle, whose launcher is signed with them) joins the package.
    $staging = Join-Path $work 'server'
    Invoke-Aqua @('build', $root, '--target', $target, '-o', (Join-Path $staging $name))
    $destination = Join-Path $Output $name
    if (Test-Path -LiteralPath $destination) { Remove-Item -LiteralPath $destination -Recurse -Force }
    Copy-Item -LiteralPath (Join-Path $staging $name) -Destination $destination -Recurse -Force
    Write-Host "aqua_wellplay: $(Join-Path $Output $name)"
} finally {
    $env:AQUA_BOTTLE_HOME = $savedBottles
    $locks | Where-Object { Test-Path -LiteralPath $_ } | Remove-Item -Force
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
