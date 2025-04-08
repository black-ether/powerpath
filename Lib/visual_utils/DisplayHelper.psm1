function Get-CharWidth {
    param([char]$char)
    $codePoint = [int]$char
    if (
        ($codePoint -ge 0x4E00 -and $codePoint -le 0x9FFF) -or
        ($codePoint -ge 0xAC00 -and $codePoint -le 0xD7AF) -or
        ($codePoint -ge 0xF900 -and $codePoint -le 0xFAFF) -or
        ($codePoint -ge 0xFF00 -and $codePoint -le 0xFFEF)
    ) { 2 } else { 1 }
}

function Get-VisualWidth {
    param([string]$str)
    $str.ToCharArray() | ForEach-Object { Get-CharWidth $_ } | Measure-Object -Sum | Select-Object -ExpandProperty Sum
}

function Format-ItemList {
    param(
        [Parameter(Mandatory)]
        [array]$Items,
        [int]$MaxNameLength = 18,
        [int]$WindowWidth = 120
    )
    
    $maxIndexLength = "[$($Items.Count)]".Length
    $totalWidth = $maxIndexLength + 1 + $MaxNameLength
    $columnCount = [Math]::Max(1, [Math]::Min([Math]::Floor($WindowWidth / $totalWidth), 8))
    
    $formattedItems = foreach ($i in 0..($Items.Count-1)) {
        $indexStr = "[$($i+1)]".PadRight($maxIndexLength)
        $name = $Items[$i].Name
        
        # Truncation logic
        $visualWidth = Get-VisualWidth $name
        $hasWideChars = $visualWidth -gt $name.Length
        $maxVisualWidth = if ($hasWideChars) { 14 } else { 17 }
        $ellipsisWidth = 3
        $remainingWidth = $maxVisualWidth - $ellipsisWidth

        if ($visualWidth -gt $maxVisualWidth) {
            $truncated = ""
            $currentWidth = 0
            foreach ($char in $name.ToCharArray()) {
                $charWidth = Get-CharWidth $char
                if ($currentWidth + $charWidth -le $remainingWidth) {
                    $truncated += $char
                    $currentWidth += $charWidth
                } else { break }
            }
            $truncated += ".."
            $truncatedName = $truncated
        } else {
            $truncatedName = $name
        }
        
        "$indexStr $truncatedName"
    }
    
    return @{
        FormattedItems = $formattedItems
        ColumnCount = $columnCount
        TotalWidth = $totalWidth
    }
}

function Write-FormattedColumns {
    param(
        [Parameter(Mandatory)]
        [array]$FormattedItems,
        [int]$ColumnCount,
        [int]$TotalWidth,
        [switch]$PassThru
    )
    $itemsPerColumn = [Math]::Ceiling($FormattedItems.Count / $ColumnCount)
    $outputLines = @()
    
    for ($row = 0; $row -lt $itemsPerColumn; $row++) {
        $line = ""
        for ($col = 0; $col -lt $ColumnCount; $col++) {
            $index = $row + ($col * $itemsPerColumn)
            if ($index -lt $FormattedItems.Count) {
                $line += $FormattedItems[$index].PadRight($TotalWidth)
            }
        }
        if ($PassThru) {
            $outputLines += $line
        } else {
            Write-Host $line
        }
    }
    
    if ($PassThru) {
        return $outputLines
    }
}

function Write-DisplayFooter {
    param(
        [int]$TotalFiles,
        [int]$TotalFolders,
        [string]$Path
    )
    Write-Host "" 
    Write-Host "$TotalFiles Files, $TotalFolders Folders     " -NoNewline -ForegroundColor DarkGray
    Write-StorageInfo -Path $Path  # Assuming this is in StorageDisplay.psm1
    Write-Host ""
    # $separator = "─" * ([Math]::Min([Console]::WindowWidth, 120) - 1)
    # Write-Host $separator -ForegroundColor DarkGray
}