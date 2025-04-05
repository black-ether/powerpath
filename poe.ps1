[CmdletBinding(DefaultParameterSetName = 'Default')]
param(
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'ChangeDirectory')]
    [int]$IndexParam,
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Add')] 
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'List')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Help')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Tree')]
    [Parameter(Mandatory = $false, Position = 0, ParameterSetName = 'Default')]
    [ValidateSet('Add', 'Open', 'List', 'Remove', 'Rename', 'Help', 'ls', 'Tree', IgnoreCase = $true)]
    [string]$Command,

    # [Parameter(Mandatory = $false, ParameterSetName = 'Tree')]
    [Parameter(Mandatory = $false, ParameterSetName = 'Add')]
    [Alias('p')]
    [string]$Path = (Get-Location).Path,

    [Parameter(Mandatory = $false, ParameterSetName = 'Tree')]
    [ValidateScript({$_ -ge 0})]
    [Alias('l')]
    [int]$LevelofDepth = 1,

    [Parameter(Mandatory = $false, ParameterSetName = 'Add')]
    # [Parameter(Mandatory = $false, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $false, ParameterSetName = 'Remove')]
    [Alias('g')]
    [string]$Group,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]

    [Parameter(Mandatory = $false, ParameterSetName = 'Tree')]
    [Alias('d')]
    [switch]$DirectoryOnly,

    [Parameter(Mandatory = $false, ParameterSetName = 'Tree')]
    [Alias('i')]
    [switch]$IndexMap,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
    [Alias('a')]
    [switch]$All,

    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $false, Position = 1, ParameterSetName = 'Open')] 
    [string]$Index,

    [Parameter(Mandatory = $true, Position = 2, ParameterSetName = 'Rename')]
    [string]$NewName
)
if ($Command -eq 'ls') {
    $Command = 'List'
}
if ($PSCmdlet.ParameterSetName -eq 'Default' -and -not $PSBoundParameters.ContainsKey('Command')) {
    $poemapPath = Join-Path -Path $PSScriptRoot -ChildPath "poemap.ps1"
    if (Test-Path $poemapPath) {
        # Run poemap.ps1 - it will handle display AND populate $PoeLastListedPaths
        & $poemapPath
    } else {
        Write-Warning "poemap.ps1 not found."
    }
    exit
}

Set-Variable -Name 'appName' -Value 'poe' -Option ReadOnly -Description 'Application name used for file naming and messages'
$storageDir = $PSScriptRoot
$dataFile = Join-Path $storageDir "poe_paths.csv"
$loaderScriptPath = Join-Path $storageDir "poe_loader.ps1"

function Test-IsValidVariableName {
    param([string]$Name)
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_]*$')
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
if ($Command -in 'add', 'add2', 'remove', 'rename', 'help') {
    if (-not (Test-Path $storageDir)) {
        try { New-Item -Path $storageDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
        catch { Write-Error "Failed create dir '$storageDir'"; exit 1 }
    }
    Update-PoeLoaderScript
}

# Inside the main script logic (after parameter declarations):
function Show-Tree {
    param(
        [string]$currentPath,
        [int]$currentDepth,
        [int]$maxDepth,
        [string]$indent = "",
        [bool]$isLast = $true,
        [bool]$showHidden = $false,
        [bool]$DirectoryOnly = $true,
        [ref]$IndexMap  # Correct parameter name for the counter reference
    )

    $excludedDirs = @('*_cache', '__pycache__', 'cache')

    if ($currentDepth -gt $maxDepth) { return }

    $params = @{
        Path        = $currentPath
        ErrorAction = 'SilentlyContinue'
    }
    if ($showHidden) { $params.Force = $true }

    $items = @(Get-ChildItem @params | Where-Object { 
        $item = $_  # Capture the current directory/file item
        (-not $DirectoryOnly -or $item.PSIsContainer) -and
        -not ($item.PSIsContainer -and ($excludedDirs | Where-Object { $item.Name -like $_ }))
    } | Sort-Object Name)

    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        $isLastItem = ($i -eq $items.Count - 1)
        
        $prefix = if ($isLastItem) { "└── " } else { "├── " }
        $fileIndent = if ($currentDepth -eq 0) { "" } else { $indent }
        
        # Prepare display name with index if enabled
        if ($IndexMap) {
            $displayName = "[$($IndexMap.Value)] $($item.Name)"
            Set-Variable -Name ($IndexMap.Value) -Value $item.FullName -Scope Global
            $IndexMap.Value++
        } else {
            $displayName = $item.Name
        }

        if ($item.PSIsContainer) {
            Write-Host "$fileIndent$prefix" -NoNewline -ForegroundColor DarkGray
            Write-Host "$($PSStyle.Bold)$($PSStyle.Foreground.Yellow)$displayName$($PSStyle.Reset)"

            $newIndent = if ($isLastItem) { "    " } else { "│   " }
            $childParams = @{
                currentPath  = $item.FullName
                currentDepth = ($currentDepth + 1)
                maxDepth     = $maxDepth
                indent       = ($indent + $newIndent)
                isLast       = $isLastItem
                showHidden   = $showHidden
            }
            if ($IndexMap) {
                $childParams['IndexMap'] = $IndexMap  # Pass the reference to child calls
            }
            Show-Tree @childParams
        }
        else {
            if (-not $DirectoryOnly) {
                Write-Host "$fileIndent$prefix" -NoNewline -ForegroundColor DarkGray
                Write-Host $displayName -ForegroundColor Gray
            }
        }
    }
}

