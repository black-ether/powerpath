param(
    [string]$Path = "."
)

# Resolve the path and check if it exists
try {
    $resolvedPath = Resolve-Path -Path $Path -ErrorAction Stop
    if (-not (Test-Path -Path $resolvedPath.Path -PathType Container)) {
        Write-Host "Error: Path is not a valid folder - $($resolvedPath.Path)" -ForegroundColor Red
        exit 1
    }
    $targetPath = $resolvedPath.Path # Use the fully qualified path string
} catch {
    Write-Host "Error: Path not found or invalid - $Path" -ForegroundColor Red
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
$separator = "─" * ([Math]::Min([Console]::WindowWidth, 120) - 1)
Write-Host $separator -ForegroundColor DarkGray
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

# --- Size Calculation and Progress Bar Logic ---

function Get-FolderSize {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$Path = (Get-Location).Path
    )

    try {
        $fso = New-Object -ComObject Scripting.FileSystemObject
        $folder = $fso.GetFolder($Path)
        $sizeBytes = $folder.Size

        if ($sizeBytes -lt 1KB) { "{0:N2} KB" -f ($sizeBytes/1KB) }
        elseif ($sizeBytes -lt 1MB) { "{0} KB" -f [math]::Round($sizeBytes/1KB) }
        elseif ($sizeBytes -lt 1GB) { "{0} MB" -f [math]::Round($sizeBytes/1MB) }
        else { "{0} GB" -f [math]::Round($sizeBytes/1GB) }
    }
    catch { $null }
}

function Show-StorageInfo {
    param(
        [string]$targetPath = (Get-Location).Path
    )

    # Check if we're at a root drive
    if ($targetPath -match '^[A-Z]:\\$') {
        $drive = Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Root -eq $targetPath }
        if (-not $drive) {
            Write-Warning "Drive $targetPath not found"
            return
        }

        $total = $drive.Used + $drive.Free
        if ($total -le 0) {
            Write-Warning "No storage information available for $targetPath"
            return
        }

        $usedPercent = [math]::Round(($drive.Used / $total) * 100)
        $barLength = 10
        $filled = '█' * [math]::Round(($usedPercent / 100) * $barLength)
        $empty = '░' * ($barLength - $filled.Length)
        
        Write-Host ("{0}: [{1}{2}] {3}% used ({4} GB free / {5} GB total)" -f 
            $drive.Name,
            $filled,
            $empty,
            $usedPercent,
            [math]::Round($drive.Free / 1GB, 1),
            [math]::Round($total / 1GB, 1))
    }
    else {
        # Handle regular folder
        $folderSizeStr = Get-FolderSize -Path $targetPath
        $item = Get-Item -Path $targetPath -ErrorAction SilentlyContinue
        if (-not $item) {
            Write-Warning "Unable to access path: $targetPath"
            return
        }
        $driveLetter = $item.PSDrive.Name.ToUpper()

        try {
            $drive = Get-PSDrive -Name $driveLetter -PSProvider FileSystem
            $totalDrive = $drive.Used + $drive.Free
            $fso = New-Object -ComObject Scripting.FileSystemObject
            $folder = $fso.GetFolder($targetPath)
            $folderSize = $folder.Size

            if ($totalDrive -gt 0) {
                $percent = [math]::Round(($folderSize/$totalDrive)*100, 1)
                $barLength = 10
                $filled = '█' * [math]::Round($percent/(100/$barLength))
                $empty = '░' * ($barLength - $filled.Length)
                
                Write-Host (" {4}  [{1}{2}] {3}% of drive used" -f 
                    (Split-Path $targetPath -Leaf),
                    $filled,
                    $empty,
                    $percent,
                    $folderSizeStr) -ForegroundColor DarkGray
            }
            else {
                Write-Host "Folder size: $folderSizeStr"
            }
        }
        catch {
            Write-Warning "Error processing storage information: $($_.Exception.Message)"
        }
    }
}
Show-StorageInfo "$PWD" # For current folder
