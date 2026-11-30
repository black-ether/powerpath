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
        [ValidateSet('n', 'nd',       # Name Ascending, Name Descending
                     'dm', 'dmd',       # Date Modified Ascending, Date Modified Descending
                     'dc', 'dcd',       # Date Created Ascending, Date Created Descending
                     's',              # Size Descending (Kept 's' as descending per common usage)
                     't',              # Type (Folders first, then files by extension, then name)
                     'la', 'lad'       # Last Access Ascending, Last Access Descending
                     )]
        [string]$SortBy = "dmd",

        [Parameter(Mandatory=$false)]
        [switch]$ShowAll,

        [Parameter(Mandatory=$false)]
        [bool]$IncludeSize = $true # When false, size calculation is skipped entirely (size sort falls back to name sort)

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
    if ($filteredItems) {
        $fso = $null
        $sortDefinition = @()
        $sortIsFullyDefined = $false # Flag for special cases that define the whole array
        $primarySortCriterion = $null # Holds property name string or size hashtable
        $sortDescending = $false      # Default direction for simple properties

        # Determine primary sort criterion based on $SortBy using a switch
        switch ($SortBy) {
            't' {
                $sortDefinition = @(
                    @{ Expression = { $_.PSIsContainer }; Descending = $true }, # Folders first
                    @{ Expression = { if ($_.PSIsContainer) { 1 } else { $_.Extension } }; Ascending = $true }, # Group folders, sort files by ext
                    @{ Expression = { $_.Name }; Ascending = $true }  # Then by name Ascending
                )
                $sortIsFullyDefined = $true
            }
            'n' { # Ascending Name
                $sortDefinition = @(
                    @{ Expression = { $_.PSIsContainer }; Descending = $true }, # Folders first
                    @{ Expression = { $_.Name }; Ascending = $true } # Name Ascending
                )
                $sortIsFullyDefined = $true
            }
            'nd' { # Descending Name
                 $sortDefinition = @(
                    @{ Expression = { $_.PSIsContainer }; Descending = $true }, # Folders first
                    @{ Expression = { $_.Name }; Descending = $true } # Name Descending
                )
                $sortIsFullyDefined = $true
            }
            's' { # Size Descending
                if (-not $IncludeSize) {
                    Write-Warning "Size calculation is disabled (showsize off). Falling back to name sort."
                    $primarySortCriterion = "Name"
                    $sortDescending = $false
                    break
                }
                try {
                    # Ensure Scripting.FileSystemObject COM object is available for accurate folder size
                    $fso = New-Object -ComObject Scripting.FileSystemObject
                    $primarySortCriterion = @{ # Calculated property for size
                        Expression = {
                            if ($_.PSIsContainer) {
                                try {
                                    # Check if path still exists before getting size
                                    if (Test-Path -LiteralPath $_.FullName -PathType Container) {
                                        # Check if helper function exists, otherwise report issue
                                        if (Get-Command Get-FolderSizeBytes -ErrorAction SilentlyContinue) {
                                            return Get-FolderSizeBytes -LiteralPath $_.FullName
                                        } else {
                                            Write-Warning "Helper function 'Get-FolderSizeBytes' not found. Folder size sort might be inaccurate or slow."
                                            # Fallback: attempt basic recursive measure (can be slow, inaccurate with links/permissions)
                                            # return (Get-ChildItem -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
                                            return [long]-1 # Indicate unknown size reliably
                                        }
                                    } else {
                                        Write-Warning "Folder disappeared before size calculation: '$($_.FullName)'"
                                        return [long]-1 # Indicate error or unknown size
                                    }
                                } catch {
                                    Write-Warning "Could not calculate size for folder '$($_.FullName)': $($_.Exception.Message)"
                                    return [long]-1
                                }
                            } else {
                                # It's a file, return its length
                                return $_.Length
                            }
                        }
                        Descending = $true # Size is Descending by default for 's'
                    }
                } catch {
                    Write-Error "Failed to create Scripting.FileSystemObject required for size sort. Fallback to name sort. Error: $($_.Exception.Message)"
                    # Fallback settings if COM object fails:
                    $primarySortCriterion = "Name"
                    $sortDescending = $false
                }
            }
            'dm' { # Date Modified Ascending
                $primarySortCriterion = "LastWriteTime"
                $sortDescending = $false
            }
            'dmd' { # Date Modified Descending
                $primarySortCriterion = "LastWriteTime"
                $sortDescending = $true
            }
            'dc' { # Date Created Ascending
                $primarySortCriterion = "CreationTime"
                $sortDescending = $false
            }
            'dcd' { # Date Created Descending
                $primarySortCriterion = "CreationTime"
                $sortDescending = $true
            }
            'la' { # Last Access Time Ascending
                 $primarySortCriterion = "LastAccessTime"
                 $sortDescending = $false
            }
            'lad' { # Last Access Time Descending
                 $primarySortCriterion = "LastAccessTime"
                 $sortDescending = $true
            }
            Default { # Fallback case if needed (shouldn't happen with ValidateSet but safe)
                 Write-Warning "Invalid SortBy value '$SortBy' detected, defaulting to 'dmd'."
                 $primarySortCriterion = "Name"
                 $sortDescending = $false
            }
        } # End Switch

        # Construct the final sort definition array if not fully handled by special cases ('t', 'n', 'nd')
        if (-not $sortIsFullyDefined) {
            # 1. Start with folder-first sort (folders always appear before files)
            $sortDefinition = @( @{ Expression = { $_.PSIsContainer }; Descending = $true } )

            # 2. Add the primary sort criterion determined in the switch
            if ($null -ne $primarySortCriterion) { # Check if primary criterion was set
                if ($primarySortCriterion -is [hashtable]) {
                    # It's the size sort hashtable
                    $sortDefinition += $primarySortCriterion
                } elseif ($primarySortCriterion -is [string]) {
                    # It's a property name string, create the sort hashtable with direction
                    $sortDefinition += @{ Expression = $primarySortCriterion; Descending = $sortDescending }
                }
            } else {
                 Write-Warning "Primary sort criterion could not be determined for SortBy '$SortBy'. Defaulting to Name sort."
                 $sortDefinition += @{ Expression = "Name"; Ascending = $true } # Safe default
            }


            # 3. Add final tie-breaker by Name Ascending, unless primary sort was Name (handled by 'n'/'nd' cases)
            #    Check if the primary criterion *resolved* to 'Name' string (covers fallback from 's' etc.)
            $primaryWasName = ($primarySortCriterion -is [string] -and $primarySortCriterion -eq "Name")
            if (-not $primaryWasName) {
                 $sortDefinition += @{ Expression = "Name"; Ascending = $true }
            }
        }

        # Apply the final sorting definition
        try {
             # Write-Verbose "Applying sort definition: $($sortDefinition | ConvertTo-Json -Depth 3)" # Use JSON for complex structures
             $itemsToDisplay = $filteredItems | Sort-Object -Property $sortDefinition
        } catch {
             Write-Error "Failed to apply sort for SortBy '$SortBy'. Error: $($_.Exception.Message)"
             Write-Warning "Sorting failed. Returning items filtered but unsorted."
             $itemsToDisplay = $filteredItems # Return filtered items as fallback
        }

        # Clean up COM object if it was created
        if ($null -ne $fso) {
            try {
                [System.Runtime.InteropServices.Marshal]::ReleaseComObject($fso) | Out-Null
            } catch {
                Write-Warning "Error releasing COM object: $($_.Exception.Message)"
            }
            Remove-Variable fso -ErrorAction SilentlyContinue
            # Trigger garbage collection for COM object cleanup
            [System.GC]::Collect()
            [System.GC]::WaitForPendingFinalizers()
        }
    } # End if($filteredItems)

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
        $indexStr = "[$($i+1)]"
        $name = $itemObject.Name

        # --- Truncation logic ---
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
    [CmdletBinding()]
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

        [Parameter(Mandatory=$false)]
        [ValidateSet("auto", "fixed")]
        [string]$LayoutMode = "auto",

        [Parameter(Mandatory=$false)]
        [ValidateRange(1,4)]
        [int]$FixedColumns = 1,

        # Optional parameters for customization
        [string]$BorderColor = "Blue",
        [string]$IndexColor = "DarkYellow",
        [string]$FolderColor = "Gray",
        [string]$FileColor = "Cyan",
        [bool]$ShowBorder = $true,
        [int]$MaxWindowWidth = 120 # Max width to consider for layout
   
    )

    # --- Display Header ---
    if ($ItemsToDisplay -and $ItemsToDisplay.Count -gt 0) { # Check if list is not null and has items
        $windowWidth = [Math]::Min([Console]::WindowWidth, $MaxWindowWidth)

            # --- >>> NEW SECTION: Determine Layout Based on Mode <<< ---
        $columnCount = 0
        $totalWidthPerItem = 0
        $formattedRows = @()
        $structuredItems = @() # May need this depending on how we structure

        if ($LayoutMode -eq "fixed") {
            # --- FIXED COLUMN LOGIC ---
            $columnCount = $FixedColumns
            $maxIndexLength = "[$($ItemsToDisplay.Count)]".Length

            # Calculate the total width available for each item column slot
            # $effectiveContentWidth = $windowWidth
            # if ($ShowBorder) {
      
            #     $effectiveContentWidth = $windowWidth - 4 # Seems high, maybe just -2 for │ and │? Let's assume -2 for now.
                                        
            # }

            # Calculate width PER item slot based on fixed columns
            $totalWidthPerItem = [Math]::Floor($windowWidth / $columnCount)
            # Calculate max name length *within* that slot
            $maxAllowedNameLength = $totalWidthPerItem - $maxIndexLength - 1 # Subtract index width and 1 space
            if ($maxAllowedNameLength -lt 1) { $maxAllowedNameLength = 1 } # Ensure at least 1 char for name

            # --- Create Structured Items (Similar to Format-ItemList but with calculated MaxNameLength) ---
            $tempStructuredItems = foreach ($i in 0..($ItemsToDisplay.Count-1)) {
                $itemObject = $ItemsToDisplay[$i]
                $indexStr = "[$($i+1)]"
                $name = $itemObject.Name

                # --- Truncation logic (copied/adapted from Format-ItemList) ---
                $visualWidth = Get-VisualWidth $name
                # Use $maxAllowedNameLength calculated above for truncation target
                $ellipsisWidth = Get-VisualWidth ".." # Usually 2 or 3 depending on font

                if ($visualWidth -gt $maxAllowedNameLength) {
                    $truncated = ""
                    $currentWidth = 0
                    $remainingWidth = $maxAllowedNameLength - $ellipsisWidth # Space before ellipsis
                    if ($remainingWidth -lt 0) {$remainingWidth = 0} # Handle edge case

                    foreach ($char in $name.ToCharArray()) {
                        $charWidth = Get-CharWidth $char
                        if ($currentWidth + $charWidth -le $remainingWidth) {
                            $truncated += $char
                            $currentWidth += $charWidth
                        } else { break }
                    }
                    $truncatedName = $truncated + ".."
                } else {
                    $truncatedName = $name
                }

                # Output structure per item
                [PSCustomObject]@{
                    IndexString    = $indexStr
                    NameString     = $truncatedName
                    IsDirectory    = $itemObject.PSIsContainer
                    OriginalItem   = $itemObject
                    MaxIndexLength = $maxIndexLength
                    MaxNameLength  = $maxAllowedNameLength # Store the calculated max length for this item
                }
            }
            $structuredItems = $tempStructuredItems # Assign to the variable used later

            # --- Arrange into Rows (using Get-FormattedRows logic) ---
            $formatResultForRows = @{
                StructuredItems   = $structuredItems
                ColumnCount       = $columnCount
                TotalWidthPerItem = $totalWidthPerItem
            }
            $formattedRows = Get-FormattedRows @formatResultForRows # Reuse Get-FormattedRows

        } else {
            # --- AUTO COLUMN LOGIC (Existing Code) ---
 
            $formatResult = Format-ItemList -Items $ItemsToDisplay -WindowWidth $windowWidth
            $structuredItems = $formatResult.StructuredItems # Extract structured items
            $columnCount = $formatResult.ColumnCount
            $totalWidthPerItem = $formatResult.TotalWidthPerItem # Width allocated per item

            # Get the structured rows for display using existing helper
            $formattedRows = Get-FormattedRows @formatResult # Pass hashtable via splatting
        }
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