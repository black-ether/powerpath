function Test-IsValidVariableName {
    param([string]$Name)
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_-]*$')
}
function Get-PowerPathVariableInfo {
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
function Get-PowerPathMappings {
    param([string]$FilePath = $Global:PowerPath_DataFile)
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
                        $varInfo = Get-PowerPathVariableInfo -Path $row.Path -PathIndex $indexFromFile -CustomName $customName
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
function Set-PowerPathGlobalVariable {
    param(
        [Parameter(Mandatory = $true)][PSCustomObject]$Mapping,
        [Parameter()][string]$Source = "powerpath script"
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
function Invoke-CommandTracked {
    
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [ValidateNotNull()]
        [PSCustomObject]$CommandInfo,
        [Parameter(Mandatory=$false)]
        [bool]$CaptureOutput = $true
    )

    $result = $CommandInfo | Select-Object *

    $result | Add-Member -MemberType NoteProperty -Name Status -Value 'Failure' -Force 
    $result | Add-Member -MemberType NoteProperty -Name StartTime -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name EndTime -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name Duration -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name Output -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name ErrorRecord -Value $null -Force
    # Ensure RuntimeIndex exists, defaulting to 1 if not provided by caller
    if (-not $result.PSObject.Properties.Name.Contains('RuntimeIndex')) {
        $result | Add-Member -MemberType NoteProperty -Name RuntimeIndex -Value 1 -Force
    }


    # Prepare for execution
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $result.StartTime = Get-Date
    $capturedOutput = if ($CaptureOutput) { @() } else { $null }
    $powershellError = $null

    try {
        if ([string]::IsNullOrWhiteSpace($result.CommandString)) {
            throw "CommandString cannot be null or empty."
        }

        $scriptBlock = [ScriptBlock]::Create($result.CommandString)

        $Error.Clear()

        Write-Verbose "Executing: $($result.CommandString)"

        if ($CaptureOutput) {
            $capturedOutput = & $scriptBlock 2>&1
        } else {
            & $scriptBlock 2>&1 | Out-Null
        }

        # Capture any errors that occurred during execution ($Error gets populated automatically)
        $powershellError = @($Error) # Make a copy

        # --- Status Determination ---
        if ($? -and $powershellError.Count -eq 0) {
            $result.Status = 'Success'
            Write-Verbose "Command Success (Index: $($result.OriginalIndex))"
        } else {
            $result.Status = 'Failure' 
            if ($powershellError.Count -gt 0) {
                 # Prioritize terminating errors if available, otherwise take the first error
                 $result.ErrorRecord = $powershellError | Where-Object { $null -ne $_.Exception  } | Select-Object -First 1
                 if($null -eq $result.ErrorRecord) {
                    $result.ErrorRecord = $powershellError[0]
                 }
                 Write-Verbose "Command Failure (Index: $($result.OriginalIndex)). Error: $($result.ErrorRecord.Exception.Message)"
            } else {
                 # Should be rare if $? is $false, but capture a generic error if $Error was empty
                 $result.ErrorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.Exception]::new("Command failed (`$?=false`) but `$Error was empty."),
                        "CommandImplicitFailure",
                        [System.Management.Automation.ErrorCategory]::NotSpecified,
                        $result.CommandString
                    )
                 Write-Verbose "Command Failure (Index: $($result.OriginalIndex)). `$?=false` but `$Error was empty."
            }
        }

    } catch {
        # Catch errors from [ScriptBlock]::Create, parameter validation, or other unexpected issues
        Write-Verbose "Caught Exception during execution attempt (Index: $($result.OriginalIndex)). Error: $($_.Exception.Message)"
        $result.Status = 'Failure'
        if ($null -eq $result.ErrorRecord) {
             $result.ErrorRecord = $_
        }
    } finally {
        $stopwatch.Stop()
        $result.EndTime = Get-Date
        $result.Duration = $stopwatch.Elapsed
        if ($CaptureOutput) {
            $result.Output = $capturedOutput
        }
    }

    return $result
}
function Set-PowerPathList {
    param (
        [System.Collections.Generic.List[object]]$reindexedMappings,
        [string]$targetDataFile,
        [switch]$Group
    )
    try {
        # Export reindexed mappings to CSV
        $reindexedMappings | Select-Object Index, Path, CustomName |
            Export-Csv -Path $targetDataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop
        
            # --- Prepare a list suitable for the global cache ---
        $mappingsForGlobalCache = [System.Collections.Generic.List[object]]::new()

        # Update variables for all mappings AND build the cache list
        foreach ($mapping in $reindexedMappings) {
            $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
            # Create the object needed for Set-PowerPathGlobalVariable
            $mappingObj = [PSCustomObject]@{
                Path         = $mapping.Path
                VariableInfo = $varInfo
            }
            Set-PowerPathGlobalVariable -Mapping $mappingObj

            # Create the object needed for the global cache (including VariableInfo)
            $cacheObj = [PSCustomObject]@{
                Index        = $mapping.Index
                Path         = $mapping.Path
                CustomName   = $mapping.CustomName
                VariableInfo = $varInfo # Include VariableInfo here
            }
            $mappingsForGlobalCache.Add($cacheObj)
        }

        # Update $global:powerpathMappings for default storage
        if (-not $Group) {
            # Assign the list that HAS VariableInfo
            $global:powerpathMappings = $mappingsForGlobalCache
            Write-Debug "Updated global:powerpathMappings cache for default list." # Added Debug message
        }
    } catch {
        Write-Error "Failed to export/update: $($_.Exception.Message)"
    }
}
function Update-MasterList {
    param(
        [Parameter(Mandatory=$true)]
        [string]$StorageDirectory # Use a parameter to receive the directory path
    )

    $masterFile = Join-Path -Path $StorageDirectory -ChildPath "pp_masterlist.csv" # The failing line

    $groupData = Get-ChildItem -Path $StorageDirectory -Filter "pp_list*.csv" | 
        Where-Object { 
            $_.Name -ne 'pp_masterlist.csv' -and 
            ($_.Name -eq 'pp_list.csv' -or $_.Name -like 'pp_list_*') 
        } |
        ForEach-Object {
            if ($_.Name -eq 'pp_list.csv') {
                $groupName = 'default'
            } else {
                $groupName = $_.BaseName.Substring("pp_list_".Length)
            }

            $mappings = Get-PowerPathMappings -FilePath $_.FullName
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
        Write-Warning "Failed to get size for folder '$Path'. Error: $($_.Exception.Message)"
        # Optionally return a specific error string instead of $null
        return "Error"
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
function Format-PowerPathCommandRow {
    param(
        [Parameter(Mandatory=$true)][int]$Index,
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][string]$CommandScript,   # Renamed/Repurposed from Path
        [Parameter(Mandatory=$false)][string]$ConditionValue = $null, # Added for condition text
        [Parameter(Mandatory=$true)][int]$RowNumber,
        [Parameter(Mandatory=$true)][int]$ColorMode,       # 1=None, 2=Simple, 3=Advanced
        [Parameter(Mandatory=$false)][psobject]$ColorConfig
    )

    # Inside Format-PowerPathCommandRow function body:

    $b = "$([char]0x1b)" # ANSI Escape Sequence Begin
    $e = "$([char]0x1b)[0m" # ANSI Escape Sequence End (Reset)

    # --- Determine the single color for the entire block ---
    $blockColorCode = '' # Default: no color
    $colorStartSequence = ''
    $colorEndSequence = $e # Reset is always needed if color *might* be applied

    try {
        switch ($ColorMode) {
            2 { # Simple Mode - Use Odd/Even row color
                if ($ColorConfig -and $ColorConfig.SimpleColors) {
                    $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
                    $blockColorCode = $ColorConfig.SimpleColors.$rowType
                    if (-not $blockColorCode) { Write-Warning "Color code for '$rowType' missing in SimpleColors." }
                } else { Write-Warning "SimpleColors configuration missing for ColorMode 2." }
            }
            3 { # Advanced Mode - Use 'Name' color from Odd/Even row config for the block
                if ($ColorConfig -and $ColorConfig.AdvancedColors) {
                    $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
                    $rowColors = $ColorConfig.AdvancedColors.$rowType
                    # Check if the row type and the 'Name' property exist
                    if ($rowColors -and $rowColors.PSObject.Properties['Name']) {
                         $blockColorCode = $rowColors.Name
                         if (-not $blockColorCode) { Write-Warning "Color code for Name in '$rowType' missing in AdvancedColors." }
                    } else { Write-Warning "Color object or Name property for '$rowType' missing in AdvancedColors." }
                } else { Write-Warning "AdvancedColors configuration missing for ColorMode 3." }
            }
            # Mode 1 (or default/error) results in $blockColorCode = ''
        }
    } catch {
         Write-Warning "Error accessing color configuration: $($_.Exception.Message)"
    }

    # Set the actual ANSI sequences based on the found code
    if (-not [string]::IsNullOrWhiteSpace($blockColorCode)) {
        $colorStartSequence = "$b[${blockColorCode}m"
    } else {
        # If no color code, don't apply start and don't need reset
        $colorStartSequence = ''
        $colorEndSequence = ''
    }

    # --- Construct the output lines ---
    $outputLines = [System.Collections.Generic.List[string]]::new()

    # Line 1: Index and Name (adjust index padding as desired)
    $outputLines.Add( ("{0,3} {1}" -f $Index, $Name) )

    # Line 2: CommandScript (Indented)
    # Ensure CommandScript is treated as a literal string if it contains special chars like $
    $outputLines.Add( ("  CommandScript: {0}" -f $CommandScript) )

    # Line 3: Condition (Indented, optional)
    $hasCondition = (-not [string]::IsNullOrWhiteSpace($ConditionValue))
    if ($hasCondition) {
        # Added padding to "Condition:" label for visual alignment with "CommandScript:"
        $outputLines.Add( ("  Condition:     {0}" -f $ConditionValue) )
    }

    # --- Apply color and join lines ---
    if ($outputLines.Count -gt 0) {
        # Apply color start to the first line
        $outputLines[0] = $colorStartSequence + $outputLines[0] + $colorEndSequence
        # Apply color end to the *last* line
        $outputLines[-1] = $outputLines[-1] + $colorEndSequence
    }

    # Join lines with newline, add a trailing newline for separation between entries
    return $outputLines -join [System.Environment]::NewLine + [System.Environment]::NewLine
}
function Format-PowerPathListRow {
    param(
        [Parameter(Mandatory=$true)]
        [int]$Index,

        [Parameter(Mandatory=$true)]
        [string]$Name,

        [Parameter(Mandatory=$true)]
        [string]$Size,

        [Parameter(Mandatory=$true)]
        [string]$Path,

        [Parameter(Mandatory=$true)]
        [int]$RowNumber,

        [Parameter(Mandatory=$true)]
        [int]$ColorMode, # 1=None, 2=Simple, 3=Advanced

        [Parameter(Mandatory=$false)]
        [psobject]$ColorConfig
    )

    $b = "$([char]0x1b)" # ANSI Escape Sequence Begin
    $e = "$([char]0x1b)[0m" # ANSI Escape Sequence End (Reset)

    # Determine if columns should be displayed based on config
    $showSizeColumn = $null -eq $ColorConfig -or $ColorConfig.DisplaySize
    $showPathColumn = $null -eq $ColorConfig -or $ColorConfig.DisplayPath

    # Define column widths
    $indexWidth = 2
    $nameWidth = 13
    $sizeWidth = 7
    $pathWidth = 10

    switch ($ColorMode) {
        1 { # No Color Mode
             $parts = @(
            "{0,$indexWidth} " -f $Index
            "{0,-$nameWidth}" -f $Name
        )
        if ($showSizeColumn) { $parts += "{0,-$sizeWidth} " -f $Size }
        if ($showPathColumn) { $parts += "{0}" -f $Path } # Path takes rest of line
        return $parts -join "  " # Join with two spaces
        }
        default { # Fallback for unexpected ColorMode values
            if ($showSizeColumn) { $parts += "{0,-$sizeWidth}" -f $Size }
            if ($showPathColumn) { $parts += "{0}" -f $Path } # Path takes rest of line
            return $parts -join "  " # Join with two spaces
        }
        2 { # Simple Mode
            Write-Debug "DEBUG: Format-PowerPathListRow entered Mode 2." # Add This
            if (-not $ColorConfig -or -not $ColorConfig.SimpleColors) { Write-Warning "SimpleColors configuration missing."; return "{0,$indexWidth}  {1,-$nameWidth}  {2,-$sizeWidth} {3}" -f $Index, $Name, $Size, $Path }
            $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
            $colorCode = $ColorConfig.SimpleColors.$rowType
            Write-Debug "DEBUG: Format-PowerPathListRow Mode 2: RowType='$rowType', ColorCode='$colorCode'" # Add This

            if (-not $colorCode) { Write-Warning "Color code for '$rowType' missing in SimpleColors."; $colorCode = '' } # Fallback

            $indexPart = "{0,$indexWidth}" -f $Index
            $namePart = "{0,-$nameWidth}  " -f $Name
            $parts = @($indexPart, $namePart)

            # Conditional parts
            if ($showSizeColumn) { $parts += "{0,-$sizeWidth}" -f $Size }
            # Path width applied for consistency when shown
            if ($showPathColumn) { $parts += "{0,-$pathWidth}" -f $Path }

            # Join the selected parts with the separator
            $content = $parts -join " | "

            # Apply color to the whole joined string
            return "$b[${colorCode}m$content$e"
        }
        3 { # Advanced Mode
            if (-not $ColorConfig -or -not $ColorConfig.AdvancedColors) { Write-Warning "AdvancedColors configuration missing."; return "{0,$indexWidth}  {1,-$nameWidth}  {2,-$sizeWidth} {3}" -f $Index, $Name, $Size, $Path }
            $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
            $colors = $ColorConfig.AdvancedColors.$rowType
            if (-not $colors) { Write-Warning "Color object for '$rowType' missing in AdvancedColors."; return "{0,$indexWidth}  {1,-$nameWidth}  {2,-$sizeWidth} {3}" -f $Index, $Name, $Size, $Path } # Fallback

            # Get individual colors, providing fallbacks if keys are missing
            $c1 = $colors.PSObject.Properties['Index'].Value # Index Color
            $c2 = $colors.PSObject.Properties['Name'].Value  # Name Color
            $c3 = $colors.PSObject.Properties['Size'].Value  # Size Color
            $c4 = $colors.PSObject.Properties['Path'].Value  # Path Color

            # Build the colored string segment by segment
            $indexProperty = $colors.PSObject.Properties['Index']
            $c1 = if ($null -ne $indexProperty) { $indexProperty.Value } else { $null }

            $nameProperty = $colors.PSObject.Properties['Name']
            $c2 = if ($null -ne $nameProperty) { $nameProperty.Value } else { $null }

            $c3 = $null # Initialize to null
            if ($showSizeColumn) {
                $sizeProperty = $colors.PSObject.Properties['Size']
                if ($null -ne $sizeProperty) {
                    $c3 = $sizeProperty.Value
                }
                # If $sizeProperty is null, $c3 remains $null from initialization
            }            
            $c4 = $null # Initialize to null
            if ($showPathColumn) {
                $pathProperty = $colors.PSObject.Properties['Path']
                if ($null -ne $pathProperty) {
                    $c4 = $pathProperty.Value
                }
                # If $pathProperty is null, $c4 remains $null from initialization
            }
            $parts = @()

            # Index part
            $indexContent = "{0,$indexWidth} " -f $Index
            $parts += if ($c1) { "$b[${c1}m${indexContent}$e" } else { $indexContent }

            # Name part
            $nameContent = " {0,-$nameWidth}  " -f $Name
            $parts += if ($c2) { "$b[${c2}m${nameContent}$e" } else { $nameContent }

            # Size part
            if ($showSizeColumn) {
                $sizeContent = "  {0,-$sizeWidth}" -f $Size
                $parts += if ($c3) { "$b[${c3}m${sizeContent}$e" } else { $sizeContent }
            }

            # Path part
            if ($showPathColumn) {
                $pathContent = " {0,-$pathWidth}" -f $Path

                $userHome = [Environment]::GetFolderPath('UserProfile')
                $maskedPath = $pathContent -replace [regex]::Escape($userHome), "~"

                # $parts += if ($c4) { "$b[${c4}m${pathContent}  $e" } else { $pathContent }
                $parts += if ($c4) { "$b[${c4}m${maskedPath}  $e" } else { $maskedPath }

                
            }

            return $parts -join "" # Concatenate colored parts directly
            }
    }
}
function Update-PowerPathLoaderScript {
    param(
        [Parameter(Mandatory=$true)]
        [string]$StorageDirParam,

        [Parameter(Mandatory=$true)]
        [string]$LoaderScriptPathParam
    )
    $loaderContent = @'
# POWERPATH Loader Script - Automatically generated/updated by powerpath.ps1
. (Join-Path -Path $PSScriptRoot -ChildPath 'pp_globals.ps1')
$ErrorActionPreference = 'SilentlyContinue'

# Process all CSV files including groups
$csvFiles = Get-ChildItem -Path $Global:PowerPath_StorageDir -Filter "pp_list*.csv" | Sort-Object Name
foreach ($csvFile in $csvFiles) {
    $powerpathDataFile = $csvFile.FullName
    if (Test-Path $powerpathDataFile) {
        try {
            $fileContent = Get-Content $powerpathDataFile -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($fileContent)) {
                $csvData = $fileContent | ConvertFrom-Csv -ErrorAction Stop
                if ($null -ne $csvData) {
                    $i = 1
                    foreach ($row in $csvData) {
                        if ($row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path)) {
                            $index = if ($row.PSObject.Properties.Name -contains 'Index') { $row.Index } else { $i }
                            $customNameValue = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                            $resolvedVarName = Get-PowerPathVariableInfoLoader -Path $row.Path -PathIndex $index -CustomName $customNameValue
                            Set-PowerPathGlobalVariableFromLoader -Path $row.Path -VarName $resolvedVarName
                            $i++
                        }
                    }
                }
            }
        } catch { }
    }
}
function Set-PowerPathGlobalCommandVariableFromLoader {
    param([string]$VarName, [string]$CommandContent, [string]$SourceFile = 'Unknown Command File') # Added SourceFile for context

    if (-not (Test-IsValidVariableNameLoader -Name $VarName)) {
         Write-Warning "Skipping command: Invalid variable name '$VarName' found in '$SourceFile'."
         return
    }
    if ([string]::IsNullOrWhiteSpace($CommandContent)) {
         Write-Warning "Skipping command '$VarName': Command content is empty in '$SourceFile'."
         return
    }

    # --- Conflict Check (Similar to path version, but checking variable type) ---
    $existingVar = Get-Variable -Name $VarName -Scope Global -ErrorAction SilentlyContinue
    $envVarExists = [Environment]::GetEnvironmentVariable($VarName) -ne $null
    $conflict = $false

    if ($existingVar) {
        # Check if it's already the exact scriptblock we intend to set or if it's not a scriptblock
        if ($existingVar.Value -isnot [ScriptBlock] -or $existingVar.Value.ToString() -ne $CommandContent) {
             # Conflict: Exists but is not the scriptblock we want (different content or different type)
             Write-Warning "POWERPATH Command variable '$VarName' conflicts with existing PowerShell variable (Type: '$($existingVar.Value.GetType().Name)'). Skipping load from '$SourceFile'."
             $conflict = $true
        } else {
             # It exists and is the same scriptblock content, no action needed
             Write-Verbose "Skipping command variable '$VarName': Already exists with same content."
             return
        }
    }
    if ($envVarExists) {
        # We still load the PS variable but warn about potential ENV var conflict
        Write-Warning "POWERPATH Command variable '$VarName' conflicts with environment variable '$VarName'. This may cause unexpected behavior."
    }

    if ($conflict) { return } # Do not proceed if PS variable conflict exists
    # --- End Conflict Check ---

    # Create new scriptblock variable
    try {
        # Create the script block from the stored string content
        $scriptBlock = [ScriptBlock]::Create($CommandContent)
        # Set the global variable
        Set-Variable -Scope Global -Name $VarName -Value $scriptBlock -Force -Option AllScope -Description 'PowerPathCommandVar' -ErrorAction Stop
        # Use Write-Verbose for successful load messages
        Write-Verbose "Loaded command variable '$VarName' from '$SourceFile' with description." # Optional: Update verbose message
    } catch {
         Write-Warning "Failed to set POWERPATH command variable '$VarName' from '$SourceFile'. Error: $($_.Exception.Message)"
    }
}
function Test-IsValidVariableNameLoader { 
    param([string]$Name) 
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_]*$')
}

