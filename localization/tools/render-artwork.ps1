param([string[]]$Alias,[string]$AliasList)
if ($AliasList) { if ($Alias) { throw 'Specify Alias or AliasList, not both.' }; $Alias=$AliasList.Split(',') }

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$localization = Split-Path $PSScriptRoot -Parent
$root = if ($env:UMINEKO_GAME_ROOT) { [IO.Path]::GetFullPath($env:UMINEKO_GAME_ROOT) } else { Split-Path $localization -Parent }
$target = Join-Path $localization 'build\artwork'
[void][IO.Directory]::CreateDirectory($target)
$cards = Get-Content -LiteralPath (Join-Path $localization 'artwork-text.json') -Raw -Encoding utf8 | ConvertFrom-Json
if ($Alias) {
    $cards = @($cards | Where-Object { $_.alias -in $Alias })
    if ($cards.Count -ne $Alias.Count) { throw 'Requested artwork aliases could not all be found' }
}
$alibi = Get-Content -LiteralPath (Join-Path $localization 'ep05-alibi-text.json') -Raw -Encoding utf8 | ConvertFrom-Json
$credits = Get-Content -LiteralPath (Join-Path $localization 'ep05-credits.json') -Raw -Encoding utf8 | ConvertFrom-Json
$credits6 = Get-Content -LiteralPath (Join-Path $localization 'ep06-credits.json') -Raw -Encoding utf8 | ConvertFrom-Json
$credits7 = Get-Content -LiteralPath (Join-Path $localization 'ep07-credits.json') -Raw -Encoding utf8 | ConvertFrom-Json
$credits8 = Get-Content -LiteralPath (Join-Path $localization 'ep08-credits.json') -Raw -Encoding utf8 | ConvertFrom-Json
$alibiBackground = Join-Path $root 'backgrounds\different_space_p1b.png'

$fonts = [Drawing.Text.PrivateFontCollection]::new()
foreach ($name in @('font8.ttf', 'font6.otf')) {
    $fonts.AddFontFile((Join-Path $root "fonts\$name"))
}
$heading = $fonts.Families | Where-Object Name -eq 'Bahij Yakout'
$body = ([Drawing.Text.InstalledFontCollection]::new()).Families | Where-Object Name -eq 'Arabic Typesetting'
$japanese = $fonts.Families | Where-Object Name -eq 'Noto Sans Japanese Medium'
if (!$heading -or !$body -or !$japanese) { throw 'Required game fonts were not loaded' }

function Draw-Line($canvas, $value, $family, $size, $fontStyle, $ink, $layout, $rtl, $align) {
    if ([string]::IsNullOrEmpty($value)) { return }
    $format = [Drawing.StringFormat]::new()
    $format.Alignment = $align
    $format.LineAlignment = [Drawing.StringAlignment]::Center
    $format.FormatFlags = [Drawing.StringFormatFlags]::NoWrap -bor [Drawing.StringFormatFlags]::NoClip
    if ($rtl) { $format.FormatFlags = $format.FormatFlags -bor [Drawing.StringFormatFlags]::DirectionRightToLeft }
    try {
        do {
            $font = [Drawing.Font]::new($family, [single]$size, $fontStyle, [Drawing.GraphicsUnit]::Pixel)
            $measured = $canvas.MeasureString($value, $font)
            if ($measured.Width -le $layout.Width) { break }
            $font.Dispose()
            $size -= 1
        } while ($size -gt 8)
        if ($size -le 8) { throw "Text does not fit: $value" }
        try { $canvas.DrawString($value, $font, $ink, $layout, $format) }
        finally { $font.Dispose() }
    } finally { $format.Dispose() }
}

function Read-CreditPixels($image) {
    $dimensions = [Drawing.Rectangle]::new(0, 0, $image.Width, $image.Height)
    $pixels = $image.LockBits($dimensions, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $buffer = [byte[]]::new($pixels.Stride * $image.Height)
        [Runtime.InteropServices.Marshal]::Copy($pixels.Scan0, $buffer, 0, $buffer.Length)
        return @{ Bytes = $buffer; Stride = $pixels.Stride }
    } finally { $image.UnlockBits($pixels) }
}

