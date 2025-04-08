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
    # This TotalWidth represents the space allocated FOR EACH column item
    $totalWidthPerItem = $maxIndexLength + 1 + $MaxNameLength
    # Calculate how many columns fit based on the width of each item
    $columnCount = [Math]::Max(1, [Math]::Min([Math]::Floor($WindowWidth / $totalWidthPerItem), 8))

    # Create structured objects instead of just strings
    $structuredItems = foreach ($i in 0..($Items.Count-1)) {
        $itemObject = $Items[$i]
        $indexStr = "[$($i+1)]" # Don't pad here, we'll handle spacing later
        $name = $itemObject.Name

        # --- Truncation logic (keep as is) ---
        $visualWidth = Get-VisualWidth $name
        $hasWideChars = $visualWidth -gt $name.Length
        $maxVisualWidth = if ($hasWideChars) { 14 } else { 17 } # Adjusted slightly based on original logic intention
        $ellipsisWidth = 3 # Width of ".."
        # Use MaxNameLength as the absolute limit, but maxVisualWidth for wide chars
        $effectiveMaxNameLength = [Math]::Min($MaxNameLength, $maxVisualWidth)


        if ($visualWidth -gt $effectiveMaxNameLength) {
             $truncated = ""
             $currentWidth = 0
             # Calculate remaining width allowance *before* ellipsis
             $remainingWidth = $effectiveMaxNameLength - $ellipsisWidth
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

        # Output structure per item
        [PSCustomObject]@{
            IndexString   = $indexStr
            NameString    = $truncatedName
            IsDirectory   = $itemObject.PSIsContainer
            OriginalItem  = $itemObject # Keep original if needed later, maybe remove if unused
            # Store necessary padding info for later use
            MaxIndexLength = $maxIndexLength
            MaxNameLength  = $MaxNameLength # The *allocated* space for the name part
        }
    }

    # Return structure including layout info
    return @{
        StructuredItems  = $structuredItems
        ColumnCount      = $columnCount
        TotalWidthPerItem = $totalWidthPerItem # Width allocated for one item column
    }
}

function Get-FormattedRows {
    param(
        [Parameter(Mandatory)]
        [array]$StructuredItems, # Now expects the structured objects
        [int]$ColumnCount,
        [int]$TotalWidthPerItem  # Width allocated for one item column
    )
    $itemsPerColumn = [Math]::Ceiling($StructuredItems.Count / $ColumnCount)
    $outputRows = @()

    for ($row = 0; $row -lt $itemsPerColumn; $row++) {
        $rowItems = @() # Array to hold item data for the current row
        for ($col = 0; $col -lt $ColumnCount; $col++) {
            $index = $row + ($col * $itemsPerColumn)
            if ($index -lt $StructuredItems.Count) {
                $currentItem = $StructuredItems[$index]
                # Add the structured item itself to the row list
                $rowItems += $currentItem
            }
            else {
                 # Add a null or placeholder if needed for alignment in the last row,
                 # or handle missing items in the writing loop later.
                 # Let's handle it in the writing loop for simplicity.
            }
        }
         if ($rowItems.Count -gt 0) {
            $outputRows += ,$rowItems # Use unary comma to ensure it's added as an array
         }
    }

    return $outputRows # Return an array of arrays (rows) of PSCustomObjects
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