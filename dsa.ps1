[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    # --- Default Parameter Set (Tree View) ---
    [Parameter(ParameterSetName = 'Default', Position = 0)]
    [string]$Path = '.',

    # --- Parameters ---
    [Parameter(ParameterSetName = 'Default')]
    [Alias('a')]
    [switch]$All,

    [Parameter(ParameterSetName = 'Default')]
    [Alias('l')]
    [ValidateScript({
        if ($_ -match '^\d+$' -or $_ -is [int]) { $true }
        else { throw "The value '$_' for parameter -Level is not a valid integer." }
    })]
    [object]$Level = 0, 

    [Parameter(ParameterSetName = 'Default')]
    [Alias('d')]
    [switch]$DirectoryOnly,

    [Parameter(ParameterSetName = 'Default')]
    [Alias('i')]
    [switch]$Index,

    [Parameter(ParameterSetName = 'Default')]
    [Alias('n')] # Using -n for info (Path + Summary)
    [switch]$ShowPathInfo,

    [Parameter(Mandatory=$false)]
    [Alias('sm')]
    [switch]$ShowMetaData,

    [Parameter(ParameterSetName = 'Default')]
    [Alias('s')]
    [switch]$ShowSize,

    [Parameter(ParameterSetName = 'Default')]
    [Alias('f')]
    [switch]$ShowFolderFileCount,

    [Parameter(ParameterSetName = 'Default')]
    [Alias('e')]
    [string[]]$Exclude,

    [Parameter(ParameterSetName = 'Default')]
    [string[]]$Color, # Accepts pairs like: element1 code1 element2 code2 ...

    # --- Reset Parameter Set ---
    [Parameter(ParameterSetName = 'Reset', Mandatory = $true)]
    [switch]$ResetColors,

    [Alias('x')]
    [string[]]$ExcludeFolder = @(),

    [Parameter(ParameterSetName = 'Default')]
    [Alias('sp')]
    [object[]]$SortProperty = @('Name'),

    [Parameter(ParameterSetName = 'Help', Mandatory = $true)]
    [Alias('h')]
    [switch]$Help
)

