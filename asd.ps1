param(
    [Parameter(Position=0)]
    [string]$Target = "." 
)

Import-Module "$PSScriptRoot\Lib\visual_utils\StorageDisplay.psm1"

# Handle index-based navigation
if ($Target -match '^\d+$') {
    $IndexParam = [int]$Target

    if (-not $global:PoeLastListedPaths) {
        Write-Error "No session index cache. Run 'asd' first to populate indices."
        exit 1
    }

    $mapping = $global:PoeLastListedPaths | Where-Object Index -eq $IndexParam | Select-Object -First 1
    if (-not $mapping) {
        Write-Error "Index '$IndexParam' not found in last listing."
        exit 1
    }

    Set-Location -LiteralPath $mapping.Path
    & $PSCommandPath  # Re-run asd.ps1 in the new directory
    exit
}

# Resolve the path and check if it exists
try {
    $resolvedPath = Resolve-Path -LiteralPath $Target -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $resolvedPath.Path -PathType Container)) {
        Write-Host "Error: Path is not a valid folder - $($resolvedPath.Path)" -ForegroundColor Red
        exit 1
    }
    $targetPath = $resolvedPath.Path # Use the fully qualified path string
} catch {
    Write-Host "Error: Path not found or invalid - $Target" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor DarkRed
    exit 1
}

# --- Folder Listing Logic ---

# Get sorted directories
$folders = Get-ChildItem -Path $targetPath -Directory | Sort-Object Name
$global:PoeLastListedPaths = @()
for ($i = 0; $i -lt $folders.Count; $i++) {
    $folder = $folders[$i]
    $global:PoeLastListedPaths += [PSCustomObject]@{
        Index = $i + 1
        Path = $folder.FullName
        CustomName = $folder.Name  # Use folder name as CustomName
        VariableInfo = [PSCustomObject]@{
            Name = $folder.Name
            Type = "FolderName"
        }
    }
}

# Display header

Write-Host "$($folders.Count) Folders in path: " -NoNewline -ForegroundColor DarkGray
Write-Host $targetPath -ForegroundColor DarkGray
Write-Host ""

if ($folders.Count -gt 0) {
    # Calculate formatting parameters
    $maxIndexLength = "[$($folders.Count)]".Length
    $maxNameLength = ($folders.Name | Measure-Object -Maximum -Property Length).Maximum
    $maxNameLength = [Math]::Max($maxNameLength, 5) 
    $totalWidth = $maxIndexLength + $maxNameLength + 3

    # Calculate column count
    $windowWidth = [Math]::Min([Console]::WindowWidth, 120)
    $columnCount = [Math]::Max(1, [Math]::Min(([Math]::Floor($windowWidth / $totalWidth)), 8))

    # Create formatted strings with aligned indexes
    $formattedFolders = @()
    for ($i = 0; $i -lt $folders.Count; $i++) {
        $index = $i + 1
        $indexStr = "[$index]".PadRight($maxIndexLength)
        $formattedFolders += "$indexStr $($folders[$i].Name)"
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
    Write-Host "No folders found in this path." -ForegroundColor DarkGray
}

Write-Host "" 
Write-StorageInfo -Path $PWD.Path
$separator = "─" * ([Math]::Min([Console]::WindowWidth, 120) - 1)
Write-Host $separator -ForegroundColor DarkGray