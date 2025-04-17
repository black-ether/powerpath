[CmdletBinding(DefaultParameterSetName = 'Default')] # Use 'Default' set when no command is given
param(
    # --- Command Parameter ---
    # Mandatory Pos 0 ONLY for action commands (Add*, List, Remove, Rename)
    # Optional Pos 0 for the 'Default' set (when just 'pp' is run)
    # NOT part of the HelpSwitch set
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'AddDefault')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'AddWithName')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'List')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Rename')]
    [Parameter(Mandatory = $false, Position = 0, ParameterSetName = 'Default')] # Optional in Default set
    [ValidateSet('Add', 'List', 'Remove', 'Rename', 'Help', 'ls', IgnoreCase = $true)]
    [string]$Command,

    # --- Path Parameter ---
    [Parameter(Mandatory = $false, Position = 1, ParameterSetName = 'AddDefault')]
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'AddWithName')]
    [Alias('p')]
    [string]$Path = $PWD.Path,

    [Parameter(Mandatory = $true, Position = 2, ParameterSetName = 'AddWithName')]
    [string]$Name,

    # --- Group Parameter ---
    [Parameter(Mandatory = $false, ParameterSetName = 'AddDefault')]
    [Parameter(Mandatory = $false, ParameterSetName = 'AddWithName')]
    [Alias('g')]
    [string]$Group,

    # --- Parameters for specific command actions ---
    # Ensure ParameterSetName matches the $Command values used above
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Remove')]
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'Rename')]
    [int]$Index,

    [Parameter(Mandatory = $true, Position = 2, ParameterSetName = 'Rename')]
    [string]$NewName,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
    [Alias('a')]
    [switch]$All,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
    [ValidateSet(1, 2, 3)]
    [int]$ColorMode,

    # --- Help Switch Parameter ---
    # Defines the HelpSwitch set. No other parameters should be mandatory in this set.
    [Parameter(Mandatory = $true, ParameterSetName = 'HelpSwitch')]
    [Alias('h')]
    [switch]$Help,

    # --- Remaining Arguments ---
    # Applies if arguments remain after binding others
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RemainingArgs
)

# --- SCRIPT LOGIC ---

# --- 1. Handle Help Switch FIRST ---
# Use $PSCmdlet.ParameterSetName for the most reliable check
if ($PSCmdlet.ParameterSetName -eq 'HelpSwitch') {

    if ($RemainingArgs -and $RemainingArgs[0] -eq 'web') {
       Start-Process 'https://github.com/black-ether'
       exit
    } else {
    Show-Help
       exit
    }
}

# --- 2. Handle Default Action (No Command Provided) ---
# This is selected if ParameterSetName is 'Default' AND $Command was not bound
if ($PSCmdlet.ParameterSetName -eq 'Default' -and -not $PSBoundParameters.ContainsKey('Command')) {
    Show-MinimalHelp
    exit
}

# --- 3. Handle 'ls' Alias ---
if ($PSBoundParameters.ContainsKey('Command') -and $Command -eq 'ls') {
    $Command = 'List'
}


Set-Variable -Name 'appName' -Value 'PowerPath' -Option ReadOnly -Description 'Application name used for file naming and messages'
$storageDir = $PSScriptRoot
$dataFile = Join-Path -Path $storageDir -ChildPath "pp_list.csv"
$loaderScriptPath = Join-Path -Path $storageDir -ChildPath "pp_loader.ps1"

$helpModuleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Lib\help'
$helpModulePath = Join-Path -Path $helpModuleDir -ChildPath 'PP.Help.psm1'
Import-Module -Name $helpModulePath -Force

# --- Configuration Loading ---
$configFileName = "pp_settings.json"

# Correctly build paths using nested Join-Path for compatibility
$scriptConfPath = Join-Path -Path $PSScriptRoot -ChildPath ".config"
$scriptConfPath = Join-Path -Path $scriptConfPath -ChildPath $configFileName

$currentDirConfPath = Join-Path -Path $PWD -ChildPath ".config"
$currentDirConfPath = Join-Path -Path $currentDirConfPath -ChildPath $configFileName

