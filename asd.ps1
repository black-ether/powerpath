param(
    [Parameter(Position=0)]
    [string]$Target = "." ,
    [Alias("df")]
    [int]$DisplayFiles = -1,
    [Alias("dd")]
    [int]$DisplayDirectories = -1,
    [Alias("a")]
    [switch]$ShowAll,
    [Parameter(HelpMessage = "Sort items by: n(name), dm (date modified), dc (date created), s (size), t (file type).")]
    [ValidateSet('n', 'nd',       # Name Ascending, Name Descending
                 'dm', 'dmd',       # Date Modified Ascending, Date Modified Descending
                 'dc', 'dcd',       # Date Created Ascending, Date Created Descending
                 's',              # Size Descending (Kept 's' as descending per common usage)
                 't',              # Type (Folders first, then files by extension, then name)
                 'la', 'lad'       # Last Access Ascending, Last Access Descending
                )]
    [string]$Sort = "dmd",
    [Alias('s')]
    [switch]$ShowSize,
    [Alias('c')]
    [switch]$Copy,
    [Alias('help')]
    [switch]$h 
)

Import-Module "$PSScriptRoot\Lib\visual_utils\StorageDisplay.psm1"
Import-Module "$PSScriptRoot\Lib\visual_utils\DisplayHelper.psm1"
Import-Module "$PSScriptRoot\Lib\ConfigHelper.psm1" 


# Initialize global variables
if (-not $global:ASDPrevDir) { 
    $global:ASDPrevDir = @() 
}
# if ($null -eq $global:PowerPathLastListedPaths) {
#     $global:PowerPathLastListedPaths = @()
# }
if (-not $global:PSBoundParameters.ContainsKey('LastListSource')) {
    $global:LastListSource = $null # Or 'none', ''
}
if ($null -eq $global:LastIndexCount) {
    $global:LastIndexCount = 0
}

