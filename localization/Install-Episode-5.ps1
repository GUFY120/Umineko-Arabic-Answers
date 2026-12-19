param(
    [switch]$RestoreOriginal,
    [ValidateSet(5, 6, 7, 8)]
    [int]$Episode = 5
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$installed = Join-Path $root 'en.file'
$original = Join-Path $PSScriptRoot 'en.file.before-episode-5'
$stage = Join-Path $PSScriptRoot 'build\install-stage.file'
$previous = Join-Path $PSScriptRoot 'build\previous-en.file'
$candidate = Join-Path $PSScriptRoot 'build\en.answers-preview.file'
$report = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'reports\build.json') -Raw | ConvertFrom-Json
$knownPatchHashes = @(
    $report.candidateSha256
    'be5b60a4e218faec6ca3bcbd2fa069f92e78b9aef61edc64879ec1e048eec705'
    '88381c6ca878fe9058b46bce9eaca2b1d3055ba1da39979030318b568e4579ec'
    '305b7dfecfec3f1d5dfd3da2e8448b60cfeb70a82f6494ad99ddf193bc3b8281'
    'f465e2b25922c312e0f5e7e27e5a9c1501cfd991733ddbe6eb198aae2692bc58'
    '70d6098de6daab74f2a93dcde029afc1e8d5888ed4217e8ec43202cf7136f8ed'
    '94ee87771da25890cfec37f1566004269e8058a65b5c7608a260163106a64c03'
    '54ea55a79f264a9a19dbcb4583d0d63f17c663dcd34c090765bd89242ddd9d8f'
    '251d27a5ca1a6cda4d93ac8c00036cd333808057b0a67c2d278914c5ddb1ea36'
    '325a669ae8de939949dc38ebd538eb4eee73a0d8b8918802e2be0ac13c47542f'
    '2f4887e03ae3b3ad4f65fd2ca7e45859da9ba38bd294351e9bbe35735e264509'
)

$installedHash = (Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash
if ($RestoreOriginal) {
    if ($installedHash -eq $report.sourceSha256) { return }
    if ($installedHash -notin $knownPatchHashes) { throw 'The installed script does not match a known patch.' }
    if ((Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash -ne $report.sourceSha256) {
        throw 'The original script backup could not be verified.'
    }
    Copy-Item -LiteralPath $original -Destination $stage -Force
    [IO.File]::Replace($stage, $installed, $previous)
    return
}

if ($report.status -ne 'episode-5-text-complete' -or
    (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash -ne $report.candidateSha256) {
    throw 'The complete Episode 5 build could not be verified.'
}
if ($Episode -ge 6 -and
    ($report.roundTripVerified -ne $true -or $report.episode6Blocks -le 0 -or
     $report.translatedEpisode6Blocks -ne $report.episode6Blocks -or
     @($report.missingEpisode6Blocks).Count -ne 0)) {
    throw 'The complete Episode 6 build could not be verified.'
}
if (($Episode -ge 7 -or $report.translatedEpisode7Blocks -gt 0) -and
    ($report.roundTripVerified -ne $true -or $report.episode7Blocks -le 0 -or
     $report.translatedEpisode7Blocks -ne $report.episode7Blocks -or
     @($report.missingEpisode7Blocks).Count -ne 0)) {
    throw 'The complete Episode 7 build could not be verified.'
}
if (($Episode -eq 8 -or $report.translatedEpisode8Blocks -gt 0) -and
    ($report.roundTripVerified -ne $true -or $report.episode8Blocks -le 0 -or
     $report.translatedEpisode8Blocks -ne $report.episode8Blocks -or
     @($report.missingEpisode8Blocks).Count -ne 0)) {
    throw 'The complete Episode 8 build could not be verified.'
}
if (Test-Path -LiteralPath $original) {
    if ((Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash -ne $report.sourceSha256) {
        throw 'The original script backup could not be verified.'
    }
    if ($installedHash -eq $report.candidateSha256) { return }
    if ($installedHash -ne $report.sourceSha256 -and $installedHash -notin $knownPatchHashes) {
        throw 'The installed script differs from the expected source.'
    }
    $savePrevious = $previous
} else {
    if ($installedHash -ne $report.sourceSha256) { throw 'The installed script differs from the expected source.' }
    $savePrevious = $original
}
Copy-Item -LiteralPath $candidate -Destination $stage -Force
[IO.File]::Replace($stage, $installed, $savePrevious)

