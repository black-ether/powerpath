[CmdletBinding(DefaultParameterSetName = 'List')]
param(
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'ChangeDirectory')]
    [int]$IndexParam,

    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Add')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'List')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Help')]
    [ValidateSet('Add', 'Open', 'List', 'Remove', 'Rename', 'Help', IgnoreCase = $true)]
    [string]$Command,

    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $false, Position = 1, ParameterSetName = 'Open')]  
    [int]$Index,

    [Parameter(Mandatory = $true, Position = 2, ParameterSetName = 'Rename')]
    [string]$NewName
)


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

function Update-PoeLoaderScript {
    $loaderContent = @'
# POE Loader Script - Automatically generated/updated by poe.ps1
$ErrorActionPreference = 'SilentlyContinue'
$poeStorageDir = $PSScriptRoot
$poeDataFile = Join-Path $poeStorageDir "poe_paths.csv"

function Test-IsValidVariableNameLoader { 
    param([string]$Name) 
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_]*$')
}

function Get-PoeVariableInfoLoader {
    param([string]$Path, [int]$PathIndex, [string]$CustomName)
    if (-not [string]::IsNullOrWhiteSpace($CustomName) -and (Test-IsValidVariableNameLoader -Name $CustomName)) { return $CustomName }
    $folderName = Split-Path -Leaf $Path
    if ([string]::IsNullOrWhiteSpace($folderName) -or $folderName -eq '\' -or $folderName -eq '/') { $folderName = "Path_$PathIndex" }
    if (Test-IsValidVariableNameLoader -Name $folderName) { return $folderName } else { return "$PathIndex" }
}

function Set-PoeGlobalVariableFromLoader {
    param([string]$Path, [string]$VarName)
    if (-not [string]::IsNullOrWhiteSpace($VarName)) {
        # NEW: Remove ALL variables with this name from all scopes
        Get-Variable -Name $VarName -Scope Global -ErrorAction SilentlyContinue | Remove-Variable -Force
        Get-Variable -Name $VarName -Scope Script -ErrorAction SilentlyContinue | Remove-Variable -Force
        Get-Variable -Name $VarName -Scope Local -ErrorAction SilentlyContinue | Remove-Variable -Force

        # Create fresh variable
        try {
            Set-Variable -Scope Global -Name $VarName -Value $Path -Force -ErrorAction Stop
        } catch { }
    }
}

if (Test-Path $poeDataFile) {
    try {
        $fileContent = Get-Content $poeDataFile -Raw -ErrorAction SilentlyContinue
        if (-not [string]::IsNullOrWhiteSpace($fileContent)) {
            $csvData = $fileContent | ConvertFrom-Csv -ErrorAction Stop
            if ($null -ne $csvData) {
                $i = 1
                foreach ($row in $csvData) {
                    if ($row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path) -and (Test-Path $row.Path -ErrorAction SilentlyContinue)) {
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
$ErrorActionPreference = 'Continue'
'@
    try {
        if (-not (Test-Path $storageDir)) { New-Item -Path $storageDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
        Set-Content -Path $loaderScriptPath -Value $loaderContent -Encoding UTF8 -NoNewline -ErrorAction Stop
    } catch { }
}

if ($Command -in 'add', 'remove', 'rename', 'help') {
    if (-not (Test-Path $storageDir)) {
        try { New-Item -Path $storageDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
        catch { Write-Error "Failed create dir '$storageDir'"; exit 1 }
    }
    Update-PoeLoaderScript
}

# --- Handle Index-Based Directory Change ---
if ($PSCmdlet.ParameterSetName -eq 'ChangeDirectory') {
    # Retrieve the path for the specified index
    $mapping = $global:poeMappings | Where-Object { $_.Index -eq $IndexParam } | Select-Object -First 1

    if ($mapping) {
        try {
            Set-Location -Path $mapping.Path -ErrorAction Stop
        } catch {
            Write-Error "Failed to change directory to '$($mapping.Path)': $($_.Exception.Message)"
        }
    } else {
        Write-Error "No path found with index $IndexParam. Use 'poe list' to see available paths."
    }
    return  # Exit the script after handling the directory change
}

switch ($Command.ToLower()) {
    'add' {
        # Resolves the current working directory path and validates if it is a valid directory.
        $currentPath = $PWD.Path
        try {
            $resolvedPath = (Resolve-Path -Path $currentPath -ErrorAction Stop).ProviderPath
            if (-not (Test-Path $resolvedPath -PathType Container)) {
                Write-Error "'$resolvedPath' is not a valid directory."; break
            }
        } catch { Write-Error "Failed to resolve '$currentPath'"; break }

        # Critical initialization check from original code
        if ($null -eq $global:poeMappings -or $global:poeMappings.GetType().FullName -ne 'System.Collections.Generic.List`1[System.Object]') {
            $loadedMappings = Get-PoeMappings
            $global:poeMappings = [System.Collections.Generic.List[object]]::new()
            if ($null -ne $loadedMappings) {
                if ($loadedMappings -is [array]) {
                    $global:poeMappings.AddRange($loadedMappings)
                } else {
                    $global:poeMappings.Add($loadedMappings)
                }
            }
        }

        # Original deduplication check (now working properly)
        if ($resolvedPath -notin $global:poeMappings.Path) {
            try {
                # Original logic for adding and reindexing
                $global:poeMappings.Add([PSCustomObject]@{
                    Index      = 0  # Temporary placeholder
                    Path       = $resolvedPath
                    CustomName = ''
                })

                # Maintain original re-indexing logic
                $reindexedMappings = [System.Collections.Generic.List[object]]::new()
                $currentIndex = 1
                foreach ($mapping in ($global:poeMappings | Sort-Object Path)) {
                    $reindexedMappings.Add([PSCustomObject]@{
                        Index      = $currentIndex
                        Path       = $mapping.Path
                        CustomName = $mapping.CustomName
                    })
                    $currentIndex++
                }
                $global:poeMappings = $reindexedMappings

                # Original export logic
                $global:poeMappings | Select-Object Index, Path, CustomName |
                    Export-Csv -Path $dataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force

                # Original variable creation logic
                $addedMapping = $global:poeMappings | Where-Object { $_.Path -eq $resolvedPath } | Select-Object -First 1
                if ($addedMapping) {
                    Write-Host "Added: $resolvedPath"
                    $varInfo = Get-PoeVariableInfo -Path $addedMapping.Path -PathIndex $addedMapping.Index -CustomName $addedMapping.CustomName
                    $mappingForVariable = [PSCustomObject]@{
                        Path         = $addedMapping.Path
                        VariableInfo = $varInfo
                    }
                    Set-PoeGlobalVariable -Mapping $mappingForVariable
                }
            } catch { 
                Write-Error "Failed add path '$resolvedPath'"
                if ($_.Exception.InnerException) {
                    Write-Error "[Inner Exception] $($_.Exception.InnerException.Message)"
                }
            }
        } else {
            Write-Warning "Path '$resolvedPath' already exists in storage"
        }
    }
    'list' {
        if ($global:poeMappings.Count -eq 0) {
            Write-Host "No paths saved"; break
        }
        Write-Host ""
        $global:poeMappings | ForEach-Object {
            $varNameDisplay = '$' + $_.VariableInfo.Name
            $sizeStr = "N/A"
            try {
                $folder = (New-Object -ComObject Scripting.FileSystemObject).GetFolder($_.Path)
                $sizeBytes = $folder.Size
                if ($sizeBytes -lt 1KB) {
                    $sizeKB = $sizeBytes / 1KB
                    $sizeStr = "{0:N2} KB" -f $sizeKB
                } elseif ($sizeBytes -lt 1MB) {
                    $sizeKB = [math]::Round($sizeBytes / 1KB)
                    $sizeStr = "{0} KB" -f $sizeKB
                } elseif ($sizeBytes -lt 1GB) {
                    $sizeMB = [math]::Round($sizeBytes / 1MB)
                    $sizeStr = "{0} MB" -f $sizeMB
                } else {
                    $sizeGB = [math]::Round($sizeBytes / 1GB)
                    $sizeStr = "{0} GB" -f $sizeGB
                }
            } catch { }
            Write-Host (" {0,3} | {1,-12} | {2,-14} | {3}" -f $_.Index, $varNameDisplay, $sizeStr, $_.Path)
        }
    }
    'open' {
        if ($Index) {
            $mapping = $global:poeMappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
            if ($mapping) {
                if (Test-Path $mapping.Path -PathType Container) {
                    Start-Process "explorer.exe" -ArgumentList $mapping.Path
                } else {
                    Write-Error "Path at index $Index does not exist: $($mapping.Path)"
                }
            } else {
                Write-Error "No path found with index $Index. Use 'poe list' to see available paths."
            }
        } else {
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
        if ($Index -le 0) { Write-Error "Invalid index" ; break }
        $mappings = Get-PoeMappings
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range" ; break }
        $mappingToRemove = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        try {
            $remainingMappings = $mappings | Where-Object { $_.Index -ne $Index }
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
            $reindexedMappings | Select-Object Index, Path, CustomName |
                Export-Csv -Path $dataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -ErrorAction Stop
            Write-Host "Removed: $($mappingToRemove.Path)"
        } catch { Write-Error "Failed to remove path" }
    }
   'rename' {
        if ($Index -le 0) { Write-Error "Invalid index"; return }
        if (-not (Test-IsValidVariableName -Name $NewName)) { Write-Error "Invalid variable name"; return }
        if ($NewName -match '^\d+$') { Write-Error "Invalid numeric name"; return }
        $mappings = Get-PoeMappings
        $allVariableNames = $mappings | ForEach-Object {
            Get-PoeVariableInfo -Path $_.Path -PathIndex $_.Index -CustomName $_.CustomName
        } | Select-Object -ExpandProperty Name

        if ($allVariableNames -contains $NewName) {
            Write-Error "Name '$NewName' conflicts with existing variable names (including auto-generated)"
            break }
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range"; break }
        $conflictingMapping = $mappings | Where-Object { $_.Index -ne $Index -and $_.VariableInfo.Name -eq $NewName }
        if ($conflictingMapping) { Write-Error "Name conflict"; break }
        
        try {
            # Store old variable name before modification
            $oldMapping = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
            $oldVarName = $oldMapping.VariableInfo.Name

            # Update mappings with new name
            $updatedData = [System.Collections.Generic.List[PSCustomObject]]::new()
            foreach ($m in $mappings) {
                if ($m.Index -eq $Index) {
                    $updatedData.Add([PSCustomObject]@{
                        Index = $m.Index
                        Path = $m.Path
                        CustomName = $NewName  # This is what the loader will use
                    })
                } else {
                    $updatedData.Add($m)
                }
            }

            # Save to CSV
            $updatedData | Select-Object Index, Path, CustomName |
                Export-Csv -Path $dataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -ErrorAction Stop

            # Remove old variable if it exists
            if (-not [string]::IsNullOrEmpty($oldVarName) -and (Get-Variable -Name $oldVarName -Scope Global -ErrorAction SilentlyContinue)) {
                Remove-Variable -Scope Global -Name $oldVarName -Force
            }

            # Create new variable using the actual mapping data
            $newMapping = $updatedData | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
            if ($newMapping) {
                $varInfo = Get-PoeVariableInfo -Path $newMapping.Path -PathIndex $newMapping.Index -CustomName $NewName
                $mappingForVariable = [PSCustomObject]@{
                    Path = $newMapping.Path
                    VariableInfo = $varInfo
                }
                Set-PoeGlobalVariable -Mapping $mappingForVariable
            }

            Write-Host "Renamed index $Index to $NewName"
        } catch { 
            Write-Error "Rename failed: $($_.Exception.Message)"
            if ($_.Exception.InnerException) {
                Write-Error "[Inner] $($_.Exception.InnerException.Message)"
            }
        }
    }
    'help' {
        Write-Host "Help information to be added."
    }
    Default { Write-Error "Invalid command" }
}