$configFilePath = if (Test-Path $scriptConfPath) {
    $scriptConfPath
} elseif (Test-Path $currentDirConfPath) {
    $currentDirConfPath
} else {
    Write-Warning "Configuration file '$configFileName' not found in script dir or current dir .config subfolder."
    $null
}

$powerpathConfig = $null

$defaultConfig = [PSCustomObject]@{
        ColorMode    = 1
        DisplaySize  = $true
        DisplayPath  = $true
        SimpleColors = [PSCustomObject]@{ EvenRow = '30;106'; OddRow = '7;30;46' }
        AdvancedColors = [PSCustomObject]@{
        EvenRow = [PSCustomObject]@{ Index = '1;41'; Name = '30;1;43'; Size = '44;90'; Path = '44;90' }
        OddRow  = [PSCustomObject]@{ Index = '1;101'; Name = '30;1;103'; Size = '90;104'; Path = '90;104' }
    }
}

if ($configFilePath -and (Test-Path $configFilePath)) {
    try {
        $powerpathConfig = Get-Content -Raw -Path $configFilePath | ConvertFrom-Json -ErrorAction Stop
        Write-Debug "Loaded configuration from: $configFilePath"

        # Ensure loaded config has the display properties, add if missing using defaults
        if (-not $powerpathConfig.PSObject.Properties.Name.Contains('DisplaySize')) {
             Write-Verbose "Configuration file '$configFilePath' is missing 'DisplaySize'. Using default $($defaultConfig.DisplaySize)."
             $powerpathConfig | Add-Member -MemberType NoteProperty -Name 'DisplaySize' -Value $defaultConfig.DisplaySize
        }
         if (-not $powerpathConfig.PSObject.Properties.Name.Contains('DisplayPath')) {
             Write-Verbose "Configuration file '$configFilePath' is missing 'DisplayPath'. Using default $($defaultConfig.DisplayPath)."
             $powerpathConfig | Add-Member -MemberType NoteProperty -Name 'DisplayPath' -Value $defaultConfig.DisplayPath
        }

    } catch {
        Write-Warning "Error reading or parsing configuration file '$configFilePath': $_. Using default configuration."
        $powerpathConfig = $defaultConfig
    }
} else {
     Write-Verbose "Configuration file not found or specified path invalid. Using default configuration values."
     $powerpathConfig = $defaultConfig
}
# --- End Configuration Loading ---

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

