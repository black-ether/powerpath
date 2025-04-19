[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    [Parameter(Mandatory=$false)]
    [Alias('Plain', 'NoAnsi')]
    [switch]$NoColor,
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
    [Alias('j')]
    [switch]$Json,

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
    [Alias('xf')]
    [string[]]$ExcludeFilesParam,

    [Parameter(ParameterSetName = 'Default')]
    [string[]]$Color, # Accepts pairs like: element1 code1 element2 code2 ...

    # --- Reset Parameter Set ---
    [Parameter(ParameterSetName = 'Reset', Mandatory = $true)]
    [switch]$ResetColors,

    [Alias('xd')]
    [string[]]$ExcludeDirectory = @(),

    [Parameter()]
    [Alias('reg', 'xdr')]
    [string[]]$ExcludeFolderRegex, 

    [Parameter(ParameterSetName = 'Default')]
    [Alias('sp')]
    [object[]]$SortProperty = @('Name'),

    [Parameter(ParameterSetName = 'Default')]
    [Alias('gb')]
    [ValidateSet('dma', 'dmd')]
    [string]$GroupBy,

    [Parameter()] [string]$MinSize,
    [Parameter()] [string]$MaxSize,

    [Parameter(ParameterSetName = 'Help', Mandatory = $true)]
    [Alias('h')]
    [switch]$Help
)

$helpModuleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Lib\help'
$helpModulePath = Join-Path -Path $helpModuleDir -ChildPath 'DSA.Help.psm1'
Import-Module -Name $helpModulePath -Force
$script:sizeCache = @{}  # Cache key: "Path:ShowHidden"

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
    return Join-Path $configDirBase 'dsa_settings.psd1'
}
function Import-DSAColorSettings {
    param([hashtable]$DefaultSettings)
    $configPath = Get-DSAColorConfigPath; if (-not $configPath) { return $DefaultSettings.Clone() }
    if (Test-Path $configPath) {
        try {
            $loadedSettings = Import-PowerShellDataFile -Path $configPath -ErrorAction SilentlyContinue -ErrorVariable loadError
            if ($loadError) { throw $loadError[0] }
            if ($loadedSettings -is [hashtable]) {
                $validSettings = $DefaultSettings.Clone()
                foreach ($key in $loadedSettings.Keys) {
                    $validSettings[$key] = $loadedSettings[$key]
                }
                # Ensure all default settings are present
                foreach ($defaultKey in $DefaultSettings.Keys) {
                    if (-not $validSettings.ContainsKey($defaultKey)) {
                        Write-Warning "Adding missing key '$defaultKey'.";
                        $validSettings[$defaultKey] = $DefaultSettings[$defaultKey]
                    }
                }
                Write-Verbose "Loaded settings from $configPath"; return $validSettings
            } else { Write-Warning "Config '$configPath' not valid hashtable. Overwriting."; Save-DSAColorSettings -Settings $DefaultSettings; return $DefaultSettings.Clone() }
        } catch { Write-Warning "Error loading '$configPath': $($_.Exception.Message). Using defaults."; return $DefaultSettings.Clone() }
    } else { Write-Verbose "Config not found at $configPath. Creating."; Save-DSAColorSettings -Settings $DefaultSettings; return $DefaultSettings.Clone() }
}
function Save-DSAColorSettings {
    param(
        [Parameter(Mandatory=$true)]
        [hashtable]$Settings
    )
    $configPath = Get-DSAColorConfigPath
    if (-not $configPath) { return }

    $lines = @()
    $lines += "@{" # Start of hashtable definition

    # Iterate through settings, sort by key name for consistent output
    $Settings.GetEnumerator() | Sort-Object Name | ForEach-Object {
        $key = $_.Name
        $value = $_.Value
        $formattedValueString = "" 

        # Check the type of the value and format accordingly for PSD1 syntax
        if ($value -is [string]) {
            # Strings need surrounding single quotes, and internal single quotes escaped (' -> '')
            $escapedValue = $value -replace "'", "''"
            $formattedValueString = "'$escapedValue'"
        }
        elseif ($value -is [bool]) {
            # Booleans should be written as $true or $false literals
            $formattedValueString = if ($value) { '$true' } else { '$false' }
        }
        elseif ($value -is [numeric]) {
            # Use number directly
            $formattedValueString = $value
       }
       # Add more elseif conditions here if you store other types like arrays (@()) etc.
       else {
            Write-Warning "Unsupported data type '$($value.GetType().FullName)' for key '$key' in Save-DSAColorSettings. Saving as string."
            $escapedValue = "$value" -replace "'", "''" # Convert to string and escape
            $formattedValueString = "'$escapedValue'"
       }

        $lines += "    '$key' = $formattedValueString"
    }
    $lines += "}" 
    $psd1Content = $lines -join [System.Environment]::NewLine
    try {
        # Save the generated content to the file
        Set-Content -Path $configPath -Value $psd1Content -Encoding UTF8 -ErrorAction Stop
        Write-Verbose "Saved color settings to $configPath"
    } catch {
        Write-Warning "Failed to save color settings to '$configPath': $($_.Exception.Message)"
    }
}
function Get-FolderSizeBytesRobo {
    param(
        [Parameter(Mandatory = $false)]
        [ValidateScript({ Test-Path -LiteralPath $_ -PathType Container })]
        [string]$LiteralPath,
        [Parameter(Mandatory = $false)]
        [bool]$ShowHidden = $false
    )
    # Generate a unique cache key
    $cacheKey = "${LiteralPath}:${ShowHidden}"
    # Return cached size if available
    if ($script:sizeCache.ContainsKey($cacheKey)) {
        Write-Verbose "Using cached size for '$LiteralPath' (ShowHidden=$ShowHidden)"
        return $script:sizeCache[$cacheKey]
    }
    # Proceed with robocopy if not cached
    $robocopyParams = @(
        $LiteralPath, 'NULL', '/L', '/NJH', '/BYTES', '/S', '/NC', '/NFL', '/NDL', '/MT:12'
    )
    if ($ShowHidden) { $robocopyParams += '/IA:HS' }
    try {
        $robocopyOutput = robocopy $robocopyParams 2>$null
        $bytesLine = $robocopyOutput | Where-Object { $_ -match "Bytes\s*:" }
        if ($bytesLine -match "Bytes\s*:\s*(\d+)") {
            $size = [long]$matches[1]
            $script:sizeCache[$cacheKey] = $size  # Cache the result
            return $size
        } else {
            Write-Verbose "Robocopy output did not contain Bytes line for '$LiteralPath'"
            return -1
        }
    } catch {
        Write-Verbose "Error running Robocopy for '$LiteralPath': $($_.Exception.Message)"
        return -1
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
            'dc'  { $sortArgs.Add('CreationTime'); Write-Verbose "Parsed key '$key' -> Date Created Ascending"; break }
            'dcd' { $sortArgs.Add(@{Expression='CreationTime'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Date Created Descending"; break }
            'la'  { $sortArgs.Add('LastAccessTime'); Write-Verbose "Parsed key '$key' -> Date Accessed Ascending"; break }
            'lad' { $sortArgs.Add(@{Expression='LastAccessTime'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Date Accessed Descending"; break }
            'fp'  { $sortArgs.Add('FullName'); Write-Verbose "Parsed key '$key' -> Full Path Ascending"; break }
            'fpd' { $sortArgs.Add(@{Expression='FullName'; Descending=$true}); Write-Verbose "Parsed key '$key' -> Full Path Descending"; break }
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

function Convert-SizeToBytes {
    param(
        [Parameter(Mandatory)]
        [string]$SizeString
    )
    $SizeString = $SizeString.Trim()
    if ($SizeString -match '^(\d+(\.\d+)?)\s*(k|m|g)?b?$') {
        $value = [double]$Matches[1]
        $unit = $Matches[3].ToLower()
        try {
            switch ($unit) {
                'k' { return [long]($value * 1KB) }
                'm' { return [long]($value * 1MB) }
                'g' { return [long]($value * 1GB) }
                default { return [long]$value } # No unit or just 'b', assume bytes
            }
        } catch {
             Write-Error "Error converting size '$SizeString' to bytes (potential overflow?): $($_.Exception.Message)"
             return $null
        }
    } else {
        Write-Warning "Invalid size format: '$SizeString'. Could not convert to bytes."
        return $null
    }
}

function Build-TreeData {
    param(
        [string]$currentPath,
        [int]$currentDepth,
        [int]$maxDepth, # Assuming 0 means infinite depth based on main script usage
        [bool]$showHidden = $false,
        [bool]$showDirectoryOnly = $false,
        [string[]]$ExcludeFiles = @(),
        [object]$SortPropertyParam # Should contain args suitable for Sort-Object
    )

    # Ensure we ALWAYS return an array, even if errors occur
    $treeData = @()
    try {
        $gciParams = @{ LiteralPath = $currentPath; ErrorAction = 'SilentlyContinue' } # Keep SilentlyContinue for GCI itself
        if ($showHidden) { $gciParams.Force = $true }

        Write-Verbose "Build-TreeData: Processing '$currentPath' at depth $currentDepth (MaxDepth: $maxDepth)"

        # Get, filter, and sort items - wrap this part in case of errors
        $sortedItems = @()
        try {
            $items = Get-ChildItem @gciParams
            $filteredItems = $items | Where-Object {
                $item = $_
                # Apply filtering logic consistent with your main script
                $include = (-not $showDirectoryOnly -or $item.PSIsContainer)
                $excludeByFilter = $false
                if (($ExcludeFiles.Count -gt 0) -and (-not $item.PSIsContainer)) {
                    $itemExtension = if ($item.Extension) { $item.Extension.ToLowerInvariant().TrimStart('.') } else { '' }
                    if ($ExcludeFiles -contains $itemExtension) { $excludeByFilter = $true }
                }
                return ($include -and (-not $excludeByFilter))
            }
            # Ensure no nulls crept in (though GCI shouldn't produce them)
            $filteredItems = $filteredItems | Where-Object { $null -ne $_ }

            if ($filteredItems.Count -gt 0) {
                Write-Verbose "Build-TreeData: Found $($filteredItems.Count) items before sorting in '$currentPath'."
                # Use the SortPropertyParam - make sure it's valid for Sort-Object
                $sortedItems = $filteredItems | Sort-Object -Property $SortPropertyParam
                Write-Verbose "Build-TreeData: Sorted $($sortedItems.Count) items in '$currentPath'."
            } else {
                 Write-Verbose "Build-TreeData: No items found or all items filtered in '$currentPath'."
            }
        } catch {
            Write-Warning "Build-TreeData: Error during Get/Filter/Sort in '$currentPath': $($_.Exception.Message)"
            # Allow execution to continue, $sortedItems will be empty.
        }


        foreach ($item in $sortedItems) {
            $itemData = [PSCustomObject]@{
                Name        = $item.Name
                FullName    = $item.FullName
                IsDirectory = $item.PSIsContainer
                # You could add more properties here if needed for JSON
                # Length      = if(-not $item.PSIsContainer) { $item.Length } else { $null }
                # LastWriteTime = $item.LastWriteTime
            }

            if ($item.PSIsContainer) {
                # --- REVISED DEPTH CHECK ---
                # Treat maxDepth 0 as infinite, otherwise check depth level (using -lt for levels down)
                if ($maxDepth -eq 0 -or ($currentDepth + 1) -lt $maxDepth) {
                    Write-Verbose "Build-TreeData: Recursing into '$($item.FullName)' (CurrentDepth: $currentDepth, NextDepth: $($currentDepth + 1))"
                    $recursiveParams = @{
                        currentPath       = $item.FullName
                        currentDepth      = $currentDepth + 1
                        maxDepth          = $maxDepth # Pass original maxDepth down
                        showHidden        = $showHidden
                        showDirectoryOnly = $showDirectoryOnly
                        ExcludeFiles = $ExcludeFiles
                        SortPropertyParam = $SortPropertyParam
                    }
                    # Recursively call and assign the result to Children
                    $childData = Build-TreeData @recursiveParams
                    # Only add Children property if the recursive call returned something
                    if ($null -ne $childData -and $childData.Count -gt 0){
                        $itemData | Add-Member -MemberType NoteProperty -Name Children -Value $childData -Force
                        Write-Verbose "Build-TreeData: Added $($childData.Count) children to '$($itemData.Name)'"     
                    }
                } else {
                    Write-Verbose "Build-TreeData: Recursive call for '$($itemData.Name)' returned no children."
                }
            } elseif ($null -eq $itemData.PSObject.Properties['Length']) {
                 # Add Length for files if not already added above
                 $itemData | Add-Member -MemberType NoteProperty -Name Length -Value $item.Length
            }

            $treeData += $itemData # Add the object for the current item
        }
    } catch {
        # Catch unexpected errors in the main try block
        Write-Error "Build-TreeData: Unexpected error processing '$currentPath': $($_.Exception.Message)"
    } finally {
        # This block ALWAYS executes
        Write-Verbose "Build-TreeData: Finished processing '$currentPath'. Returning $($treeData.Count) node(s)."
    }
    return $treeData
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
    slash = $true
}


# --- Load or Initialize Color Settings ---
$ColorSettings = Import-DSAColorSettings -DefaultSettings $DefaultColors
try {
    # Attempt conversion - this handles strings like "true", "false" (case-insensitive) and numbers 0, 1
    $slash = [System.Convert]::ToBoolean($ColorSettings.slash)
} catch {
    # If conversion fails (e.g., value was something else), default to false and warn
    Write-Warning "Could not convert configuration value '$($ColorSettings.slash)' for 'slash' setting to Boolean. Defaulting to \$false."
    $slash = $true
}
if ($NoColor.IsPresent) {
    Write-Verbose "Plain text output requested. Disabling ANSI colors."
    $AnsiReset = '' 

    # 1. Create an explicit, separate array of the keys first.
    $keysArray = @($ColorSettings.Keys)

    # 2. Iterate over the separate array of keys.
    foreach ($key in $keysArray) {

        $ColorSettings[$key] = ''
    }
    # $ColorSettings['slash'] = $false # Uncomment this if needed, place it after the loop

}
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
    if ($Color.Count % 2 -ne 0) {
        Write-Warning "Odd number of -Color args. Requires key-value pairs (e.g., -Color @('file', '1;33', 'slash', 'true'))."
    } else {
        $tempSettings = $ColorSettings.Clone()
        $changeApplied = $false
        for ($i = 0; $i -lt $Color.Count; $i += 2) {
            $element = $Color[$i].ToLower() # Key (e.g., 'file', 'slash')
            $userInput = $Color[$i+1]     # Value (e.g., '1;33', 'false')

            if ($tempSettings.ContainsKey($element)) {
                $newValue = $null          # Variable to hold the final value to be stored
                $isValidInput = $false     # Flag to track if input is valid for the key type

                # --- Handle 'slash' key specifically ---
                if ($element -eq 'slash') {
                    if ($userInput -match '^(?i)(true|false)$') { # Case-insensitive match for true/false
                        try {
                            $newValue = [System.Convert]::ToBoolean($userInput)
                            $isValidInput = $true # Set flag for valid boolean input
                            Write-Verbose "Interpreted boolean value '$userInput' as '$newValue' for element '$element'"
                        } catch {
                            Write-Warning "Failed to convert '$userInput' to boolean for '$element'."
                        }
                    } else {
                        Write-Warning "Invalid value '$userInput' for '$element'. Expected 'true' or 'false'."
                    }
                }
                # --- ELSE: Handle all other keys (assumed to be colors) ---
                else {
                    # --- Use CORRECT variable names $userInput, $newValue, $isValidInput ---
                    if ($userInput -match '^[\d;]+$') { # Check $userInput
                        # Simplified format (e.g., "1;33") - wrap it
                        $newValue = "$([char]0x1b)[${userInput}m" # Assign to $newValue, use $userInput
                        $isValidInput = $true                   # Set flag for valid color input
                        Write-Verbose "Interpreted simplified code '$userInput' as '$newValue' for element '$element'"
                    }
                    elseif ($userInput -match '^(\e\[|\$?\(\s*\[char\]0x1b\s*\)\[).+m$') { # Check $userInput
                        # Full ANSI format - use as is
                        $newValue = $userInput                  # Assign to $newValue, use $userInput
                        $isValidInput = $true                   # Set flag for valid color input
                        Write-Verbose "Using provided full ANSI code '$userInput' for element '$element'"
                    }
                    else {
                        # Invalid format for a color
                        Write-Warning "Invalid format '$userInput' for color element '$element'. Expected digits/semicolons (e.g., '1;31') or full ANSI sequence (e.g., '$([char]0x1b)[1;31m')." # Use $userInput
                    }
                    # --- End Variable Name Fixes ---
                }

                # --- Apply the change IF input was valid AND value is different ---
                # --- This check IS necessary ---
                if ($isValidInput -and $null -ne $newValue) {
                    if (-not $tempSettings.ContainsKey($element) -or $tempSettings[$element] -ne $newValue) {
                        $tempSettings[$element] = $newValue # Store the boolean OR the string
                        $changeApplied = $true
                        Write-Verbose "Setting staged for update: $element = $newValue"
                    } else {
                         Write-Verbose "Setting for '$element' is already '$($tempSettings[$element])'. No change needed."
                    }
                } # End if ($isValidInput...)

            } else { # Key not found
                 Write-Warning "Unknown setting element '$($Color[$i])'. Allowed elements: $($ColorSettings.Keys | Sort-Object | Out-String)."
            }
        } # End for loop

        # If any changes were applied, update the main settings and flag for saving
        if ($changeApplied) {
            $ColorSettings = $tempSettings
            $colorsWereChanged = $true
            # Update the $slash variable immediately if it was changed
            if ($tempSettings.ContainsKey('slash')) {
                 try { $slash = [System.Convert]::ToBoolean($tempSettings.slash) } catch { $slash = $false } # Re-apply conversion robustness
            }
        }
    } # End else (even number of args)

    # Save if changes were made
    if ($colorsWereChanged) {
        Write-Verbose "Saving updated settings."
        Save-DSAColorSettings -Settings $ColorSettings
    }
} # End if ($PSBoundParameters.ContainsKey('Color'))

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
        [string[]]$ExcludeFiles = @(),
        [bool]$ShowSizeParam = $false,
        [bool]$ShowFolderFileCountParam = $false,
        [bool]$ShowMetaDataParameter = $false,
        [object[]]$SortPropertyParam,
        [ref]$DisplayedFoldersRef,
        [ref]$DisplayedFilesRef,
        [bool]$slash
    )

    # $excludedDirs = $ExcludeDirectory
    # $localAnsiReset = "$([char]0x1b)[0m"

    $gciParams = @{ LiteralPath = $currentPath; ErrorAction = 'SilentlyContinue' }
    if ($showHidden) { $gciParams.Force = $true }

        # Get items, filter nulls just in case
    $filteredItems = @(Get-ChildItem @gciParams | Where-Object {
        # --- Start REPLACEMENT Where-Object Block for Invoke-TreeRecursion ---
        $item = $_
        $include = (-not $showDirectoryOnly -or $item.PSIsContainer) 
        $excludeDir = $false
        $excludeFile = $false 
        $sizeOk = $true

        # --- Folder Exclusion ---
        if ($item.PSIsContainer) {
            # 1. Check -like patterns (-x / $ExcludeDirectory)
            # Accessing $ExcludeDirectory directly (assuming it's available from script scope or passed appropriately)
            if ($PSBoundParameters.ContainsKey('ExcludeDirectory') -and $ExcludeDirectory) { 
                foreach ($likePattern in $ExcludeDirectory) {
                    if ($item.Name -like $likePattern) {
                        Write-Verbose "Excluding directory '$($item.Name)' during recursion due to -like match on '$likePattern' (-x)"
                        $excludeDir = $true
                        break 
                    }
                }
            }

            # 2. Check -match patterns (-reg / $ExcludeFolderRegex) only if not already excluded by -like
            # Accessing $ExcludeFolderRegex directly (assuming it's available from script scope)
            if (-not $excludeDir -and $PSBoundParameters.ContainsKey('ExcludeFolderRegex') -and $ExcludeFolderRegex) { 
                foreach ($regexPattern in $ExcludeFolderRegex) {
                    try {
                        if ($item.Name -match $regexPattern) {
                            Write-Verbose "Excluding directory '$($item.Name)' during recursion due to -match on '$regexPattern' (-reg)"
                            $excludeDir = $true
                            break 
                        }
                    } catch {
                        Write-Warning "Invalid regex pattern '$regexPattern' provided via -reg/-xreg during recursion. Error: $($_.Exception.Message)"
                    }
                }
            }
        }

        # --- File Exclusion ---
        if (-not $excludeDir -and (-not $item.PSIsContainer) -and $ExcludeFilesList.Count -gt 0) { # Or $ExcludeFiles in the function
            # Use the original item name
            foreach ($pattern in $ExcludeFilesList) { # Or $ExcludeFiles
                # Match original name against the original pattern
                if ($item.Name -match $pattern) {
                    Write-Verbose "Excluding file '$($item.Name)' due to pattern match '$pattern' (-xf)"
                    $excludeFile = $true
                    break
                }
            }
        }

            # --- Size Exclusion ---
        # Apply only if not already excluded by name/type/folder rules AND if it's a file
        if (-not $excludeDir -and -not $excludeFile) {
            $itemSize = [long]-1 # Default to -1 (unknown/error)
    
            if (-not $item.PSIsContainer) {
                # It's a file, use its Length property
                $itemSize = $item.Length
                Write-Verbose "Checking file '$($item.Name)' during recursion size: $itemSize bytes"
            }
            elseif ($item.PSIsContainer) {
                # It's a directory, call Get-FolderSizeBytesRobo
                # Use the function's $showHidden parameter
                Write-Verbose "Calculating size for directory '$($item.FullName)' during recursion..."
                $itemSize = Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden:$showHidden
                 Write-Verbose "Calculated size for directory '$($item.FullName)' during recursion: $itemSize bytes"
            }
    
            # Only apply size filter if we got a valid size (>= 0)
            if ($itemSize -ge 0) {
                # Check MinSize (using $script:minSizeBytes)
                if ($null -ne $script:minSizeBytes -and $itemSize -lt $script:minSizeBytes) {
                    $sizeOk = $false
                     Write-Verbose "Excluding '$($item.Name)' during recursion (size $($itemSize) B) - below MinSize ($($script:minSizeBytes) B)"
                }
                # Check MaxSize only if MinSize check passed
                if ($sizeOk -and $null -ne $script:maxSizeBytes -and $itemSize -gt $script:maxSizeBytes) {
                    $sizeOk = $false
                    Write-Verbose "Excluding '$($item.Name)' during recursion (size $($itemSize) B) - above MaxSize ($($script:maxSizeBytes) B)"
                }
            } else {
                Write-Verbose "Could not determine size for '$($item.Name)' during recursion (returned $itemSize). Skipping size filter for this item."
                # Keep $sizeOk = $true if size determination failed? Or set to $false? Currently keeping $true.
            }
        }
        # --- Final Decision ---
        return ($include -and (-not $excludeDir) -and (-not $excludeFile) -and $sizeOk)
        # --- End REPLACEMENT Where-Object Block ---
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
                    $itemSize = [long]-1; try { if ($_.PSIsContainer) { 
                        # This now uses the CACHED function
                        Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden $showHidden 
                    } else { 
                        $_.Length 
                    } } catch { Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)" }; return $itemSize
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
        $prefix = if ($isLastItem) { "╰── " } else { "├── " }
        $coloredPrefix = "$($LocalColorSettings['line'])$prefix$AnsiReset"

        # --- Index Logic in Invoke-TreeRecursion ---
        $indexPart = ""; if ($null -ne $IndexCounterRef) {
            $currentIndex = $IndexCounterRef.Value
            $indexDisplay = "$($LocalColorSettings['indexB'])[$($LocalColorSettings['indexN'])$currentIndex$AnsiReset$($LocalColorSettings['indexB'])]$AnsiReset "
            $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue
            if ($null -ne $existingVar) {
                if ($existingVar.Description -eq $Script:DSAVariableMarker) {
                    Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay
                } else {
                    $warningMessage = "..."; $Script:IndexConflictWarnings.Add($warningMessage); $indexPart = $indexDisplay
                }
            } else {
                Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay
            }
            # Add to the *script-scoped* array
            $Script:dsaIndexedPaths += [PSCustomObject]@{
                Index = $currentIndex
                Path = $item.FullName
                Source = 'dsa'
            }
            $IndexCounterRef.Value++
        }

        # --- Original Display Logic ---
        if ($item.PSIsContainer) {
            $folderSuffix = if ($slash -and (($currentDepth + 1) -le $maxDepth)) { "/" } else { "" }
            $namePart = "$($LocalColorSettings['folderS'])$($item.Name)$folderSuffix$($AnsiReset)" # folderS color
            $folderCountPart = ""; if ($ShowFolderFileCountParam) {
                 $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' }; if ($showHidden) { $countParams.Force = $true }
                 $filesCount = (Get-ChildItem @countParams -File).Count; $dirsCount = (Get-ChildItem @countParams -Directory).Count
                 $folderCountPart = " $($LocalColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$AnsiReset"
             }
             $folderSizePart = ""; if ($ShowSizeParam) {
                 try {
                     $folderSize = if ($item.PSObject.Properties['CalculatedSize']) { $item.CalculatedSize } else { Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden $showHidden }
                     if ($null -eq $folderSize) { $folderSize = 0 }
                     $formattedFolderSize = Format-Bytes $folderSize -Concise
                     $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;90m" } else { $LocalColorSettings['meta'] }
                     $folderSizePart = " $sizeColor$formattedFolderSize$AnsiReset"
                 } catch { Write-Verbose "Could not calculate size for '$($item.FullName)': $($_.Exception.Message)" }
             }
             $metaDataPart = ""; if ($ShowMetaDataParameter) {
                 $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes
                 $metaDataPart = " $($LocalColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset"
             }
            Write-Output "$indent$coloredPrefix$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"

            if (($currentDepth + 1) -le $maxDepth) {
                $childIndentPrefix = if ($isLastItem) { "    " } else { "│   " }
                $coloredChildIndentPrefix = "$($LocalColorSettings['line'])$childIndentPrefix$AnsiReset"
                $childIndent = $indent + $coloredChildIndentPrefix

                # --- Recursive Call - WITHOUT GroupBy ---
                $childParams = @{
                    currentPath = $item.FullName; currentDepth = $currentDepth + 1; maxDepth = $maxDepth
                    indent = $childIndent; showHidden = $showHidden; showDirectoryOnly = $showDirectoryOnly
                    LocalColorSettings= $LocalColorSettings; ExcludeFiles = $ExcludeFiles
                    ShowSizeParam = $ShowSizeParam; IndexCounterRef = $IndexCounterRef
                    DisplayedFoldersRef = $DisplayedFoldersRef; DisplayedFilesRef = $DisplayedFilesRef
                    SortPropertyParam = $SortPropertyParam; ShowFolderFileCountParam = $ShowFolderFileCountParam
                    ShowMetaDataParameter = $ShowMetaDataParameter; slash = $slash
                    # GroupBy parameter is intentionally omitted
                }
                Invoke-TreeRecursion @childParams
            }
        } else { # File
            if (-not $showDirectoryOnly) {
                $DisplayedFilesRef.Value++
                $namePart = "$($LocalColorSettings['file'])$($item.Name)$AnsiReset"
                 $sizePart = ""; if ($ShowSizeParam) {
                     $formattedSize = Format-Bytes $item.Length -Concise
                     $sizeColor = if ($item.Length -ge 1GB) { "$([char]0x1b)[1;90m" } else { $LocalColorSettings['meta'] }
                     $sizePart = " $sizeColor$formattedSize$AnsiReset"
                 }
                 $metaDataPart = ""; if ($ShowMetaDataParameter) {
                     $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes
                     $metaDataPart = " $($LocalColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset"
                 }
                Write-Output "$indent$coloredPrefix$indexPart$namePart$sizePart$metaDataPart"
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
$Script:dsaIndexedPaths = @() # Initialize an empty array with script scope
if ($Index.IsPresent) { $indexRef = [ref]$Script:dsa_index_counter }

# 4. Prep Exclude List
$ExcludeFilesList = @()
if ($PSBoundParameters.ContainsKey('ExcludeFilesParam')) {
    $ExcludeFilesList = $ExcludeFilesParam | ForEach-Object { # Assuming -xf maps to -ExcludeFilesParam
        $_.Trim()
    } | Where-Object { $_ -ne '' }
}

# 5. Init Displayed Counters
$Script:displayedFolders = 0
$Script:displayedFiles = 0
$displayedFoldersRef = [ref]$Script:displayedFolders
$displayedFilesRef = [ref]$Script:displayedFiles
$Script:IndexConflictWarnings = [System.Collections.Generic.List[string]]::new()


# 5.5 Initialize size variables in script scope
$script:minSizeBytes = $null
$script:maxSizeBytes = $null

# Parse MinSize parameter if provided
if ($PSBoundParameters.ContainsKey('MinSize')) {
    $script:minSizeBytes = Convert-SizeToBytes $MinSize
    if ($null -eq $script:minSizeBytes -and -not [string]::IsNullOrEmpty($MinSize)) { # Check if conversion failed for non-empty input
        Write-Error "Invalid -MinSize value '$MinSize'. Please use format like '100', '50kb', '10mb', '1.5gb'."
        # Consider exiting or handling the error appropriately
        # Exit # Example: Exit if invalid
    }
}

# Parse MaxSize parameter if provided
if ($PSBoundParameters.ContainsKey('MaxSize')) {
    $script:maxSizeBytes = Convert-SizeToBytes $MaxSize
    if ($null -eq $script:maxSizeBytes -and -not [string]::IsNullOrEmpty($MaxSize)) { # Check if conversion failed for non-empty input
        Write-Error "Invalid -MaxSize value '$MaxSize'. Please use format like '100', '50kb', '10mb', '1.5gb'."
        # Consider exiting or handling the error appropriately
        # Exit # Example: Exit if invalid
    }
}

# Optional: Validate MinSize is not greater than MaxSize
if ($null -ne $script:minSizeBytes -and $null -ne $script:maxSizeBytes -and $script:minSizeBytes -gt $script:maxSizeBytes) {
    Write-Error "-MinSize ($MinSize) cannot be greater than -MaxSize ($MaxSize)."
    # Consider exiting or handling the error appropriately
    # Exit # Example: Exit if invalid
}

Write-Verbose "Filtering enabled - MinSize: $($minSizeBytes) bytes, MaxSize: $($maxSizeBytes) bytes"


# 7. Get Top-Level Items and Prepare $topLevelContent
$gciParams = @{ LiteralPath = $BasePath; ErrorAction = 'SilentlyContinue' }
if ($All.IsPresent) { $gciParams.Force = $true }
# $excludedDirs = $ExcludeDirectory

Write-Verbose "Getting top-level items from $BasePath"
$filteredTopLevelItems = @(Get-ChildItem @gciParams | Where-Object {
    $item = $_
    $include = (-not $DirectoryOnly.IsPresent -or $item.PSIsContainer) 
    $excludeDir = $false
    $excludeFile = $false
    $sizeOk = $true 

    # --- Folder Exclusion ---
    if ($item.PSIsContainer) {
        # 1. Check -like patterns (-x / $ExcludeDirectory)
        if ($PSBoundParameters.ContainsKey('ExcludeDirectory') -and $ExcludeDirectory) { 
            foreach ($likePattern in $ExcludeDirectory) {
                if ($item.Name -like $likePattern) {
                    Write-Verbose "Excluding top-level directory '$($item.Name)' due to -like match on '$likePattern' (-x)"
                    $excludeDir = $true
                    break 
                }
            }
        }

        # 2. Check -match patterns (-reg / $ExcludeFolderRegex) only if not already excluded by -like
        if (-not $excludeDir -and $PSBoundParameters.ContainsKey('ExcludeFolderRegex') -and $ExcludeFolderRegex) {
             foreach ($regexPattern in $ExcludeFolderRegex) {
                 try {
                     if ($item.Name -match $regexPattern) {
                         Write-Verbose "Excluding top-level directory '$($item.Name)' due to -match on '$regexPattern' (-reg)"
                         $excludeDir = $true
                         break 
                     }
                 } catch {
                     Write-Warning "Invalid top-level regex pattern '$regexPattern' provided via -reg/-xreg. Error: $($_.Exception.Message)"
                 }
             }
        }
    }

    # --- File Exclusion ---
    # Using the main script's variable: $ExcludeFilesList
    if (-not $excludeDir -and (-not $item.PSIsContainer) -and $ExcludeFilesList.Count -gt 0) { # Or $ExcludeFiles in the function
        # Use the original item name
        foreach ($pattern in $ExcludeFilesList) { # Or $ExcludeFiles
            # Match original name against the original pattern
            if ($item.Name -match $pattern) {
                Write-Verbose "Excluding file '$($item.Name)' due to pattern match '$pattern' (-xf)"
                $excludeFile = $true
                break
            }
        }
    }

    # --- Size Exclusion ---
    # Apply only if not already excluded by name/type/folder rules
    if (-not $excludeDir -and -not $excludeFile) {

         # --- MODIFICATION START ---
        # Check IF size filtering is enabled for this run BEFORE calculating anything
        $isSizeFilteringActive = ($null -ne $script:minSizeBytes) -or ($null -ne $script:maxSizeBytes)

        # Only calculate and check size if MinSize or MaxSize parameters were actually used
        if ($isSizeFilteringActive) {
            Write-Verbose "Size filtering is active this run. Proceeding with size check for '$($item.Name)'."

            $itemSize = [long]-1 # Default to -1 (unknown/error)

            if (-not $item.PSIsContainer) {
                # It's a file, use its Length property (cheap)
                $itemSize = $item.Length
                Write-Verbose "Checking file '$($item.Name)' size: $itemSize bytes"
            }
            elseif ($item.PSIsContainer) {
                # It's a directory, call Get-FolderSizeBytesRobo (expensive)
                # Use $All.IsPresent for the -ShowHidden equivalent in top-level scope
                Write-Verbose "Calculating size for directory '$($item.FullName)' (Filter Active)..."
                $itemSize = Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden:$All.IsPresent
                Write-Verbose "Calculated size for directory '$($item.FullName)': $itemSize bytes (Filter Active)"
            }

            # Only apply size filter if we got a valid size (>= 0)
            if ($itemSize -ge 0) {
                # Check MinSize (using $script:minSizeBytes)
                # $sizeOk is initialized to $true at the top of the Where-Object block
                if ($null -ne $script:minSizeBytes -and $itemSize -lt $script:minSizeBytes) {
                    $sizeOk = $false
                    Write-Verbose "Excluding '$($item.Name)' (size $($itemSize) B) - below MinSize ($($script:minSizeBytes) B)"
                }
                # Check MaxSize only if MinSize check passed
                if ($sizeOk -and ($null -ne $script:maxSizeBytes) -and $itemSize -gt $script:maxSizeBytes) {
                    $sizeOk = $false
                    Write-Verbose "Excluding '$($item.Name)' (size $($itemSize) B) - above MaxSize ($($script:maxSizeBytes) B)"
                }
            } else {
                Write-Verbose "Could not determine size for '$($item.Name)' (returned $itemSize). Skipping size filter for this item."
                # Keep $sizeOk = $true if size determination failed. If we can't check size, don't exclude based on it.
            }
        } else {
            # Size filtering is NOT active for this run.
            # $sizeOk remains $true (its initial value), so the item won't be excluded based on size.
            Write-Verbose "Size filtering not active for '$($item.Name)'. Skipping size calculation in filter."
        }

    }    
    # --- Final Decision ---
    return ($include -and (-not $excludeDir) -and (-not $excludeFile) -and $sizeOk)
    # --- End REPLACEMENT Where-Object Block ---
})
# Defensive filter for nulls
$filteredTopLevelItems = $filteredTopLevelItems | Where-Object { $null -ne $_ } # Keep this null filter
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

# --- BRANCH: JSON Output or Formatted Tree Output ---
if ($Json.IsPresent) {

    # --- JSON Output Path ---
    Write-Verbose "JSON output requested. Building tree data structure..."

    # 1. Prepare parameters for Build-TreeData
    $buildTreeParams = @{
        currentPath       = $BasePath
        currentDepth      = 0
        maxDepth          = $MaxDepth
        showHidden        = $All.IsPresent
        showDirectoryOnly = $DirectoryOnly.IsPresent
        ExcludeFiles = $ExcludeFilesList
        SortPropertyParam = ConvertTo-SortArgument -InputSortProperty $SortProperty
    }
    # Write-Host ($buildTreeParams | Out-String) -ForegroundColor Yellow


    # 2. Call Build-TreeData
    $treeDataObject = Build-TreeData @buildTreeParams
   

    # 3. Convert to JSON
    $jsonDepth = if ($MaxDepth -gt 0) { $MaxDepth + 10 } else { 100 }
    Write-Verbose "Converting data structure to JSON with depth $jsonDepth"
    $jsonOutput = $treeDataObject | ConvertTo-Json -Depth $jsonDepth
    Write-Verbose $jsonOutput # Write the JSON here for debug BEFORE the final output

    # 4. Output the JSON string and exit
    $jsonOutput
    exit 0

} else {
    # --- Formatted Tree Output Path (Existing Logic) ---
    Write-Verbose "Formatted tree output requested. Proceeding with standard display logic."

# 6. Print Root Path
if ($ShowPathInfo.IsPresent) {
    Write-Output ""
    Write-Output " $($ColorSettings['meta'])$BasePath$($AnsiReset)"
}

# 8. Process Top-Level Items and Start Recursion (Tree View)
$rootFolderName = Split-Path -Path $BasePath -Leaf
if ($slash) {
    $rootFolderName += "/"
}
Write-Output ""
Write-Output "$($ColorSettings['group'])$rootFolderName$($AnsiReset)"
# Write-Output "$($ColorSettings['line'])│   " Add this line if you want more space between the root and the first item

Write-Verbose "Starting tree display. MaxDepth = $MaxDepth. Processing $($topLevelContent.Count) top-level groups or items in \$topLevelContent."
# $topLevelContent now contains either sorted groups or sorted items
for ($i = 0; $i -lt $topLevelContent.Count; $i++) {
    $contentItem = $topLevelContent[$i] # GroupInfo or FileSystemInfo
    # --- Add Verbose line for debugging ---
    if ($null -ne $contentItem) {
        Write-Verbose "Main Loop Iteration ${i}: contentItem Type = $($contentItem.GetType().Name), Name = '$($contentItem.Name)'"
    } else {
        Write-Verbose "Main Loop Iteration ${i}: contentItem is NULL"
    }

    $isLastContentItem = ($i -eq $topLevelContent.Count - 1)

    # Check if we are processing Groups or Items (only applies at top level now)
    if ($PSBoundParameters.ContainsKey('GroupBy') -and $contentItem -is [Microsoft.PowerShell.Commands.GroupInfo]) {
        # --- BRANCH 1: Processing a Group (Top Level) ---
        $group = $contentItem
        $itemsInGroupRaw = $group.Group

        # Filter items based on display conditions BEFORE deciding to show the group
        $displayableItemsInGroup = @($itemsInGroupRaw | Where-Object { -not $DirectoryOnly.IsPresent -or $_.PSIsContainer })

        # Only display the group if it has visible children
        if ($displayableItemsInGroup.Count -gt 0) {
            # Display Group Header (Using original group count)
            $groupPrefix = if ($isLastContentItem) { "╰── " } else { "├── " }
            $coloredGroupPrefix = "$($ColorSettings['line'])$groupPrefix$AnsiReset"
            Write-Output "$coloredGroupPrefix$($ColorSettings['group'])$($group.Name)$($AnsiReset) ($($group.Count))"

             # Process Items WITHIN the Group
            $parsedGroupSortArgs = ConvertTo-SortArgument -InputSortProperty $SortProperty

            # Determine if size is needed AND if it likely hasn't been calculated yet
            $needsSizeCalculationWithinGroup = $false
            if ($ShowSize.IsPresent -or ($parsedGroupSortArgs | Where-Object { $_ -is [hashtable] -and $_.Expression -eq 'CalculatedSize' })) {
                # Check if the first item *already* has the property. If so, assume they all do.
                # Added error check for empty group
                if ($displayableItemsInGroup.Count -gt 0 -and -not $displayableItemsInGroup[0].PSObject.Properties['CalculatedSize']) {
                    $needsSizeCalculationWithinGroup = $true
                } elseif ($displayableItemsInGroup.Count -eq 0) {
                    # Handle empty group case if necessary, though the outer loop might prevent this
                    Write-Verbose "Group is empty, no size calculation needed here."
                } else {
                    Write-Verbose "Size property seems to already exist, skipping calculation within group."
                }
            }

            # Start by assigning directly. This will be overwritten if calculation is needed.
            $itemsToProcessInGroup = $displayableItemsInGroup

            # Conditionally run the Select-Object to add the property ONLY if needed
            if ($needsSizeCalculationWithinGroup) {
                Write-Verbose "Calculating size within group processing..."
                $itemsToProcessInGroup = $displayableItemsInGroup | Select-Object -Property *, @{
                    Name       = 'CalculatedSize'
                    Expression = {
                        # Original calculation logic here...
                        $itemSize = [long]-1
                        try {
                            if ($_.PSIsContainer) {
                                # Make sure $All variable is accessible or passed correctly if needed
                                $itemSize = Get-FolderSizeBytesRobo -LiteralPath $_.FullName -ShowHidden ($All -and $All.IsPresent) # Safer check for $All
                            } else {
                                $itemSize = $_.Length
                            }
                        } catch {
                            Write-Verbose "Err calc size $($_.FullName): $($_.Exception.Message)"
                        }
                        return $itemSize
                    }
                }
            } else {
                Write-Verbose "Skipping size calculation within group processing (already exists or not needed)."
                # $itemsToProcessInGroup already equals $displayableItemsInGroup
            }

            $sortedItemsInGroup = $itemsToProcessInGroup | Sort-Object -Property $parsedGroupSortArgs

            # Loop through sorted items to display in the group
            for ($j = 0; $j -lt $sortedItemsInGroup.Count; $j++) {
                $item = $sortedItemsInGroup[$j]
                $isLastItemInGroup = ($j -eq $sortedItemsInGroup.Count - 1)

                Write-Verbose "--> Inner Loop j=$j, Count=$($sortedItemsInGroup.Count), isLast=$isLastItemInGroup, ItemName='$($item.Name)'"

                $itemIndentPrefix = if ($isLastContentItem) { "    " } else { "│   " }
                $coloredItemIndentPrefix = "$($ColorSettings['line'])$itemIndentPrefix$AnsiReset"
                $itemPrefix = if ($isLastItemInGroup) { "╰── " } else { "├── " }
                $coloredItemPrefix = "$($ColorSettings['line'])$itemPrefix$AnsiReset"

                Write-Verbose "    Prefixes: IndentPrefix='$itemIndentPrefix', ItemPrefix='$itemPrefix'" # Debug Prefixes

                            # --- Index Logic (for Top-Level Items) ---
                $indexPart = ""; if ($null -ne $indexRef) {
                    $currentIndex = $indexRef.Value
                    $indexDisplay = "$($ColorSettings['indexB'])[$($ColorSettings['indexN'])$currentIndex$AnsiReset$($ColorSettings['indexB'])]$AnsiReset "
                    $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue
                    if ($null -ne $existingVar) {
                        if ($existingVar.Description -eq $Script:DSAVariableMarker) {
                            Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay
                        } else {
                            $warningMessage = "..."; $Script:IndexConflictWarnings.Add($warningMessage); $indexPart = $indexDisplay
                        }
                    } else {
                        Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay
                    }

                    # Add to $dsaIndexedPaths for top-level items
                    $dsaIndexedPaths += [PSCustomObject]@{
                        Index = $currentIndex
                        Path = $item.FullName
                        Source = 'dsa'
                    }

                    $indexRef.Value++
                }

                # --- Display item ---
                if ($item.PSIsContainer) {
                    $Script:displayedFolders++
                    $folderSuffix = if ($slash -and ($MaxDepth -ge 1)) { "/" } else { "" }
                    $namePart = "$($ColorSettings['folderM'])$($item.Name)$folderSuffix$($AnsiReset)" # folderM color
                    $folderCountPart = ""; if ($ShowFolderFileCount.IsPresent) { $countParams = @{ LiteralPath = $item.FullName; ErrorAction = 'SilentlyContinue' }; if ($All.IsPresent) { $countParams.Force = $true }; $filesCount = (Get-ChildItem @countParams -File).Count; $dirsCount = (Get-ChildItem @countParams -Directory).Count; $folderCountPart = " $($ColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$AnsiReset" }
                    $folderSizePart = ""; if ($ShowSize.IsPresent) { try { $folderSize = if ($item.PSObject.Properties['CalculatedSize']) { $item.CalculatedSize } else { Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden ($All.IsPresent) }; if ($null -eq $folderSize) { $folderSize = 0 }; $formattedFolderSize = Format-Bytes $folderSize -Concise; $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }; $folderSizePart = " $sizeColor$formattedFolderSize$AnsiReset" } catch { Write-Verbose "Size err: $($_.Exception.Message)" } }
                    $metaDataPart = ""; if ($ShowMetaData.IsPresent) { $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); $attrStr = Format-FileAttributes $item.Attributes; $metaDataPart = " $($ColorSettings['meta'])[$dateStr]"; if (-not [string]::IsNullOrEmpty($attrStr)) { $metaDataPart += " [$attrStr]" }; $metaDataPart += "$AnsiReset" }
                    Write-Output "$($coloredItemIndentPrefix)$($coloredItemPrefix)$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"

                    if ($MaxDepth -ge 1) {
                        $childIndentPrefixInternal = if ($isLastItemInGroup) { "    " } else { "│   " }
                        $coloredChildIndentPrefixInternal = "$($ColorSettings['line'])$childIndentPrefixInternal$AnsiReset"
                        $childIndent = $coloredItemIndentPrefix + $coloredChildIndentPrefixInternal

                        # --- Recursive Call - WITHOUT GroupBy ---
                        $recursionParams = @{
                            currentPath = $item.FullName; currentDepth = 1; maxDepth = $MaxDepth
                            indent = $childIndent; showHidden = $All.IsPresent; showDirectoryOnly = $DirectoryOnly.IsPresent
                            LocalColorSettings= $ColorSettings; ExcludeFiles = $ExcludeFilesList
                            ShowSizeParam = $ShowSize.IsPresent; IndexCounterRef = $indexRef
                            DisplayedFoldersRef = $displayedFoldersRef; DisplayedFilesRef = $displayedFilesRef
                            SortPropertyParam = $SortProperty; ShowFolderFileCountParam = $ShowFolderFileCount.IsPresent
                            ShowMetaDataParameter = $ShowMetaData.IsPresent; slash = $slash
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
                        Write-Output "$($coloredItemIndentPrefix)$($coloredItemPrefix)$indexPart$namePart$sizePart$metaDataPart"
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
            $prefix = if ($isLastItem) { "╰── " } else { "├── " } #root tree ├── or ╰──
            $coloredPrefix = "$($ColorSettings['line'])$prefix$AnsiReset"

            # --- Index Logic ---
            if ($shouldDisplayItem) {
                # --- Index Logic (for Top-Level Items) ---
                $indexPart = ""; if ($null -ne $indexRef) {
                    $currentIndex = $indexRef.Value
                    $indexDisplay = "$($ColorSettings['indexB'])[$($ColorSettings['indexN'])$currentIndex$AnsiReset$($ColorSettings['indexB'])]$AnsiReset "
                    $existingVar = Get-Variable -Name $currentIndex -Scope Global -ErrorAction SilentlyContinue
                    if ($null -ne $existingVar) {
                        if ($existingVar.Description -eq $Script:DSAVariableMarker) {
                            Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay
                        } else {
                            $warningMessage = "..."; $Script:IndexConflictWarnings.Add($warningMessage); $indexPart = $indexDisplay
                        }
                    } else {
                        Set-Variable -Name $currentIndex -Value $item.FullName -Scope Global -Force -Description $Script:DSAVariableMarker; $indexPart = $indexDisplay
                    }
                    # Add to $dsaIndexedPaths for top-level items
                    $dsaIndexedPaths += [PSCustomObject]@{
                        Index = $currentIndex
                        Path = $item.FullName
                        Source = 'dsa'
                    }
                    $indexRef.Value++
                }
            }

            # --- Original Display Logic ---
            if ($item.PSIsContainer) {
                $Script:displayedFolders++
            
                # Folder suffix formatting
                $folderSuffix = if ($slash -and ($MaxDepth -ge 1)) { "/" } else { "" }
                $namePart = "$($ColorSettings['folderM'])$($item.Name)$folderSuffix$($AnsiReset)"
            
                # Folder count display logic
                $folderCountPart = ""
                if ($ShowFolderFileCount.IsPresent) {
                    $countParams = @{
                        LiteralPath = $item.FullName
                        ErrorAction = 'SilentlyContinue'
                    }
                    if ($All.IsPresent) { $countParams.Force = $true }
                    $filesCount = (Get-ChildItem @countParams -File).Count
                    $dirsCount = (Get-ChildItem @countParams -Directory).Count
                    $folderCountPart = " $($ColorSettings['meta'])[$($filesCount)/$($dirsCount) | F/D]$AnsiReset"
                }
            
                # Folder size display logic
                $folderSizePart = ""
                if ($ShowSize.IsPresent) {
                    try {
                        $folderSize = if ($item.PSObject.Properties['CalculatedSize']) {
                            $item.CalculatedSize
                        } else {
                            Get-FolderSizeBytesRobo -LiteralPath $item.FullName -ShowHidden ($All.IsPresent)
                        }
                        if ($null -eq $folderSize) { $folderSize = 0 }
                        $formattedFolderSize = Format-Bytes $folderSize -Concise
                        $sizeColor = if ($folderSize -ge 1GB) { "$([char]0x1b)[1;37m" } else { $ColorSettings['meta'] }
                        $folderSizePart = " $sizeColor$formattedFolderSize$AnsiReset"
                    }
                    catch {
                        Write-Verbose "Size err: $($_.Exception.Message)"
                    }
                }
            
                # Metadata display logic
                $metaDataPart = ""
                if ($ShowMetaData.IsPresent) {
                    $dateStr = $item.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
                    $attrStr = Format-FileAttributes $item.Attributes
                    $metaDataPart = " $($ColorSettings['meta'])[$dateStr]"
                    if (-not [string]::IsNullOrEmpty($attrStr)) {
                        $metaDataPart += " [$attrStr]"
                    }
                    $metaDataPart += "$AnsiReset"
                }
            
                # Final output assembly
                Write-Output "$coloredPrefix$indexPart$namePart$folderCountPart$folderSizePart$metaDataPart"
            

                if ($MaxDepth -ge 1) {
                    $childIndentPrefix = if ($isLastItem) { "    " } else { "│   " } #root tree |
                    $coloredChildIndentPrefix = "$($ColorSettings['line'])$childIndentPrefix$AnsiReset"
                    $childIndent = $coloredChildIndentPrefix

                    # --- Recursive Call - WITHOUT GroupBy ---
                    $recursionParams = @{
                        currentPath = $item.FullName; currentDepth = 1; maxDepth = $MaxDepth
                        indent = $childIndent; showHidden = $All.IsPresent; showDirectoryOnly = $DirectoryOnly.IsPresent
                        LocalColorSettings= $ColorSettings; ExcludeFiles = $ExcludeFilesList
                        ShowSizeParam = $ShowSize.IsPresent; IndexCounterRef = $indexRef
                        DisplayedFoldersRef = $displayedFoldersRef; DisplayedFilesRef = $displayedFilesRef
                        SortPropertyParam = $SortProperty; ShowFolderFileCountParam = $ShowFolderFileCount.IsPresent
                        ShowMetaDataParameter = $ShowMetaData.IsPresent; slash = $slash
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
                    Write-Output "$coloredPrefix$indexPart$namePart$sizePart$metaDataPart"
                }
            }
        } # End if ($shouldDisplayItem)
    } # End of Grouping vs Item check
} # End main loop ($topLevelContent)
Write-Verbose "Tree display finished. Displayed Folders: $Script:displayedFolders, Files: $Script:displayedFiles"

# 9. Calculate and Display Bottom Info (CONDITIONAL on -n)
if ($ShowPathInfo.IsPresent) {
    Write-Output ""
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
        if ($ExcludeFilesList.Count -gt 0) {
            Write-Verbose "Calculating excluded file stats for extensions: $($ExcludeFilesList -join ', ')"
            $excludedFiles = $allItemsForTotalStats | Where-Object { (-not $_.PSIsContainer) -and $_.Extension -and ($ExcludeFilesList -contains $_.Extension.ToLowerInvariant().TrimStart('.')) }
            if ($excludedFiles.Count -gt 0) {
                 $excludedGroups = $excludedFiles | Group-Object -Property { $_.Extension.ToLowerInvariant() } | Sort-Object Name
                 $summaryParts = foreach ($group in $excludedGroups) { "$($group.Name) ($($group.Count))" }
                 $excludedFilesSummary = $summaryParts -join " "
            }
             Write-Verbose "Excluded Files Summary: $excludedFilesSummary"
        }

        # Format and Print Info Block
        $infoColor = $ColorSettings['meta']
        $line1 = "$infoColor`[ Folders $($Script:displayedFolders)/$totalFolders ]$($AnsiReset)"
        $line1 += "  $infoColor`[ Files $($Script:displayedFiles)/$totalFiles ]$($AnsiReset)"
        $line1 += "  $infoColor`[ Size : $formattedTotalSize ]$($AnsiReset)"
        $line2 = "$infoColor`[ Excluded Files: $excludedFilesSummary ]$($AnsiReset)"
        Write-Host $line1
        Write-Host $line2

    } catch {
        Write-Warning "Could not retrieve full directory statistics for info block: $($_.Exception.Message)"
    }
}
if ($MaxDepth -eq 0 -and (-not $ShowPathInfo.IsPresent)) {
    Write-Output ""
}
if ($Script:IndexConflictWarnings.Count -gt 0) {
    foreach ($warning in $Script:IndexConflictWarnings) {
        Write-Warning $warning
    }
}
if ($Index.IsPresent) {
    $global:LastListedPaths = $dsaIndexedPaths
    $global:LastListSource = 'dsa'
}
} # End of if ($Json.IsPresent) / else block
