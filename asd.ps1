param(
    [Parameter(Position=0)]
    [string]$Target = "." ,

    [Alias("df")]
    [int]$DisplayFiles = -1,
    
    [Alias("dd")]
    [int]$DisplayDirectories = -1
)

Import-Module "$PSScriptRoot\Lib\visual_utils\StorageDisplay.psm1"

# Initialize global variables if not set
$global:ASDPrevDir = $global:ASDPrevDir ?? @()
$global:PoeLastListedPaths = $global:PoeLastListedPaths ?? @()

# --- Config Management ---
$configPath = Join-Path $PSScriptRoot ".config\settings.json"

# Ensure config directory exists
if (-not (Test-Path (Split-Path $configPath -Parent))) {
    New-Item -ItemType Directory -Path (Split-Path $configPath -Parent) -Force | Out-Null
}

# Load or initialize config
try {
    $config = if (Test-Path $configPath) {
        Get-Content $configPath -Raw | ConvertFrom-Json
    } else {
        [PSCustomObject]@{
            DisplayFiles = 1
            DisplayDirectories = 1
        }
    }
} catch {
    Write-Host "Invalid config, resetting to defaults" -ForegroundColor Red
    $config = [PSCustomObject]@{
        DisplayFiles = 1
        DisplayDirectories = 1
    }
}

# Update config if valid parameters provided
$needsSave = $false
if ($DisplayFiles -in 0,1) {
    $config.DisplayFiles = $DisplayFiles
    $needsSave = $true
}
if ($DisplayDirectories -in 0,1) {
    $config.DisplayDirectories = $DisplayDirectories
    $needsSave = $true
}
if ($needsSave) {
    $config | ConvertTo-Json | Out-File $configPath -Force
}


# Handle '-' (go back)
if ($Target -eq '-') {
    if ($global:ASDPrevDir.Count -eq 0) {
        Write-Error "No previous directory stored"
        exit 1
    }
    $prev = $global:ASDPrevDir[-1]
    try {
        Set-Location -LiteralPath $prev -ErrorAction Stop
    } catch {
        Write-Error "Failed to navigate back to: $prev"
        exit 1
    }
    $global:ASDPrevDir = $global:ASDPrevDir[0..($global:ASDPrevDir.Count - 2)]
    & $PSCommandPath
    exit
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

    # Record previous directory before changing
    $currentBeforeChange = $PWD.Path
    try {
        Set-Location -LiteralPath $mapping.Path -ErrorAction Stop
    } catch {
        Write-Error "Failed to navigate to path: $($mapping.Path)"
        exit 1
    }
    # Add to stack *before* re-running (avoids recursion)
    if ($PWD.Path -ne $currentBeforeChange) {
        $global:ASDPrevDir += $currentBeforeChange
        $global:ASDPrevDir = $global:ASDPrevDir | Select-Object -Last 4
    }
    & $PSCommandPath
    exit
}

# Handle direct paths (e.g., 'asd D:\')
try {
    $resolvedPath = Resolve-Path -LiteralPath $Target -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $resolvedPath.Path -PathType Container)) {
        Write-Host "Error: Path is not a valid folder - $($resolvedPath.Path)" -ForegroundColor Red
        exit 1
    }
    $targetPath = $resolvedPath.Path # Use the fully qualified path string
    $currentBeforeChange = $PWD.Path
    Set-Location -LiteralPath $targetPath
    if ($PWD.Path -ne $currentBeforeChange) {
        $global:ASDPrevDir += $currentBeforeChange
        $global:ASDPrevDir = $global:ASDPrevDir | Select-Object -Last 4
    }
} catch {
    Write-Host "Error: Path not found or invalid - $Target" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor DarkRed
    exit 1
}

# --- Folder Listing Logic ---

# Get sorted directories
$showFiles = $config.DisplayFiles -eq 1
$showFolders = $config.DisplayDirectories -eq 1

$folders = if ($showFolders) { Get-ChildItem -Path $targetPath -Directory | Sort-Object Name } else { @() }
$files = if ($showFiles) { Get-ChildItem -Path $targetPath -File | Sort-Object Name } else { @() }
$itemsToDisplay = @($folders) + @($files)
# Calculate actual total files and folders (including hidden)
$totalFiles = (Get-ChildItem -Path $targetPath -File -Force).Count
$totalFolders = (Get-ChildItem -Path $targetPath -Directory -Force).Count


$global:PoeLastListedPaths = @()
for ($i = 0; $i -lt $itemsToDisplay.Count; $i++) {
    $item = $itemsToDisplay[$i]
    $global:PoeLastListedPaths += [PSCustomObject]@{
        Index          = $i + 1
        Path           = $item.FullName
        CustomName     = $item.Name
        VariableInfo   = @{
            Name = $item.Name
            Type = if ($item.PSIsContainer) { "FolderName" } else { "FileName" }
        } | ConvertTo-Json -Compress  
    }
}