$global:powerpathMappings = Get-PowerPathMappings
if (-not (Test-Path variable:global:PowerPathSizeCache)) {
    Write-Debug "Initializing GLOBAL PowerPathSizeCache for the first time in this session."
    $global:PowerPathSizeCache = @{}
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
            $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
            $mappingObj = [PSCustomObject]@{
                Path = $mapping.Path
                VariableInfo = $varInfo
            }
            Set-PowerPathGlobalVariable -Mapping $mappingObj
        }

        # Update $global:powerpathMappings for default storage
        if (-not $Group) {
            $global:powerpathMappings = $reindexedMappings
        }
    } catch {
        Write-Error "Failed to export/update: $($_.Exception.Message)"
    }
}
function Update-PowerPathLoaderScript {
    $loaderContent = @'
# POWERPATH Loader Script - Automatically generated/updated by powerpath.ps1
$ErrorActionPreference = 'SilentlyContinue'
$powerpathStorageDir = $PSScriptRoot

# Process all CSV files including groups
$csvFiles = Get-ChildItem -Path $powerpathStorageDir -Filter "pp_list*.csv" | Sort-Object Name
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
        return $folder.Size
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
if ($Command -in 'add', 'add2', 'remove', 'rename', 'help') {
    if (-not (Test-Path $storageDir)) {
        try { New-Item -Path $storageDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
        catch { Write-Error "Failed create dir '$storageDir'"; exit 1 }
    }
    Update-PowerPathLoaderScript
}
function Update-MasterList {
    $masterFile = Join-Path $storageDir "pp_masterlist.csv"
    
    $groupData = Get-ChildItem -Path $storageDir -Filter "pp_list*.csv" | 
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
            if (-not $ColorConfig -or -not $ColorConfig.SimpleColors) { Write-Warning "SimpleColors configuration missing."; return "{0,$indexWidth}  {1,-$nameWidth}  {2,-$sizeWidth} {3}" -f $Index, $Name, $Size, $Path }
            $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
            $colorCode = $ColorConfig.SimpleColors.$rowType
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

switch ($Command.ToLower()) {
    'add' {
        # --- Initialize variables ---
        $resolvedPathToAdd = $null
        $customNameToStore = ''
        $isReinterpretingPathAsName = $false # Flag to track reinterpretation

        # --- Check for Path Reinterpretation as Name ---
        # Conditions: AddDefault set, Path provided, Group provided, Path !Exists, Path IsValidVarName
        if ($PSCmdlet.ParameterSetName -eq 'AddDefault' -and
            $PSBoundParameters.ContainsKey('Path') -and # Path was explicitly given
            $Path -ne $PWD.Path -and # Make sure it wasn't explicitly '.' or $PWD
            $PSBoundParameters.ContainsKey('Group') -and # Group must be specified for this specific case
            -not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue) -and # Path does NOT exist
            (Test-IsValidVariableName -Name $Path) ) { # Path IS a valid variable name

            # *** Reinterpret Path as Name for Current Directory ***
            Write-Debug "Reinterpreting provided argument '$Path' as custom name for current directory (Group: '$Group')."
            $isReinterpretingPathAsName = $true
            $customNameToStore = $Path          # Use the non-path argument as the custom name
            $resolvedPathToAdd = $PWD.Path      # Set the path to add to the current directory ($PWD)

            # Optional: Double-check the name validity (might be redundant but safe)
            if (-not (Test-IsValidVariableName -Name $customNameToStore)) {
                 Write-Error "Invalid custom name derived from argument: '$customNameToStore'."
                 break # Exit Add command
            }

        } else {
            # *** Standard Path and Name Determination ***
            $isReinterpretingPathAsName = $false # Ensure flag is false

            # 1. Determine Custom Name (if AddWithName set was used)
            if ($PSBoundParameters.ContainsKey('Name')) { # Check if 'Name' parameter (Pos 2) is bound
                if (-not (Test-IsValidVariableName -Name $Name)) {
                    Write-Error "Invalid custom name provided: '$Name'. Names must start with a letter or underscore..."
                    break # Exit Add command
                }
                $customNameToStore = $Name
                Write-Debug "Using Custom Name '$customNameToStore' from parameter."
            } else {
                Write-Debug "No custom name provided via positional parameter."
            }

            # 2. Resolve Path (using the bound $Path value, which might be default $PWD or user-provided)
            try {
                $resolvedPathToAdd = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
                # Basic check after resolution (might be slightly redundant)
                if (-not (Test-Path -LiteralPath $resolvedPathToAdd)) {
                    Write-Error "Resolved path '$resolvedPathToAdd' does not exist or is not accessible."; break
                }
            } catch {
                # This catches errors resolving genuinely intended paths OR the default $PWD
                Write-Error "Failed to resolve path: '$Path'"
                Write-Debug "Add Command Error: $($_.Exception.Message)"
                break # Exit Add command
            }
        } # End Standard Path/Name Determination


        # --- Variable Name Conflict Check (Uses final determined path/name) ---
        $potentialVarNameInfo = Get-PowerPathVariableInfo -Path $resolvedPathToAdd -PathIndex 999 -CustomName $customNameToStore # Use dummy index for check
        $potentialVarName = $potentialVarNameInfo.Name
        if ($potentialVarName) {
            $envVarExists = $null -ne [Environment]::GetEnvironmentVariable($potentialVarName)
            $psVarExists = Get-Variable -Name $potentialVarName -Scope Global -ErrorAction SilentlyContinue
            if ($envVarExists -or $psVarExists) {
                Write-Warning "The intended variable name '$potentialVarName' (derived from path or custom name) might conflict with an existing environment or PowerShell variable. This could cause issues."
            }
        }
        # --- End Conflict Check ---

        # --- Determine target file and load mappings ---
        if ($PSBoundParameters.ContainsKey('Group')) {
            $targetDataFile = Join-Path $storageDir "pp_list_$($Group.ToLower()).csv"
            $mappings = [System.Collections.Generic.List[object]]@(Get-PowerPathMappings -FilePath $targetDataFile)
        } else {
            $targetDataFile = $dataFile
            if ($null -eq $global:powerpathMappings) {
                $global:powerpathMappings = [System.Collections.Generic.List[object]]::new()
            }
            $mappings = $global:powerpathMappings
        }
        if (-not $mappings) { $mappings = [System.Collections.Generic.List[object]]::new() }
        if (-not ($mappings -is [System.Collections.Generic.List[object]])) {
             $mappings = [System.Collections.Generic.List[object]]@($mappings)
        }
        # --- End Loading Mappings ---

        # --- Check Existence, Add or Update/Warn ---
        # Use $resolvedPathToAdd for checking
        $existingMappingIndex = $mappings.FindIndex({$_.Path -eq $resolvedPathToAdd})

        if ($existingMappingIndex -eq -1) {
            # Path does not exist, add it
            try {
                $mappings.Add([PSCustomObject]@{
                    Index      = 0 # Will be re-indexed
                    Path       = $resolvedPathToAdd   # Use determined path
                    CustomName = $customNameToStore # Use determined name
                })

                # Reindex
                $reindexedMappings = [System.Collections.Generic.List[object]]::new()
                $currentIndex = 1
                foreach ($mapping in ($mappings | Sort-Object Path)) {
                    $reindexedMappings.Add([PSCustomObject]@{
                        Index      = $currentIndex
                        Path       = $mapping.Path
                        CustomName = $mapping.CustomName # Preserve name
                    })
                    $currentIndex++
                }

                # Export and update variables
                Export-And-Update -reindexedMappings $reindexedMappings -targetDataFile $targetDataFile -Group:$PSBoundParameters.ContainsKey('Group')

                # Output success message
                $groupMsg = if ($PSBoundParameters.ContainsKey('Group')) { " to group '$Group'" } else { " to default storage" }
                # Adjust description if path was reinterpreted
                $pathDesc = if ($isReinterpretingPathAsName) { "(Current Directory)" } else { "'$resolvedPathToAdd'" }
                $nameMsg = if ($customNameToStore) { " with name '$customNameToStore'" } else { "" }
                $userHome = [Environment]::GetFolderPath('UserProfile')
                $fileMsgBase = if ($PSBoundParameters.ContainsKey('Group')) { $targetDataFile } else { $dataFile }
                $maskedFile = $fileMsgBase -replace [regex]::Escape($userHome), "~"

                Write-Host "Added: $pathDesc$nameMsg$groupMsg (file: '$maskedFile')"

            } catch {
                Write-Error "Failed to add path '$resolvedPathToAdd' to '$targetDataFile'. Error: $($_.Exception.Message)"
                 if ($_.Exception.InnerException) { Write-Error "[Inner Exception] $($_.Exception.InnerException.Message)" }
            }
        } else {
            # Path already exists
            $existingMapping = $mappings[$existingMappingIndex]
            $groupMsg = if ($PSBoundParameters.ContainsKey('Group')) { "group '$Group'" } else { 'default storage' }
            # Use determined path in message
            $warningMessageBase = "Path '$resolvedPathToAdd'"
            if ($isReinterpretingPathAsName) { $warningMessageBase += " (Current Directory)" } # Clarify if needed
            $warningMessage = "$warningMessageBase already exists in $groupMsg."

            # Check if a NEW name was provided (either positionally or via reinterpretation)
            # AND it's different from the existing one
            $nameProvided = $PSBoundParameters.ContainsKey('Name') -or $isReinterpretingPathAsName
            if ($nameProvided -and $existingMapping.CustomName -ne $customNameToStore) {
                Write-Warning "$warningMessage Updating assigned name to '$customNameToStore'."
                $existingMapping.CustomName = $customNameToStore # Update the name in the list

                # Reindex needed because variable name might change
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

            } else {
                # Just issue the standard warning if no relevant name change occurred
                Write-Warning $warningMessage
            }
        } # End Add/Update Logic
        break # Added break statement at the end of the 'add' case
    } # End 'add' case
    'list' {
        # --- Determine Effective Color Mode ---
        # Priority: Command-line parameter -> Config file -> Default (1)
        $effectiveColorMode = 1
        $updateConfig = $false
        
        if ($PSBoundParameters.ContainsKey('ColorMode')) {
            # Parameter was explicitly used
            $effectiveColorMode = $ColorMode
            Write-Debug "Using ColorMode from parameter: $effectiveColorMode"
    
            # Check if config exists and if the value needs updating
            if ($powerpathConfig -and $powerpathConfig.PSObject.Properties.Match('ColorMode').Count -gt 0) {
                if ($powerpathConfig.ColorMode -ne $ColorMode) {
                     Write-Verbose "Updating ColorMode configuration setting from $($powerpathConfig.ColorMode) to $ColorMode."
                     $powerpathConfig.ColorMode = $ColorMode
                     $updateConfig = $true
                } else {
                     Write-Debug "Parameter ColorMode ($ColorMode) matches config file. No update needed."
                }
            } else {
                Write-Warning "Cannot update configuration: \$powerpathConfig object not loaded or missing ColorMode property."
            }
    
        } elseif ($powerpathConfig -and $powerpathConfig.PSObject.Properties.Match('ColorMode').Count -gt 0) {
            # Parameter not used, use config file value (if valid)
            if ($powerpathConfig.ColorMode -in 1, 2, 3) {
                $effectiveColorMode = $powerpathConfig.ColorMode
                Write-Debug "Using ColorMode from config: $effectiveColorMode"
            } else {
                Write-Warning "Invalid ColorMode '$($powerpathConfig.ColorMode)' in config file. Using default mode 1 for this run."
                $effectiveColorMode = 1

            }
        } else {
            # Parameter not used and config value unavailable/invalid, use default
            Write-Debug "Using default ColorMode: $effectiveColorMode"
        }
    
        # --- Save Config if it was Updated ---
        if ($updateConfig -and $configFilePath) {
            try {
                # Use a sufficient depth to ensure nested objects like AdvancedColors are saved correctly
                $powerpathConfig | ConvertTo-Json -Depth 5 | Set-Content -Path $configFilePath -Encoding UTF8 -Force -ErrorAction Stop
                Write-Verbose "Configuration saved successfully to '$configFilePath'."
            } catch {
                Write-Warning "Failed to save updated configuration to '$configFilePath': $_"
            }
        }
        
        if ($All) {
            Update-MasterList
            break
        }

        $targetDataFile = if ($Group) {
            Join-Path $storageDir "pp_list_$($Group.ToLower()).csv"
        } else {
            $dataFile
        }
        $mappings = Get-PowerPathMappings -FilePath $targetDataFile
        $global:LastListedPaths = $mappings
        $global:LastListSource = 'powerpath' 
        $global:PowerPathLastListedSourceFile = $targetDataFile
        if ($mappings.Count -eq 0) {
            Write-Host "No paths saved in $(if ($Group) { "group '$Group'" } else { 'default storage' })"
            $global:LastListedPaths = $null
            break
        }
        # --- Cache Handling ---
        $groupKey = if ($Group) { $Group.ToLower() } else { 'default' }
        if (-not $global:PowerPathSizeCache.ContainsKey($groupKey)) {
            Write-Debug "Initializing size cache for group '$groupKey'"
            $global:PowerPathSizeCache[$groupKey] = @{}
        }
        $currentGroupCache = $global:PowerPathSizeCache[$groupKey]
        $currentListingPaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        # --- End Cache Handling ---

        $showSize = $powerpathConfig.DisplaySize
        $i = 1 # Initialize row counter

        Write-Host "" # Header Space
        # --- Main Listing Loop ---
        $mappings | ForEach-Object {
            [void]$currentListingPaths.Add($_.Path) # Add path to tracker for cache cleanup
            $varNameDisplay = $_.VariableInfo.Name
            $filePath = $_.Path
            $item = Get-Item -LiteralPath $filePath -ErrorAction SilentlyContinue
            # --- Size Calculation/Caching ---
            $sizeStr = "N/A"
            if ($showSize) {
                $cachedSizeUsed = $false # Keep this specific to the calc block
    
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
                            $folderSize = Get-FolderSize -Path $filePath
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
                } else { # $item is null (path doesn't exist)
                    if ($currentGroupCache.ContainsKey($filePath)) {
                        Write-Debug "Removing non-existent path '$filePath' from cache"
                        $currentGroupCache.Remove($filePath)
                    }
                    # $sizeStr remains "N/A" from initialization above
                }
            } # End of the 'if ($showSize)' block
            # --- End Size Calculation/Caching ---
            
            # --- Format and Output ---
            $rowString = Format-PowerPathListRow -Index $_.Index `
                                          -Name $varNameDisplay `
                                          -Size $sizeStr `
                                          -Path $_.Path `
                                          -RowNumber $i `
                                          -ColorMode $effectiveColorMode `
                                          -ColorConfig $powerpathConfig

            Write-Host $rowString
            # --- End Format and Output ---
            $i++ # Increment row counter
        }# --- End ForEach-Object Process ---

        # --- Cache Cleanup ---
        # Remove entries from the cache that are no longer in the current listing for this group
        $cachedPathsToRemove = $currentGroupCache.Keys | Where-Object { -not $currentListingPaths.Contains($_) }
        if ($cachedPathsToRemove) {
            Write-Debug "Cleaning up stale cache entries for group '$groupKey': $($cachedPathsToRemove -join ', ')"
            foreach ($stalePath in $cachedPathsToRemove) {
                $currentGroupCache.Remove($stalePath)
            }
        }
        # --- End of Cache Cleanup ---
         Write-Host "" # Footer Space
    }
    'remove' {
        if ($Index -le 0) { Write-Error "Invalid index"; break }
        
        # ---=== PRE-CHECKS ===---
        # 1. Check if the last list operation was actually 'powerpath list'
        if ($global:LastListSource -ne 'powerpath') { 
            Write-Error "Cannot remove item. Last list was generated by '$($global:LastListSource)' (expected 'powerpath'). Run 'powerpath list' first."
            return
        }

        # 2. Check if the list and source file info exist
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0 -or -not $global:PowerPathLastListedSourceFile) { # UPDATED Check
            Write-Error "No valid 'powerpath list' data found. Run 'pp list' again."
            return
        }
        # Get the source file and the list content from globals
        $targetDataFile = $global:PowerPathLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)
        
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range"; List contains $($mappings.Count) items. break }
        
        $mappingToRemove = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        if ($null -eq $mappingToRemove) { Write-Error "Could not find mapping for index $Index."; break } # Safety check

        try {
            $remainingMappings = $mappings | Where-Object { $_.Index -ne $Index }
            $varNameToRemove = $mappingToRemove.VariableInfo.Name
            $pathAssociated = $mappingToRemove.Path
            $existingVar = Get-Variable -Scope Global -Name $varNameToRemove -ErrorAction SilentlyContinue
            if ($null -ne $existingVar -and $existingVar.Value -eq $pathAssociated) {
                Write-Debug "Removing global variable '$varNameToRemove' as it exists and holds the expected path '$pathAssociated'."
                Remove-Variable -Scope Global -Name $varNameToRemove -Force -ErrorAction SilentlyContinue
            } else {
                Write-Debug "Skipping removal of global variable '$varNameToRemove' (doesn't exist or holds unexpected value: '$($existingVar.Value)')"
            }
            $varName = $mappingToRemove.CustomName
            if ([string]::IsNullOrWhiteSpace($varName)) {
                $varName = Split-Path -Path $mappingToRemove.Path -Leaf
            }
            $varNameSanitized = $varName -replace '[^\w]', '_'
            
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
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_'
            } else { 'default' }
            if ($global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
                Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to remove operation."
                $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
            }
            # --- End Cache Invalidation ---
            # Update variables for all mappings (regardless of group)
            foreach ($mapping in $reindexedMappings) {
                $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                $mappingObj = [PSCustomObject]@{
                    Path = $mapping.Path
                    VariableInfo = $varInfo
                }
                Set-PowerPathGlobalVariable -Mapping $mappingObj
            }

            # Only update $global:powerpathMappings for default storage
            if (-not $PSBoundParameters.ContainsKey('Group')) {
                $global:powerpathMappings = $reindexedMappings
            }

            $groupName = if ($targetDataFile -ne $dataFile) { 
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_','' 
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
        # 1. Check if the last list operation was actually 'powerpath list'
        if ($global:LastListSource -ne 'powerpath') { # NEW CHECK
            Write-Error "Cannot remove item. Last list was generated by '$($global:LastListSource)' (expected 'powerpath'). Run 'pp list' first."
            return
        }

        # 2. Check if the list and source file info exist 
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0 -or -not $global:PowerPathLastListedSourceFile) { # UPDATED Check
            Write-Error "No valid 'powerpath list' data found. Run 'pp list' again."
            return
        }

        # Get the source file and the list content from globals
        $targetDataFile = $global:PowerPathLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)

        # Rest of the validation logic (variable name conflicts, etc.)
        $allVariableNames = $mappings | ForEach-Object {
            Get-PowerPathVariableInfo -Path $_.Path -PathIndex $_.Index -CustomName $_.CustomName
        } | Select-Object -ExpandProperty Name

        if ($allVariableNames -contains $NewName) {
            Write-Error "Name '$NewName' conflicts with existing variable names (including auto-generated)"
            break
        }
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range"; break }
        
        $conflictingMapping = $mappings | Where-Object { $_.Index -ne $Index -and $_.VariableInfo.Name -eq $NewName }
        if ($conflictingMapping) { Write-Error "Name conflict"; break }

        try {
            # Check Value Before Removal
            $oldMapping = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
            if ($null -eq $oldMapping) { Write-Error "Could not find mapping for index $Index."; break } # Safety check
            $oldVarName = $oldMapping.VariableInfo.Name
            $oldPath = $oldMapping.Path # Get the path associated with the old mapping

            # Check if the old variable exists AND holds the expected path
            $varToRemove = Get-Variable -Scope Global -Name $oldVarName -ErrorAction SilentlyContinue
            if ($null -ne $varToRemove -and $varToRemove.Value -eq $oldPath) {
                Write-Debug "Removing global variable '$oldVarName' as it exists and holds the expected path '$oldPath'."
                Remove-Variable -Scope Global -Name $oldVarName -Force -ErrorAction SilentlyContinue # Use -Force here too for consistency
            } else {
                # Variable doesn't exist, or it exists but holds a DIFFERENT value (like 123)
                Write-Debug "Skipping removal of global variable '$oldVarName' (doesn't exist or holds unexpected value: '$($varToRemove.Value)')"
            }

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
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_'
            } else { 'default' }
            if ($global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
                Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to rename operation."
                $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
            }
            # --- End Cache Invalidation ---

            # Update global variables if this is the default storage
            $defaultDataFileFull = (Get-Item $dataFile).FullName
            $targetDataFileFull = (Get-Item $targetDataFile).FullName
            if ($targetDataFileFull -eq $defaultDataFileFull) {
                # Only update global variables if modifying DEFAULT storage
                $global:powerpathMappings = $reindexedMappings
                # Re-process mappings to update variables
                foreach ($mapping in $reindexedMappings) {
                    $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                    $mappingObj = [PSCustomObject]@{
                        Path = $mapping.Path
                        VariableInfo = $varInfo
                    }
                    Set-PowerPathGlobalVariable -Mapping $mappingObj
                }
            }

            # Output success message
            $groupName = if ($targetDataFile -ne $dataFile) { 
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_','' 
            }
            Write-Host "Renamed index $Index to '$NewName' in $(if ($groupName) { "group '$groupName'" } else { 'default list' })"
        } catch {
            Write-Error "Failed to rename entry. Error: $($_.Exception.Message)"
        }
    }
    'help' {
        Show-Help
        exit 0
    }

}