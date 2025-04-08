param(
    [Parameter(Position=0)]
    [string]$Target = "." ,
    [Alias("df")]
    [int]$DisplayFiles = -1,
    [Alias("dd")]
    [int]$DisplayDirectories = -1
)

Import-Module "$PSScriptRoot\Lib\visual_utils\StorageDisplay.psm1"
Import-Module "$PSScriptRoot\Lib\visual_utils\DisplayHelper.psm1"

# Function to retrieve and prepare directory contents for display
function Get-DirectoryContents {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [PSCustomObject]$Configuration
    )

    # Get all items once for counting totals (using -Force like original counts)
    $allItemsForCount = Get-ChildItem -Path $Path -Force -ErrorAction SilentlyContinue # Add EA for robustness
    $totalFiles = 0
    $totalFolders = 0
    if ($allItemsForCount) { # Check if GCI returned anything
         $totalFiles = ($allItemsForCount | Where-Object { -not $_.PSIsContainer }).Count
         $totalFolders = ($allItemsForCount | Where-Object { $_.PSIsContainer }).Count
    }

    # Get items for display (without -Force, like original display)
    $itemsForDisplayRaw = Get-ChildItem -Path $Path -ErrorAction SilentlyContinue # Add EA for robustness

    # Build the display list according to config and original sort order
    $itemsToDisplay = @()
    if ($itemsForDisplayRaw) { # Check if GCI returned anything
        if ($Configuration.display.directories -eq 1) { # Access nested property
            $itemsToDisplay += $itemsForDisplayRaw | Where-Object { $_.PSIsContainer } | Sort-Object Name
        }
        if ($Configuration.display.files -eq 1) { # Access nested property
            $itemsToDisplay += $itemsForDisplayRaw | Where-Object { -not $_.PSIsContainer } | Sort-Object Name
        }
    }

    # Return results as an object
    return [PSCustomObject]@{
        ItemsToDisplay = $itemsToDisplay
        TotalFiles     = $totalFiles
        TotalFolders   = $totalFolders
    }
}

# Initialize global variables
if (-not $global:ASDPrevDir) { 
    $global:ASDPrevDir = @() 
}
$global:PoeLastListedPaths = $global:PoeLastListedPaths ?? @()

# --- Config Management ---
$configPath = Join-Path $PSScriptRoot ".config\settings.json"
$configDir = Split-Path $configPath -Parent

# Ensure config directory exists
if (-not (Test-Path $configDir)) {
    New-Item -ItemType Directory -Path $configDir -Force | Out-Null
}

# Load or initialize config
$defaultConfig = [PSCustomObject]@{
    display = [PSCustomObject]@{ # Use nested structure
        files       = 1
        directories = 1
    }
}
$config = $defaultConfig 
if (Test-Path $configPath) {
    try {
        $loadedConfig = Get-Content $configPath -Raw | ConvertFrom-Json -ErrorAction Stop

        $isValid = $true
        if ($null -eq $loadedConfig -or $null -eq $loadedConfig.display) {
            $isValid = $false
        } elseif ($null -eq $loadedConfig.display.files -or $null -eq $loadedConfig.display.directories) {
             # Check if the sub-properties exist (allow 0 as a valid value)
             $isValid = $false
        }

        if ($isValid) {
             $config = $loadedConfig # Use loaded config if valid
             # Ensure display object exists if loaded config was partial
             if ($null -eq $config.display) { $config.display = $defaultConfig.display }
             if ($null -eq $config.display.files) { $config.display.files = $defaultConfig.display.files }
             if ($null -eq $config.display.directories) { $config.display.directories = $defaultConfig.display.directories }

        } else {
            Write-Host "Config file '$configPath' is missing required 'display' properties or structure. Using defaults for display settings." -ForegroundColor Yellow
            # If partially valid, merge defaults carefully
            if ($null -ne $loadedConfig) {
                $config = $loadedConfig
                $config.display = $defaultConfig.display #
            } else {
                 $config = $defaultConfig 
            }
        }

    } catch {
        Write-Host "Invalid JSON in config file '$configPath'. Resetting to defaults. Error: $($_.Exception.Message)" -ForegroundColor Red
        $config = $defaultConfig
    }
}

