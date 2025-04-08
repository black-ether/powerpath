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
$showFiles = $config.DisplayFiles -eq 1
$showFolders = $config.DisplayDirectories -eq 1

$folders = if ($showFolders) { Get-ChildItem -Path $targetPath -Directory | Sort-Object Name } else { @() }
$files = if ($showFiles) { Get-ChildItem -Path $targetPath -File | Sort-Object Name } else { @() }
$itemsToDisplay = @($folders) + @($files)

# Calculate totals
$totalFiles = (Get-ChildItem -Path $targetPath -File -Force).Count
$totalFolders = (Get-ChildItem -Path $targetPath -Directory -Force).Count

Write-Host $targetPath -ForegroundColor DarkGray
Write-Host ""

# Update global cache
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

# --- Display Section ---
if ($itemsToDisplay.Count -gt 0) {
    $windowWidth = [Math]::Min([Console]::WindowWidth, 120)
    $formatResult = Format-ItemList -Items $itemsToDisplay -WindowWidth $windowWidth
    Write-FormattedColumns @formatResult
    Write-DisplayFooter -TotalFiles $totalFiles -TotalFolders $totalFolders -Path $targetPath
} else {
    Write-Host "No items to display." -ForegroundColor DarkGray
}