function Restore-TextImage($sourcePath, $alternatePath, $region, $radius, $darkInk) {
    if (!('RestoreCreditsBackground' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'RestoreCreditsBackground.cs')
    }
    $source = [Drawing.Bitmap]::new((Join-Path $root $sourcePath))
    $alternate = [Drawing.Bitmap]::new((Join-Path $root $alternatePath))
    try {
        if ($source.Size -ne $alternate.Size) { throw 'Artwork reference size differs' }
        $pixels = Read-CreditPixels $source
        $reference = Read-CreditPixels $alternate
        [RestoreCreditsBackground]::RestoreTextRegion(
            $pixels.Bytes, $reference.Bytes, $source.Width, $source.Height, $pixels.Stride,
            $region[0], $region[1], $region[2], $region[3], $radius, $darkInk
        )
        $rect = [Drawing.Rectangle]::new(0,0,$source.Width,$source.Height)
        $bitmap = [Drawing.Bitmap]::new($source.Width,$source.Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $targetPixels = $bitmap.LockBits($rect,[Drawing.Imaging.ImageLockMode]::WriteOnly,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try { [Runtime.InteropServices.Marshal]::Copy($pixels.Bytes,0,$targetPixels.Scan0,$pixels.Bytes.Length) }
        finally { $bitmap.UnlockBits($targetPixels) }
        return $bitmap
    } finally {
        $source.Dispose()
        $alternate.Dispose()
    }
}

function Restore-Episode7CreditRoll($image, $english, $episode = 7) {
    $references = @(
        @{Path='graphics\locale\end_7a.png'; Offset=0}
        @{Path='graphics\locale_en\end_5a.png'; Offset=3948}
        @{Path='graphics\locale\end_4a.png'; Offset=11064}
    )
    if ($episode -eq 8) {
        $references = @(
            @{Path='graphics\locale\end_8b.png'; Offset=0}
            @{Path='graphics\locale\end_4a.png'; Offset=-6384; Scale=2}
            @{Path='graphics\locale_en\end_5a.png'; Offset=-13500; Scale=2}
            @{Path='graphics\locale_en\end_7a.png'; Offset=-17448; Scale=2}
        )
    }
    $opened = @()
    try {
        foreach ($reference in $references) {
            $alternate = [Drawing.Bitmap]::new((Join-Path $root $reference.Path))
            $opened += $alternate
            if ($alternate.Width -ne $image.Width -or $alternate.Height -lt $image.Height+$reference.Offset) {
                throw 'Episode 7 credit reference dimensions differ'
            }
        }
        $canvas = [Drawing.Graphics]::FromImage($image)
        try { $canvas.DrawImageUnscaled($english,0,0) } finally { $canvas.Dispose() }
        $fmt = [Drawing.Imaging.PixelFormat]::Format24bppRgb
        # Process strips with overlapping margins to avoid large per-pixel masks.
        $ranges = if ($episode -eq 8) { @(@(680,16490),@(16740,17050)) } else { @(@(1580,15270),@(15980,16660)) }
        $redStart = if ($episode -eq 8) { 16770 } else { 16080 }
        $redEnd = if ($episode -eq 8) { 16890 } else { 16220 }
        foreach ($range in $ranges) {
            for ($y=$range[0]; $y -lt $range[1]; $y+=768) {
                $end=[Math]::Min($range[1],$y+768)
                $top=[Math]::Max(0,$y-160)
                $bottom=[Math]::Min($image.Height,$end+160)
                $height=$bottom-$top
                $region=[Drawing.Rectangle]::new(0,$top,$image.Width,$height)
                $band=$english.Clone($region,$fmt)
                try { $original=Read-CreditPixels $band } finally { $band.Dispose() }
                $alternates=[byte[][]]::new($opened.Count)
                for ($i=0; $i -lt $opened.Count; $i++) {
                    $scale = if ($references[$i].Scale) { $references[$i].Scale } else { 1 }
                    if ($scale -eq 2) {
                        $wanted = $top*$scale+$references[$i].Offset
                        $start = [Math]::Max(0,$wanted)
                        $stop = [Math]::Min($opened[$i].Height,$wanted+$height*$scale)
                        if ($stop -le $start) {
                            $alternates[$i] = [byte[]]::new($height*$original.Stride)
                            [RestoreCreditsBackground]::FillBytes($alternates[$i],[byte]255)
                        } else {
                            $rect=[Drawing.Rectangle]::new(0,$start,$image.Width,$stop-$start)
                            $band=$opened[$i].Clone($rect,$fmt)
                            try {
                                $alternates[$i]=[RestoreCreditsBackground]::AlignRows((Read-CreditPixels $band).Bytes,$original.Stride,$height,$scale,$wanted-$start)
                            } finally { $band.Dispose() }
                        }
                    } else {
                        $rect=[Drawing.Rectangle]::new(0,$top+$references[$i].Offset,$image.Width,$height)
                        $band=$opened[$i].Clone($rect,$fmt)
                        try { $alternates[$i]=(Read-CreditPixels $band).Bytes } finally { $band.Dispose() }
                    }
                }
                $first=[Math]::Max(0,$range[0]-$top)
                $last=[Math]::Min($height,$range[1]-$top)
                [RestoreCreditsBackground]::Restore($original.Bytes,$alternates,[int[]]::new($opened.Count),$image.Width,$height,$original.Stride,$first,$last,$redStart-$top,$redEnd-$top,37)
                $rect=[Drawing.Rectangle]::new(0,$y,$image.Width,$end-$y)
                $pixels=$image.LockBits($rect,[Drawing.Imaging.ImageLockMode]::WriteOnly,$fmt)
                try {
                    if ($pixels.Stride -ne $original.Stride) { throw 'Unexpected credit stride' }
                    [Runtime.InteropServices.Marshal]::Copy($original.Bytes,($y-$top)*$original.Stride,$pixels.Scan0,($end-$y)*$original.Stride)
                } finally { $image.UnlockBits($pixels) }
                $alternates=$null
                $original=$null
                Write-Output "Episode $episode credit restoration rows $y - $end"
            }
        }
    } finally { foreach($alternate in $opened){ $alternate.Dispose() } }
}
function Restore-CreditRoll($image, $englishPath, $episode) {
    if (!('RestoreCreditsBackground' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'RestoreCreditsBackground.cs')
    }
    $english = [Drawing.Bitmap]::new($englishPath)
    try {
        if ($image.Size -ne $english.Size) { throw 'Credit roll source size differs' }
        if ($episode -in @(7,8)) {
            Restore-Episode7CreditRoll $image $english $episode
            return
        }
        $original = Read-CreditPixels $english
        # The roll paintings share the same artwork but have different lead-in space.
        $sources = @(
            @{Path="graphics\locale\end_${episode}a.png"; Offset=0}
            @{Path='graphics\locale\end_4a.png'; Offset=7116}
            @{Path='graphics\locale_en\end_7a.png'; Offset=-3948}
        )
        if ($episode -eq 7) {
            $sources = @(
                @{Path='graphics\locale\end_7a.png'; Offset=0}
                @{Path='graphics\locale_en\end_5a.png'; Offset=3948}
                @{Path='graphics\locale\end_4a.png'; Offset=11064}
            )
        } elseif ($episode -eq 6) {
            $sources += @{Path='graphics\locale_en\end_5a.png'; Offset=0}
        }
        $alternates = [byte[][]]::new($sources.Count)
        $offsets = [int[]]::new($sources.Count)
        for ($i = 0; $i -lt $sources.Count; $i++) {
            $alternate = [Drawing.Bitmap]::new((Join-Path $root $sources[$i].Path))
            try {
                if ($alternate.Width -ne $image.Width) { throw 'Credit roll source width differs' }
                $alternates[$i] = (Read-CreditPixels $alternate).Bytes
                if ($episode -eq 6 -and $i -gt 0) {
                    $alternates[$i] = [RestoreCreditsBackground]::AlignRows(
                        $alternates[$i], $original.Stride, $image.Height, 2, $sources[$i].Offset - 8160
                    )
                } else {
                    $offsets[$i] = $sources[$i].Offset
                }
            } finally { $alternate.Dispose() }
        }
        if ($episode -eq 7) {
            [RestoreCreditsBackground]::Restore($original.Bytes, $alternates, $offsets, $image.Width, $image.Height, $original.Stride, 1580, 15270, 16080, 16220, 37)
            [RestoreCreditsBackground]::Restore($original.Bytes, $alternates, $offsets, $image.Width, $image.Height, $original.Stride, 15980, 16660, 16080, 16220, 37)
        } elseif ($episode -eq 6) {
            [RestoreCreditsBackground]::Restore($original.Bytes, $alternates, $offsets, $image.Width, $image.Height, $original.Stride, 730, 13620, 14065, 14225, 36)
            [RestoreCreditsBackground]::Restore($original.Bytes, $alternates, $offsets, $image.Width, $image.Height, $original.Stride, 14035, 14400, 14065, 14225, 36)
        } else {
            [RestoreCreditsBackground]::Restore($original.Bytes, $alternates, $offsets, $image.Width, $image.Height, $original.Stride, 1400, 18760, 20010, 20265, 37)
            [RestoreCreditsBackground]::Restore($original.Bytes, $alternates, $offsets, $image.Width, $image.Height, $original.Stride, 19990, 20590, 20010, 20265, 37)
        }
        $rect = [Drawing.Rectangle]::new(0, 0, $image.Width, $image.Height)
        $pixels = $image.LockBits($rect, [Drawing.Imaging.ImageLockMode]::WriteOnly, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try { [Runtime.InteropServices.Marshal]::Copy($original.Bytes, 0, $pixels.Scan0, $original.Bytes.Length) }
        finally { $image.UnlockBits($pixels) }
    } finally {
        $english.Dispose()
    }
}


function Restore-QuizBackground($sourcePath) {
    if (!('RestoreCreditsBackground' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'RestoreCreditsBackground.cs')
    }
    $source = [Drawing.Bitmap]::new((Join-Path $root $sourcePath))
    $alternate = [Drawing.Bitmap]::new((Join-Path $root ($sourcePath -replace 'locale_en','locale')))
    try {
        if ($source.Size -ne $alternate.Size) { throw 'Quiz reference size differs' }
        $pixels = Read-CreditPixels $source
        $reference = Read-CreditPixels $alternate
        [RestoreCreditsBackground]::CleanQuiz($pixels.Bytes,$reference.Bytes,$source.Width,$source.Height,$pixels.Stride)
        if ($sourcePath -match 'mondai_8\.png$') {
            # The dark question mark is part of the illustrated clue, not a source-language label.
            $original = Read-CreditPixels $source
            for ($yy=385;$yy -lt 480;$yy++) {
                $offset = $yy*$pixels.Stride+1080*3
                [Array]::Copy($original.Bytes,$offset,$pixels.Bytes,$offset,95*3)
            }
        }
        $bitmap = [Drawing.Bitmap]::new($source.Width,$source.Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $rect = [Drawing.Rectangle]::new(0,0,$source.Width,$source.Height)
        $targetPixels = $bitmap.LockBits($rect,[Drawing.Imaging.ImageLockMode]::WriteOnly,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try { [Runtime.InteropServices.Marshal]::Copy($pixels.Bytes,0,$targetPixels.Scan0,$pixels.Bytes.Length) }
        finally { $bitmap.UnlockBits($targetPixels) }
        return $bitmap
    } finally { $source.Dispose(); $alternate.Dispose() }
}

function Draw-Credit($canvas, $text, $size, $box, $align) {
    foreach ($offset in @(@(-5,0),@(5,0),@(0,-5),@(0,5),@(-4,-4),@(4,4))) {
        $outline = [Drawing.RectangleF]::new($box.X + $offset[0], $box.Y + $offset[1], $box.Width, $box.Height)
        Draw-Line $canvas $text $heading $size ([Drawing.FontStyle]::Bold) ([Drawing.Brushes]::Black) $outline $true $align
    }
    Draw-Line $canvas $text $heading $size ([Drawing.FontStyle]::Bold) ([Drawing.Brushes]::White) $box $true $align
}

foreach ($card in $cards) {
    $source = [Drawing.Image]::FromFile((Join-Path $root $card.source))
    try { $w = $source.Width; $h = $source.Height }
    finally { $source.Dispose() }
    $pixelFormat = if ($card.style -eq 'credits-roll') {
        [Drawing.Imaging.PixelFormat]::Format24bppRgb
    } else {
        [Drawing.Imaging.PixelFormat]::Format32bppArgb
    }
    $bitmap = [Drawing.Bitmap]::new($w, $h, $pixelFormat)
    if ($card.style -eq 'credits-roll') {
        $episode = [int]$card.episode
        if (!$episode) { $episode = 5 }
        Restore-CreditRoll $bitmap (Join-Path $root $card.source) $episode
    }
    $canvas = [Drawing.Graphics]::FromImage($bitmap)
    $canvas.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $center = [Drawing.StringAlignment]::Center
    $right = [Drawing.StringAlignment]::Near
    $regular = [Drawing.FontStyle]::Regular
    $bold = [Drawing.FontStyle]::Bold
    $white = [Drawing.Brushes]::White
    $black = [Drawing.Brushes]::Black
    try {
        if ($card.style -eq 'credits-roll' -and $card.episode -eq 8) {
            foreach ($row in $credits8.roll) {
                $size = if ($row[0] -lt 1000) { 135 } else { 267 }
                $align = if ($row[0] -lt 1000) { $center } else { $right }
                Draw-Credit $canvas $row[1] $size ([Drawing.RectangleF]::new(28,$row[0]-26,$w-56,238)) $align
            }
            foreach ($row in $credits8.rollTitles) {
                Draw-Credit $canvas $row[1] 115 ([Drawing.RectangleF]::new(25,$row[0]-20,$w-50,145)) $center
            }
        } elseif ($card.style -eq 'ep8-narrative') {
            $canvas.Clear([Drawing.Color]::Transparent)
            foreach ($row in $credits8.narrative.($card.alias)) {
                $y = $row.y
                $x = [Math]::Min($row.x, $w - $row.width - 25)
                foreach ($line in $row.lines) {
                    Draw-Credit $canvas $line 60 ([Drawing.RectangleF]::new($x,$y,$row.width,69)) $right
                    $y += 64
                }
            }
        } elseif ($card.style -eq 'ep8-production') {
            $original = [Drawing.Image]::FromFile((Join-Path $root $card.source))
            try { $canvas.DrawImageUnscaled($original,0,0) } finally { $original.Dispose() }
            $roles = @($credits7.voiceRoles)
            $first = 4980; $step = 93.2
            $canvas.FillRectangle($black,128,$first,800,4660)
            for ($j=0;$j -lt $roles.Count;$j++) {
                Draw-Line $canvas $roles[$j] $heading 78 $bold $white ([Drawing.RectangleF]::new(130,$first+$j*$step,790,$step)) $true $right
            }
            foreach ($row in $credits8.productionLabels) {
                $canvas.FillRectangle($black,120,$row[0],$w-240,$row[1])
                Draw-Line $canvas $row[2] $heading ($row[1]*0.93) $bold $white ([Drawing.RectangleF]::new(130,$row[0],$w-260,$row[1])) $true $right
            }
        } elseif ($card.style -eq 'date-short') {
            $canvas.Clear([Drawing.Color]::Black)
            Draw-Line $canvas $card.body[0] $heading 82 $bold $white ([Drawing.RectangleF]::new(0,$h/2-50,$w,92)) $true $center
            Draw-Line $canvas $card.body[1] $japanese 45 $regular $white ([Drawing.RectangleF]::new(0,$h/2+45,$w,60)) $false $center
        } elseif ($card.style -in @('dedication','dedication-art')) {
            if ($card.style -eq 'dedication-art') {
                $background = Restore-TextImage $card.source 'graphics\locale\last2.png' @(460,604,1460,657) 6 $true
                try { $canvas.DrawImageUnscaled($background,0,0) } finally { $background.Dispose() }
                Draw-Credit $canvas $card.body[0] 53 ([Drawing.RectangleF]::new(145,605,$w-290,82)) $center
            } else {
                $canvas.Clear([Drawing.Color]::Black)
                Draw-Line $canvas $card.body[0] $heading 53 $regular $white ([Drawing.RectangleF]::new(140,605,$w-280,82)) $true $center
            }
        } elseif ($card.style -eq 'credits-roll' -and $card.episode -eq 7) {
            $units = $w / 380
            foreach ($row in $credits7.roll) {
                $y = $row[0] * $units
                Draw-Credit $canvas $row[1] 322 ([Drawing.RectangleF]::new(28,$y - 18,$w - 55,405)) $right
            }
            foreach ($label in $credits7.rollTitles) {
                Draw-Credit $canvas $label[1] 143 ([Drawing.RectangleF]::new(0,$label[0] * $units - 15,$w,185)) $center
            }
        } elseif ($card.style -eq 'credits-roll' -and $card.episode -eq 6) {
            $units = $w / 380
            foreach ($row in $credits6.roll) {
                $y = $row[0] * $units
                Draw-Credit $canvas $row[1] 222 ([Drawing.RectangleF]::new(28,$y - 20,$w - 55,220)) $right
                if ($row.Count -gt 2) {
                    Draw-Credit $canvas ('(' + $row[2] + ')') 73 ([Drawing.RectangleF]::new(28,$y + 169,$w - 55,95)) $right
                }
            }
            foreach ($label in $credits6.rollTitles) {
                Draw-Credit $canvas $label[1] 106 ([Drawing.RectangleF]::new(0,$label[0] * $units,$w,124)) $center
            }
        } elseif ($card.style -eq 'credits-roll') {
            for ($i = 0; $i -lt $credits.roll.Count; $i++) {
                $row = $credits.roll[$i]
                $y = if ($i -lt 17) { 1430 + 585 * $i } else { 11545 + 457 * ($i - 17) }
                Draw-Credit $canvas $row[0] 322 ([Drawing.RectangleF]::new(28,$y,$w - 55,405)) $right
                if ($row.Count -gt 1) {
                    Draw-Credit $canvas ('(' + $row[1] + ')') 112 ([Drawing.RectangleF]::new(28,$y + 378,$w - 55,132)) $right
                }
            }
            Draw-Credit $canvas 'اللعبة الخامسة' 143 ([Drawing.RectangleF]::new(0,19990,$w,215)) $center
            Draw-Credit $canvas '«نهاية الساحرة الذهبية»' 143 ([Drawing.RectangleF]::new(0,20295,$w,215)) $center
        } elseif ($card.style -eq 'credits-production') {
            $image = [Drawing.Image]::FromFile((Join-Path $root $card.source))
            try { $canvas.DrawImageUnscaled($image, 0, 0) }
            finally { $image.Dispose() }
            $units = $w / 380
            $production = if ($card.episode -eq 7) { $credits7 } elseif ($card.episode -eq 6) { $credits6 } else { $credits }
            $voiceBottom = if ($card.episode -eq 7) { 1301 } elseif ($card.episode -eq 6) { 1263 } else { 1205 }
            $canvas.FillRectangle($black, 100, 367.5 * $units, 855, ($voiceBottom - 367.5) * $units)
            for ($i = 0; $i -lt $production.voiceRoles.Count; $i++) {
                $y = 367.5 + $i * 18.66
                Draw-Line $canvas $production.voiceRoles[$i] $heading 80 $bold $white ([Drawing.RectangleF]::new(115,$y * $units,802,18.66 * $units)) $true $right
            }
            foreach ($label in $production.productionLabels) {
                $y = $label[0] * $units
                $height = $label[1] * $units
                $canvas.FillRectangle($black, 114, $y, $w - 230, $height)
                Draw-Line $canvas $label[2] $heading ($height * 0.93) $bold $white ([Drawing.RectangleF]::new(125,$y,$w - 255,$height)) $true $right
            }
        } elseif ($card.style -eq 'story-index') {
            $background = Restore-TextImage 'graphics\locale_en\story\story_list1.png' 'graphics\locale\story\story_list1.png' @(1070,290,1480,373) 12 $false
            $alternate = [Drawing.Bitmap]::new((Join-Path $root 'graphics\locale\story\story_list1.png'))
            try {
                $pixels = Read-CreditPixels $background
                $reference = Read-CreditPixels $alternate
                [RestoreCreditsBackground]::CleanStoryIndex($pixels.Bytes,$reference.Bytes,$background.Width,$background.Height,$pixels.Stride)
                $rect=[Drawing.Rectangle]::new(0,0,$background.Width,$background.Height)
                $output=$background.LockBits($rect,[Drawing.Imaging.ImageLockMode]::WriteOnly,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
                try { [Runtime.InteropServices.Marshal]::Copy($pixels.Bytes,0,$output.Scan0,$pixels.Bytes.Length) }
                finally { $background.UnlockBits($output) }
                $canvas.DrawImageUnscaled($background,0,0)
            } finally { $background.Dispose(); $alternate.Dispose() }
            $glow = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(36,250,243,181))
            $ink = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(55,55,49))
            $muted = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(90,48,48,44))
            $allRows = ($cards | Where-Object alias -eq 'story_list9').body
            if (!$allRows) {
                $allRows = ((Get-Content -LiteralPath (Join-Path $localization 'artwork-text.json') -Raw -Encoding utf8 | ConvertFrom-Json) | Where-Object alias -eq 'story_list9').body
            }
            $centers=@(330,419,511,608,698,791,881,976,1065)
            try {
                for ($i=0; $i -lt $allRows.Count; $i++) {
                    $y=$centers[$i]-30
                    $rowWidth = if ($i -eq 8) { 398 } else { 510 }; $rowLeft=1270-$rowWidth/2
                    if ($i -lt $card.body.Count) {
                        foreach ($offset in @(@(-3,0),@(3,0),@(0,-3),@(0,3),@(-2,-2),@(2,2))) {
                            Draw-Line $canvas $allRows[$i] $heading 38 $regular $glow ([Drawing.RectangleF]::new($rowLeft+$offset[0],$y+$offset[1],$rowWidth,60)) $true $center
                        }
                        Draw-Line $canvas $allRows[$i] $heading 38 $regular $ink ([Drawing.RectangleF]::new($rowLeft,$y,$rowWidth,60)) $true $center
                    } else {
                        Draw-Line $canvas $allRows[$i] $heading 38 $regular $muted ([Drawing.RectangleF]::new($rowLeft,$y,$rowWidth,60)) $true $center
                    }
                }
            } finally { $glow.Dispose(); $ink.Dispose(); $muted.Dispose() }
        } elseif ($card.style -eq 'epitaph') {
            $background = Restore-TextImage $card.source 'graphics\locale\hibun.png' @(12,42,617,625) 2 $true
            try { $canvas.DrawImageUnscaled($background,0,0) }
            finally { $background.Dispose() }
            for ($i = 0; $i -lt $card.body.Count; $i++) {
                Draw-Line $canvas $card.body[$i] $heading 20 $regular $black ([Drawing.RectangleF]::new(17,48+26*$i,$w-34,28)) $true $center
            }
        } elseif ($card.style -eq 'notice') {
            $background = Restore-TextImage $card.source 'graphics\locale\text008.png' @(325,415,1520,880) 8 $false
            try { $canvas.DrawImageUnscaled($background,0,0) }
            finally { $background.Dispose() }
            $y = 441
            foreach ($line in $card.body) {
                Draw-Line $canvas $line $heading 47 $bold $white ([Drawing.RectangleF]::new(395,$y,1010,54)) $true $right
                $y += 55
            }
        } elseif ($card.style -eq 'station') {
            $canvas.Clear([Drawing.Color]::Black)
            for ($i=0; $i -lt $card.body.Count; $i++) {
                Draw-Line $canvas $card.body[$i] $heading 105 $bold $white ([Drawing.RectangleF]::new(155,365+120*$i,$w-310,125)) $true $center
            }
        } elseif ($card.style -eq 'episode') {
            $canvas.Clear([Drawing.Color]::Black)
            Draw-Line $canvas $card.heading[0] $heading 39 $bold $white ([Drawing.RectangleF]::new(28,29,820,51)) $true $right
            Draw-Line $canvas $card.heading[1] $heading 43 $bold $white ([Drawing.RectangleF]::new(28,77,820,56)) $true $right
            $y = 144
            foreach ($line in $card.body) {
                Draw-Line $canvas $line $body 41 $regular $white ([Drawing.RectangleF]::new(28,$y,822,45)) $true $right
                $y += 35
            }
        } elseif ($card.style -eq 'alibi') {
            # The installed cards use the same background at 30 percent brightness.
            $background = [Drawing.Image]::FromFile($alibiBackground)
            $shade = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(178,0,0,0))
            try {
                $canvas.DrawImageUnscaled($background, 0, 0)
                $canvas.FillRectangle($shade,0,0,$w,$h)
            } finally {
                $shade.Dispose()
                $background.Dispose()
            }
            $deemphasized = @($alibi.eliminationOrder | Select-Object -First $card.cleared)
            $dimInk = [Drawing.Brushes]::DimGray
            for ($i = 0; $i -lt $alibi.heading.Count; $i++) {
                $y = 275 + $i * 54
                Draw-Line $canvas $alibi.heading[$i] $heading 53 $bold $white ([Drawing.RectangleF]::new(170,$y,$w - 340,58)) $true $center
            }
            for ($i = 0; $i -lt $alibi.body.Count; $i++) {
                $y = 501 + $i * 44
                $ink = if ($deemphasized -contains ($i + 1)) { $dimInk } else { $white }
                $canvas.FillRectangle($ink,$w - 307,$y + 10,28,28)
                Draw-Line $canvas $alibi.body[$i] $heading 45 $regular $ink ([Drawing.RectangleF]::new(170,$y,$w - 495,50)) $true $right
            }
        } elseif ($card.style -eq 'evidence') {
            $canvas.Clear([Drawing.Color]::White)
            $headingStep = 101
            $bodyStep = 49
            $y = ($h - $card.heading.Count * $headingStep - $card.body.Count * $bodyStep) / 2
            foreach ($line in $card.heading) {
                Draw-Line $canvas $line $heading 92 $bold $black ([Drawing.RectangleF]::new(250,$y,$w - 550,$headingStep)) $true $right
                $y += $headingStep
            }
            foreach ($line in $card.body) {
                Draw-Line $canvas $line $heading 47 $regular $black ([Drawing.RectangleF]::new(250,$y,$w - 550,$bodyStep)) $true $right
                $y += $bodyStep
            }
        } elseif ($card.style -eq 'quiz') {
            $clean = Restore-QuizBackground $card.source
            try { $canvas.DrawImageUnscaled($clean,0,0) }
            finally { $clean.Dispose() }
            $darkBrown = [Drawing.SolidBrush]::new([Drawing.Color]::FromArgb(65,37,17))
            try {
                Draw-Line $canvas 'اللغز' $heading 65 $bold $darkBrown ([Drawing.RectangleF]::new(1390,62,243,91)) $true $center
                Draw-Line $canvas 'الإجابة' $heading 53 $bold $white ([Drawing.RectangleF]::new(48,101,225,75)) $true $center
                $n = $card.body.Count
                $top = 207
                $rows = [int][Math]::Ceiling($card.choices.Count / 2.0)
                if ($card.oneColumn) { $rows = $card.choices.Count }
                $optionsY = 735
                $step = [Math]::Min(56, [Math]::Floor(($optionsY-$top-20)/$n))
                $size = [Math]::Min(52, $step-1)
                $y = $top
                foreach ($line in $card.body) {
                    Draw-Line $canvas $line $heading $size $regular $black ([Drawing.RectangleF]::new(620,$y,1155,$step)) $true $right
                    $y += $step
                }
                for ($j=0;$j -lt $card.choices.Count;$j++) {
                    $c = [string][char](65+$j)
                    $row = [int][Math]::Floor($j/2.0)
                    $col = $j % 2
                    $x = 620 + $col * 580
                    $width = 560
                    if ($card.oneColumn) { $row=$j; $x=620; $width=1155 }
                    $ly = $optionsY + $row*70
                    Draw-Line $canvas ($c+'.') $heading 49 $bold $black ([Drawing.RectangleF]::new($x+$width-65,$ly,65,67)) $false ([Drawing.StringAlignment]::Center)
                    Draw-Line $canvas $card.choices[$j] $heading 48 $bold $black ([Drawing.RectangleF]::new($x,$ly,$width-76,67)) $true $right
                }
            } finally { $darkBrown.Dispose() }

        } elseif ($card.style -eq 'cast') {
            $canvas.Clear([Drawing.Color]::Black)
            Draw-Line $canvas $card.body[0] $heading 120 $bold $white ([Drawing.RectangleF]::new(0,$h / 2 - 85,$w,170)) $true $center
        } elseif ($card.style -eq 'chapter') {
            $canvas.Clear([Drawing.Color]::Transparent)
            $y = $h * 0.702
            foreach ($line in $card.body) {
                Draw-Line $canvas $line $body 80 $bold $white ([Drawing.RectangleF]::new(40,$y,$w - 82,82)) $true $right
                $y += 86
            }
        } elseif ($card.style -eq 'date') {
            $canvas.Clear([Drawing.Color]::Black)
            Draw-Line $canvas $card.body[0] $body 45 $regular $white ([Drawing.RectangleF]::new(0,$h / 2 - 94,$w,62)) $true $center
            Draw-Line $canvas $card.body[1] $heading 60 $bold $white ([Drawing.RectangleF]::new(0,$h / 2 - 41,$w,82)) $true $center
            Draw-Line $canvas $card.body[2] $japanese 45 $regular $white ([Drawing.RectangleF]::new(0,$h / 2 + 42,$w,65)) $false $center
        } elseif ($card.style -eq 'twilight') {
            $canvas.Clear([Drawing.Color]::Black)
            Draw-Line $canvas $card.body[0] $heading 132 $regular $white ([Drawing.RectangleF]::new(0,$h / 2 - 93,$w,186)) $true $center
        } elseif ($card.style -eq 'ending') {
            $canvas.Clear([Drawing.Color]::White)
            $height = 74
            $y = ($h - $card.body.Count * $height) / 2
            foreach ($line in $card.body) {
                Draw-Line $canvas $line $heading 54 $regular $black ([Drawing.RectangleF]::new(100,$y,$w - 200,$height)) $true $center
                $y += $height
            }
        } else { throw "Unknown card style: $($card.style)" }
        $bitmap.Save((Join-Path $target ($card.alias + '.png')), [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $canvas.Dispose()
        $bitmap.Dispose()
    }
}
$fonts.Dispose()
Write-Output "$($cards.Count) localized text images rendered"