# Handle 'Tree' command
if ($Command -eq 'Tree') {
    try {
        $resolvedPath = Resolve-Path $Path -ErrorAction Stop
    }
    catch {
        Write-Host "Invalid path: $Path" -ForegroundColor Red
        exit
    }

    Write-Host " $resolvedPath" -ForegroundColor DarkGray

    $params = @{
        Path        = $resolvedPath
        ErrorAction = 'SilentlyContinue'
    }
    if ($All) { $params.Force = $true }

    $excludedDirs = @('*_cache', '__pycache__', 'cache')
    $items = Get-ChildItem @params | 
    Where-Object { 
        $item = $_  # Capture the current directory/file item
        (-not $DirectoryOnly -or $item.PSIsContainer) -and
        -not ($item.PSIsContainer -and ($excludedDirs | Where-Object { $item.Name -like $_ }))
    } | 
        Sort-Object Name

    # Initialize index if -Index is used
    $counter = 1 

    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        $isLastItem = ($i -eq $items.Count - 1)
        
        $prefix = if ($isLastItem) { "└── " } else { "├── " }
        
        # Prepare display name with index if enabled
        $displayName = if ($IndexMap) { "[$counter] $($item.Name)" } else { $item.Name }

        if ($item.PSIsContainer) {
            Write-Host "$prefix" -NoNewline -ForegroundColor DarkGray
            Write-Host "$($PSStyle.Bold)$($PSStyle.Foreground.BrightYellow)$displayName$($PSStyle.Reset)"
            if ($IndexMap) {
                Set-Variable -Name $counter -Value $item.FullName -Scope Global
                $counter++ 
            }

            if ($LevelofDepth -ge 1) {
                $childIndent = if ($isLastItem) { "    " } else { "│   " }
                $showTreeParams = @{
                    currentPath  = $item.FullName
                    currentDepth = 1
                    maxDepth     = $LevelofDepth
                    indent       = $childIndent
                    isLast       = $false
                    showHidden   = $All.IsPresent
                }
                if ($IndexMap) {
                    $showTreeParams['IndexMap'] = [ref]$counter  # Correct parameter name
                }
                Show-Tree @showTreeParams
            }
        }
        else {
            if (-not $DirectoryOnly) {
                Write-Host "$prefix" -NoNewline -ForegroundColor DarkGray
                Write-Host $displayName -ForegroundColor Gray
                if ($IndexMap) { 
                    Set-Variable -Name $counter -Value $item.FullName -Scope Global
                    $counter++ 
                }
            }
        }
    }
    exit
}
# --- Handle Index-Based Directory Change ---
if ($PSCmdlet.ParameterSetName -eq 'ChangeDirectory') {
    if ($null -eq $global:PoeLastListedPaths) {
        Write-Error "Session index cache is empty. Run 'poe list' first to populate indices for quick navigation."
        return # Exit the script
    }

    # Retrieve the path using the index from the *last listed paths*
    $mapping = $global:PoeLastListedPaths | Where-Object { $_.Index -eq $IndexParam } | Select-Object -First 1
    if ($mapping) {
        try {
            Set-Location -Path $mapping.Path -ErrorAction Stop
        } catch {
            Write-Error "Failed to change directory to '$($mapping.Path)': $($_.Exception.Message)"
        }
    } else {
        Write-Error "Index '$IndexParam' not found in the results of the last 'poe list' command. Run 'poe list' again to see available indices."
    }
    return  # Exit the script after handling the directory change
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
        # Determine the path to add
        if ($PSBoundParameters.ContainsKey('Path')) {
            $resolvedPath = $Path
        } else {
            $resolvedPath = $PWD.Path
        }
        try {
            $resolvedPath = (Resolve-Path -Path $resolvedPath -ErrorAction Stop).ProviderPath
            if (-not (Test-Path $resolvedPath -PathType Container)) {
                Write-Error "'$resolvedPath' is not a valid directory."; break
            }
        } catch { 
            Write-Error "Failed to resolve '$resolvedPath'"
            break 
        }

        $varName = Split-Path -Path $resolvedPath -Leaf
        $envVarExists = $null -ne [Environment]::GetEnvironmentVariable($varName)
        $psVarExists = Get-Variable -Name $varName -Scope Global -ErrorAction SilentlyContinue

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

        if ($All) {
            Update-MasterList
            break
        }

        $targetDataFile = if ($Group) {
            Join-Path $storageDir "poe_paths_$($Group.ToLower()).csv"
        } else {
            $dataFile
        }
    
        # Load mappings from the correct file (bypass global variable)
        $mappings = Get-PoeMappings -FilePath $targetDataFile

        $global:PoeLastListedPaths = $mappings
        $global:PoeLastListedSourceFile = $targetDataFile
    
        if ($mappings.Count -eq 0) {
            Write-Host "No paths saved in $(if ($Group) { "group '$Group'" } else { 'default storage' })"
            $global:PoeLastListedPaths = $null
            break
        }
    
        Write-Host ""
        Write-Host "Paths in $(if ($Group) { "group '$Group'" } else { 'default list' }) (Use 'poe [Index]' to navigate):"
        Write-Host "--------------------------------------------------" # Optional separator
 
        $mappings | ForEach-Object {
            $varNameDisplay = $_.VariableInfo.Name
            $sizeStr = Get-FolderSize -Path $_.Path
            if (-not $sizeStr) {
                $sizeStr = "N/A"  # Fallback if there's an error
            }
            Write-Host ("`e[96m{0,3}`e[0m  | {1,-12} | {2,-14} | {3}" -f $_.Index, $varNameDisplay, $sizeStr, $_.Path)
        }
        Write-Host "--------------------------------------------------" 
    }
    'open' {
        if ($Index) {
            # Resolve variable names (e.g., $mRod)
            if ($Index.StartsWith('$')) {
                $varName = $Index.Substring(1)  # Remove the $ prefix
                $resolvedPath = Get-Variable -Name $varName -ValueOnly -ErrorAction SilentlyContinue
                if (-not $resolvedPath) {
                    Write-Error "Variable '$varName' does not exist."
                    return
                }
                $targetPath = $resolvedPath
            } else {
                # Try to parse as an index number
                if ([int]::TryParse($Index, [ref]$null)) {
                    $mapping = $global:PoeLastListedPaths | Where-Object { $_.Index -eq [int]$Index } | Select-Object -First 1
                    if ($mapping) {
                        $targetPath = $mapping.Path
                    } else {
                        Write-Error "No path found with index $Index. Use 'poe list' to see available paths."
                        return
                    }
                } else {
                    # Treat as a direct path (e.g., "C:\path\to\folder")
                    $targetPath = $Index
                }
            }

            if ($targetPath) {
                if (Test-Path $targetPath -PathType Container) {
                    Start-Process "explorer.exe" -ArgumentList $targetPath
                } else {
                    Write-Error "Path does not exist: $targetPath"
                }
            }
        } else {
            # Default to current directory
            $currentPath = (Get-Location).Path
            if (Test-Path $currentPath -PathType Container) {
                Start-Process "explorer.exe" -ArgumentList $currentPath
            } else {
                Write-Error "Current path does not exist: $currentPath"
            }
        }
        break
    }
    'remove' {
        if ($Index -le 0) { Write-Error "Invalid index"; break }
        
        # Determine the target file
        if (-not $global:PoeLastListedPaths -or -not $global:PoeLastListedSourceFile) {
            Write-Error "No recent list found. Run 'poe list' first to populate paths."
            return
        }

        $targetDataFile = $global:PoeLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:PoeLastListedPaths) 

        if ($Index -gt $mappings.Count) { Write-Error "Index out of range"; break }
        
        $mappingToRemove = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        
        try {
            $remainingMappings = $mappings | Where-Object { $_.Index -ne $Index }

            $varName = $mappingToRemove.CustomName
            if ([string]::IsNullOrWhiteSpace($varName)) {
                $varName = Split-Path -Path $mappingToRemove.Path -Leaf
            }
            Remove-Variable -Name $varName -Scope Global -ErrorAction SilentlyContinue
            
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
        if ($Index -le 0) { Write-Error "Invalid index"; return }
        if (-not (Test-IsValidVariableName -Name $NewName)) { Write-Error "Invalid variable name"; return }
        if ($NewName -match '^\d+$') { Write-Error "Invalid numeric name"; return }

        # Determine the target file
        if (-not $global:PoeLastListedPaths -or -not $global:PoeLastListedSourceFile) {
            Write-Error "No recent list found. Run 'poe list' first to populate paths."
            return
        }

        # Get mappings from the correct file
        $targetDataFile = $global:PoeLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:PoeLastListedPaths) 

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
    Default { Write-Error "Invalid command" }
}