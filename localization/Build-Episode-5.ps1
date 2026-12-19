$ErrorActionPreference = 'Stop'
$node = (Get-Command node -CommandType Application -ErrorAction Stop).Source

& $node (Join-Path $PSScriptRoot 'tools\prepare.cjs')
if ($LASTEXITCODE -ne 0) { throw 'Could not read the installed game script.' }

& (Join-Path $PSScriptRoot 'tools\render-artwork.ps1')

& $node (Join-Path $PSScriptRoot 'tools\build.cjs')
if ($LASTEXITCODE -ne 0) { throw 'The Arabic script did not pass verification.' }