function Show-Help {
    $b="$([char]0x1b)"
    $e="$([char]0x1b)[0m"
    $h1="1;92m"
    $h2="1;96m"
    Write-Host ""
    Write-Host @"
$b[1;37;44m DSA - Directory Tree view with high customization$e
===========================================
$b[${h1}DESCRIPTION:$e
    Displays a tree view of the directory structure with various customization options. 
    Supports color customization, file/folder filtering, and summary statistics.

$b[${h1}PARAMETERS$e
    $b[${h2}-All, -a$e                     Show hidden items
    $b[${h2}-Level, -l <num>$e             Depth limit (0=limit to root folder)
    $b[${h2}-DirectoryOnly, -d$e           Hide files
    $b[${h2}-Index, -i$e                   Show index numbers and generate global variable for quick access
    $b[${h2}-ShowPathInfo, -n$e            Show summary stats 
                                 (current path, total files/folders,size, excluded files)
    $b[${h2}-ShowSize, -s$e                Show file sizes
    $b[${h2}-ShowFolderFileCount, -f$e     Show file counts in folders
    $b[${h2}-Exclude, -e <ext>$e           Exclude file extensions (comma-separated)
    $b[${h2}-Color <element code>$e        Customize colors with PowerShell-escaped color code
                         ($b[31m`$b[31m$e for red, `$e for reset)
    $b[${h2}-ResetColors$e                 Reset to default colors
    $b[${h2}-Path <path> (optional)$e      Directory Path (default: current directory)
    $b[${h2}-Help, -h$e                    Show this help message
===========================================
$b[${h1}Configirable Color Elements:$e
    $b[${h2}indexB (index brackets), indexN(index numbers), line, 
    meta, folderM(root level folder), folderS(sub-folders), file$e
    
    Examples:
    dsa -c @('file', $b[32m"`$b[32m"$e) # set file color to green
    dsa -c @('folderM', $b[34m"`$b[1;34m"$e) # set folderM color to bold blue
    dsa -r # reset colors to default

    See more information on the official github page.
===========================================
$b[${h1}EXAMPLES:$e
    dsa -a -l 3 -d -s -n -e txt,lib 

$b[${h1}CONFIG:$e
    Colors saved to: $(Get-DSAColorConfigPath)
"@
}
function Get-DSAColorConfigPath {
    # Determine the script's root directory
    $scriptRoot = $PSScriptRoot
    if (-not $scriptRoot) {
        $scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Definition
    }
    $configDirBase = Join-Path $scriptRoot '.config'
    # Ensure the config directory exists
    if (-not (Test-Path $configDirBase)) {
        try {
            New-Item -Path $configDirBase -ItemType Directory -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Warning "Could not create config dir: $configDirBase. $($_.Exception.Message)"
            return $null
        }
    }
    # Return the full path to the config file
    return Join-Path $configDirBase 'dsa_colors.psd1'
}
function Load-DSAColorSettings {
    param([hashtable]$DefaultSettings)
    $configPath = Get-DSAColorConfigPath; if (-not $configPath) { return $DefaultSettings.Clone() }
    if (Test-Path $configPath) {
        try {
            $loadedSettings = Import-PowerShellDataFile -Path $configPath -ErrorAction SilentlyContinue -ErrorVariable loadError
            if ($loadError) { throw $loadError[0] }
            if ($loadedSettings -is [hashtable]) {
                $validSettings = $DefaultSettings.Clone()
                foreach ($key in $loadedSettings.Keys) {
                    if ($validSettings.ContainsKey($key) -and ($loadedSettings[$key] -is [string]) -and $loadedSettings[$key]) {
                         if ($loadedSettings[$key] -match '^(\e\[|\$?\(\s*\[char\]0x1b\s*\)\[).+m$') { $validSettings[$key] = $loadedSettings[$key] }
                         else { Write-Warning "Invalid ANSI format for key '$key'. Using default." }
                    } else { Write-Warning "Ignoring unknown/invalid key '$key'." }
                }
                foreach ($defaultKey in $DefaultSettings.Keys) { if (-not $validSettings.ContainsKey($defaultKey)) { Write-Warning "Adding missing key '$defaultKey'."; $validSettings[$defaultKey] = $DefaultSettings[$defaultKey] } }
                Write-Verbose "Loaded color settings from $configPath"; return $validSettings
            } else { Write-Warning "Config '$configPath' not valid hashtable. Overwriting."; Save-DSAColorSettings -Settings $DefaultSettings; return $DefaultSettings.Clone() }
        } catch { Write-Warning "Error loading '$configPath': $($_.Exception.Message). Using defaults."; return $DefaultSettings.Clone() }
    } else { Write-Verbose "Config not found at $configPath. Creating."; Save-DSAColorSettings -Settings $DefaultSettings; return $DefaultSettings.Clone() }
}
function Save-DSAColorSettings {
    param([Parameter(Mandatory=$true)][hashtable]$Settings)
    $configPath = Get-DSAColorConfigPath; if (-not $configPath) { return }
    $psd1Content = "@{"
    $Settings.GetEnumerator() | Sort-Object Name | ForEach-Object { $escapedValue = $_.Value -replace "'", "''"; $psd1Content += "`n    '$($_.Name)' = '$($escapedValue)'" }
    $psd1Content += "`n}"
    try { Set-Content -Path $configPath -Value $psd1Content -Encoding UTF8 -ErrorAction Stop; Write-Verbose "Saved color settings to $configPath" }
    catch { Write-Warning "Failed to save color settings to '$configPath': $($_.Exception.Message)" }
}
function Get-FolderSizeBytesRobo {
    param (
        [Parameter(Mandatory = $false)]
        [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
        [string]$LiteralPath,

        [Parameter(Mandatory = $false)]
        [bool]$ShowHidden = $false
    )

    # Base Robocopy parameters
    $robocopyParams = @(
        $LiteralPath,
        'NULL',
        '/L',       # List only (no copy)
        '/NJH',     # No Job Header
        '/BYTES',   # Size in bytes
        '/S',       # Include non-empty subdirectories
        '/NC',      # No Class (disable file class)
        '/NFL',     # No File List
        '/NDL',     # No Directory List
        '/MT:12'    # Multi-threaded (12 threads)
    )

    # Include hidden/system files if $ShowHidden is true
    if ($ShowHidden) {
        $robocopyParams += '/IA:HS' # Include files with Hidden/System attributes
    }

    try {
        # Execute Robocopy and capture output, redirect stderr to null
        # Add -ErrorAction SilentlyContinue to the Where-Object potentially
        $robocopyOutput = robocopy $robocopyParams 2>$null
        $bytesLine = $robocopyOutput | Where-Object { $_ -match "Bytes\s*:" } -ErrorAction SilentlyContinue

        if ($bytesLine -match "Bytes\s*:\s*(\d+)") {
            return [long]$matches[1]
        } else {
            Write-Verbose "Robocopy output did not contain expected Bytes line for '$LiteralPath'. Output: $($robocopyOutput -join "`n")"
            return [long]-1 # Return -1 if size couldn't be parsed
        }
    } catch {
        Write-Verbose "Error running Robocopy for '$LiteralPath': $($_.Exception.Message)"
        return [long]-1 # Return -1 on execution error
    }
}
function Format-Bytes {
    param([Parameter(Mandatory=$true)][long]$bytes, [switch]$Concise)
    if ($bytes -lt 0) { return "N/A" }; if ($bytes -eq 0) { return "0 B" }
    $suffixes = 'B', 'KB', 'MB', 'GB', 'TB', 'PB', 'EB'; $index = 0
    if ($bytes -gt 0) { $index = [math]::Floor( [math]::Log($bytes, 1024) ) }
    if ($index -ge $suffixes.Length) { $index = $suffixes.Length - 1 }
    $number = $bytes / [math]::Pow(1024, $index)
    if ($Concise.IsPresent) {
        if ($index -eq 0) { return "{0} B" -f $bytes }
        else { return "{0} {1}" -f ([math]::Floor($number)), $suffixes[$index] }
    } else {
        $decimals = if ($index -eq 0) { 0 } elseif ($number -lt 10) { 2 } elseif ($number -lt 100) { 1 } else { 0 }
        return "{0:N$($decimals)} {1}" -f $number, $suffixes[$index]
    }
}

function Format-FileAttributes {
    param([System.IO.FileAttributes]$Attributes)
    # Return concise string like R H S A for ReadOnly, Hidden, System, Archive
    $flags = @()
    if ($Attributes -band [System.IO.FileAttributes]::ReadOnly)  { $flags += "R" }
    if ($Attributes -band [System.IO.FileAttributes]::Archive)   { $flags += "A" }
    if ($Attributes -band [System.IO.FileAttributes]::Hidden)    { $flags += "H" }
    if ($Attributes -band [System.IO.FileAttributes]::System)    { $flags += "S" }

    return $flags -join ""
}
# --- Helper Function to Parse Sort Property ---
function ConvertTo-SortArgument {
    param(
        [Parameter(Mandatory=$true)]
        [object]$InputSortProperty
    )

    Write-Verbose "ConvertTo-SortArgument received type: $($InputSortProperty.GetType().Name), value: $($InputSortProperty -join '; ')"

    # --- Check for direct pass-through (Advanced Sort-Object syntax) ---
    if ($InputSortProperty -is [array]) {
        # Check if any element in the array is a Hashtable
        $containsHashtable = $false
        foreach ($element in $InputSortProperty) {
            if ($element -is [hashtable]) {
                $containsHashtable = $true
                break
            }
        }
        # If it contains a hashtable, assume it's advanced syntax and pass through directly
        if ($containsHashtable) {
            Write-Verbose "Detected advanced Sort-Object syntax (array with Hashtable). Passing through directly."
            # The calling code's check for 'CalculatedSize' needs will still work on this returned array
            return $InputSortProperty
        }
        # If it's an array of ONLY strings (or objects convertible to strings), proceed to key parsing below.
    }

    # --- Normalize string / simple array input into a list of lower-case keys ---
    $sortKeys = [System.Collections.Generic.List[string]]::new()

    if ($InputSortProperty -is [string]) {
        $splitKeys = $InputSortProperty.Split(',') | ForEach-Object { $_.Trim().ToLowerInvariant() }
        $sortKeys.AddRange([string[]]$splitKeys)
    } elseif ($InputSortProperty -is [array]) { # Now we know it's an array of non-hashtables
        $processedKeys = $InputSortProperty | ForEach-Object { $_.ToString().Trim().ToLowerInvariant() }
        $sortKeys.AddRange([string[]]$processedKeys)
    } else { # Single object, not array or string with comma
        $key = $InputSortProperty.ToString().Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($key)) {
            Write-Warning "Empty or invalid -SortProperty provided. Defaulting to Name."
            $sortKeys.Add('n')
        } else {
            $sortKeys.Add($key)
        }
    }
    $sortKeys = $sortKeys | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    # --- Translate keys into Sort-Object arguments ---
    $sortArgs = [System.Collections.Generic.List[object]]::new()
    $nameSortKeyFound = $false
    foreach ($key in $sortKeys) {
        if ($key -in 'n', 'nd') { $nameSortKeyFound = $true }
        switch ($key) {
            'df'  { $sortArgs.Add(@{Expression='PSIsContainer'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Directory First"; break }
            'ff'  { $sortArgs.Add('PSIsContainer'); Write-Verbose "Parsed key '$key' -> File First"; break }
            's'   { $sortArgs.Add(@{Expression='CalculatedSize'; Descending=$false}); Write-Verbose "Parsed key '$key' -> Size Ascending"; break }
            'sd'  { $sortArgs.Add(@{Expression='CalculatedSize'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Size Descending"; break }
            'n'   { $sortArgs.Add('Name'); Write-Verbose "Parsed key '$key' -> Name Ascending"; break }
            'name'{ $sortArgs.Add('Name'); Write-Verbose "Parsed key '$key' -> Name Ascending (literal)"; break } # Add this case
            'nd'  { $sortArgs.Add(@{Expression='Name'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Name Descending"; break }
            'dm'  { $sortArgs.Add('LastWriteTime'); Write-Verbose "Parsed key '$key' -> Date Modified Ascending"; break }
            'dmd' { $sortArgs.Add(@{Expression='LastWriteTime'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Date Modified Descending"; break }
            't'   { $sortArgs.Add('Extension'); Write-Verbose "Parsed key '$key' -> Type (Extension) Ascending"; break }
            'td'  { $sortArgs.Add(@{Expression='Extension'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Type (Extension) Descending"; break }
            default {
                Write-Warning "Unrecognized sort key '$key'. Passing it directly to Sort-Object."
                $sortArgs.Add($key)
                if ($key -eq 'name') { $nameSortKeyFound = $true }
                break
            }
        }
    }

    # --- Ensure Name stability sort ---
    if (-not $nameSortKeyFound) {
        $addDefaultNameSort = $true
        if ($sortArgs.Count -gt 0) {
            $lastKey = $sortArgs[-1]
            $addDefaultNameSort = -not (($lastKey -is [string] -and $lastKey -eq 'Name') -or ($lastKey -is [hashtable] -and $lastKey.Expression -eq 'Name'))
        }
        if ($addDefaultNameSort) {
            Write-Verbose "Appending default 'Name' sort for stability."
            $sortArgs.Add('Name')
        }
    }

    # --- Default if empty ---
    if ($sortArgs.Count -eq 0) {
        Write-Warning "Could not determine valid sort properties from input. Defaulting to Name."
        $sortArgs.Add('Name')
    }

    Write-Verbose "ConvertTo-SortArgument parsed keys to: $($sortArgs | ConvertTo-Json -Depth 1 -Compress)"
    return $sortArgs.ToArray()
}

# --- Handle Help Parameter ---
if ($PSCmdlet.ParameterSetName -eq 'Help') {
    Show-Help
    exit 0
}

# --- ANSI Reset Code ---
$AnsiReset = "$([char]0x1b)[0m"

# --- Default Color Settings ---
$b="$([char]0x1b)"
$DefaultColors = @{
    indexN  = "$b[1;37m" # Index numbers, Bright White (Bold)
    indexB  = "$b[90m" # Index brackets, Dark Gray
    line    = "$b[90m"
    meta = "$b[90m" # Dark Gray (Also used for size/folder count)
    folderM = "$b[1;93m" # Bright Yellow (Bold)
    folderS = "$b[33m" # Yellow
    file    = "$b[37m" # White (Default/Gray)
}

# --- Load or Initialize Color Settings ---
$ColorSettings = Load-DSAColorSettings -DefaultSettings $DefaultColors


# --- Handle Parameter Sets ---
if ($PSCmdlet.ParameterSetName -eq 'Reset') {
    Write-Host "Resetting color configuration to defaults..."
    $ColorSettings = $DefaultColors.Clone(); Save-DSAColorSettings -Settings $ColorSettings
    Write-Host "Default color settings saved."; $configFilePath = Get-DSAColorConfigPath
    if ($configFilePath) { Write-Host "Config file: $configFilePath" }; exit 0
}

# --- Default Parameter Set (Tree View Logic) ---

# --- Process -Color Parameter ---
$colorsWereChanged = $false
if ($PSBoundParameters.ContainsKey('Color')) {
    if ($Color.Count % 2 -ne 0) { Write-Warning "Odd number of -Color args. Requires pairs." }
    else { $tempSettings = $ColorSettings.Clone(); $changeApplied = $false
        for ($i = 0; $i -lt $Color.Count; $i += 2) { $element = $Color[$i].ToLower(); $userInputCode = $Color[$i+1]
            if ($tempSettings.ContainsKey($element)) {
                $finalCodeToUse = $null
                $isValidFormat = $false

                if ($userInputCode -match '^[\d;]+$') {
                    # It's the simplified format (e.g., "2;3;90") - wrap it
                    $finalCodeToUse = "$([char]0x1b)[${userInputCode}m"
                    $isValidFormat = $true
                    Write-Verbose "Interpreted simplified code '$userInputCode' as '$finalCodeToUse' for element '$element'"
                }
                # Check if user provided the full format already
                elseif ($userInputCode -match '^(\e\[|\$?\(\s*\[char\]0x1b\s*\)\[).+m$') {
                    # It's the full ANSI format - use as is
                    $finalCodeToUse = $userInputCode
                    $isValidFormat = $true
                     Write-Verbose "Using provided full ANSI code '$userInputCode' for element '$element'"
                }
                # Handle invalid formats
                else {
                    Write-Warning "Invalid format '$userInputCode' for '$element'. Expected digits/semicolons (e.g., '1;31') or full ANSI sequence (e.g., '$([char]0x1b)[1;31m')."
                }

                # If a valid format was found, apply the change if necessary
                if ($isValidFormat -and $null -ne $finalCodeToUse) {
                    if ($tempSettings[$element] -ne $finalCodeToUse) {
                        $tempSettings[$element] = $finalCodeToUse
                        $changeApplied = $true
                        Write-Verbose "Color staged for update: $element = $finalCodeToUse"
                    } else {
                         Write-Verbose "Color for '$element' is already set to '$finalCodeToUse'. No change needed."
                    }
                }
            } else {
                Write-Warning "Unknown color element '$($Color[$i])'. Allowed elements: $($ColorSettings.Keys | Sort-Object | Out-String). Check -Help for details."
            }
        }
        if($changeApplied) { $ColorSettings = $tempSettings; $colorsWereChanged = $true }
    }
    if ($colorsWereChanged) { Write-Verbose "Saving updated colors."; Save-DSAColorSettings -Settings $ColorSettings }
}

# --- Define a unique marker for variables created by dsa ---
$Script:DSAVariableMarker = "DSAVariable"

# --- Internal Recursive Function ---
function Invoke-TreeRecursion {
    param(
        [string]$currentPath,
        [int]$currentDepth,
        [int]$maxDepth,
        [string]$indent = "",
        [bool]$showHidden = $false,
        [bool]$showDirectoryOnly = $false,
        $IndexCounterRef,
        [hashtable]$LocalColorSettings,
        [string[]]$ExcludeExtensions = @(),
        [bool]$ShowSizeParam = $false,
        [bool]$ShowFolderFileCountParam = $false,
        [bool]$ShowMetaDataParameter = $false,
        [object[]]$SortPropertyParam,
        [ref]$DisplayedFoldersRef,
        [ref]$DisplayedFilesRef
    )

    $excludedDirs = $ExcludeFolder
    $localAnsiReset = "$([char]0x1b)[0m"

    $gciParams = @{ LiteralPath = $currentPath; ErrorAction = 'SilentlyContinue' }
    if ($showHidden) { $gciParams.Force = $true }

    $filteredItems = @(Get-ChildItem @gciParams | Where-Object {
        # --- Keep your existing Where-Object filtering logic EXACTLY as it was ---
        $item = $_; $include = (-not $showDirectoryOnly -or $item.PSIsContainer); $excludeDir = $false
        if ($item.PSIsContainer -and ($excludedDirs | Where-Object { $item.Name -like $_ })) { $excludeDir = $true }
        $excludeByFilter = $false
        if (($ExcludeExtensions.Count -gt 0) -and (-not $item.PSIsContainer)) {
            $extension = if ($item.Extension) { $item.Extension -replace '^\.' } else { '' }
            if ($ExcludeExtensions -icontains $extension) { $excludeByFilter = $true }
        }
        return ($include -and (-not $excludeDir) -and (-not $excludeByFilter))
        # --- End of existing Where-Object logic ---
   })
   
   # Initialize $items as an empty array
   $itemsToProcess = @()
   $items = @()
   
   # Only parse and sort if there are items
   if ($filteredItems.Count -gt 0) {
    # Call the NEW ConvertTo-SortArgument
    $parsedSortArgs = ConvertTo-SortArgument -InputSortProperty $SortPropertyParam
    Write-Verbose "Recursion Depth $currentDepth - Parsed Sort Args: $($parsedSortArgs | ConvertTo-Json -Depth 1 -Compress)"

    # Determine if CalculatedSize is needed based on PARSED args OR display flag
    $needsSizeData = $false
    if ($ShowSizeParam) { # Display always triggers need
        $needsSizeData = $true
        Write-Verbose "Recursion Depth $currentDepth - Size display requested, will ensure size data exists."
    } elseif ($parsedSortArgs | Where-Object { $_ -is [hashtable] -and $_.ContainsKey('Expression') -and $_['Expression'] -eq 'CalculatedSize' }) {
        # Check if sorting triggers need
        $needsSizeData = $true
        Write-Verbose "Recursion Depth $currentDepth - Size sorting detected in parsed arguments, will ensure size data exists."
    }

    # Add CalculatedSize property IF needed
    if ($needsSizeData) {
        Write-Verbose "Recursion Depth $currentDepth - Adding 'CalculatedSize' property..."
        $itemsToProcess = $filteredItems | Select-Object -Property *, @{
            Name = 'CalculatedSize'; Expression = {
                $itemSize = [long]-1; try { if ($_.PSIsContainer) { $itemSize = Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden $showHidden } else { $itemSize = $_.Length } } catch { Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)" }; return $itemSize
            }
        }
    } else {
        $itemsToProcess = $filteredItems # No size data needed
    }

    # Sort using the PARSED arguments
    Write-Verbose "Recursion Depth $currentDepth - Sorting Items..."
    $items = $itemsToProcess | Sort-Object -Property $parsedSortArgs

} else {
    Write-Verbose "Recursion Depth $currentDepth - No items found after filtering in path '$currentPath'."
    # $items remains @()
}

    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]; $isLastItem = ($i -eq $items.Count - 1)
        $prefix = if ($isLastItem) { "└── " } else { "├── " }
        $coloredPrefix = "$($LocalColorSettings['line'])$prefix$localAnsiReset"
        $indexPart = ""; if ($null -ne $IndexCounterRef) {
            $currentIndex = $IndexCounterRef.Value
            # Format the index display string regardless
            $indexDisplay = "$($LocalColorSettings['indexB'])[$($LocalColorSettings['indexN'])$currentIndex$localAnsiReset$($LocalColorSettings['indexB'])]$localAnsiReset "
   
            $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue

            # Check if the global variable already exists
            if ($null -ne $existingVar) {
                # Variable exists, check if it's ours
                if ($existingVar.Description -eq $Script:DSAVariableMarker) {
                    # It's ours - safe to overwrite (or just update if needed, Force handles overwrite)
                    Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker
                    $indexPart = $indexDisplay
                } else {
                    # It exists but isn't ours - issue warning and skip
                    $warningMessage = "Index [$currentIndex]: Global variable '$currentIndex' already exists (and was NOT created by this script). Skipping assignment for item: '$($item.FullName)'"
                    $Script:IndexConflictWarnings.Add($warningMessage)
                    $indexPart = $indexDisplay # Still show the number in the output
                }
            } else {
                # It doesn't exist - create the global variable with the description
                Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker
                $indexPart = $indexDisplay # Set the display string
            }
            # Increment the counter for the next item in sequence
            $IndexCounterRef.Value++
        }

        if ($item.PSIsContainer) {
            $DisplayedFoldersRef.Value++
            $namePart = "$($LocalColorSettings['folderS'])$($item.Name)$localAnsiReset"

            # --- Calculate and Format Folder File Count ---
            $folderCountPart = ""
            if ($ShowFolderFileCountParam) {
                $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' } # Match GCI error action
                if ($showHidden) { $countParams.Force = $true }

                # Count files and directories directly within the current folder (Depth 1)
                $filesCount = (Get-ChildItem @countParams -File).Count
                $dirsCount = (Get-ChildItem @countParams -Directory).Count

                # Format the output string
                $folderCountPart = " $($LocalColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$localAnsiReset"
            }
            # --- Print folder name + optional count ---
            $folderSizePart = ""
            if ($ShowSizeParam) { # Use the passed parameter state
                try {
                    # Calculate size (respecting hidden flag)
                    $folderSize = Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden $showHidden
                    if ($null -eq $folderSize) { $folderSize = 0 } # Handle empty/inaccessible
                    $formattedFolderSize = Format-Bytes $folderSize -Concise
                    # --- Conditional Color ---
                    $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;90m" } else { $LocalColorSettings['meta'] }
                    $folderSizePart = " $sizeColor$formattedFolderSize$localAnsiReset"
                } catch {
                    Write-Verbose "Could not calculate size for '$($item.FullName)': $($_.Exception.Message)"
                    # $folderSizePart remains "" if calculation fails
                }
            }

            $metaDataPart = ""
            if ($ShowMetaDataParameter) {
                $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
                $attrStr = Format-FileAttributes $item.Attributes
                $metaDataPart = " $($LocalColorSettings['meta'])[$dateStr]" # Start with date
                if (-not [string]::IsNullOrEmpty($attrStr)) {
                    $metaDataPart += " [$attrStr]" # Add attributes if any
                }
                $metaDataPart += "$localAnsiReset" # Add reset after meta info
            }
            # --- Print folder name + optional count + optional size ---
            Write-Host "$indent$coloredPrefix$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"

            
            if (($currentDepth + 1) -le $maxDepth) {
                $childIndentPrefix = if ($isLastItem) { "    " } else { "│   " }
                $coloredChildIndentPrefix = "$($LocalColorSettings['line'])$childIndentPrefix$localAnsiReset"
                $childIndent = $indent + $coloredChildIndentPrefix
                $childParams = @{
                    currentPath      = $item.FullName; currentDepth = $currentDepth + 1; maxDepth = $maxDepth
                    indent           = $childIndent; showHidden = $showHidden; showDirectoryOnly = $showDirectoryOnly
                    LocalColorSettings= $LocalColorSettings; ExcludeExtensions = $ExcludeExtensions
                    ShowSizeParam    = $ShowSizeParam
                    IndexCounterRef = $IndexCounterRef
                    DisplayedFoldersRef = $DisplayedFoldersRef
                    DisplayedFilesRef   = $DisplayedFilesRef
                    SortPropertyParam = $SortPropertyParam
                    ShowFolderFileCountParam = $ShowFolderFileCountParam
                    ShowMetaDataParameter = $ShowMetaDataParameter
                }
                Invoke-TreeRecursion @childParams
            }
        }
        else { # It's a file
            if (-not $showDirectoryOnly) {
                $DisplayedFilesRef.Value++
                $namePart = "$($LocalColorSettings['file'])$($item.Name)$localAnsiReset"
                $sizePart = ""; if ($ShowSizeParam) {
                    $formattedSize = Format-Bytes $item.Length -Concise
                    $sizeColor = if ($item.Length -ge 1GB) { "$([char]0x1b)[1;90m" } else { $LocalColorSettings['meta'] }
                    $sizePart = " $sizeColor$formattedSize$localAnsiReset"
                    $metaDataPart = " $($LocalColorSettings['meta'])[$dateStr]" # Start with date
                    if (-not [string]::IsNullOrEmpty($attrStr)) {
                        $metaDataPart += " [$attrStr]"
                    }
                    $metaDataPart += "$localAnsiReset"
                }
                Write-Host "$indent$coloredPrefix$indexPart$namePart$sizePart$metaDataPart" # Print file
            }
        }
    }
}

# --- Main Script Execution (Default Set) ---

# 1. Resolve Path
try {
    $resolvedPath = Resolve-Path -LiteralPath $Path -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $resolvedPath.ProviderPath -PathType Container)) { throw "'$($resolvedPath.ProviderPath)' is not a directory." }
    $BasePath = $resolvedPath.ProviderPath
    if ($null -eq $BasePath -or $BasePath -eq '') {
        Write-Error "Critical error: BasePath could not be determined from the input path '$Path'. Please check the path and permissions. Exiting."
        exit 1
    }
} catch { Write-Error "Error resolving path '$Path': $($_.Exception.Message)"; exit 1 }

# 2. Parse Level
if ($Level -is [string] -and $Level -match '^\d+$') { $MaxDepth = [int]$Level }
elseif ($Level -is [int]) { $MaxDepth = $Level }
else { Write-Warning "Invalid -Level '$Level'. Using 0."; $MaxDepth = 0 }

# 3. Init Index
$Script:dsa_index_counter = 1; $indexRef = $null
if ($Index.IsPresent) { $indexRef = [ref]$Script:dsa_index_counter }

# 4. Prep Exclude List
$ExcludeExtensionsList = @()
if ($PSBoundParameters.ContainsKey('Exclude')) {
    $ExcludeExtensionsList = $Exclude | ForEach-Object { $_.ToLowerInvariant().TrimStart('.') }
}

# 5. Init Displayed Counters
$Script:displayedFolders = 0
$Script:displayedFiles = 0
$displayedFoldersRef = [ref]$Script:displayedFolders
$displayedFilesRef = [ref]$Script:displayedFiles
$Script:IndexConflictWarnings = [System.Collections.Generic.List[string]]::new()


# 6. Print Root Path
if ($ShowPathInfo.IsPresent) {
     Write-Host ""
     Write-Host " $($ColorSettings['meta'])$BasePath$($AnsiReset)"
}

# 7. Get Top-Level Items
$gciParams = @{ LiteralPath = $BasePath; ErrorAction = 'SilentlyContinue' }
if ($All.IsPresent) { $gciParams.Force = $true }
$excludedDirs = $ExcludeFolder

# Get filtered items first (NO Sort-Object Name here anymore)
$filteredTopLevelItems = @(Get-ChildItem @gciParams | Where-Object {
    # --- Your existing Where-Object filtering logic ---
    $item = $_;
    $include = (-not $DirectoryOnly.IsPresent -or $item.PSIsContainer); $excludeDir = $false
    if ($item.PSIsContainer -and ($excludedDirs | Where-Object { $item.Name -like $_ })) { $excludeDir = $true }
    $excludeByFilter = $false
    if (($ExcludeExtensionsList.Count -gt 0) -and (-not $item.PSIsContainer)) {
        $itemExtension = if ($item.Extension) { $item.Extension.ToLowerInvariant().TrimStart('.') } else { '' }
        if ($ExcludeExtensionsList -contains $itemExtension) { $excludeByFilter = $true }
    }
    return ($include -and (-not $excludeDir) -and (-not $excludeByFilter))
    # --- End of Where-Object logic ---
}) 

# Initialize $topLevelItems as an empty array
$itemsToProcessTopLevel = @()
$topLevelItems = @()

# Only parse and sort if there are items found after filtering
if ($filteredTopLevelItems.Count -gt 0) {
    # Call the NEW ConvertTo-SortArgument
    $parsedTopLevelSortArgs = ConvertTo-SortArgument -InputSortProperty $SortProperty
    Write-Verbose "Main Script - Parsed Top Level Sort Args: $($parsedTopLevelSortArgs | ConvertTo-Json -Depth 1 -Compress)"

    # Determine if CalculatedSize is needed based on PARSED args OR display flag
    $needsSizeDataTopLevel = $false
    if ($ShowSize.IsPresent) { # Display always triggers need
        $needsSizeDataTopLevel = $true
         Write-Verbose "Main Script - Size display requested, will ensure size data exists."
    } elseif ($parsedTopLevelSortArgs | Where-Object { $_ -is [hashtable] -and $_.ContainsKey('Expression') -and $_['Expression'] -eq 'CalculatedSize' }) {
        # Check if sorting triggers need
        $needsSizeDataTopLevel = $true
        Write-Verbose "Main Script - Size sorting detected in parsed arguments, will ensure size data exists."
    }

    # Add CalculatedSize property IF needed
    if ($needsSizeDataTopLevel) {
        Write-Verbose "Main Script - Adding 'CalculatedSize' property to top-level items..."
         $itemsToProcessTopLevel = $filteredTopLevelItems | Select-Object -Property *, @{
            Name = 'CalculatedSize'; Expression = {
                $itemSize = [long]-1; try { if ($_.PSIsContainer) { $itemSize = Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden ($All.IsPresent) } else { $itemSize = $_.Length } } catch { Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)" }; return $itemSize
            }
        }
    } else {
        $itemsToProcessTopLevel = $filteredTopLevelItems # No size data needed
    }

    # Sort using the PARSED arguments
    Write-Verbose "Main Script - Sorting Top Level Items..."
    $topLevelItems = $itemsToProcessTopLevel | Sort-Object -Property $parsedTopLevelSortArgs

} else {
    Write-Verbose "Main Script - No top level items found after filtering."
    # $topLevelItems remains @()
}

# 8. Process Top-Level Items and Start Recursion (Tree View)
Write-Host " "
Write-Verbose "Starting tree display. MaxDepth = $MaxDepth"
for ($i = 0; $i -lt $topLevelItems.Count; $i++) {
    $item = $topLevelItems[$i]; $isLastItem = ($i -eq $topLevelItems.Count - 1)
    $prefix = if ($isLastItem) { "└── " } else { "├── " }
    $coloredPrefix = "$($ColorSettings['line'])$prefix$AnsiReset"
    $indexPart = ""; if ($null -ne $indexRef) {
        $currentIndex = $indexRef.Value
        # Format the index display string regardless (Using $AnsiReset for main scope)
        $indexDisplay = "$($ColorSettings['indexB'])[$($ColorSettings['indexN'])$currentIndex$AnsiReset$($ColorSettings['indexB'])]$AnsiReset "
        $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue

        # Check if the global variable already exists
        if ($null -ne $existingVar) {
            # Variable exists, check if it's ours
            if ($existingVar.Description -eq $Script:DSAVariableMarker) {
                # It's ours - safe to overwrite
                Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker
                $indexPart = $indexDisplay
            } else {
                # It exists but isn't ours - issue warning and skip
                $warningMessage = "Index [$currentIndex]: Global variable '$currentIndex' already exists (and was NOT created by this script). Skipping assignment for item: '$($item.FullName)'"
                $Script:IndexConflictWarnings.Add($warningMessage)
                $indexPart = $indexDisplay # Still show the number in the output
            }
        } else {
            # It doesn't exist - create the global variable with the description
            Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker
            $indexPart = $indexDisplay # Set the display string
        }
        # Increment the counter for the next item in sequence
        $indexRef.Value++
    }

    if ($item.PSIsContainer) {
        $Script:displayedFolders++
        $namePart = "$($ColorSettings['folderM'])$($item.Name)$AnsiReset"

        # --- NEW: Calculate and Format Folder File Count for Top Level ---
        $folderCountPart = ""
        if ($ShowFolderFileCount.IsPresent) {
            $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' } # Match GCI error action
            if ($All.IsPresent) { $countParams.Force = $true }

            # Count files and directories directly within the current folder (Depth 1)
            $filesCount = (Get-ChildItem @countParams -File).Count
            $dirsCount = (Get-ChildItem @countParams -Directory).Count

            # Format the output string
            $folderCountPart = " $($ColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$AnsiReset"
        }
        # --- Print top-level folder name + optional count ---
        $folderSizePart = ""
        if ($ShowSize.IsPresent) { # Use the direct parameter state here
            try {
                # Calculate size (respecting hidden flag)
                $folderSize = Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden ($All.IsPresent)
                if ($null -eq $folderSize) { $folderSize = 0 } # Handle empty/inaccessible
                $formattedFolderSize = Format-Bytes $folderSize -Concise
                # --- Conditional Color ---
                $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }
                $folderSizePart = " $sizeColor$formattedFolderSize$AnsiReset"
            } catch {
                 Write-Verbose "Could not calculate size for '$($item.FullName)': $($_.Exception.Message)"
                 # $folderSizePart remains "" if calculation fails
            }
        }

            $metaDataPart = ""
        if ($ShowMetaData.IsPresent) {
            $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
            $attrStr = Format-FileAttributes $item.Attributes
            $metaDataPart = " $($ColorSettings['meta'])[$dateStr]" # Start with date
            if (-not [string]::IsNullOrEmpty($attrStr)) {
                $metaDataPart += " [$attrStr]" # Add attributes if any
            }
            $metaDataPart += "$AnsiReset" # Add reset after meta info
        }

        # --- Print top-level folder name + optional count + optional size ---
        Write-Host "$coloredPrefix$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart" 

        if ($MaxDepth -ge 1) {
            $childIndentPrefix = if ($isLastItem) { "    " } else { "│   " }
            $coloredChildIndentPrefix = "$($ColorSettings['line'])$childIndentPrefix$AnsiReset"
            $childIndent = $coloredChildIndentPrefix
            $recursionParams = @{
                currentPath      = $item.FullName; currentDepth = 1; maxDepth = $MaxDepth
                indent           = $childIndent; showHidden = $All.IsPresent; showDirectoryOnly = $DirectoryOnly.IsPresent
                LocalColorSettings= $ColorSettings; ExcludeExtensions = $ExcludeExtensionsList
                ShowSizeParam    = $ShowSize.IsPresent
                IndexCounterRef = $indexRef
                DisplayedFoldersRef = $displayedFoldersRef
                DisplayedFilesRef   = $displayedFilesRef
                SortPropertyParam = $SortProperty
                ShowFolderFileCountParam = $ShowFolderFileCount.IsPresent
                ShowMetaDataParameter = $ShowMetaData.IsPresent
            }
            Invoke-TreeRecursion @recursionParams
        }
    }
    else { # Top-level file
        if (-not $DirectoryOnly.IsPresent) {
            $Script:displayedFiles++
            $namePart = "$($ColorSettings['file'])$($item.Name)$AnsiReset"
            $sizePart = ""; if ($ShowSize.IsPresent) {
                 $formattedSize = Format-Bytes $item.Length -Concise
                 $sizeColor = if ($item.Length -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }
                 $sizePart = " $sizeColor$formattedSize$AnsiReset"
                $metaDataPart = ""
            if ($ShowMetaData.IsPresent) {
                $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
                $attrStr = Format-FileAttributes $item.Attributes
                $metaDataPart = " $($ColorSettings['meta'])[$dateStr]" # Start with date
                if (-not [string]::IsNullOrEmpty($attrStr)) {
                    $metaDataPart += " [$attrStr]" # Add attributes if any
                }
                $metaDataPart += "$AnsiReset" # Add reset after meta info
        }
            }
            Write-Host "$coloredPrefix$indexPart$namePart$sizePart$metaDataPart" # Print top-level file
        }
    }
}
Write-Verbose "Tree display finished. Displayed Folders: $Script:displayedFolders, Files: $Script:displayedFiles"

# 9. Calculate and Display Bottom Info (CONDITIONAL on -n)
if ($ShowPathInfo.IsPresent) {
    Write-Host ""
    try {
        # Calculate Total Stats
        $gciTotalStatsParams = @{ LiteralPath = $BasePath; Recurse = $true; ErrorAction = 'SilentlyContinue' }
        if ($All.IsPresent) { $gciTotalStatsParams.Force = $true }
        $allItemsForTotalStats = @(Get-ChildItem @gciTotalStatsParams)
        $totalFolders = ($allItemsForTotalStats | Where-Object { $_.PSIsContainer }).Count
        $totalFiles = ($allItemsForTotalStats | Where-Object { -not $_.PSIsContainer }).Count
        $totalSize = ($allItemsForTotalStats | Where-Object { -not $_.PSIsContainer } | Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
        if ($null -eq $totalSize) { $totalSize = 0 }
        $formattedTotalSize = Format-Bytes $totalSize
        Write-Verbose "Total Stats: Folders: $totalFolders, Files: $totalFiles, Size: $formattedTotalSize"

        # Calculate Excluded File Stats
        $excludedFilesSummary = "none"
        if ($ExcludeExtensionsList.Count -gt 0) {
            Write-Verbose "Calculating excluded file stats for extensions: $($ExcludeExtensionsList -join ', ')"
            $excludedFiles = $allItemsForTotalStats | Where-Object { (-not $_.PSIsContainer) -and $_.Extension -and ($ExcludeExtensionsList -contains $_.Extension.ToLowerInvariant().TrimStart('.')) }
            if ($excludedFiles.Count -gt 0) {
                 $excludedGroups = $excludedFiles | Group-Object -Property { $_.Extension.ToLowerInvariant() } | Sort-Object Name
                 $summaryParts = foreach ($group in $excludedGroups) { "$($group.Name) ($($group.Count))" }
                 $excludedFilesSummary = $summaryParts -join " "
            }
             Write-Verbose "Excluded Files Summary: $excludedFilesSummary"
        }

        # Format and Print Info Block
        $separator = "$($ColorSettings['line'])-----------$($AnsiReset)"
        $infoColor = $ColorSettings['meta']
        $line1 = "$infoColor`[ Folders $($Script:displayedFolders)/$totalFolders ]$($AnsiReset)"
        $line1 += "  $infoColor`[ Files $($Script:displayedFiles)/$totalFiles ]$($AnsiReset)"
        $line1 += "  $infoColor`[ Size : $formattedTotalSize ]$($AnsiReset)"
        $line2 = "$infoColor`[ Excluded Files: $excludedFilesSummary ]$($AnsiReset)"
        Write-Host $separator
        Write-Host $line1
        Write-Host $line2

    } catch {
        Write-Warning "Could not retrieve full directory statistics for info block: $($_.Exception.Message)"
    }
}

if ($Script:IndexConflictWarnings.Count -gt 0) {
    foreach ($warning in $Script:IndexConflictWarnings) {
        Write-Warning $warning
    }
}