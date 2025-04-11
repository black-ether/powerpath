[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Add')] 
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'List')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Help')]
    [Parameter(Mandatory = $false, Position = 0, ParameterSetName = 'Default')]
    [ValidateSet('Add', 'List', 'Remove', 'Rename', 'Help', 'ls', IgnoreCase = $true)]
    [string]$Command,

    [Parameter(Mandatory = $false, Position = 1, ParameterSetName = 'Add')]
    [Alias('p')]
    [string]$Path = $PWD.Path,

    [Parameter(Mandatory = $false, ParameterSetName = 'Add')]
    [Alias('g')]
    [string]$Group,

    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Rename')]
    [int]$Index,

    [Parameter(Mandatory = $true, Position = 2, ParameterSetName = 'Rename')]
    [string]$NewName,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
    [Alias('a')]
    [switch]$All
)
if ($Command -eq 'ls') {
    $Command = 'List'
}
Write-Debug "=== PARAMETER SET DEBUGGING ==="
Write-Debug "Selected ParameterSet: [$($PSCmdlet.ParameterSetName)]"
Write-Debug "Bound Parameters: $($PSBoundParameters | ConvertTo-Json -Compress)"

Set-Variable -Name 'appName' -Value 'poe' -Option ReadOnly -Description 'Application name used for file naming and messages'
$storageDir = $PSScriptRoot
$dataFile = Join-Path $storageDir "poe_paths.csv"
$loaderScriptPath = Join-Path $storageDir "poe_loader.ps1"

function Test-IsValidVariableName {
    param([string]$Name)
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_-]*$')
}

function Get-PoeVariableInfo {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][int]$PathIndex,
        [Parameter()][string]$CustomName
    )
    if (-not [string]::IsNullOrWhiteSpace($CustomName)) {
        if (Test-IsValidVariableName -Name $CustomName) {
            return [PSCustomObject]@{ Name = $CustomName; Type = 'Custom' }
        }
    }
    $folderName = Split-Path -Leaf $Path
    if ([string]::IsNullOrWhiteSpace($folderName) -or $folderName -eq '\' -or $folderName -eq '/') {
        $folderName = "Path_$PathIndex"
    }
    if ([string]::IsNullOrWhiteSpace($folderName)) {
        $folderName = "$PathIndex"
    }
    if (Test-IsValidVariableName -Name $folderName) {
        return [PSCustomObject]@{ Name = $folderName; Type = 'FolderName' }
    }
    return [PSCustomObject]@{ Name = "$PathIndex"; Type = 'Index' }
}

function Reset-C {
    # reset text color
    $escapeCode = [char]0x1b
    return "$($escapeCode)[0m"
}
function Get-PoeMappings {
    param([string]$FilePath = $dataFile)
    $mappings = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path $FilePath)) {
        return $mappings
    }
    try {
        $fileContent = Get-Content $FilePath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if (![string]::IsNullOrWhiteSpace($fileContent)) {
            $csvData = @($fileContent | ConvertFrom-Csv -Delimiter ',' -ErrorAction Stop)
            if ($null -ne $csvData -and $csvData -isnot [array]) {
                $csvData = @($csvData)
            }
            if ($null -ne $csvData -and $csvData.Count -gt 0) {
                foreach ($row in $csvData) {
                    if ($null -ne $row -and $row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path)) {
                        $indexFromFile = $null
                        if ($row.PSObject.Properties.Name -contains 'Index' -and $row.Index -match '^\d+$') {
                            $indexFromFile = [int]$row.Index
                        }
                        $customName = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                        $varInfo = Get-PoeVariableInfo -Path $row.Path -PathIndex $indexFromFile -CustomName $customName
                        if ($mappings.Path -notcontains $row.Path) {
                            $mappings.Add([PSCustomObject]@{
                                Index      = $indexFromFile
                                Path       = $row.Path
                                CustomName = $customName
                                VariableInfo = $varInfo
                            })
                        }
                    }
                }
            }
        }
    } catch {
        Write-Error "Failed to read or parse '$FilePath'. Error: $($_.Exception.Message)"
    }
    return $mappings
}