function Get-PowerPathVariableInfoLoader {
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

function Set-PowerPathGlobalVariableFromLoader {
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
                Write-Warning "POWERPATH variable '$VarName' conflicts with existing PowerShell variable (Current value: '$($existingVar.Value)'). Skipping."
            }
            if ($envConflict) {
                Write-Warning "POWERPATH variable '$VarName' conflicts with environment variable. This may cause unexpected behavior."
            }
            return
        }
        # Create new variable
        try {
            Set-Variable -Scope Global -Name $VarName -Value $Path -Force -ErrorAction Stop
        } catch { }
        #  Write-Warning "Failed to set POWERPATH variable '$VarName'"
    }
}

# --- Load Commands ---
Write-Verbose "Loading PowerPath Commands from '$Global:PowerPath_CommandDataDir'..." # Added directory path to message
$commandCsvFiles = Get-ChildItem -Path $Global:PowerPath_CommandDataDir -Filter "pp_commands*.csv" -File -ErrorAction SilentlyContinue | Sort-Object Name # Added -File parameter

if ($null -eq $commandCsvFiles -or $commandCsvFiles.Count -eq 0) { # Check Count explicitly
    Write-Verbose "No PowerPath command files found matching 'pp_commands*.csv' in '$Global:PowerPath_CommandDataDir'."
} else {
    Write-Verbose "Found $($commandCsvFiles.Count) command file(s)."
    foreach ($commandCsvFile in $commandCsvFiles) {
        $cmdFilePath = $commandCsvFile.FullName
        Write-Verbose "Processing command file: $($commandCsvFile.Name)"
        # Use Import-Csv directly inside try/catch for better error handling per file
        try {
            $commandCsvData = Import-Csv -Path $cmdFilePath -ErrorAction Stop
            if ($null -ne $commandCsvData) {
                # Handle case where CSV has rows but might be empty after filtering/processing
                $rowCount = 0
                foreach ($commandRow in $commandCsvData) {
                    $rowCount++
                    # Check if required columns CustomName and Path (holding command content) exist and have values
                    if ($commandRow.PSObject.Properties['CustomName'] -and `
                        $commandRow.PSObject.Properties['CommandScript'] -and `
                        -not [string]::IsNullOrWhiteSpace($commandRow.CustomName) -and `
                        -not [string]::IsNullOrWhiteSpace($commandRow.CommandScript)) { # Check columns have content

                        $cmdName = $commandRow.CustomName
                        $cmdContent = $commandRow.CommandScript

                        # Call the new function to set the command variable
                        Set-PowerPathGlobalCommandVariableFromLoader -VarName $cmdName -CommandContent $cmdContent -SourceFile $commandCsvFile.Name

                    } else {
                        # --- FIX START ---
                        # Corrected variable interpolation and removed HTML tags
                        Write-Warning "Skipping row $($rowCount) in '$($commandCsvFile.Name)': Missing or empty 'CustomName' or 'CommandScript' column."
                        # --- FIX END ---
                    }
                }
                # --- FIX START ---
                # Corrected variable interpolation and removed HTML tags/extra characters
                Write-Verbose "Processed $($rowCount) row(s) from '$($commandCsvFile.Name)'."
                # --- FIX END ---
            } else {
                # --- FIX START ---
                # Corrected variable interpolation
                Write-Verbose "No data rows found in '$($commandCsvFile.Name)'."
                # --- FIX END ---
            }
        } catch {
            # Error message seems fine, just ensuring context
            Write-Warning "Failed to read or process command file '$($commandCsvFile.Name)'. Error: $($_.Exception.Message)"
        }
    }
}
foreach ($csvFile in $csvFiles) {
    $powerpathDataFile = $csvFile.FullName
    if (Test-Path $powerpathDataFile) {
        try {
            $fileContent = Get-Content $powerpathDataFile -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($fileContent)) {
                $csvData = $fileContent | ConvertFrom-Csv -ErrorAction Stop
                if ($null -ne $csvData) {
                    $i = 1
                    foreach ($row in $csvData) {
                        if ($row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path)) {
                            $index = if ($row.PSObject.Properties.Name -contains 'Index') { $row.Index } else { $i }
                            $customNameValue = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                            $resolvedVarName = Get-PowerPathVariableInfoLoader -Path $row.Path -PathIndex $index -CustomName $customNameValue
                            Set-PowerPathGlobalVariableFromLoader -Path $row.Path -VarName $resolvedVarName
                            $i++
                        }
                    }
                }
            }
        } catch { }
    }
}
# --- End Load Commands ---
$ErrorActionPreference = 'Continue'
'@
try {
    if (-not (Test-Path $StorageDirParam -PathType Container)) { # Check if it's a directory
         Write-Warning "Loader Update: Storage directory '$StorageDirParam' not found. Attempting to create."
         New-Item -Path $StorageDirParam -ItemType Directory -Force -ErrorAction Stop | Out-Null
    }
    Set-Content -Path $LoaderScriptPathParam -Value $loaderContent -Encoding UTF8 -NoNewline -ErrorAction Stop
    Write-Verbose "Loader script updated successfully at '$LoaderScriptPathParam'" 
} catch {
     Write-Warning "Failed to update PowerPath loader script at '$LoaderScriptPathParam'. Error: $($_.Exception.Message)"
}
}
function Resolve-AmbiguousRunInput {
    param(
        [Parameter(Mandatory=$true)]
        [string]$InputName
    )
    Write-Warning "Ambiguous Input: '$InputName' matches BOTH a command list file ('pp_commands_$InputName.csv') and a defined command variable (`$$InputName`)"
    while ($true) {
        $choice = Read-Host "Which do you want to run? (Enter 'L' for List file, 'C' for Command variable, or 'S' to Skip)"
        switch ($choice.Trim().ToUpper()) {
            'L' { return 'list' }
            'C' { return 'command' }
            'S' { return 'skip' }
            default { Write-Host "Invalid choice '$choice'. Please enter L, C, or S." -ForegroundColor Red }
        }
    }
}
function Format-SingleCommandOutputLine {
    param(
        [Parameter(Mandatory=$true)]
        [PSCustomObject]$Result
    )

    # --- Determine Base Info ---
    $statusIndicator = switch ($Result.Status) {
        'Success'          { "🟢" }
        'Failure'          { "🔴" }
        'Skipped'          { "⚪" } # For BreakOnError
        'SkippedCondition' { "⚪" } # For Condition skips
        default            { "❓" }
    }
    # Show duration only if executed (Success or Failure)
    $durationString = if ($Result.Status -match 'Success|Failure') {
                       if ($null -ne $Result.Duration) { " ($($Result.Duration.TotalSeconds.ToString('N3'))s)" } else { "" }
                   } else { "" }
    # Don't include #index for single command output
    $outputLineBase = "$statusIndicator$durationString > $($Result.CommandString)"

    # --- Check for Condition Info ---
    $hasCondition = $false
    $conditionOutputInfo = $null # Placeholder
    if ($Result.PSObject.Properties.Name -contains 'ConditionString' -and -not [string]::IsNullOrWhiteSpace($Result.ConditionString)) {
         $hasCondition = $true
         $condStr = $Result.ConditionString
         $condResult = if ($Result.PSObject.Properties.Name -contains 'ConditionResult') { $Result.ConditionResult } else { $null }
         $condEvalError = if ($Result.PSObject.Properties.Name -contains 'ConditionEvalError') { $Result.ConditionEvalError } else { $null }

         # Determine Status Text & Color
         $conditionStatusText = ""
         $conditionColor = "Gray"
         $reason = $null

         if ($null -ne $condEvalError) {
             $conditionStatusText = "C=ERR"
             $conditionColor = "Yellow"
             $reason = $condEvalError -replace '^PARALLEL-WARN:\s*' -replace 'Condition evaluation FAILED.*?Error:\s*'
         } elseif ($null -ne $condResult) {
             $conditionStatusText = if ($condResult) { "C=T" } else { "C=F" }
             $conditionColor = if ($condResult) { "Green" } else { "Red" }
         } else {
             $conditionStatusText = "C=?" # Fallback
         }
         # Store details needed for printing
         $conditionOutputInfo = @{
             StatusText = $conditionStatusText
             Color      = $conditionColor
             Script     = $condStr
             Reason     = $reason
         }
    }

    # --- Print the Line ---
    Write-Host $outputLineBase -NoNewline

    if ($hasCondition) {
        # Print condition part: " | C=X [ script ]"
        Write-Host " | " -NoNewline
        Write-Host $conditionOutputInfo.StatusText -ForegroundColor $conditionOutputInfo.Color -NoNewline
        Write-Host " [ $($conditionOutputInfo.Script) ]" -NoNewline # Condition script itself, default color
        if ($null -ne $conditionOutputInfo.Reason) {
            Write-Host " (Error: $($conditionOutputInfo.Reason))" -ForegroundColor Yellow -NoNewline
        }
    } elseif ($Result.Status -eq 'Failure' -and $null -ne $Result.ErrorRecord) {
        # Append Error for failures WITHOUT conditions
        $errorMsg = try { ($Result.ErrorRecord.Exception.Message).Trim() } catch { $Result.ErrorRecord.ToString() }
        # Check for CommandNotFound specifically for parallel, even though this is sequential context? Maybe remove parallel check here.
        $isCommandNotFound = $false
        if ($Result.ErrorRecord.Exception -is [System.Management.Automation.CommandNotFoundException] -or
            ($null -ne $Result.ErrorRecord.Exception.InnerException -and $Result.ErrorRecord.Exception.InnerException -is [System.Management.Automation.CommandNotFoundException])) {
             $isCommandNotFound = $true
        }
        # Simplification: Just show the error message for single command failures.
        Write-Host " - Error: $errorMsg" -NoNewline -ForegroundColor Red
    } elseif ($Result.Status -eq 'Skipped') {
        # Append reason for BreakOnError skips
        Write-Host " - Skipped (BreakOnError)" -NoNewline -ForegroundColor Gray
    }

    # Terminate the line
    Write-Host ""
}
function Test-CommandConditionFromDefaultCsv {
    param(
        [Parameter(Mandatory=$true)]
        [string]$CommandName, # The CustomName/VariableName to look up

        [Parameter(Mandatory=$true)]
        [string]$DefaultCsvPath, # Path from $Global:PowerPath_DefaultCommandFile

        # Output variable to store potential evaluation error message
        [ref]$ConditionErrorMsg
    )

    $conditionString = $null
    # Silently check default CSV
    if (Test-Path -LiteralPath $DefaultCsvPath -PathType Leaf) {
        try {
            $defaultCommands = Import-Csv -LiteralPath $DefaultCsvPath -ErrorAction SilentlyContinue # Suppress import errors
            if ($null -ne $defaultCommands) {
                $csvEntry = $defaultCommands | Where-Object { $_.CustomName -ceq $CommandName } # Case-sensitive match
                if ($null -ne $csvEntry -and $csvEntry.PSObject.Properties.Name -contains 'Condition') {
                    $conditionString = $csvEntry.Condition
                }
            }
        } catch {
            Write-Warning "Error reading or parsing default command CSV '$DefaultCsvPath' while checking condition for '$CommandName': $($_.Exception.Message)"
        }
    }

    # Evaluate condition if found
    if (-not [string]::IsNullOrWhiteSpace($conditionString)) {
        Write-Verbose "Evaluating Condition from default CSV for '$CommandName': $conditionString"
        try {
            $condBlock = [ScriptBlock]::Create($conditionString)
            $conditionResult = $condBlock.InvokeReturnAsIs()
            $run = [bool]$conditionResult
            Write-Verbose "Condition from default CSV result for '$CommandName': $run"
            return $run # Return $true or $false based on evaluation
        } catch {
            $errorMessage = "Condition evaluation FAILED (from default CSV) for '$CommandName'. Condition: '$conditionString'. Error: $($_.Exception.Message)."
            Write-Warning $errorMessage
            $ConditionErrorMsg.Value = $errorMessage # Pass error message back via reference parameter
            return $false # Treat evaluation error as condition false
        }
    } else {
        # No condition found in default CSV for this command name
        return $true # Default to run if no condition defined
    }
}
Export-ModuleMember -Function Invoke-CommandTracked, Get-PowerPathMappings, Get-PowerPathVariableInfo, Set-PowerPathGlobalVariable, Test-IsValidVariableName, Set-PowerPathList, Update-MasterList, Get-FolderSize, Format-FileSize, Format-PowerPathListRow, Update-PowerPathLoaderScript, Resolve-AmbiguousRunInput, Format-SingleCommandOutputLine, Test-CommandConditionFromDefaultCsv, Format-PowerPathCommandRow