function Get-VisualWidth {
    param (
        [string]$str
    )
    $width = 0
    foreach ($char in $str.ToCharArray()) {
        $codePoint = [int][char]$char
        # Check for wide characters (CJK, Hangul, etc.)
        if (
            ($codePoint -ge 0x4E00 -and $codePoint -le 0x9FFF) -or  # CJK Unified Ideographs
            ($codePoint -ge 0xAC00 -and $codePoint -le 0xD7AF) -or  # Hangul Syllables
            ($codePoint -ge 0xF900 -and $codePoint -le 0xFAFF) -or  # CJK Compatibility Ideographs
            ($codePoint -ge 0xFF00 -and $codePoint -le 0xFFEF)      # Fullwidth Forms
        ) {
            $width += 2  # Wide character takes 2 units
        } else {
            $width += 1  # Narrow character takes 1 unit
        }
    }
    return $width
}

# Display header
Write-Host $targetPath -ForegroundColor DarkGray
Write-Host ""

# Calculate formatting parameters
if ($itemsToDisplay.Count -gt 0) {
    $maxIndexLength = "[$($itemsToDisplay.Count)]".Length
    $maxNameLength = 18
    $totalWidth = $maxIndexLength + 1 + $maxNameLength

    # Calculate column count
    $windowWidth = [Math]::Min([Console]::WindowWidth, 120)
    $columnCount = [Math]::Max(1, [Math]::Min(([Math]::Floor($windowWidth / $totalWidth)), 8))

    # Create formatted strings with aligned indexes
    $formattedFolders = @()
    for ($i = 0; $i -lt $itemsToDisplay.Count; $i++) {
        $index = $i + 1
        $indexStr = "[$index]".PadRight($maxIndexLength)
        # Truncate name based on visual width and language detection
        $name = $itemsToDisplay[$i].Name

        # Detect if the name contains wide characters (non-English)
        $hasWideChars = $false
        foreach ($char in $name.ToCharArray()) {
            $codePoint = [int][char]$char
            if (
                ($codePoint -ge 0x4E00 -and $codePoint -le 0x9FFF) -or
                ($codePoint -ge 0xAC00 -and $codePoint -le 0xD7AF) -or
                ($codePoint -ge 0xF900 -and $codePoint -le 0xFAFF) -or
                ($codePoint -ge 0xFF00 -and $codePoint -le 0xFFEF)
            ) {
                $hasWideChars = $true
                break
            }
        }

        # Set max visual width based on language
        if ($hasWideChars) {
            $maxVisualWidth = 14  # Shorter for non-English (e.g., 7 wide chars + "...")
        } else {
            $maxVisualWidth = 17  # Longer for English
        }

        $ellipsisWidth = 3  # "..." takes 3 narrow units
        $visualWidth = Get-VisualWidth -str $name

        if ($visualWidth -gt $maxVisualWidth) {
            $remainingWidth = $maxVisualWidth - $ellipsisWidth
            $truncated = ""
            $currentWidth = 0
            foreach ($char in $name.ToCharArray()) {
                $charCode = [int][char]$char
                $charWidth = if (
                    ($charCode -ge 0x4E00 -and $charCode -le 0x9FFF) -or
                    ($charCode -ge 0xAC00 -and $charCode -le 0xD7AF) -or
                    ($charCode -ge 0xF900 -and $charCode -le 0xFAFF) -or
                    ($charCode -ge 0xFF00 -and $charCode -le 0xFFEF)
                ) { 2 } else { 1 }
                
                if ($currentWidth + $charWidth -le $remainingWidth) {
                    $truncated += $char
                    $currentWidth += $charWidth
                } else {
                    break
                }
            }
            $truncated += "..."
            $truncatedName = $truncated
        } else {
            $truncatedName = $name
        }

        # Add formatted entry to the array
        $formattedFolders += "$indexStr $truncatedName"
    }

    # Manual column display
    $itemsPerColumn = [Math]::Ceiling($formattedFolders.Count / $columnCount)
    for ($row = 0; $row -lt $itemsPerColumn; $row++) {
        $line = ""
        for ($col = 0; $col -lt $columnCount; $col++) {
            $index = $row + ($col * $itemsPerColumn)
            if ($index -lt $formattedFolders.Count) {
                $line += $formattedFolders[$index].PadRight($totalWidth)
            }
        }
        Write-Host $line -ForegroundColor DarkYellow
    }
} else {
    Write-Host "No items to display." -ForegroundColor DarkGray
}

Write-Host "" 
Write-Host "$totalFiles Files, $totalFolders Folders     " -NoNewline -ForegroundColor DarkGray
Write-StorageInfo -Path $PWD.Path
Write-Host ""
$separator = "─" * ([Math]::Min([Console]::WindowWidth, 120) - 1)
Write-Host $separator -ForegroundColor DarkGray