# Update config
$needsSave = $false
if ($DisplayFiles -in 0,1) {
    if ($config.display.files -ne $DisplayFiles) {
        $config.display.files = $DisplayFiles
        $needsSave = $true
   }
} else {
   $DisplayFiles = $config.display.files
}
if ($DisplayDirectories -in 0,1) {
    if ($config.display.directories -ne $DisplayDirectories) {
        $config.display.directories = $DisplayDirectories
        $needsSave = $true
     }
} else {
    $DisplayDirectories = $config.display.directories
}
if ($needsSave) {
    try {
        $config | ConvertTo-Json -Depth 3 | Out-File $configPath -Force -Encoding UTF8 -ErrorAction Stop
    } catch {
         Write-Warning "Failed to save updated configuration to '$configPath': $($_.Exception.Message)"
    }
}

# Navigation Handling
$targetPath = $null

# Handle '-' (go back)
if ($Target -eq '-') {
    # Explicitly ensure we are working with an array copy
    $historyArray = @($global:ASDPrevDir)
    if ($historyArray.Count -eq 0) {
        Write-Error "No previous directory stored"
        exit 1
    }
    $prev = $historyArray[-1]
    try {
        Set-Location -LiteralPath $prev -ErrorAction Stop
        $global:ASDPrevDir = @($historyArray[0..($historyArray.Count - 2)])
        $targetPath = $PWD.Path 
    } catch {
        Write-Error "Failed to navigate back to: '$($prev)' - $($_.Exception.Message)"
        exit 1
    }
}

# Handle index-based navigation
if ($Target -match '^\d+$') {
    $IndexParam = [int]$Target

    if (-not $global:PoeLastListedPaths.Count) {
        Write-Error "No session index cache. Run 'asd' first."
        exit 1
    }

    $mapping = $global:PoeLastListedPaths | Where-Object Index -eq $IndexParam | Select-Object -First 1
    if (-not $mapping) {
        Write-Error "Index '$IndexParam' not found."
        exit 1
    }

    # Check if the path is a file or directory
    $mappingItem = $null
    try {
        $mappingItem = Get-Item -LiteralPath $mapping.Path -ErrorAction Stop
    } catch {
        Write-Error "Path not found or inaccessible: $($mapping.Path)"
        exit 1
    }

    if ($mappingItem.PSIsContainer) {  # It's a directory
        $currentBeforeChange = $PWD.Path
        try {
            Set-Location -LiteralPath $mapping.Path -ErrorAction Stop
            $targetPath = $PWD.Path
        } catch {
            Write-Error "Failed to navigate to path: $($mapping.Path)"
            exit 1
        }
        if ($PWD.Path -ne $currentBeforeChange) {
            $global:ASDPrevDir = @($global:ASDPrevDir) + $currentBeforeChange | Select-Object -Last 4
        }
    } else {  # It's a file
        Start-Process -FilePath $mapping.Path
        exit 0
    }
}

# Handle direct paths
if (-not $targetPath) {
    try {
        $resolvedPath = Resolve-Path -LiteralPath $Target -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $resolvedPath.Path -PathType Container)) {
            Write-Host "Error: Path is not a valid folder - $($resolvedPath.Path)" -ForegroundColor Red
            exit 1
        }
        $targetPath = $resolvedPath.Path
        $currentBeforeChange = $PWD.Path
        Set-Location -LiteralPath $targetPath
        if ($PWD.Path -ne $currentBeforeChange) {
            $global:ASDPrevDir = @($global:ASDPrevDir) + $currentBeforeChange | Select-Object -Last 4
        }
    } catch {
        Write-Host "Error: Path not found or invalid - $Target" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor DarkRed
        exit 1
    }
}

# Fallback to current directory if no path was set
if (-not $targetPath) {
    $targetPath = $PWD.Path
}

# --- Get Directory Contents ---
# Call the local function to get items and totals
$directoryData = Get-DirectoryContents -Path $targetPath -Configuration $config

# Extract results
$itemsToDisplay = $directoryData.ItemsToDisplay
$totalFiles = $directoryData.TotalFiles
$totalFolders = $directoryData.TotalFolders

Write-Host $targetPath -ForegroundColor DarkGray
Write-Host ""

