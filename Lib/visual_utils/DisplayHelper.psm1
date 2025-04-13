function Get-FolderSizeBytes {
    param (
        [Parameter(Mandatory = $false)]
        [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
        [string]$LiteralPath
    )

    $robocopyOutput = robocopy $LiteralPath NULL /L /NJH /BYTES /S /NC /NFL /NDL /MT:12

    $bytesLine = $robocopyOutput | Where-Object { $_ -match "Bytes\s*:" }

    if ($bytesLine -match "Bytes\s*:\s*(\d+)") {
        return [long]$matches[1]
    } else {
        throw "Robocopy could not determine folder size."
    }
}

function Get-DirectoryContents {
    param(
        [Parameter(Mandatory)]
        [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
        [string]$LiteralPath,

        [Parameter(Mandatory)]
        [PSCustomObject]$Configuration,

        [Parameter()]
        [ValidateSet('name', 'dm', 'dc', 's', 't')]
        [string]$SortBy = "name",

        [Parameter(Mandatory=$false)]
        [switch]$ShowAll

    )

    # Get all items once for counting totals (using -Force like original counts)
    $allItemsForCount = Get-ChildItem -Path $LiteralPath -Force -ErrorAction SilentlyContinue # Add EA for robustness
    $totalFiles = 0
    $totalFolders = 0
    if ($allItemsForCount) {
        $totalFiles = ($allItemsForCount | Where-Object { -not $_.PSIsContainer }).Count
        $totalFolders = ($allItemsForCount | Where-Object { $_.PSIsContainer }).Count
   }


   $gciDisplayParams = @{ Path = $LiteralPath; ErrorAction = 'SilentlyContinue' }
    if ($ShowAll) {
        # If -a is used, force retrieval of all items (including hidden)
        $gciDisplayParams.Force = $true
    }
    # Retrieve the initial set of items to potentially display
    $potentialDisplayItems = Get-ChildItem @gciDisplayParams
    # Filter items based on configuration ONLY if $ShowAll is FALSE
    $filteredItems = @()
    if ($potentialDisplayItems) { # Check if GCI returned anything
        if ($ShowAll) {
            # If -a is used, bypass configuration filtering, take all retrieved items
            $filteredItems = $potentialDisplayItems
        } else {
            # If -a is NOT used, apply filtering based on configuration
            foreach ($item in $potentialDisplayItems) {
                if ($item.PSIsContainer) {
                    # It's a directory, include if config allows
                    if ($Configuration.display.directories -eq 1) {
                        $filteredItems += $item
                    }
                } else {
                    # It's a file, include if config allows
                    if ($Configuration.display.files -eq 1) {
                        $filteredItems += $item
                    }
                }
            }
        }
    }
    # --- REVISED SORTING LOGIC (applied AFTER filtering) ---
    $itemsToDisplay = @()
    if ($filteredItems) { # Only sort if there are items left after filtering
        $sortParams = @{ Property = "Name"; Descending = $false } # Default sort parameters
        $fso = $null # Initialize $fso outside the specific sort block

        # Determine sort parameters based on $SortBy
        if ($SortBy -eq 's') {
            try {
                $fso = New-Object -ComObject Scripting.FileSystemObject
                $sortParams.Property = @{
                    Expression = {
                        if ($_.PSIsContainer) {
                            try {
                                if (Test-Path -LiteralPath $_.FullName -PathType Container) {
                                    # Use helper function if available, otherwise estimate or skip
                                    if (Get-Command Get-FolderSizeBytes -ErrorAction SilentlyContinue) {
                                        return Get-FolderSizeBytes -LiteralPath $_.FullName
                                    } else {
                                        Write-Warning "Get-FolderSizeBytes not found. Folder size sort might be inaccurate."
                                        return -1 # Indicate error or unknown size
                                    }
                                } else {
                                    Write-Warning "Folder disappeared before size calculation: '$($_.FullName)'"
                                    return -1
                                }
                            } catch {
                                Write-Warning "Could not calculate size for folder '$($_.FullName)': $($_.Exception.Message)"
                                return -1
                            }
                        } else {
                            return $_.Length
                        }
                    }
                }
                $sortParams.Descending = $true # Largest first for size
            } catch {
                Write-Error "Failed to create Scripting.FileSystemObject. Cannot sort by size. $($_.Exception.Message)"
                $SortBy = 'name' # Fallback to name sort
                $sortParams.Property = "Name"
                $sortParams.Descending = $false
            }
        } elseif ($SortBy -eq 'dm') {
            $sortParams.Property = "LastWriteTime"
            # $sortParams.Descending = $true # Uncomment for newest first
        } elseif ($SortBy -eq 'dc') {
            $sortParams.Property = "CreationTime"
            # $sortParams.Descending = $true # Uncomment for newest first
        } elseif ($SortBy -eq 't') {
             # Group directories first, then sort by extension/name

             $sortParams = @(
                 @{ Expression = { -not $_.PSIsContainer }; Descending = $true }, # Files (false) before Folders (true) is default, use -not to reverse
                 @{ Expression = { $_.PSIsContainer }; Ascending = $true }, # Folders first (true before false)
                 @{ Expression = { if ($_.PSIsContainer) { 1 } else { $_.Extension } }; Ascending = $true }, # Sort folders together (using 1), then by extension
                 @{ Expression = { $_.Name }; Ascending = $true } # Then by name
             )
             # Sort-Object handles multiple properties correctly
             $itemsToDisplay = $filteredItems | Sort-Object $sortParams
        } else { # 'name' or default
             # Group directories first, then sort by name
             $sortParams = @(
                 @{ Expression = { $_.PSIsContainer }; Descending = $true }, # Folders first
                 @{ Expression = { $_.Name }; Ascending = $true } # Then by name
             )
             $itemsToDisplay = $filteredItems | Sort-Object $sortParams
        }

        # Apply sorting if not handled by specific cases ('t' or 'name' above)
        if ($SortBy -ne 't' -and $SortBy -ne 'name') {
             $itemsToDisplay = $filteredItems | Sort-Object @{ Expression = { $_.PSIsContainer }; Descending = $true }, $sortParams
        }


        # Clean up COM object if it was created
        if ($null -ne $fso) {
            try {
                [System.Runtime.InteropServices.Marshal]::ReleaseComObject($fso) | Out-Null
            } catch {
                Write-Warning "Error releasing COM object: $($_.Exception.Message)"
            }
            Remove-Variable fso -ErrorAction SilentlyContinue
            [System.GC]::Collect()
            [System.GC]::WaitForPendingFinalizers()
        }
    }

    # Return results as an object
    return [PSCustomObject]@{
        ItemsToDisplay = $itemsToDisplay
        TotalFiles     = $totalFiles
        TotalFolders   = $totalFolders
    }
}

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

function Write-FormattedListDisplay {
    [CmdletBinding()] # Good practice for advanced functions
    param(
        [Parameter(Mandatory)]
        [System.Collections.IList]$ItemsToDisplay, # Use IList for better type handling of arrays/lists

        [Parameter(Mandatory)]
        [int]$TotalFiles,

        [Parameter(Mandatory)]
        [int]$TotalFolders,

        [Parameter(Mandatory)]
        [string]$TargetPath,

        [Parameter(Mandatory=$false)]
        [bool]$ShowSize = $true,

        [Parameter(Mandatory=$false)]
        [bool]$ShowCounter = $true,

        # Optional parameters for customization
        [string]$BorderColor = "Blue",
        [string]$IndexColor = "DarkYellow",
        [string]$FolderColor = "Gray",
        [string]$FileColor = "Cyan",
        [bool]$ShowBorder = $true,
        [int]$MaxWindowWidth = 120 # Max width to consider for layout
    )

    # --- Start of logic moved from asd.ps1 ---

    if ($ItemsToDisplay -and $ItemsToDisplay.Count -gt 0) { # Check if list is not null and has items
        $windowWidth = [Math]::Min([Console]::WindowWidth, $MaxWindowWidth)

        # Get structured data and layout info using existing helper
        $formatResult = Format-ItemList -Items $ItemsToDisplay -WindowWidth $windowWidth
        # $structuredItems = $formatResult.StructuredItems # Not directly needed if Get-FormattedRows uses the result
        $columnCount = $formatResult.ColumnCount
        $totalWidthPerItem = $formatResult.TotalWidthPerItem # Width allocated per item

        # Calculate total width needed *inside* the border
        $maxContentWidth = $totalWidthPerItem * $columnCount

        # --- Border handling ---
        $horizontalBorder = ""
        $verticalBorder = ""
        $borderWidth = 0
        if ($ShowBorder) {
            # $borderPadding = 4 # Informational, not directly used in width calc
            $borderWidth = $maxContentWidth + 2 # +2 for the spaces inside │...│
            $horizontalBorder = "┌$('─' * $borderWidth)┐"
            $verticalBorder = "│"
        }
        # --- End Border handling ---

        # Get the structured rows for display using existing helper
        $formattedRows = Get-FormattedRows @formatResult # Pass hashtable via splatting

        # --- Display output ---
        if ($ShowBorder) {
            Write-Host $horizontalBorder -ForegroundColor $BorderColor
        }

        # Loop through rows of structured items
        foreach ($row in $formattedRows) {
            if ($ShowBorder) {
                Write-Host $verticalBorder -NoNewline -ForegroundColor $BorderColor
                Write-Host " " -NoNewline # Space after left border
            }

            # Process each item in the current row
            # $currentLineContentLength = 0 # Not strictly needed calculation anymore
            for ($i = 0; $i -lt $columnCount; $i++) {
                if ($i -lt $row.Count) {
                    $item = $row[$i]

                    # Determine color for the name
                    $nameColor = if ($item.IsDirectory) { $FolderColor } else { $FileColor }

                    # Write Index (padded)
                    $indexPadded = $item.IndexString.PadRight($item.MaxIndexLength)
                    Write-Host $indexPadded -NoNewline -ForegroundColor $IndexColor

                    # Write Space separator
                    Write-Host " " -NoNewline

                    # Write Name (padded to its allocated space)
                    $nameVisualWidth = Get-VisualWidth $item.NameString
                    $namePaddingCount = [Math]::Max(0, $item.MaxNameLength - $nameVisualWidth)
                    $namePadded = $item.NameString + (' ' * $namePaddingCount)

                    Write-Host $namePadded -NoNewline -ForegroundColor $nameColor
                } else {
                    Write-Host (' ' * $totalWidthPerItem) -NoNewline
                }
            } # End column loop

            if ($ShowBorder) {
                Write-Host " " -NoNewline # Space before right border
                Write-Host $verticalBorder -ForegroundColor $BorderColor
            } else {
                Write-Host # Newline if no border
            }
        } # End row loop (foreach $row...)

        # --- Display Bottom Border ---
        if ($ShowBorder) {
            Write-Host "└$('─' * $borderWidth)┘" -ForegroundColor $BorderColor
        }

        # --- Display Footer (Conditional) ---
        if ($ShowCounter -or $ShowSize) {
            Write-DisplayFooter -TotalFiles $TotalFiles -TotalFolders $TotalFolders -Path $TargetPath -ShowSize $ShowSize -ShowCounter $ShowCounter
        }
    } # --- End of main IF ($ItemsToDisplay) ---
    else {
        # Display Footer When NO Items Exist (Conditional)
        if ($ShowCounter -or $ShowSize) {
                Write-DisplayFooter -TotalFiles $TotalFiles -TotalFolders $TotalFolders -Path $TargetPath -ShowSize $ShowSize -ShowCounter $ShowCounter
        }
    } # --- End of ELSE (no items) ---

}

function Write-DisplayFooter {
    param(
        [int]$TotalFiles,
        [int]$TotalFolders,
        [string]$Path,
        [Parameter(Mandatory=$false)]
        [bool]$ShowSize = $true,
        [Parameter(Mandatory=$false)]
        [bool]$ShowCounter = $true
    )
    if ($ShowCounter -or $ShowSize) {
        Write-Host ""
    }
    if ($ShowCounter) {
        Write-Host "$TotalFiles Files, $TotalFolders Folders      " -NoNewline -ForegroundColor DarkGray
    }
    if ($ShowSize) {
        Write-StorageInfo -Path $Path
    }
    elseif ($ShowCounter) {
    }
    if ($ShowCounter -or $ShowSize) {
        if ($ShowCounter -and -not $ShowSize) {
            # Write-Host ""
        }
        elseif ($ShowSize){
        }
        else { 
        }
   }

   if ($ShowCounter -and !$ShowSize) {
    #  Write-Host "" 
   }
}
Export-ModuleMember -Function Get-CharWidth, Get-VisualWidth, Format-ItemList, Get-FormattedRows, Write-DisplayFooter, Write-FormattedListDisplay, Get-DirectoryContents