$global:poeMappings = Get-PoeMappings
if (-not (Test-Path variable:global:PoeSizeCache)) {
    Write-Debug "Initializing GLOBAL PoeSizeCache for the first time in this session."
    $global:PoeSizeCache = @{} # Initialize ONLY if it doesn't exist globally
}
function Set-PoeGlobalVariable {
    param(
        [Parameter(Mandatory = $true)][PSCustomObject]$Mapping,
        [Parameter()][string]$Source = "poe script"
    )
    if ($null -eq $Mapping -or $null -eq $Mapping.VariableInfo -or [string]::IsNullOrEmpty($Mapping.VariableInfo.Name)) {
        return
    }
    $varName = $Mapping.VariableInfo.Name
    $Path = $Mapping.Path
    $existingVar = Get-Variable -Scope Global -Name $varName -ErrorAction SilentlyContinue
    if (-not $existingVar -or $existingVar.Value -eq $Path) {
        try {
            Set-Variable -Scope Global -Name $varName -Value $Path -Force -ErrorAction Stop
        } catch { }
    }
}
function Export-And-Update {
    param (
        [System.Collections.Generic.List[object]]$reindexedMappings,
        [string]$targetDataFile,
        [switch]$Group
    )
    try {
        # Export reindexed mappings to CSV
        $reindexedMappings | Select-Object Index, Path, CustomName |
            Export-Csv -Path $targetDataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop

        # Update variables for all mappings
        foreach ($mapping in $reindexedMappings) {
            $varInfo = Get-PoeVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
            $mappingObj = [PSCustomObject]@{
                Path = $mapping.Path
                VariableInfo = $varInfo
            }
            Set-PoeGlobalVariable -Mapping $mappingObj
        }

        # Update $global:poeMappings for default storage
        if (-not $Group) {
            $global:poeMappings = $reindexedMappings
        }
    } catch {
        Write-Error "Failed to export/update: $($_.Exception.Message)"
    }
}
function Update-PoeLoaderScript {
    $loaderContent = @'
# POE Loader Script - Automatically generated/updated by poe.ps1
$ErrorActionPreference = 'SilentlyContinue'
$poeStorageDir = $PSScriptRoot

# Process all CSV files including groups
$csvFiles = Get-ChildItem -Path $poeStorageDir -Filter "poe_paths*.csv" | Sort-Object Name
foreach ($csvFile in $csvFiles) {
    $poeDataFile = $csvFile.FullName
    if (Test-Path $poeDataFile) {
        try {
            $fileContent = Get-Content $poeDataFile -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($fileContent)) {
                $csvData = $fileContent | ConvertFrom-Csv -ErrorAction Stop
                if ($null -ne $csvData) {
                    $i = 1
                    foreach ($row in $csvData) {
                        if ($row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path)) {
                            $index = if ($row.PSObject.Properties.Name -contains 'Index') { $row.Index } else { $i }
                            $customNameValue = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                            $resolvedVarName = Get-PoeVariableInfoLoader -Path $row.Path -PathIndex $index -CustomName $customNameValue
                            Set-PoeGlobalVariableFromLoader -Path $row.Path -VarName $resolvedVarName
                            $i++
                        }
                    }
                }
            }
        } catch { }
    }
}
function Test-IsValidVariableNameLoader { 
    param([string]$Name) 
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_]*$')
}

function Get-PoeVariableInfoLoader {
    param([string]$Path, [int]$PathIndex, [string]$CustomName)
    if (-not [string]::IsNullOrWhiteSpace($CustomName) -and (Test-IsValidVariableNameLoader -Name $CustomName)) { 
        return $CustomName 
    }
    $folderName = Split-Path -Leaf $Path
    if ([string]::IsNullOrWhiteSpace($folderName) -or $folderName -eq '\' -or $folderName -eq '/') { 
        $folderName = "Path_$PathIndex" 
    }
    if (Test-IsValidVariableNameLoader -Name $folderName) { 
        return $folderName 
    } else { 
        return "$PathIndex" 
    }
}