function Show-AsdHelp {
    # ANSI Escape Codes & Styles
    $b = "$([char]0x1b)"   # ANSI Escape character
    $e = "$([char]0x1b)[0m"   # ANSI Reset code

    # Minimal Styles Requested
    $title = "1;37;41m" # Style for Title: Bold White text on Red background
    $h1    = "1;30;43m" # Style for H1 headers: Bold Black text on Yellow background
    $cmd   = "1;33m"    # Style for Commands/Paths: Bold Yellow text

    $hconfigPath = "$PSScriptRoot\.config\asd_settings.json"

    # --- Help Output ---
    Write-Host "" # Start with a blank line

    # Use a Here-String for the main content block
    Write-Host @"
$b[${title} asd - Auto-Switch Directory ⚡ | Version RED.1 $e
=================================================================
$b[${h1}DESCRIPTION:$e
    Quickly list and jump into directories or open files using 
    index-based navigation.

$b[${h1}USAGE:$e
    $b[${cmd}asd$e                     List files/folders with index
    $b[${cmd}asd <index>$e             cd/open item by index
    $b[${cmd}asd -c <index>$e          Copy item to clipboard (file/folder itself)
    $b[${cmd}asd .. | ~ | - $e         Standard cd-like navigation
    $b[${cmd}asd <pp_index>$e          Jump to a bookmarked path from PowerPath list

$b[${h1}FLAGS:$e
    $b[${cmd}-a$e                     Show all (including hidden)
    $b[${cmd}-df <0|1>$e              Toggle file display (0 = hide, 1 = show)
    $b[${cmd}-dd <0|1>$e              Toggle directory display (0 = hide, 1 = show)
    $b[${cmd}-ShowSize, -s$e           Calculate and display the storage summary
    $b[${cmd}-sort <mode>$e           Sort output. Keys: 

                            - s: Size
                            - t : File Extension      
                            - n, nd: Name Ascending, Descending
                            - la, lad: Last Access Ascending, Descending
                            - dc, dcd: Date Created Ascending, Descending
                            - dm, dmd: Date Modified Ascending, Descending (Default)

$b[${h1}CONFIG:$e
    Edit $b[${cmd} $hconfigPath $e to customize:
      colors, borders, path/header/footer and file display

$b[${h1}EXAMPLES:$e

    $b[${cmd}asd -a$e                List all items (inc. hidden)
    $b[${cmd}asd 3$e                 cd into item #3
    $b[${cmd}asd -c 3$e              Copy item #3 to the clipboard
    $b[${cmd}asd -sort s$e           Sort by size (largest first)

=================================================================
MIT License (c) 2025 Black-Ether (JoJo)
"@
}
if ($h) {
    Show-AsdHelp
    exit
}

# Load or initialize config
$defaultConfig = [PSCustomObject]@{
    display = [PSCustomObject]@{
        files       = 1
        directories = 1
        layoutMode = "fixed"
        "fixedColumns"= 3
        showBorder  = $true
        showpath     = $true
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

if ($Copy -and $Target -notmatch '^\d+$') {
    Write-Error "asd -c expects an index from the latest listing, e.g. asd -c 1"
    exit 2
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

    if ($Copy) {
        # Copy the file/folder itself to the clipboard (paste into
        # Explorer/Finder/file manager/browser), like bash asd -c.
        try {
            if ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') {
                Add-Type -AssemblyName System.Windows.Forms
                $files = New-Object System.Collections.Specialized.StringCollection
                [void]$files.Add($mapping.Path)
                [System.Windows.Forms.Clipboard]::SetFileDropList($files)
            } elseif ($IsMacOS) {
                $env:POWERPATH_ASD_COPY_PATH = $mapping.Path
                & osascript -e 'set the clipboard to POSIX file (system attribute "POWERPATH_ASD_COPY_PATH")' | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "osascript failed" }
            } elseif ($IsLinux) {
                $uri = 'file://' + [uri]::EscapeUriString($mapping.Path)
                if ($env:WAYLAND_DISPLAY -and (Get-Command wl-copy -ErrorAction SilentlyContinue)) {
                    "$uri`r`n" | & wl-copy --type text/uri-list
                } elseif (Get-Command xclip -ErrorAction SilentlyContinue) {
                    "$uri`r`n" | & xclip -selection clipboard -t text/uri-list
                } else {
                    throw "no clipboard tool found (install wl-copy or xclip)"
                }
                if ($LASTEXITCODE -ne 0) { throw "clipboard tool failed" }
            } else {
                throw "unsupported OS for clipboard copy"
            }
        } catch {
            Write-Error "Failed to copy '$($mapping.Path)' to the clipboard. Error: $($_.Exception.Message)"
            exit 1
        }
        Write-Host "Copied $($mapping.Path)"
        exit 0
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
    Write-Verbose "Attempting to open file: $($mapping.Path)"
    try {
        if ($IsWindows) {
            # Invoke-Item is idiomatic on Windows for opening files/URLs
            Invoke-Item -LiteralPath $mapping.Path -ErrorAction Stop
        } elseif ($IsLinux) {
            # Use xdg-open on Linux
            Start-Process xdg-open -ArgumentList $mapping.Path -ErrorAction Stop
        } elseif ($IsMacOS) {
            # Use open on macOS
            Start-Process open -ArgumentList $mapping.Path -ErrorAction Stop
        } else {
            Write-Warning "Unsupported OS for native file opening. Attempting Invoke-Item as a fallback."
            Invoke-Item -LiteralPath $mapping.Path -ErrorAction SilentlyContinue # Try but don't stop script if it fails
        }
        # Exit successfully after attempting to launch the file opener
        exit 0

    } catch {
        # Catch errors from Invoke-Item or Start-Process
        Write-Error "Failed to open file '$($mapping.Path)' using the default application. Error: $($_.Exception.Message)"
        exit 1 # Exit with error if opening fails
    }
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
    # Clean up leftover stale index variables from previous runs
    $prevCount = 0
    if ($global:LastIndexCount) { $prevCount = [math]::Max($prevCount, [int]$global:LastIndexCount) }
    if ($global:LastListedPaths) { $prevCount = [math]::Max($prevCount, [int]$global:LastListedPaths.Count) }

    if ($prevCount -gt $itemsToDisplay.Count) {
        for ($i = ($itemsToDisplay.Count + 1); $i -le $prevCount; $i++) {
            $v = Get-Variable -Name $i -Scope Global -ErrorAction SilentlyContinue
            if ($v -and $v.Description -eq 'DSAVariable') {
                Remove-Variable -Name $i -Scope Global -Force -ErrorAction SilentlyContinue
            }
        }
    }
    $global:LastIndexCount = $itemsToDisplay.Count

    $indexCounter = 0
    $global:LastListedPaths = $itemsToDisplay | ForEach-Object {
        $indexCounter++

        # Expose displayed index as global variable ($1, $2, ...) matching dsa convention
        $existingVar = Get-Variable -Name $indexCounter -Scope Global -ErrorAction SilentlyContinue
        if ($null -eq $existingVar -or $existingVar.Description -eq 'DSAVariable') {
            Set-Variable -Name $indexCounter -Value $_.FullName -Scope Global -Force -Description 'DSAVariable'
        }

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
                            -ShowSize $ShowSize.IsPresent `
                            -ShowCounter $config.display.counter `
                            -LayoutMode $config.display.layoutMode `
                            -FixedColumns $config.display.fixedColumns
}
