param(
    [Parameter(Position=0)]
    [string]$Target = "." ,
    [Alias("df")]
    [int]$DisplayFiles = -1,
    [Alias("dd")]
    [int]$DisplayDirectories = -1,
    [Alias("a")]
    [switch]$ShowAll,
    [Parameter(HelpMessage = "Sort items by: name, dm (date modified), dc (date created), s (size), t (file type).")]
    [ValidateSet('name', 'dm', 'dc', 's', 't')]
    [string]$Sort = "name"
)

Import-Module "$PSScriptRoot\Lib\visual_utils\StorageDisplay.psm1"
Import-Module "$PSScriptRoot\Lib\visual_utils\DisplayHelper.psm1"
Import-Module "$PSScriptRoot\Lib\ConfigHelper.psm1" 


# Initialize global variables
if (-not $global:ASDPrevDir) { 
    $global:ASDPrevDir = @() 
}
if ($null -eq $global:PowerPathLastListedPaths) {
    $global:PowerPathLastListedPaths = @()
}
if (-not $global:PSBoundParameters.ContainsKey('LastListSource')) {
    $global:LastListSource = $null # Or 'none', ''
}

# Load or initialize config
$defaultConfig = [PSCustomObject]@{
    display = [PSCustomObject]@{
        files       = 1
        directories = 1
        showBorder  = $true
        showpath     = $true
        showsize     = $true
        counter      = $true
        colors      = [PSCustomObject]@{ 
            border = "Blue"
            index  = "DarkYellow"
            folder = "Gray"          
            file   = "Cyan"          
        }
    }
}
# --- Config Management ---
# Get the effective configuration, considering defaults, saved file, and command-line params
$configResult = Get-ASDConfiguration -ScriptRoot $PSScriptRoot `
                                      -DefaultConfig $defaultConfig `
                                      -DisplayFilesParam $DisplayFiles `
                                      -DisplayDirsParam $DisplayDirectories

# Extract the final config object to use
$config = $configResult.EffectiveConfig

# Save the configuration ONLY if command-line parameters caused a change
if ($configResult.NeedsSave) {
    Save-ASDConfiguration -ScriptRoot $PSScriptRoot -Configuration $config
}

# Ensure script variables reflect the FINAL config values (important if -df/-dd weren't used)
$DisplayFiles = $config.display.files
$DisplayDirectories = $config.display.directories

# --- Navigation Handling ---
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
    $mapping = $null

    if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0) {
        Write-Error "No items listed in the current session. Run 'asd' or 'pp ls' first."
        exit 1
    }

    $mapping = $global:LastListedPaths | Where-Object Index -eq $IndexParam | Select-Object -First 1
    if (-not $mapping) {
        Write-Error "Index '$IndexParam' not found in the last listed items (Source: $($global:LastListSource))."

        exit 1
    }

    # Check if the path is a file or directory
    $mappingItem = $null
    try {
        $mappingItem = Get-Item -LiteralPath $mapping.Path -Force -ErrorAction Stop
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
            $global:ASDPrevDir = (@($global:ASDPrevDir | ForEach-Object { $_.ToString() }) + $currentBeforeChange) | Select-Object -Last 4
        }
    } else {  # It's a file
        Invoke-Item -LiteralPath $mapping.Path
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
            $global:ASDPrevDir = (@($global:ASDPrevDir | ForEach-Object { $_.ToString() }) + $currentBeforeChange) | Select-Object -Last 4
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
if ($targetPath) {
    # ... (Get-DirectoryContents call remains the same) ...
    $directoryData = Get-DirectoryContents -LiteralPath $targetPath `
                                           -Configuration $config `
                                           -SortBy $Sort `
                                           -ShowAll:$ShowAll

    $itemsToDisplay = @($directoryData.ItemsToDisplay)
    $totalFiles = $directoryData.TotalFiles
    $totalFolders = $directoryData.TotalFolders

    if ($config.display.showpath) {
        Write-Host $targetPath -ForegroundColor DarkGray
        Write-Host ""
    }

    # Update the SINGLE global cache and set the SOURCE <--- MODIFIED SECTION
    $indexCounter = 0
    $global:LastListedPaths = $itemsToDisplay | ForEach-Object {
        $indexCounter++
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
    # Set the source indicator
    $global:LastListSource = 'asd'

    # Call the dedicated display function from the imported module
    Write-FormattedListDisplay -ItemsToDisplay $itemsToDisplay `
                            -TotalFiles $totalFiles `
                            -TotalFolders $totalFolders `
                            -TargetPath $targetPath `
                            -BorderColor $config.display.colors.border `
                            -IndexColor $config.display.colors.index `
                            -FolderColor $config.display.colors.folder `
                            -FileColor $config.display.colors.file `
                            -ShowBorder $config.display.showBorder `
                            -ShowSize $config.display.showsize `
                            -ShowCounter $config.display.counter
}