function Set-PoeGlobalVariableFromLoader {
    param([string]$Path, [string]$VarName)
    if (-not [string]::IsNullOrWhiteSpace($VarName)) {
        # Check for existing variable with different path
        $existingVar = Get-Variable -Name $VarName -Scope Global -ErrorAction SilentlyContinue
        $envVarExists = [Environment]::GetEnvironmentVariable($VarName) -ne $null
        $psConflict = $false
        $envConflict = $false
        if ($existingVar) {
            if ($existingVar.Value -eq $Path) { 
                return  # Same path, no action
            } else {
                $psConflict = $true
            }
        }
        
        if ($envVarExists) {
            $envConflict = $true
        }

        # Show warnings if conflicts found
        if ($psConflict -or $envConflict) {
            if ($psConflict) {
                Write-Warning "POE variable '$VarName' conflicts with existing PowerShell variable (Current value: '$($existingVar.Value)'). Skipping."
            }
            if ($envConflict) {
                Write-Warning "POE variable '$VarName' conflicts with environment variable. This may cause unexpected behavior."
            }
            return
        }
        # Create new variable
        try {
            Set-Variable -Scope Global -Name $VarName -Value $Path -Force -ErrorAction Stop
        } catch { }
        #  Write-Warning "Failed to set POE variable '$VarName'"
    }
}

foreach ($csvFile in $csvFiles) {
    $poeDataFile = $csvFile.FullName
    if (Test-Path $poeDataFile) {
        try {
            $fileContent = Get-Content $poeDataFile -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($fileContent)) {
                $csvData = $fileContent | ConvertFrom-Csv -ErrorAction Stop
                if ($null -ne $csvData) {
                    $i = 1
                    foreach ($row in $csvData) {
                        if ($row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path)) {
                            $index = if ($row.PSObject.Properties.Name -contains 'Index') { $row.Index } else { $i }
                            $customNameValue = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                            $resolvedVarName = Get-PoeVariableInfoLoader -Path $row.Path -PathIndex $index -CustomName $customNameValue
                            Set-PoeGlobalVariableFromLoader -Path $row.Path -VarName $resolvedVarName
                            $i++
                        }
                    }
                }
            }
        } catch { }
    }
}
$ErrorActionPreference = 'Continue'
'@
    try {
        if (-not (Test-Path $storageDir)) { New-Item -Path $storageDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
        Set-Content -Path $loaderScriptPath -Value $loaderContent -Encoding UTF8 -NoNewline -ErrorAction Stop
    } catch { }
}

