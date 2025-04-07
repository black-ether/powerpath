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

# Display header
Write-Host $targetPath -ForegroundColor DarkGray
Write-Host ""

# Calculate formatting parameters
if ($itemsToDisplay.Count -gt 0) {
    $maxIndexLength = "[$($itemsToDisplay.Count)]".Length
    $maxNameLength = ($itemsToDisplay.Name | Measure-Object -Maximum -Property Length).Maximum
    $maxNameLength = [Math]::Max($maxNameLength, 5) 
    $totalWidth = $maxIndexLength + $maxNameLength + 3

    # Calculate column count
    $windowWidth = [Math]::Min([Console]::WindowWidth, 120)
    $columnCount = [Math]::Max(1, [Math]::Min(([Math]::Floor($windowWidth / $totalWidth)), 8))

    # Create formatted strings with aligned indexes
    $formattedFolders = @()
    for ($i = 0; $i -lt $itemsToDisplay.Count; $i++) {
        $index = $i + 1
        $indexStr = "[$index]".PadRight($maxIndexLength)
        $formattedFolders += "$indexStr $($itemsToDisplay[$i].Name)"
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
Write-Host "$($files.Count) Files, $($folders.Count) Folders     " -NoNewline -ForegroundColor DarkGray
Write-StorageInfo -Path $PWD.Path
$separator = "─" * ([Math]::Min([Console]::WindowWidth, 120) - 1)
Write-Host $separator -ForegroundColor DarkGray