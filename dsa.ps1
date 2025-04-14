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

    [Parameter(ParameterSetName = 'Default')]
    [Alias('gb')]
    [ValidateSet('dma', 'dmd')]
    [string]$GroupBy,

    [Parameter(ParameterSetName = 'Help', Mandatory = $true)]
    [Alias('h')]
    [switch]$Help
)

function Show-Help {
    $b = "$([char]0x1b)" # ANSI Escape character
    $e = "$([char]0x1b)[0m" # ANSI Reset code
    $h1 = "1;92m" # Style for H1 headers (Bold Green)
    $h2 = "1;96m" # Style for H2 headers/parameters (Bold Cyan)
    $hl = "1;37;44m" # Style for Title background (Bold White text on Blue background)
    $cfgPath = try { Get-DSAColorConfigPath } catch { "$HOME\.config\dsa_colors.psd1" } # Get config path or default

    Write-Host ""
    Write-Host @"
$b[${hl} DSA - Directory Structure Analyzer by Black-Ether(JoJo) $e
=================================================================
$b[${h1}DESCRIPTION:$e
    Displays a feature-rich, customizable tree view of a directory structure.
    Supports color customization, file/folder filtering (by extension or pattern),
    sorting, grouping, size display, counts, index generation, and summary statistics.
    ("dsa" stands for Directory Structure Analyzer—also really fast to type.)

$b[${h1}PARAMETERS$e
    $b[${h2}-Path <path>, -p <path>$e      Directory Path to analyze (Default: Current Directory).
    $b[${h2}-All, -a$e                      Show hidden files and folders.
    $b[${h2}-Level, -l <num>$e              Set recursion depth limit. (Default: 0 = current folder only,
                                    e.g., -l 2 shows current + 2 levels deep).
    $b[${h2}-DirectoryOnly, -d$e           Hide files, showing only directories.
    $b[${h2}-Index, -i$e                   Show index numbers [1], [2]... and generate temporary, session-only
                                    global variables (`$1`, `$2`...) for quick access to items.
                                    Checks for existing global variables; warns and skips if a name is taken.
                                    Variables are cleared when the PowerShell session ends.
    $b[${h2}-ShowSize, -s$e                Display file and folder sizes.
    $b[${h2}-ShowFolderFileCount, -f$e     Show the count of files/subfolders within each directory.
    $b[${h2}-Exclude, -e <ext1,ext2>$e     Exclude files with specific extensions (comma-separated, no spaces).
    $b[${h2}-ExcludeFolder, -x <pattern>$e Exclude folders matching a pattern (e.g., '*_cache', 'node_modules').
                                    Uses the -like operator for matching.
    $b[${h2}-GroupBy, -gb <dma|dmd>$e      Group root level folders. Supports:
                                    'dma': Date Modified Ascending
                                    'dmd': Date Modified Descending
    $b[${h2}-SortBy, -sp <sortArgs>$e      Advanced sorting (comma-separated, no spaces). Options:
                                    df: Directory First        ff: File First
                                    s:  Size Ascending         sd: Size Descending
                                    n:  Name Ascending         nd: Name Descending
                                    dm: Date Modified Asc.     dmd: Date Modified Desc.
                                    t:  Type (Ext) Asc.        td: Type (Ext) Desc.
                                    Can also use advanced Sort-Object syntax (see examples).
    $b[${h2}-ShowPathInfo, -n$e            Show summary statistics (path, total files/folders, size, exclusions)
                                    at the end of the output.
    $b[${h2}-Color, -c <element code>$e    Customize colors/styles using ANSI codes. Specify element and code
                                    as a two-item array. Can be used multiple times.
                                    Example: -c @('files','96') -c @('indexN','93')
    $b[${h2}-ResetColors, -r$e             Reset color settings to their default values.
    $b[${h2}-Help, -h$e                     Show this help message.

$b[${h1}CONFIGURABLE COLOR ELEMENTS (-c):$e
    Use $b[${h2}-c @('element', 'code')$e to set colors. Supported elements:
    $b[${h2}meta$e      : Path, footer text, size/file counts.
    $b[${h2}group$e     : Group header text (when using -gb).
    $b[${h2}folderM$e   : Main (root level) folders.
    $b[${h2}folderS$e   : Sub-level folders.
    $b[${h2}files$e     : File names.
    $b[${h2}indexN$e    : Index numbers (inside brackets).
    $b[${h2}indexB$e    : Index brackets `[]`.
    $b[${h2}lines$e     : Tree connecting lines.

    Color Code Examples:
    dsa -c @('files', '96')                  # Set file color to Bright Cyan (96)
    dsa -c @('meta', '2;3;90')             # Dim, italic gray for meta text
    dsa -c @('indexN', '37;44') @('indexB', '37;44') # White text on blue bg for index

    (Note: Use PowerShell string escaping for complex codes if needed in scripts,
     e.g., `$b[31m``$b[1;31m$e` for bold red, ````$e` for reset)

$b[${h1}EXAMPLES:$e
    # Basic listing
    dsa

    # Show hidden, level 3 depth, only dirs, show size, show summary, exclude txt/lib
    dsa -a -l 3 -d -s -n -e txt,lib

    # Show hidden, index items, exclude node_modules folders, sort by size descending
    dsa -a -i -x node_modules -sp sd

    # Group by modification date (desc), sort directories first then by name descending
    dsa -gb dmd -sp df,nd

    # Advanced Sort: Dirs first, then by size descending, then by name ascending
    dsa -sp @(@{Expression='PSIsContainer'; Descending=`$true}, @{Expression='CalculatedSize'; Descending=`$true}, 'Name')

    # Set file color to green and index numbers to yellow for this run
    dsa -c @('files', '92') -c @('indexN', '93')

    # Reset colors to default
    dsa -r

$b[${h1}CONFIGURATION:$e
    Customize persistent colors and styles in the config file.
    Default location: $cfgPath
    See GitHub page /black-ether for more details.
=================================================================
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

function Get-DateGroup {
    param(
        [Parameter(Mandatory=$true)]
        [datetime]$InputDate
    )

    # --- Calculate Date Boundaries ---
    # Use UtcNow for calculations and then convert InputDate to local for comparison if needed,
    # or consistently use local time. Let's stick to local for simplicity here based on original code.
    $now = Get-Date
    $today = $now.Date
    $yesterday = $today.AddDays(-1)

    # Using system default week start (as before)
    $dayOfWeekValue = [int]$today.DayOfWeek # Use system default (e.g., Sunday=0 in US, Monday=1 in DE)

    # Calculate start of current and previous week based on system default
    $startOfWeek = $today.AddDays(-$dayOfWeekValue)
    $startOfLastWeek = $startOfWeek.AddDays(-7)

    # Calculate start of current/previous month and year
    $startOfMonth = $today.AddDays(-($today.Day - 1))
    $startOfLastMonth = $startOfMonth.AddMonths(-1)
    $startOfYear = $today.AddDays(-($today.DayOfYear - 1))
    # $startOfLastYear = $startOfYear.AddYears(-1) # Could add this too

    # --- Input Date Comparison ---
    $inputDateOnly = $InputDate.Date # Compare Date parts only

    # --- Categorization Logic (Most recent first) ---
    if ($inputDateOnly -eq $today) { return "Today" }
    if ($inputDateOnly -eq $yesterday) { return "Yesterday" }
    if ($inputDateOnly -ge $startOfWeek) { return "Earlier this Week" }
    if ($inputDateOnly -ge $startOfLastWeek) { return "Last Week" }
    if ($inputDateOnly -ge $startOfMonth) { return "Earlier this Month" }
    if ($inputDateOnly -ge $startOfLastMonth) { return "Last Month" }
    if ($inputDateOnly -ge $startOfYear) { return "Earlier this Year" }

    return $InputDate.Year.ToString() # e.g., "2023", "2022"

}

# --- Helper Hashtable for sorting Date Groups  ---
# Use larger gaps for easier future insertion
$Script:DateGroupSortOrder = @{
    "Today"             = 10
    "Yesterday"         = 20
    "Earlier this Week" = 30
    "Last Week"         = 40
    "Earlier this Month"= 50
    "Last Month"        = 60
    "Earlier this Year" = 70

}


$topLevelContent = $groupedItemsArray | Sort-Object @{ Expression = {
        $groupName = $_.Name
        if ($Script:DateGroupSortOrder.ContainsKey($groupName)) {
            $sortValue = $Script:DateGroupSortOrder[$groupName]
            # It's a named category
            return $sortValue
        } elseif ($groupName -match '^\d{4}$') {

            $baseYearSortValue = 1000 # Base value placing years after named groups
            $currentYear = (Get-Date).Year
            $groupYear = [int]$groupName
            $sortValue = $baseYearSortValue + ($currentYear - $groupYear)
            # Make more recent years have lower numbers: Higher offset = older year
            return $sortValue
        } else {
            # Fallback for unexpected group names - sort last
            return 99999
        }
    }; Ascending=$true }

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
    group   = "$b[1;96m"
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
# --- Reverted Invoke-TreeRecursion (No Grouping Logic) ---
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
        [object[]]$SortPropertyParam, # Still needed for sorting within recursion
        [ref]$DisplayedFoldersRef,
        [ref]$DisplayedFilesRef
        # Removed [string]$GroupBy parameter - no longer needed here
    )

    $excludedDirs = $ExcludeFolder # Assumes $Script:ExcludeFolder is accessible
    $localAnsiReset = "$([char]0x1b)[0m"

    $gciParams = @{ LiteralPath = $currentPath; ErrorAction = 'SilentlyContinue' }
    if ($showHidden) { $gciParams.Force = $true }

    # Get items, filter nulls just in case
    $filteredItems = @(Get-ChildItem @gciParams | Where-Object {
        # --- Original filtering logic ---
        $item = $_; $include = (-not $showDirectoryOnly -or $item.PSIsContainer); $excludeDir = $false
        if ($item.PSIsContainer -and ($excludedDirs | Where-Object { $item.Name -like $_ })) { $excludeDir = $true }
        $excludeByFilter = $false
        if (($ExcludeExtensions.Count -gt 0) -and (-not $item.PSIsContainer)) {
            $extension = if ($item.Extension) { $item.Extension -replace '^\.' } else { '' }
            if ($ExcludeExtensions -icontains $extension) { $excludeByFilter = $true }
        }
        return ($include -and (-not $excludeDir) -and (-not $excludeByFilter))
    })
    $filteredItems = $filteredItems | Where-Object { $null -ne $_ }

    # Initialize variables
    $itemsToProcess = @()
    $sortedItems = @() # Renamed from $recursiveContent for clarity

    if ($filteredItems.Count -gt 0) {
        # Determine if size is needed for sorting/display
        $parsedSortArgs = ConvertTo-SortArgument -InputSortProperty $SortPropertyParam
        $needsSizeData = $false
        if ($ShowSizeParam) { $needsSizeData = $true }
        elseif ($parsedSortArgs | Where-Object { $_ -is [hashtable] -and $_.Expression -eq 'CalculatedSize' }) { $needsSizeData = $true }

        # Prepare items (add size if needed)
        if ($needsSizeData) {
            $itemsToProcess = $filteredItems | Select-Object -Property *, @{
                Name = 'CalculatedSize'; Expression = {
                    $itemSize = [long]-1; try { if ($_.PSIsContainer) { $itemSize = Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden $showHidden } else { $itemSize = $_.Length } } catch { Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)" }; return $itemSize
                }
            }
        } else {
            $itemsToProcess = $filteredItems
        }

        # Sort the prepared items
        Write-Verbose "Recursion Depth $currentDepth - Sorting $($itemsToProcess.Count) items directly."
        $sortedItems = $itemsToProcess | Sort-Object -Property $parsedSortArgs

    } else {
        Write-Verbose "Recursion Depth $currentDepth - No items found after filtering in path '$currentPath'."
        # $sortedItems remains @()
    }

    # --- Original Recursive Display Loop ---
    for ($i = 0; $i -lt $sortedItems.Count; $i++) {
        $item = $sortedItems[$i] # It's always a FileSystemInfo object now
        $isLastItem = ($i -eq $sortedItems.Count - 1)

        # Standard prefix calculation
        $prefix = if ($isLastItem) { "└── " } else { "├── " }
        $coloredPrefix = "$($LocalColorSettings['line'])$prefix$localAnsiReset"

        # --- Index Logic ---
        $indexPart = ""; if ($null -ne $IndexCounterRef) {
            $currentIndex = $IndexCounterRef.Value
            $indexDisplay = "$($LocalColorSettings['indexB'])[$($LocalColorSettings['indexN'])$currentIndex$localAnsiReset$($LocalColorSettings['indexB'])]$localAnsiReset "
            $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue
            if ($null -ne $existingVar) {
                if ($existingVar.Description -eq $Script:DSAVariableMarker) { Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay }
                else { $warningMessage = "..."; $Script:IndexConflictWarnings.Add($warningMessage); $indexPart = $indexDisplay }
            } else { Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay }
            $IndexCounterRef.Value++
        }

        # --- Original Display Logic ---
        if ($item.PSIsContainer) {
            $DisplayedFoldersRef.Value++
            $namePart = "$($LocalColorSettings['folderS'])$($item.Name)$localAnsiReset" # folderS color
            $folderCountPart = ""; if ($ShowFolderFileCountParam) {
                 $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' }; if ($showHidden) { $countParams.Force = $true }
                 $filesCount = (Get-ChildItem @countParams -File).Count; $dirsCount = (Get-ChildItem @countParams -Directory).Count
                 $folderCountPart = " $($LocalColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$localAnsiReset"
             }
             $folderSizePart = ""; if ($ShowSizeParam) {
                 try {
                     $folderSize = if ($item.PSObject.Properties['CalculatedSize']) { $item.CalculatedSize } else { Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden $showHidden }
                     if ($null -eq $folderSize) { $folderSize = 0 }
                     $formattedFolderSize = Format-Bytes $folderSize -Concise
                     $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;90m" } else { $LocalColorSettings['meta'] }
                     $folderSizePart = " $sizeColor$formattedFolderSize$localAnsiReset"
                 } catch { Write-Verbose "Could not calculate size for '$($item.FullName)': $($_.Exception.Message)" }
             }
             $metaDataPart = ""; if ($ShowMetaDataParameter) {
                 $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes
                 $metaDataPart = " $($LocalColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$localAnsiReset"
             }
            Write-Host "$indent$coloredPrefix$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"

            if (($currentDepth + 1) -le $maxDepth) {
                $childIndentPrefix = if ($isLastItem) { "    " } else { "│   " }
                $coloredChildIndentPrefix = "$($LocalColorSettings['line'])$childIndentPrefix$localAnsiReset"
                $childIndent = $indent + $coloredChildIndentPrefix

                # --- Recursive Call - WITHOUT GroupBy ---
                $childParams = @{
                    currentPath = $item.FullName; currentDepth = $currentDepth + 1; maxDepth = $maxDepth
                    indent = $childIndent; showHidden = $showHidden; showDirectoryOnly = $showDirectoryOnly
                    LocalColorSettings= $LocalColorSettings; ExcludeExtensions = $ExcludeExtensions
                    ShowSizeParam = $ShowSizeParam; IndexCounterRef = $IndexCounterRef
                    DisplayedFoldersRef = $DisplayedFoldersRef; DisplayedFilesRef = $DisplayedFilesRef
                    SortPropertyParam = $SortPropertyParam; ShowFolderFileCountParam = $ShowFolderFileCountParam
                    ShowMetaDataParameter = $ShowMetaDataParameter
                    # GroupBy parameter is intentionally omitted
                }
                Invoke-TreeRecursion @childParams
            }
        } else { # File
            if (-not $showDirectoryOnly) {
                $DisplayedFilesRef.Value++
                $namePart = "$($LocalColorSettings['file'])$($item.Name)$localAnsiReset"
                 $sizePart = ""; if ($ShowSizeParam) {
                     $formattedSize = Format-Bytes $item.Length -Concise
                     $sizeColor = if ($item.Length -ge 1GB) { "$([char]0x1b)[1;90m" } else { $LocalColorSettings['meta'] }
                     $sizePart = " $sizeColor$formattedSize$localAnsiReset"
                 }
                 $metaDataPart = ""; if ($ShowMetaDataParameter) {
                     $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes
                     $metaDataPart = " $($LocalColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$localAnsiReset"
                 }
                Write-Host "$indent$coloredPrefix$indexPart$namePart$sizePart$metaDataPart"
            }
        }
    } # End original recursive loop
}
# --- End Reverted Invoke-TreeRecursion ---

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

# 7. Get Top-Level Items and Prepare $topLevelContent
$gciParams = @{ LiteralPath = $BasePath; ErrorAction = 'SilentlyContinue' }
if ($All.IsPresent) { $gciParams.Force = $true }
$excludedDirs = $ExcludeFolder

Write-Verbose "Getting top-level items from $BasePath"
$filteredTopLevelItems = @(Get-ChildItem @gciParams | Where-Object {
    # --- Original filtering logic ---
    $item = $_; $include = (-not $DirectoryOnly.IsPresent -or $item.PSIsContainer); $excludeDir = $false
    if ($item.PSIsContainer -and ($excludedDirs | Where-Object { $item.Name -like $_ })) { $excludeDir = $true }
    $excludeByFilter = $false
    if (($ExcludeExtensionsList.Count -gt 0) -and (-not $item.PSIsContainer)) {
        $itemExtension = if ($item.Extension) { $item.Extension.ToLowerInvariant().TrimStart('.') } else { '' }
        if ($ExcludeExtensionsList -contains $itemExtension) { $excludeByFilter = $true }
    }
    return ($include -and (-not $excludeDir) -and (-not $excludeByFilter))
})
# Defensive filter for nulls
$filteredTopLevelItems = $filteredTopLevelItems | Where-Object { $null -ne $_ }
Write-Verbose "Found $($filteredTopLevelItems.Count) top-level items after filtering."

# --- Determine final content for the loop ---
$topLevelContent = @() # Initialize CLEARLY here

if ($filteredTopLevelItems.Count -gt 0) {
    # Prepare items (potentially adding size) - This happens regardless of grouping
    $itemsToProcessTopLevel = @()
    $parsedSortArgs = ConvertTo-SortArgument -InputSortProperty $SortProperty # Parse sort args once
    $needsSizeDataTopLevel = $false
    if ($ShowSize.IsPresent) { $needsSizeDataTopLevel = $true }
    elseif ($parsedSortArgs | Where-Object { $_ -is [hashtable] -and $_.Expression -eq 'CalculatedSize' }) { $needsSizeDataTopLevel = $true }

    if ($needsSizeDataTopLevel) {
        Write-Verbose "Main Script - Adding 'CalculatedSize' property..."
        $itemsToProcessTopLevel = $filteredTopLevelItems | Select-Object -Property *, @{ Name = 'CalculatedSize'; Expression = { $itemSize = [long]-1; try { if ($_.PSIsContainer) { $itemSize = Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden ($All.IsPresent) } else { $itemSize = $_.Length } } catch { Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)" }; return $itemSize } }
    } else {
        $itemsToProcessTopLevel = $filteredTopLevelItems
    }
    Write-Verbose "Prepared $($itemsToProcessTopLevel.Count) items for processing."

    # --- Assign to $topLevelContent based on grouping ---
    # Decide whether to Group or Sort directly (using $itemsToProcessTopLevel)
    if ($PSBoundParameters.ContainsKey('GroupBy')) {
        # --- Grouping Path (Top Level Only) ---
        Write-Verbose "Main Script - Grouping by DateModified"
        # Add Group Key, ensuring it's not empty
        $itemsWithGroupKeyMaybeNull = $itemsToProcessTopLevel | Select-Object -Property *, @{ Name='DateGroupKey'; Expression={Get-DateGroup -InputDate $_.LastWriteTime} }
        $itemsWithGroupKey = $itemsWithGroupKeyMaybeNull | Where-Object { -not [string]::IsNullOrEmpty($_.DateGroupKey) }
        Write-Verbose "Items with Group Key Count: $($itemsWithGroupKey.Count)"

        # Group Items
        $groupedItemsResult = $itemsWithGroupKey | Group-Object -Property DateGroupKey
        # --- Force to Array and Check Count ---
        $groupedItemsArray = @($groupedItemsResult) # Force conversion to array
        $actualGroupCount = $groupedItemsArray.Count
        Write-Verbose "Grouped Items Actual Count (from Array): $actualGroupCount"
        if ($actualGroupCount -gt 1) {
            Write-Verbose "Sorting $($actualGroupCount) groups based on '$GroupBy'..."

            # Define the complex sort expression (remains the same as before)
            $groupSortExpression = @{ Expression = {
                    $groupName = $_.Name
                    if ($Script:DateGroupSortOrder.ContainsKey($groupName)) {
                        return $Script:DateGroupSortOrder[$groupName] # Named groups get 10-70
                    } elseif ($groupName -match '^\d{4}$') {
                        $baseYearSortValue = 1000
                        $currentYear = (Get-Date).Year
                        $groupYear = [int]$groupName
                        return $baseYearSortValue + ($currentYear - $groupYear) # Years get 1000+
                    } else {
                        return 99999 # Fallback
                    }
                } # End of Expression Hashtable
            } # End of Sort Property Definition

            # Apply sorting dynamically based on $GroupBy value
            if ($GroupBy -eq 'dma') {
                # Date Modified Ascending requested (Today first, Oldest Year last)
                Write-Verbose "-> Applying Ascending sort to groups."
                # Sort using the expression, default is ascending
                $topLevelContent = $groupedItemsArray | Sort-Object -Property $groupSortExpression
            }
            else { # $GroupBy must be 'dmd' because of ValidateSet
                # Date Modified Descending requested (Oldest Year first, Today last)
                 Write-Verbose "-> Applying Descending sort to groups."
                 # Sort using the expression, add -Descending switch
                $topLevelContent = $groupedItemsArray | Sort-Object -Property $groupSortExpression -Descending
            }

        } elseif ($actualGroupCount -eq 1) {
            # Only one group, no sorting needed
            Write-Verbose "Assigning single group array directly..."
            $topLevelContent = $groupedItemsArray
        } else {
            # No groups found
            Write-Verbose "No groups found after grouping."
             $topLevelContent = @()
        }
        Write-Verbose "Main Script - \$topLevelContent count AFTER assignment: $($topLevelContent.Count)"

    } else {
        # --- Direct Sorting Path (No Grouping) ---
        Write-Verbose "Main Script - Sorting prepared items directly..."
        $parsedSortArgs = ConvertTo-SortArgument -InputSortProperty $SortProperty
        $topLevelContent = $itemsToProcessTopLevel | Sort-Object -Property $parsedSortArgs
        Write-Verbose "Main Script - Assigning $($topLevelContent.Count) sorted items to \$topLevelContent."
    }

} else {
    Write-Verbose "Main Script - No top level items found after filtering. \$topLevelContent is empty."
}

# 8. Process Top-Level Items and Start Recursion (Tree View)
Write-Host " "
Write-Verbose "Starting tree display. MaxDepth = $MaxDepth. Processing $($topLevelContent.Count) top-level groups or items in \$topLevelContent."
# $topLevelContent now contains either sorted groups or sorted items
for ($i = 0; $i -lt $topLevelContent.Count; $i++) {
    $contentItem = $topLevelContent[$i] # GroupInfo or FileSystemInfo
    # --- Add Verbose line for debugging ---
    # Note: Corrected syntax ${i} and added check for $null before calling GetType()
    if ($null -ne $contentItem) {
        Write-Verbose "Main Loop Iteration ${i}: contentItem Type = $($contentItem.GetType().Name), Name = '$($contentItem.Name)'"
    } else {
        Write-Verbose "Main Loop Iteration ${i}: contentItem is NULL"
    }

    $isLastContentItem = ($i -eq $topLevelContent.Count - 1)

    # Check if we are processing Groups or Items (only applies at top level now)
    # Added check '-and $contentItem -is [Microsoft.PowerShell.Commands.GroupInfo]' for robustness
    if ($PSBoundParameters.ContainsKey('GroupBy') -and $contentItem -is [Microsoft.PowerShell.Commands.GroupInfo]) {
        # --- BRANCH 1: Processing a Group (Top Level) ---
        $group = $contentItem
        $itemsInGroupRaw = $group.Group

        # Filter items based on display conditions BEFORE deciding to show the group
        $displayableItemsInGroup = @($itemsInGroupRaw | Where-Object { -not $DirectoryOnly.IsPresent -or $_.PSIsContainer })

        # Only display the group if it has visible children
        if ($displayableItemsInGroup.Count -gt 0) {
            # Display Group Header (Using original group count)
            $groupPrefix = if ($isLastContentItem) { "└── " } else { "├── " }
            $coloredGroupPrefix = "$($ColorSettings['line'])$groupPrefix$AnsiReset"
            Write-Host "$coloredGroupPrefix$($ColorSettings['group'])$($group.Name)$($AnsiReset) ($($group.Count))"

            # Process Items WITHIN the Group
            $parsedGroupSortArgs = ConvertTo-SortArgument -InputSortProperty $SortProperty
            $needsSizeDataForGroup = $ShowSize.IsPresent -or ($parsedGroupSortArgs | Where-Object { $_ -is [hashtable] -and $_.Expression -eq 'CalculatedSize' })
            $itemsToProcessInGroup = @()
            if ($needsSizeDataForGroup) {
                $itemsToProcessInGroup = $displayableItemsInGroup | Select-Object -Property *, @{ Name='CalculatedSize'; Expression={ if ($_.PSObject.Properties['CalculatedSize']) { return $_.CalculatedSize }; $itemSize = [long]-1; try { if($_.PSIsContainer){ $itemSize = Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden ($All.IsPresent) } else { $itemSize = $_.Length } } catch { Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)"}; return $itemSize }}
            } else {
                $itemsToProcessInGroup = $displayableItemsInGroup
            }
            $sortedItemsInGroup = $itemsToProcessInGroup | Sort-Object -Property $parsedGroupSortArgs

            # Loop through sorted items to display in the group
            for ($j = 0; $j -lt $sortedItemsInGroup.Count; $j++) {
                $item = $sortedItemsInGroup[$j]
                $isLastItemInGroup = ($j -eq $sortedItemsInGroup.Count - 1)

                Write-Verbose "--> Inner Loop j=$j, Count=$($sortedItemsInGroup.Count), isLast=$isLastItemInGroup, ItemName='$($item.Name)'"

                $itemIndentPrefix = if ($isLastContentItem) { "    " } else { "│   " }
                $coloredItemIndentPrefix = "$($ColorSettings['line'])$itemIndentPrefix$AnsiReset"
                $itemPrefix = if ($isLastItemInGroup) { "└── " } else { "├── " }
                $coloredItemPrefix = "$($ColorSettings['line'])$itemPrefix$AnsiReset"

                Write-Verbose "    Prefixes: IndentPrefix='$itemIndentPrefix', ItemPrefix='$itemPrefix'" # Debug Prefixes


                # --- Index Logic ---
                $indexPart = ""; if ($null -ne $indexRef) { $currentIndex = $indexRef.Value; $indexDisplay = "$($ColorSettings['indexB'])[$($ColorSettings['indexN'])$currentIndex$AnsiReset$($ColorSettings['indexB'])]$AnsiReset "; $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue; if ($null -ne $existingVar) { if ($existingVar.Description -eq $Script:DSAVariableMarker) { Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay } else { $warningMessage = "Index [$currentIndex] conflict..."; $Script:IndexConflictWarnings.Add($warningMessage); $indexPart = $indexDisplay } } else { Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay }; $indexRef.Value++ }

                # --- Display item ---
                if ($item.PSIsContainer) {
                    $Script:displayedFolders++
                    $namePart = "$($ColorSettings['folderM'])$($item.Name)$AnsiReset" # folderM color
                    $folderCountPart = ""; if ($ShowFolderFileCount.IsPresent) { $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' }; if ($All.IsPresent) { $countParams.Force = $true }; $filesCount = (Get-ChildItem @countParams -File).Count; $dirsCount = (Get-ChildItem @countParams -Directory).Count; $folderCountPart = " $($ColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$AnsiReset" }
                    $folderSizePart = ""; if ($ShowSize.IsPresent) { try { $folderSize = if ($item.PSObject.Properties['CalculatedSize']) { $item.CalculatedSize } else { Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden ($All.IsPresent) }; if ($null -eq $folderSize) { $folderSize = 0 }; $formattedFolderSize = Format-Bytes $folderSize -Concise; $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }; $folderSizePart = " $sizeColor$formattedFolderSize$AnsiReset" } catch { Write-Verbose "Size err: $($_.Exception.Message)" } }
                    $metaDataPart = ""; if ($ShowMetaData.IsPresent) { $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes; $metaDataPart = " $($ColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset" }
                    Write-Host "$($coloredItemIndentPrefix)$($coloredItemPrefix)$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"

                    if ($MaxDepth -ge 1) {
                        $childIndentPrefixInternal = if ($isLastItemInGroup) { "    " } else { "│   " }
                        $coloredChildIndentPrefixInternal = "$($ColorSettings['line'])$childIndentPrefixInternal$AnsiReset"
                        $childIndent = $coloredItemIndentPrefix + $coloredChildIndentPrefixInternal

                        # --- Recursive Call - WITHOUT GroupBy ---
                        $recursionParams = @{
                            currentPath = $item.FullName; currentDepth = 1; maxDepth = $MaxDepth
                            indent = $childIndent; showHidden = $All.IsPresent; showDirectoryOnly = $DirectoryOnly.IsPresent
                            LocalColorSettings= $ColorSettings; ExcludeExtensions = $ExcludeExtensionsList
                            ShowSizeParam = $ShowSize.IsPresent; IndexCounterRef = $indexRef
                            DisplayedFoldersRef = $displayedFoldersRef; DisplayedFilesRef = $displayedFilesRef
                            SortPropertyParam = $SortProperty; ShowFolderFileCountParam = $ShowFolderFileCount.IsPresent
                            ShowMetaDataParameter = $ShowMetaData.IsPresent
                            # GroupBy intentionally omitted
                        }
                        Invoke-TreeRecursion @recursionParams
                    }
                } else { # File within group
                    if (-not $DirectoryOnly.IsPresent) {
                        $Script:displayedFiles++
                        $namePart = "$($ColorSettings['file'])$($item.Name)$AnsiReset"
                        $sizePart = ""; if ($ShowSize.IsPresent) { $formattedSize = Format-Bytes $item.Length -Concise; $sizeColor = if ($item.Length -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }; $sizePart = " $sizeColor$formattedSize$AnsiReset" }
                        $metaDataPart = ""; if ($ShowMetaData.IsPresent) { $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes; $metaDataPart = " $($ColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset" }
                        Write-Host "$($coloredItemIndentPrefix)$($coloredItemPrefix)$indexPart$namePart$sizePart$metaDataPart"
                    }
                }
            } # End inner loop for items within group
        } # End if ($displayableItemsInGroup.Count -gt 0)
        # Else: Group is not displayed if it has no displayable children

    } else {
        # --- BRANCH 2: Processing a regular Item (No Grouping OR item from non-grouping path) ---
        $item = $contentItem # Should be a FileSystemInfo object
        # Check if $item is null before proceeding - added robustness
        if ($null -eq $item) {
            # Write-Warning "Skipping null item found in topLevelContent at index $i."
            continue # Skip to next iteration
        }
        $isLastItem = $isLastContentItem

        # Apply display filtering
        $shouldDisplayItem = (-not $DirectoryOnly.IsPresent -or $item.PSIsContainer)
        if ($shouldDisplayItem) {
            # Prefix calculation
            $prefix = if ($isLastItem) { "└── " } else { "├── " }
            $coloredPrefix = "$($ColorSettings['line'])$prefix$AnsiReset"

            # --- Index Logic ---
            $indexPart = ""; if ($null -ne $indexRef) { $currentIndex = $indexRef.Value; $indexDisplay = "$($ColorSettings['indexB'])[$($ColorSettings['indexN'])$currentIndex$AnsiReset$($ColorSettings['indexB'])]$AnsiReset "; $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue; if ($null -ne $existingVar) { if ($existingVar.Description -eq $Script:DSAVariableMarker) { Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay } else { $warningMessage = "Index [$currentIndex] conflict..."; $Script:IndexConflictWarnings.Add($warningMessage); $indexPart = $indexDisplay } } else { Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay }; $indexRef.Value++ }

            # --- Original Display Logic ---
            if ($item.PSIsContainer) {
                $Script:displayedFolders++
                $namePart = "$($ColorSettings['folderM'])$($item.Name)$AnsiReset" # folderM color
                $folderCountPart = ""; if ($ShowFolderFileCount.IsPresent) { $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' }; if ($All.IsPresent) { $countParams.Force = $true }; $filesCount = (Get-ChildItem @countParams -File).Count; $dirsCount = (Get-ChildItem @countParams -Directory).Count; $folderCountPart = " $($ColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$AnsiReset" }
                $folderSizePart = ""; if ($ShowSize.IsPresent) { try { $folderSize = if ($item.PSObject.Properties['CalculatedSize']) { $item.CalculatedSize } else { Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden ($All.IsPresent) }; if ($null -eq $folderSize) { $folderSize = 0 }; $formattedFolderSize = Format-Bytes $folderSize -Concise; $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }; $folderSizePart = " $sizeColor$formattedFolderSize$AnsiReset" } catch { Write-Verbose "Size err: $($_.Exception.Message)" } }
                $metaDataPart = ""; if ($ShowMetaData.IsPresent) { $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes; $metaDataPart = " $($ColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset" }
                Write-Host "$coloredPrefix$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"

                if ($MaxDepth -ge 1) {
                    $childIndentPrefix = if ($isLastItem) { "    " } else { "│   " }
                    $coloredChildIndentPrefix = "$($ColorSettings['line'])$childIndentPrefix$AnsiReset"
                    $childIndent = $coloredChildIndentPrefix

                    # --- Recursive Call - WITHOUT GroupBy ---
                    $recursionParams = @{
                        currentPath = $item.FullName; currentDepth = 1; maxDepth = $MaxDepth
                        indent = $childIndent; showHidden = $All.IsPresent; showDirectoryOnly = $DirectoryOnly.IsPresent
                        LocalColorSettings= $ColorSettings; ExcludeExtensions = $ExcludeExtensionsList
                        ShowSizeParam = $ShowSize.IsPresent; IndexCounterRef = $indexRef
                        DisplayedFoldersRef = $displayedFoldersRef; DisplayedFilesRef = $displayedFilesRef
                        SortPropertyParam = $SortProperty; ShowFolderFileCountParam = $ShowFolderFileCount.IsPresent
                        ShowMetaDataParameter = $ShowMetaData.IsPresent
                        # GroupBy intentionally omitted
                    }
                    Invoke-TreeRecursion @recursionParams
                }
            } else { # File (no grouping)
                if (-not $DirectoryOnly.IsPresent) {
                    $Script:displayedFiles++
                    $namePart = "$($ColorSettings['file'])$($item.Name)$AnsiReset"
                    $sizePart = ""; if ($ShowSize.IsPresent) { $formattedSize = Format-Bytes $item.Length -Concise; $sizeColor = if ($item.Length -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }; $sizePart = " $sizeColor$formattedSize$AnsiReset" }
                    $metaDataPart = ""; if ($ShowMetaData.IsPresent) { $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes; $metaDataPart = " $($ColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset" }
                    Write-Host "$coloredPrefix$indexPart$namePart$sizePart$metaDataPart"
                }
            }
        } # End if ($shouldDisplayItem)
    } # End of Grouping vs Item check
} # End main loop ($topLevelContent)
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