function Get-FolderSizeBytesRobo {
    param (
        [Parameter(Mandatory = $false)]
        [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
        [string]$LiteralPath
    )

    $robocopyOutput = robocopy $LiteralPath NULL /L /NJH /BYTES /S /NC /NFL /NDL /MT:12

    $bytesLine = $robocopyOutput | Where-Object { $_ -match "Bytes\s*:" }

    if ($bytesLine -match "Bytes\s*:\s*(\d+)") {
        return [long]$matches[1]
    } else {
        throw "Robocopy could not determine folder size."
    }
}
function Get-FolderSizeBytesFSO {
    param([string]$Path)
    try {
        $fso = New-Object -ComObject Scripting.FileSystemObject
        $folder = $fso.GetFolder($Path)
        return $folder.Size # Return raw bytes
    } catch {
        Write-Warning "Error getting size for ${Path}: $($_.Exception.Message)"
        return -1 
    }
}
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

        # Determine human-readable format
        if ($sizeBytes -lt 1KB) {
            $sizeKB = $sizeBytes / 1KB
            $sizeStr = "{0:N2} KB" -f $sizeKB
        } 
        elseif ($sizeBytes -lt 1MB) {
            $sizeKB = [math]::Round($sizeBytes / 1KB)
            $sizeStr = "{0} KB" -f $sizeKB
        } 
        elseif ($sizeBytes -lt 1GB) {
            $sizeMB = [math]::Round($sizeBytes / 1MB)
            $sizeStr = "{0} MB" -f $sizeMB
        } 
        else {
            $sizeGB = [math]::Round($sizeBytes / 1GB)
            $sizeStr = "{0} GB" -f $sizeGB
        }

        return $sizeStr
    }
    catch {
        return $null
    }
}
function Format-FileSize {
    param (
        [long]$Size
    )
    if ($Size -ge 1TB) { "{0:N2} TB" -f ($Size / 1TB) }
    elseif ($Size -ge 1GB) { "{0:N2} GB" -f ($Size / 1GB) }
    elseif ($Size -ge 1MB) { "{0:N2} MB" -f ($Size / 1MB) }
    elseif ($Size -ge 1KB) { "{0:N0} KB" -f ($Size / 1KB) }
    else { "{0:N0} B" -f $Size }
}
if ($Command -in 'add', 'add2', 'remove', 'rename', 'help') {
    if (-not (Test-Path $storageDir)) {
        try { New-Item -Path $storageDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
        catch { Write-Error "Failed create dir '$storageDir'"; exit 1 }
    }
    Update-PoeLoaderScript
}
function Update-MasterList {
    $masterFile = Join-Path $storageDir "poe_masterpaths.csv"
    
    $groupData = Get-ChildItem -Path $storageDir -Filter "poe_paths*.csv" | 
        Where-Object { 
            $_.Name -ne 'poe_masterpaths.csv' -and 
            ($_.Name -eq 'poe_paths.csv' -or $_.Name -like 'poe_paths_*') 
        } |
        ForEach-Object {
            if ($_.Name -eq 'poe_paths.csv') {
                $groupName = 'default'
            } else {
                $groupName = $_.BaseName.Substring("poe_paths_".Length)
            }

            $mappings = Get-PoeMappings -FilePath $_.FullName
            [PSCustomObject]@{
                GroupName = $groupName
                PathCount = $mappings.Count
            }
        }

    $sortedGroups = $groupData | Sort-Object {
        if ($_.GroupName -eq 'default') { "0" } else { $_.GroupName }
    }

    $sortedGroups | Export-Csv -Path $masterFile -NoTypeInformation -Force
    
    $sortedGroups | Format-Table -AutoSize -Property @(
        @{Label="Group"; Expression={$_.GroupName}}
        @{Label="Paths"; Expression={$_.PathCount}}
    )
}

switch ($Command.ToLower()) {
    'add' {
        Write-Debug "=== ADD COMMAND DEBUG ==="
        Write-Debug "Path: [$Path]"
        Write-Debug "Group: [$Group] (Exists: $($PSBoundParameters.ContainsKey('Group')))"
        Write-Debug "Target Data File: [$(if ($Group) { "poe_paths_$Group.csv" } else { $dataFile })]"
        try {
            $resolvedPath = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
            if (-not (Test-Path -LiteralPath $resolvedPath)) {
                Write-Error "'$resolvedPath' does not exist or is not accessible."; break
            }
        } catch { 
            Write-Error "Failed to resolve '$Path'"
            Write-Debug "Add Command Error: $($_.Exception.Message)" 
            throw $_ #debug line
            break 
        }

        $varName = Split-Path -Path $resolvedPath -Leaf
        $varNameSanitized = $varName -replace '[^\w]', '_'
        $envVarExists = $null -ne [Environment]::GetEnvironmentVariable($varNameSanitized)
        $psVarExists = Get-Variable -Name $varNameSanitized -Scope Global -ErrorAction SilentlyContinue
        if ($envVarExists -or $psVarExists) {
            Write-Warning "The name '$varName' conflicts with an existing environment or PowerShell variable. This may cause unexpected behavior."
        }
        
        if ($PSBoundParameters.ContainsKey('Group')) {
            $targetDataFile = Join-Path $storageDir "poe_paths_$($Group.ToLower()).csv"
            $mappings = [System.Collections.Generic.List[object]]@(Get-PoeMappings -FilePath $targetDataFile)
        } else {
            $targetDataFile = $dataFile
            if ($null -eq $global:poeMappings) {
                $global:poeMappings = [System.Collections.Generic.List[object]]::new()
            }
            $mappings = $global:poeMappings
        }
        if (-not $mappings) {
            $mappings = [System.Collections.Generic.List[object]]::new()
        }

        # Additional type safety check
        if (-not ($mappings -is [System.Collections.Generic.List[object]])) {
            $mappings = [System.Collections.Generic.List[object]]@($mappings)
        }

        if ($resolvedPath -notin $mappings.Path) {
            try {
                $mappings.Add([PSCustomObject]@{
                    Index      = 0
                    Path       = $resolvedPath
                    CustomName = ''
                })

                # Reindex all paths
                $reindexedMappings = [System.Collections.Generic.List[object]]::new()
                $currentIndex = 1
                foreach ($mapping in ($mappings | Sort-Object Path)) {
                    $reindexedMappings.Add([PSCustomObject]@{
                        Index      = $currentIndex
                        Path       = $mapping.Path
                        CustomName = $mapping.CustomName
                    })
                    $currentIndex++
                }

                # Export and update variables
                Export-And-Update -reindexedMappings $reindexedMappings -targetDataFile $targetDataFile -Group:$PSBoundParameters.ContainsKey('Group')

                # Output success message
                if ($PSBoundParameters.ContainsKey('Group')) {
                    Write-Host "Added: $resolvedPath to group '$Group' (file: $targetDataFile)"
                } else {
                    Write-Host "Added: $resolvedPath to default storage (file: $targetDataFile)"
                }
            } catch { 
                Write-Error "Failed to add path '$resolvedPath' to '$targetDataFile'. Error: $($_.Exception.Message)"
                if ($_.Exception.InnerException) {
                    Write-Error "[Inner Exception] $($_.Exception.InnerException.Message)"
                }
            }
        } else {
            Write-Warning "Path '$resolvedPath' already exists in $(if ($Group) { "group '$Group'" } else { 'storage' })"
        }
    }
    'list' {
        Write-Debug "=== LIST COMMAND DEBUG ==="
        Write-Debug "Group: [$Group]"
        Write-Debug "All: [$All]"

        $targetDataFile = if ($Group) {
            Join-Path $storageDir "poe_paths_$($Group.ToLower()).csv"
        } else {
            $dataFile
        }
        Write-Debug "Using Data File: [$targetDataFile]"

        
        if ($All) {
            Update-MasterList
            break
        }

        $targetDataFile = if ($Group) {
            Join-Path $storageDir "poe_paths_$($Group.ToLower()).csv"
        } else {
            $dataFile
        }
    
        # Load mappings from the correct file 
        $mappings = Get-PoeMappings -FilePath $targetDataFile

        $global:LastListedPaths = $mappings
        $global:LastListSource = 'poe' 
        $global:PoeLastListedSourceFile = $targetDataFile
    
        if ($mappings.Count -eq 0) {
            Write-Host "No paths saved in $(if ($Group) { "group '$Group'" } else { 'default storage' })"
            $global:LastListedPaths = $null
            break
        }
    
        # Determine the key for the cache (group name or 'default')
        $groupKey = if ($Group) { $Group.ToLower() } else { 'default' }

        # Ensure the cache exists for this specific group/default
        if (-not $global:PoeSizeCache.ContainsKey($groupKey)) {
            Write-Debug "Initializing size cache for group '$groupKey'"
            $global:PoeSizeCache[$groupKey] = @{}
        }
        $currentGroupCache = $global:PoeSizeCache[$groupKey] # Reference the specific cache for this group

        # Keep track of paths actually present in this listing to clean up the cache later
        $currentListingPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

        Write-Host ""
        $mappings | ForEach-Object {
            [void]$currentListingPaths.Add($_.Path) # Add path to tracker

            $varNameDisplay = $_.VariableInfo.Name
            # ... (rest of your existing varNameDisplay logic) ...
            $filePath = $_.Path
            $item = Get-Item -LiteralPath $filePath -ErrorAction SilentlyContinue

            # --- Start of Size Calculation Changes ---
            $sizeStr = "N/A"
            $cachedSizeUsed = $false

            if ($item) {
                $currentLastWriteTimeUtc = $item.LastWriteTimeUtc

                # Check if the path exists in the cache for this group
                if ($currentGroupCache.ContainsKey($filePath)) {
                    $cachedInfo = $currentGroupCache[$filePath]
                    # Check if the LastWriteTime matches the cached one
                    if ($cachedInfo.LastWriteTimeUtc -eq $currentLastWriteTimeUtc) {
                        $sizeStr = $cachedInfo.Size # Use cached size
                        $cachedSizeUsed = $true
                        Write-Debug "Cache hit for '$filePath'"
                    } else {
                        Write-Debug "Cache stale for '$filePath' (Time mismatch)"
                        # Time mismatch, needs recalculation (handled below)
                    }
                } else {
                    Write-Debug "Cache miss for '$filePath'"
                    # Not in cache, needs calculation (handled below)
                }

                # If size wasn't retrieved from cache, calculate and update cache
                if (-not $cachedSizeUsed) {
                    Write-Debug "Calculating size for '$filePath'"
                    if ($item.PSIsContainer) {
                        # Folder: Use COM-based folder size calculation
                        $folderSize = Get-FolderSize -Path $filePath # Assuming Get-FolderSize returns the formatted string
                        $sizeStr = if ($folderSize) { $folderSize } else { "N/A" }
                    } else {
                        # File: Use .Length property and format
                        $sizeStr = Format-FileSize -Size $item.Length
                    }
                    # Update the cache with the new size and current timestamp
                    $currentGroupCache[$filePath] = @{
                        Size = $sizeStr
                        LastWriteTimeUtc = $currentLastWriteTimeUtc
                    }
                }
            } else {
                # Item doesn't exist, ensure it's removed from cache if it was there
                if ($currentGroupCache.ContainsKey($filePath)) {
                    Write-Debug "Removing non-existent path '$filePath' from cache"
                    $currentGroupCache.Remove($filePath)
                }
                $sizeStr = "N/A" # Ensure size is N/A
            }
            # --- End of Size Calculation Changes ---

            # --- Non-Color Mode ---

            # $Boldtext = if ($_.Index % 2 -eq 0) { '1' } else { '49' }  # light gray vs white

            # Write-Host ("`e[${Boldtext}m {0,3}  {1,-12}  {2,-14} {3} `e[0m" -f $_.Index, $varNameDisplay, $sizeStr, $_.Path)


            # --- Simple Color Themes ---
            
            # $bgColor = if ($_.Index % 2 -eq 0) { '106' } else { '46' }  # light gray vs white
            # $textColor = '30'  # black text

            # Write-Host ("`e[1;${bgColor};${textColor}m {0,3}  {1,-12}  {2,-14} {3} `e[0m" -f $_.Index, $varNameDisplay, $sizeStr, $_.Path)


            # --- Advanced Color Themes ---
            if ($_.Index % 2 -eq 0) {
                $c1 = '1;41';     $c2 = '30;1;43';   $c3 = '90;44';    $c4 = '90;44'
            } else {
                $c1 = '1;101';     $c2 = '30;1;103';   $c3 = '90;104';    $c4 = '90;104'
            }
            $empty = @(
                [PSCustomObject]@{ columnB = "|"; index = 1; name = "Music";    size = "1GB"; path = "D:\Music";    columnE = ""  }
            )
            $line = @(
                "{0,0}"-f$empty.columnB
                "`e[${c1}m{0,3}  `e[0m"-f$_.Index
                "`e[${c2}m {0,-10} `e[0m"-f$varNameDisplay
                "`e[${c3}m {0,-8}`e[0m"-f$sizeStr
                "`e[${c4}m {0,-30} `e[0m"-f$_.Path
                "`e[${c4}m {0,0}`e[0m"-f$empty.name
            ) -join''

            Write-Host $line


        }
        # --- Start of Cache Cleanup ---
        # Remove entries from the cache that are no longer in the current listing for this group
        $cachedPathsToRemove = $currentGroupCache.Keys | Where-Object { -not $currentListingPaths.Contains($_) }
        if ($cachedPathsToRemove) {
            Write-Debug "Cleaning up stale cache entries for group '$groupKey': $($cachedPathsToRemove -join ', ')"
            foreach ($stalePath in $cachedPathsToRemove) {
                $currentGroupCache.Remove($stalePath)
            }
        }
        # --- End of Cache Cleanup ---
         Write-Host ""
    }
    'remove' {
        if ($Index -le 0) { Write-Error "Invalid index"; break }
        
        # ---=== PRE-CHECKS ===---
        # 1. Check if the last list operation was actually 'poe list'
        if ($global:LastListSource -ne 'poe') { 
            Write-Error "Cannot remove item. Last list was generated by '$($global:LastListSource)' (expected 'poe'). Run 'poe list' first."
            return
        }

        # 2. Check if the list and source file info exist
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0 -or -not $global:PoeLastListedSourceFile) { # UPDATED Check
            Write-Error "No valid 'poe list' data found. Run 'poe list' again."
            return
        }
        # Get the source file and the list content from globals
        $targetDataFile = $global:PoeLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)
        
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range"; List contains $($mappings.Count) items. break }
        
        $mappingToRemove = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        
        try {
            $remainingMappings = $mappings | Where-Object { $_.Index -ne $Index }

            $varName = $mappingToRemove.CustomName
            if ([string]::IsNullOrWhiteSpace($varName)) {
                $varName = Split-Path -Path $mappingToRemove.Path -Leaf
            }
            $varNameSanitized = $varName -replace '[^\w]', '_'
            Remove-Variable -Name $varNameSanitized -Scope Global -ErrorAction SilentlyContinue
            
            # Reindex the remaining entries
            $reindexedMappings = [System.Collections.Generic.List[object]]::new()
            $currentIndex = 1
            foreach ($mapping in ($remainingMappings | Sort-Object Path)) {
                $reindexedMappings.Add([PSCustomObject]@{
                    Index        = $currentIndex
                    Path         = $mapping.Path
                    CustomName   = $mapping.CustomName
                })
                $currentIndex++
            }

            # Save to the target file
            $reindexedMappings | Select-Object Index, Path, CustomName |
                Export-Csv -Path $targetDataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop

            # --- Cache Invalidation ---
            # Determine group key based on the file that was modified
            $groupNameForInvalidation = if ($targetDataFile -ne $dataFile) {
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'poe_paths_'
            } else { 'default' }
            if ($global:PoeSizeCache.ContainsKey($groupNameForInvalidation)) {
                Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to remove operation."
                $global:PoeSizeCache.Remove($groupNameForInvalidation)
            }
            # --- End Cache Invalidation ---
            # Update variables for all mappings (regardless of group)
            foreach ($mapping in $reindexedMappings) {
                $varInfo = Get-PoeVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                $mappingObj = [PSCustomObject]@{
                    Path = $mapping.Path
                    VariableInfo = $varInfo
                }
                Set-PoeGlobalVariable -Mapping $mappingObj
            }

            # Only update $global:poeMappings for default storage
            if (-not $PSBoundParameters.ContainsKey('Group')) {
                $global:poeMappings = $reindexedMappings
            }

            $groupName = if ($targetDataFile -ne $dataFile) { 
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'poe_paths_','' 
            }
            Write-Host "Removed index $Index from $(if ($groupName) { "group '$groupName'" } else { 'default list' })"
        } catch {
            Write-Error "Failed to remove path. Error: $($_.Exception.Message)"
        }
    }
   'rename' {
        if ($Index -le 0) { Write-Error "Invalid index"; break }
        if (-not (Test-IsValidVariableName -Name $NewName)) { Write-Error "Invalid variable name"; return }
        if ($NewName -match '^\d+$') { Write-Error "Invalid numeric name"; return }

         # ---=== PRE-CHECKS ===---
        # 1. Check if the last list operation was actually 'poe list'
        if ($global:LastListSource -ne 'poe') { # NEW CHECK
            Write-Error "Cannot remove item. Last list was generated by '$($global:LastListSource)' (expected 'poe'). Run 'poe list' first."
            return
        }

        # 2. Check if the list and source file info exist 
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0 -or -not $global:PoeLastListedSourceFile) { # UPDATED Check
            Write-Error "No valid 'poe list' data found. Run 'poe list' again."
            return
        }

        # Get the source file and the list content from globals
        $targetDataFile = $global:PoeLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)

        # Rest of the validation logic (variable name conflicts, etc.)
        $allVariableNames = $mappings | ForEach-Object {
            Get-PoeVariableInfo -Path $_.Path -PathIndex $_.Index -CustomName $_.CustomName
        } | Select-Object -ExpandProperty Name

        if ($allVariableNames -contains $NewName) {
            Write-Error "Name '$NewName' conflicts with existing variable names (including auto-generated)"
            break
        }
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range"; break }
        
        $conflictingMapping = $mappings | Where-Object { $_.Index -ne $Index -and $_.VariableInfo.Name -eq $NewName }
        if ($conflictingMapping) { Write-Error "Name conflict"; break }

        try {
            # Store old variable name before modification
            $oldMapping = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
            $oldVarName = $oldMapping.VariableInfo.Name

            Remove-Variable -Scope Global -Name $oldVarName -ErrorAction SilentlyContinue

            # Update mappings with new name
            $updatedData = [System.Collections.Generic.List[PSCustomObject]]::new()
            foreach ($m in $mappings) {
                if ($m.Index -eq $Index) {
                    $updatedData.Add([PSCustomObject]@{
                        Index = $m.Index
                        Path = $m.Path
                        CustomName = $NewName
                    })
                } else {
                    $updatedData.Add($m)
                }
            }

            # Reindex if needed (optional, but safe to include)
            $reindexedMappings = $updatedData

            # Save to the target file
            $reindexedMappings | Select-Object Index, Path, CustomName |
                Export-Csv -Path $targetDataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop

            # --- Cache Invalidation ---
            # Determine group key based on the file that was modified
            $groupNameForInvalidation = if ($targetDataFile -ne $dataFile) {
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'poe_paths_'
            } else { 'default' }
            if ($global:PoeSizeCache.ContainsKey($groupNameForInvalidation)) {
                Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to rename operation."
                $global:PoeSizeCache.Remove($groupNameForInvalidation)
            }
            # --- End Cache Invalidation ---

            # Update global variables if this is the default storage
            $defaultDataFileFull = (Get-Item $dataFile).FullName
            $targetDataFileFull = (Get-Item $targetDataFile).FullName
            if ($targetDataFileFull -eq $defaultDataFileFull) {
                # Only update global variables if modifying DEFAULT storage
                $global:poeMappings = $reindexedMappings
                # Re-process mappings to update variables
                foreach ($mapping in $reindexedMappings) {
                    $varInfo = Get-PoeVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                    $mappingObj = [PSCustomObject]@{
                        Path = $mapping.Path
                        VariableInfo = $varInfo
                    }
                    Set-PoeGlobalVariable -Mapping $mappingObj
                }
            }

            # Output success message
            $groupName = if ($targetDataFile -ne $dataFile) { 
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'poe_paths_','' 
            }
            Write-Host "Renamed index $Index to '$NewName' in $(if ($groupName) { "group '$groupName'" } else { 'default list' })"
        } catch {
            Write-Error "Failed to rename entry. Error: $($_.Exception.Message)"
        }
    }
    'help' {
        Write-Host "Help information to be added."
    }
    Default {
        # Short help info for default behavior
        Write-Host "Usage: poe [command] <flag>"
        Write-Host "Available commands: Add, List, Remove, Rename, Help"
        Write-Host "Type 'poe help' for detailed help."
    }
}