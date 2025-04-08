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
    DisplayFiles = 1
    DisplayDirectories = 1
}
$config = $defaultConfig 
if (Test-Path $configPath) {
    try {
        $config = Get-Content $configPath -Raw | ConvertFrom-Json -ErrorAction Stop 
        if ($null -eq $config.DisplayFiles -or $null -eq $config.DisplayDirectories) {
            Write-Host "Config file '$configPath' is missing required properties. Resetting to defaults." -ForegroundColor Yellow
            $config = $defaultConfig
        }
    } catch {
        Write-Host "Invalid config file '$configPath'. Resetting to defaults. Error: $($_.Exception.Message)" -ForegroundColor Red
        $config = $defaultConfig 
    }
} 

# Update config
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

# --- Folder Listing Logic ---
$allItemsForCount = Get-ChildItem -Path $targetPath -Force 
$totalFiles = ($allItemsForCount | Where-Object { -not $_.PSIsContainer }).Count
$totalFolders = ($allItemsForCount | Where-Object { $_.PSIsContainer }).Count

# Get items for display (without -Force, like original display)
$itemsForDisplay = Get-ChildItem -Path $targetPath 

# Build the display list according to config and original sort order
$itemsToDisplay = @()
if ($config.DisplayDirectories -eq 1) {
    $itemsToDisplay += $itemsForDisplay | Where-Object { $_.PSIsContainer } | Sort-Object Name
}
if ($config.DisplayFiles -eq 1) {
    $itemsToDisplay += $itemsForDisplay | Where-Object { -not $_.PSIsContainer } | Sort-Object Name
}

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
if ($itemsToDisplay.Count -gt 0) {
    $windowWidth = [Math]::Min([Console]::WindowWidth, 120)
    $formatResult = Format-ItemList -Items $itemsToDisplay -WindowWidth $windowWidth
    Write-FormattedColumns @formatResult
    Write-DisplayFooter -TotalFiles $totalFiles -TotalFolders $totalFolders -Path $targetPath
} else {
    Write-Host "No items to display." -ForegroundColor DarkGray
}