# Update global cache
$indexCounter = 0 
$global:PoeLastListedPaths = $itemsToDisplay | ForEach-Object {
    $indexCounter++ # Increment index for each item
    [PSCustomObject]@{
        Index        = $indexCounter
        Path         = $_.FullName
        CustomName   = $_.Name
        VariableInfo = @{
            Name = $_.Name
            Type = if ($_.PSIsContainer) { "FolderName" } else { "FileName" }
        } | ConvertTo-Json -Compress
    }
}

# --- Display Section ---
$ASDBorderColor = "Blue"
$ASDIndexColor = "DarkYellow" # Color for "[1]" part
$ASDFolderColor = "Gray"      # Color for folder names
$ASDFileColor = "Cyan"      # Color for file names

$ASDShowBorder = $true

if ($itemsToDisplay.Count -gt 0) {
    $windowWidth = [Math]::Min([Console]::WindowWidth, 120)

    # Get structured data and layout info
    $formatResult = Format-ItemList -Items $itemsToDisplay -WindowWidth $windowWidth
    $structuredItems = $formatResult.StructuredItems
    $columnCount = $formatResult.ColumnCount
    $totalWidthPerItem = $formatResult.TotalWidthPerItem # Width allocated per item

    # Calculate total width needed *inside* the border
    $maxContentWidth = $totalWidthPerItem * $columnCount

    # --- Border handling (keep as is, uses maxContentWidth now) ---
    if ($ASDShowBorder) {
        $borderPadding = 4  # 2 characters per side for " │ " ..." │"
        $borderWidth = $maxContentWidth + 2 # +2 for the spaces inside │...│
        $horizontalBorder = "┌$('─' * $borderWidth)┐"
        $verticalBorder = "│"
    }
    # --- End Border handling ---

    # Get the structured rows for display
    $formattedRows = Get-FormattedRows @formatResult # Pass hashtable via splatting

    # --- Display output ---
    if ($ASDShowBorder) {
        Write-Host $horizontalBorder -ForegroundColor $ASDBorderColor
    }

    # Loop through rows of structured items
    foreach ($row in $formattedRows) {
        if ($ASDShowBorder) {
            Write-Host $verticalBorder -NoNewline -ForegroundColor $ASDBorderColor
            Write-Host " " -NoNewline # Space after left border
        }

        # Process each item in the current row
        $currentLineContentLength = 0
        for ($i = 0; $i -lt $columnCount; $i++) {
            if ($i -lt $row.Count) {
                $item = $row[$i]

                # Determine color for the name
                $nameColor = if ($item.IsDirectory) { $ASDFolderColor } else { $ASDFileColor }

                # Write Index (padded)
                $indexPadded = $item.IndexString.PadRight($item.MaxIndexLength)
                Write-Host $indexPadded -NoNewline -ForegroundColor $ASDIndexColor

                # Write Space separator
                Write-Host " " -NoNewline

                # Write Name (padded to its allocated space)
                # Calculate current visual width of the name string
                $nameVisualWidth = Get-VisualWidth $item.NameString
                # Calculate padding spaces needed based on visual width vs allocated character space
                $namePaddingCount = [Math]::Max(0, $item.MaxNameLength - $nameVisualWidth)
                $namePadded = $item.NameString + (' ' * $namePaddingCount)

                Write-Host $namePadded -NoNewline -ForegroundColor $nameColor

                # Track the length used by this item column
                $currentLineContentLength += $totalWidthPerItem
            } else {
                 # If fewer items in this row than columns, add padding for empty columns
                 Write-Host (' ' * $totalWidthPerItem) -NoNewline
                 $currentLineContentLength += $totalWidthPerItem
            }
        }

        if ($ASDShowBorder) {
            Write-Host " " -NoNewline # Space before right border
            Write-Host $verticalBorder -ForegroundColor $ASDBorderColor
        } else {
             Write-Host # Newline if no border
        }
    } # End foreach row

    if ($ASDShowBorder) {
        Write-Host "└$('─' * $borderWidth)┘" -ForegroundColor $ASDBorderColor
    }
    Write-DisplayFooter -TotalFiles $totalFiles -TotalFolders $totalFolders -Path $targetPath
}
else {
    Write-DisplayFooter -TotalFiles $totalFiles -TotalFolders $totalFolders -Path $targetPath
}