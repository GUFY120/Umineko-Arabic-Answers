param(
    [Parameter(Position=0)][string]$GameDirectory,
    [ValidateSet('Install','Remove','Restore')][string]$Action='Install',
    [switch]$CheckOnly
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2.0
$manifest=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'compatibility.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$sourcePackage=Join-Path $PSScriptRoot 'localization'
function Hash([string]$File) { (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLowerInvariant() }
function Assert-Closed {
    if (@(Get-Process -ErrorAction SilentlyContinue | Where-Object {$_.ProcessName -match 'onscripter|umineko'}).Count -gt 0) {
        throw 'Close Umineko / ONScripter completely and try again.'
    }
}
function Assert-SameHash([string]$File,[string]$Expected) {
    if (!(Test-Path -LiteralPath $File -PathType Leaf) -or (Hash $File) -ne $Expected) {
        throw "Missing or incompatible file: $File"
    }
}
function Assert-PlainDirectory([string]$Directory) {
    if (Test-Path -LiteralPath $Directory) {
        $item=Get-Item -LiteralPath $Directory -Force
        if (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Refusing redirected or invalid directory: $Directory"
        }
    }
}
function Write-Json([string]$File,$Object) {
    [IO.File]::WriteAllText($File,($Object | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
}
function Replace-Script([string]$Candidate,[string]$Expected,[string]$Backup) {
    Assert-Closed
    Assert-SameHash $installed $currentHash
    Assert-SameHash $Candidate $Expected
    $temp=Join-Path $root ('um-answers-install-'+[Guid]::NewGuid().ToString('N')+'.tmp')
    Copy-Item -LiteralPath $Candidate -Destination $temp
    Assert-SameHash $temp $Expected
    try {
        [IO.File]::Replace($temp,$installed,$Backup)
        if ((Hash $installed) -ne $Expected) {
            $rollback=Join-Path $root ('um-answers-rollback-'+[Guid]::NewGuid().ToString('N')+'.tmp')
            Copy-Item -LiteralPath $Backup -Destination $rollback
            Assert-SameHash $rollback $currentHash
            [IO.File]::Replace($rollback,$installed,$null)
            throw 'Installed script verification failed. Previous script restored.'
        }
    } finally {
        if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp -Force }
    }
}
try {
    if (!$GameDirectory) {
        Write-Host 'Enter the game folder containing onscripter-ru.exe and en.file:'
        $GameDirectory=Read-Host 'Game folder'
    }
    $GameDirectory=$GameDirectory.Trim().Trim('"')
    if (!$GameDirectory -or !(Test-Path -LiteralPath $GameDirectory -PathType Container)) { throw 'Game folder not found.' }
    $root=(Resolve-Path -LiteralPath $GameDirectory).Path
    $installed=Join-Path $root 'en.file'
    $exe=Join-Path $root 'onscripter-ru.exe'
    if (!(Test-Path -LiteralPath $installed -PathType Leaf) -or !(Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw 'Select the actual ONScripter-RU game folder, not the downloaded ZIP folder.'
    }
    Assert-Closed
    $state=Join-Path $root 'um-arabic-answers'
    Assert-PlainDirectory $state
    $legacyStateOriginal=Join-Path $state 'questions-en.file'
    $legacyOriginal=Join-Path $root 'localization\en.file.before-episode-5'
    $backupDir=Join-Path $state 'originals'
    Assert-PlainDirectory $backupDir
    $currentHash=Hash $installed
    $referenceHash=$manifest.questionScriptSha256
    $prior=$null
    $priorDirectory=$null
    if (Test-Path -LiteralPath $state -PathType Container) {
        foreach($v in @(Get-ChildItem -LiteralPath $state -Directory -Filter 'v-*')) {
            if ($v.Name -notmatch '^v-[a-f0-9]{12}$' -or ($v.Attributes -band [IO.FileAttributes]::ReparsePoint)) {continue}
            $record=Join-Path $v.FullName 'install.json'
            if (!(Test-Path -LiteralPath $record -PathType Leaf)) {continue}
            try {
                $entry=Get-Content -LiteralPath $record -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($entry.sourceSha256 -match '^[a-f0-9]{64}$' -and $entry.sourceSha256 -ne $currentHash -and $entry.candidateSha256 -eq $currentHash) {
                    $prior=$entry; $priorDirectory=$v.FullName; break
                }
            } catch { continue }
        }
    }
    $legacy=$currentHash -in $manifest.legacyAnswerScriptSha256
    $baseHash=if($prior){$prior.sourceSha256}elseif($legacy){$referenceHash}else{$currentHash}
    $original=Join-Path $backupDir ($baseHash+'.file')
    $baseFile=$installed
    if($prior -or $legacy) {
        $baseFile=$null
        foreach($candidateBackup in @($original,$legacyStateOriginal,$legacyOriginal)){
            if((Test-Path -LiteralPath $candidateBackup -PathType Leaf) -and (Hash $candidateBackup) -eq $baseHash){
                $baseFile=$candidateBackup;break
            }
        }
        if(!$baseFile){throw 'Cannot locate the exact original Questions Arc backup. No files changed.'}
    }
    Assert-SameHash $baseFile $baseHash
    if ($Action -in @('Remove','Restore')) {
        if (!$prior -and !$legacy) { Write-Host 'No recognized Answers Arc installation is active; nothing changed.'; exit 0 }
        if ($CheckOnly) { Write-Host 'Removal compatibility check passed.'; exit 0 }
        [void][IO.Directory]::CreateDirectory($state)
        $rollbackBackup=Join-Path $state ('before-restore-'+[Guid]::NewGuid().ToString('N')+'.file')
        Replace-Script $baseFile $baseHash $rollbackBackup
        Write-Host 'SUCCESS: Answers Arc removed. Original pre-install script verified; save files and all original assets are unchanged.'
        exit 0
    }
    $node=(Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1)
    if (!$node) { throw 'Node.js 18 or later is required. Install it from https://nodejs.org/ and reopen the installer.' }
    $nodeVersion=& $node.Source --version
    if ($LASTEXITCODE -ne 0 -or $nodeVersion -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 18) { throw 'Node.js 18 or later is required.' }
    Write-Host 'Checking script structure and game compatibility...'
    $validation=& $node.Source (Join-Path $sourcePackage 'tools\compatibility.cjs') $baseFile
    if ($LASTEXITCODE -ne 0) { throw 'Unsupported script structure. No game files changed.' }
    $compatible=$validation | ConvertFrom-Json
    if ($compatible.sourceSha256 -ne $baseHash) {throw 'Source validation hash differs.'}
    Write-Host "Compatibility mode: $($compatible.mode)"
    $assetVariant=$false
    foreach($asset in $manifest.assets){
        $assetPath=Join-Path $root $asset.path
        if(!(Test-Path -LiteralPath $assetPath -PathType Leaf)){throw "Missing required file: $assetPath"}
        if((Hash $assetPath) -eq $asset.sha256){continue}
        if(!$asset.alternateReference){throw "Incompatible engine, font or Answers image: $assetPath"}
        # Some Questions translations repaint reference artwork. Only its
        # dimensions are needed; never overwrite it. Re-render instead of using
        # cached images produced from a different reference.
        $stream=[IO.File]::OpenRead($assetPath)
        try {
            $header=[byte[]]::new(24)
            if($stream.Read($header,0,24) -ne 24){throw "Invalid PNG: $assetPath"}
            if(([BitConverter]::ToString($header[0..7])) -ne '89-50-4E-47-0D-0A-1A-0A'){throw "Invalid PNG: $assetPath"}
            $width=[BitConverter]::ToUInt32([byte[]]@($header[19],$header[18],$header[17],$header[16]),0)
            $height=[BitConverter]::ToUInt32([byte[]]@($header[23],$header[22],$header[21],$header[20]),0)
            if($width -ne $asset.width -or $height -ne $asset.height){throw "Different reference image dimensions: $assetPath"}
        } finally {$stream.Dispose()}
        $assetVariant=$true
        Write-Host "Different compatible-sized Questions reference: $($asset.path)"
    }
    Add-Type -AssemblyName System.Drawing
    $fontFamilies=([Drawing.Text.InstalledFontCollection]::new()).Families
    if (!($fontFamilies | Where-Object Name -eq 'Arabic Typesetting')) { throw 'Required Windows font Arabic Typesetting is missing. Install/enable the font before running setup.' }
    if ($CheckOnly) { Write-Host 'Compatibility check passed. No game files changed.'; exit 0 }
    $packageFiles=@(Get-ChildItem -LiteralPath (Join-Path $sourcePackage 'tools') -File | Where-Object Extension -in @('.cjs','.cs','.ps1'))+
        @(Get-ChildItem -LiteralPath (Join-Path $sourcePackage 'translations') -File -Filter '*.json')+
        @(Get-ChildItem -LiteralPath $sourcePackage -File | Where-Object Name -match '^(artwork-text|portable-compatibility|ep0[5-8]-.+)\.json$')
    $packageHashInput=($packageFiles|Sort-Object FullName|ForEach-Object { $_.FullName.Substring($sourcePackage.Length+1).Replace('\','/')+':'+(Hash $_.FullName) }) -join "`n"
    $hashAlgorithm=[Security.Cryptography.SHA256]::Create()
    try { $packageHash=([BitConverter]::ToString($hashAlgorithm.ComputeHash([Text.Encoding]::UTF8.GetBytes($packageHashInput)))).Replace('-','').ToLowerInvariant() } finally { $hashAlgorithm.Dispose() }
    if ($prior -and !$assetVariant -and $prior.packageSha256 -eq $packageHash) {
        $intact=$true
        try {
            if (@($prior.artwork).Count -ne $manifest.expectedArtwork) { throw 'Artwork record count mismatch' }
            foreach($a in $prior.artwork) { Assert-SameHash (Join-Path $priorDirectory ('artwork\'+$a.file)) $a.sha256 }
        } catch { $intact=$false }
        if ($intact) { Write-Host 'This version is already installed and verified. No files changed.'; exit 0 }
        Write-Host 'Previous generated artwork is incomplete; building a new isolated version.'
    }
    $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))
    if ($drive.AvailableFreeSpace -lt 1GB) { throw 'At least 1 GB of free disk space is required for rebuilding the artwork.' }
    [void][IO.Directory]::CreateDirectory($state)
    [void][IO.Directory]::CreateDirectory($backupDir)
    if (Test-Path -LiteralPath $original) { Assert-SameHash $original $baseHash }
    if (!(Test-Path -LiteralPath $original)) {
        Copy-Item -LiteralPath $baseFile -Destination $original
        Assert-SameHash $original $baseHash
    }
    $id=[Guid]::NewGuid().ToString('N').Substring(0,12)
    $work=Join-Path $state ('work-'+$id)
    $version=Join-Path $state ('v-'+$id)
    $localization=Join-Path $work 'localization'
    foreach($d in @($localization,(Join-Path $localization 'tools'),(Join-Path $localization 'translations'))) {[void][IO.Directory]::CreateDirectory($d)}
    foreach($f in $packageFiles) {
        $relative=$f.FullName.Substring($sourcePackage.Length+1)
        Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $localization $relative)
    }
    Copy-Item -LiteralPath $original -Destination (Join-Path $localization 'en.file.before-episode-5')
    $previousRoot=$env:UMINEKO_GAME_ROOT
    $previousArt=$env:UMINEKO_ARTWORK_DIRECTORY
    try {
        $env:UMINEKO_GAME_ROOT=$root
        $env:UMINEKO_ARTWORK_DIRECTORY='um-arabic-answers/v-'+$id+'/artwork'
        Write-Host 'Extracting the compatible Questions Arc script...'
        & $node.Source (Join-Path $localization 'tools\prepare.cjs')
        if ($LASTEXITCODE -ne 0) { throw 'Extraction failed.' }
        # If a previous build already contains the exact final artwork, reuse
        # it only when every source input and all 191 generated images match.
        $cache=Join-Path $root 'localization\build\artwork'
        $reuse=!$assetVariant
        try {
            if (@($manifest.verifiedArtwork).Count -ne $manifest.expectedArtwork) {throw 'Cache record count differs'}
            foreach($a in $manifest.verifiedArtworkInputs){Assert-SameHash (Join-Path $localization $a.path) $a.sha256}
            foreach($a in $manifest.verifiedArtwork){Assert-SameHash (Join-Path $cache $a.file) $a.sha256}
        } catch {$reuse=$false}
        if ($reuse) {
            Write-Host 'Reusing the verified artwork from the previous localized build.'
            $artOut=Join-Path $localization 'build\artwork'
            [void][IO.Directory]::CreateDirectory($artOut)
            foreach($a in $manifest.verifiedArtwork){Copy-Item -LiteralPath (Join-Path $cache $a.file) -Destination (Join-Path $artOut $a.file);Assert-SameHash (Join-Path $artOut $a.file) $a.sha256}
        } else {
        Write-Host 'Rendering localized artwork. Credits can take several minutes; please wait...'
        # Separate worker processes release large credit-image allocations and
        # use the default Windows PowerShell on both Windows 10 and Windows 11.
        $cards=Get-Content -LiteralPath (Join-Path $localization 'artwork-text.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $childPowerShell=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $renderer=Join-Path $localization 'tools\render-artwork.ps1'
        $rolls=@($cards|Where-Object style -eq 'credits-roll')
        $regular=@($cards|Where-Object style -ne 'credits-roll')
        $groups=@()
        foreach($c in $rolls){$groups+=,@($c.alias)}
        for($j=0;$j -lt $regular.Count;$j+=20) {
            $last=[Math]::Min($j+19,$regular.Count-1)
            $groups+=,@($regular[$j..$last]|ForEach-Object {$_.alias})
        }
        $groupIndex=0
        foreach($group in $groups){
            $groupIndex++
            Write-Host "Artwork batch $groupIndex / $($groups.Count)"
            & $childPowerShell -NoProfile -ExecutionPolicy Bypass -File $renderer -AliasList ($group -join ',')
            if ($LASTEXITCODE -ne 0) { throw "Artwork batch $groupIndex failed." }
            foreach($a in $group){
                $file=Join-Path $localization ("build\artwork\"+$a+'.png')
                if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Item -LiteralPath $file).Length -lt 24) {
                    throw "Artwork output missing or incomplete: $a"
                }
            }
        }
        }
        Write-Host 'Building and verifying all four Answers Arc episodes...'
        & $node.Source (Join-Path $localization 'tools\build.cjs') | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Script build failed.' }
    } finally {
        $env:UMINEKO_GAME_ROOT=$previousRoot
        $env:UMINEKO_ARTWORK_DIRECTORY=$previousArt
    }
    $report=Get-Content -LiteralPath (Join-Path $localization 'reports\build.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if (!$report.roundTripVerified -or !$report.questionsStoryVerified -or $report.sourceSha256 -ne $baseHash -or $report.translatedBlocks -ne 34016 -or (($report.translatedArtwork + @($report.preservedSharedArtwork).Count) -ne $manifest.expectedArtwork)) { throw 'Build verification failed.' }
    if (@($report.preservedSharedArtwork).Count -gt 0) { Write-Host ('Shared Questions artwork preserved: '+@($report.preservedSharedArtwork).Count) }
    for($ep=5;$ep -le 8;$ep++){
        $blocks=$report.("episode${ep}Blocks")
        $missing=$report.("missingEpisode${ep}Blocks")
        if ($blocks -ne $manifest.expectedBlocks[$ep-5] -or @($missing).Count -ne 0) { throw "Incomplete Episode $ep." }
    }
    $candidate=Join-Path $localization 'build\en.answers-preview.file'
    Assert-SameHash $candidate $report.candidateSha256
    $artDir=Join-Path $localization 'build\artwork'
    $artFiles=@(Get-ChildItem -LiteralPath $artDir -File -Filter '*.png')
    if ($artFiles.Count -ne $manifest.expectedArtwork) { throw 'Artwork count mismatch.' }
    $artRecords=@($artFiles | ForEach-Object { [pscustomobject]@{file=$_.Name;sha256=(Hash $_.FullName)} })
    [void][IO.Directory]::CreateDirectory($version)
    Move-Item -LiteralPath $artDir -Destination (Join-Path $version 'artwork')
    foreach($a in $artRecords) { Assert-SameHash (Join-Path $version ('artwork\'+$a.file)) $a.sha256 }
    $candidateCopy=Join-Path $version 'en.answers-preview.file'
    Copy-Item -LiteralPath $candidate -Destination $candidateCopy
    Copy-Item -LiteralPath (Join-Path $localization 'reports\build.json') -Destination (Join-Path $version 'build-report.json')
    Write-Json (Join-Path $version 'install.json') ([pscustomobject]@{sourceSha256=$baseHash;candidateSha256=$report.candidateSha256;packageSha256=$packageHash;artwork=$artRecords})
    $previous=Join-Path $version 'previous-en.file'
    Replace-Script $candidateCopy $report.candidateSha256 $previous
    Write-Host 'SUCCESS: Episodes 5-8 installed. Questions Arc and save files retained.'
    Write-Host "Game folder: $root"
    Write-Host "Original Questions script backup: $original"
    Write-Host 'Use Remove-Answers.cmd to remove only the Answers Arc patch.'
    # Keep the isolated build workspace for diagnosis; it has no live game references.
    exit 0
} catch {
    Write-Host ('INSTALLATION STOPPED: '+$_.Exception.Message) -ForegroundColor Red
    Write-Host 'The installer never intentionally overwrites game files until all verification checks pass.'
    exit 1
}