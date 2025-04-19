[CmdletBinding(DefaultParameterSetName = 'Default')] # Use 'Default' set when no command is given
param(
    # --- Command Parameter ---
    # Mandatory Pos 0 ONLY for action commands (Add*, List, Remove, Rename)
    # Optional Pos 0 for the 'Default' set (when just 'pp' is run)
    # NOT part of the HelpSwitch set
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'AddDefault')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'AddWithName')]
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'AddCommand')]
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
    [Parameter(Mandatory = $true, ParameterSetName = 'AddCommand')]  # ADD: Mandatory for AddCommand set
    [Alias("N")] 
    [string]$Name,

    # --- Group Parameter ---
    [Parameter(Mandatory = $true, ParameterSetName = 'AddCommand')] # Mandatory FOR AddCommand set
    [Alias('c', 'cmd')]
    [scriptblock]$CommandScript,

    [Parameter(Mandatory = $false, ParameterSetName = 'AddCommand')]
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
    [Alias('lc')] # Alias to -c
    [switch]$ListCommands,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
[Alias('cg')] # Example alias
[string]$CommandGroupFilter,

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
$helpModuleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Lib\help'
$helpModulePath = Join-Path -Path $helpModuleDir -ChildPath 'PP.Help.psm1'
Import-Module -Name $helpModulePath -Force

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
# --- Command Data Storage ---
$commandDataDir = Join-Path -Path $storageDir -ChildPath 'data\commands' # Note: Using '\' for Join-Path compatibility
$defaultCommandFile = Join-Path -Path $commandDataDir -ChildPath "pp_commands.csv"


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
$powerpathCommandDataDir = Join-Path -Path $powerpathStorageDir -ChildPath 'data\commands' # Define command data dir path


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
        Set-Variable -Scope Global -Name $VarName -Value $scriptBlock -Force -Option AllScope -ErrorAction Stop
        # Use Write-Verbose for successful load messages
        Write-Verbose "Loaded command variable '$VarName' from '$SourceFile'"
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
# --- Load Commands ---
Write-Verbose "Loading PowerPath Commands from '$powerpathCommandDataDir'..." # Added directory path to message
$commandCsvFiles = Get-ChildItem -Path $powerpathCommandDataDir -Filter "pp_commands*.csv" -File -ErrorAction SilentlyContinue | Sort-Object Name # Added -File parameter

if ($null -eq $commandCsvFiles -or $commandCsvFiles.Count -eq 0) { # Check Count explicitly
    Write-Verbose "No PowerPath command files found matching 'pp_commands*.csv' in '$powerpathCommandDataDir'."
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
                        $commandRow.PSObject.Properties['Path'] -and `
                        -not [string]::IsNullOrWhiteSpace($commandRow.CustomName) -and `
                        -not [string]::IsNullOrWhiteSpace($commandRow.Path)) { # Check columns have content

                        $cmdName = $commandRow.CustomName
                        $cmdContent = $commandRow.Path

                        # Call the new function to set the command variable
                        Set-PowerPathGlobalCommandVariableFromLoader -VarName $cmdName -CommandContent $cmdContent -SourceFile $commandCsvFile.Name

                    } else {
                        # --- FIX START ---
                        # Corrected variable interpolation and removed HTML tags
                        Write-Warning "Skipping row $($rowCount) in '$($commandCsvFile.Name)': Missing or empty 'CustomName' or 'Path' column."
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
# --- End Load Commands ---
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
# Ensure data directory exists if adding command data
if ($Command -eq 'Add' -and $PSCmdlet.ParameterSetName -eq 'AddCommand') {
    # For adding commands, ensure the command data directory exists
    if (-not (Test-Path $commandDataDir)) {
        try {
            Write-Verbose "Creating data directory: $commandDataDir"
            New-Item -Path $commandDataDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Error "Failed create directory '$commandDataDir'. Error: $($_.Exception.Message)"
            exit 1 # Stop if we can't create the needed directory
        }
    }
}

# Update Loader Script (Keep original condition for now - may need changes later)
if ($Command -in 'add', 'add2', 'remove', 'rename', 'help') {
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
        $isReinterpretingPathAsName = $false

        if ($PSCmdlet.ParameterSetName -eq 'AddCommand') {

            $commandVarName = $Name # Already bound via -Name flag
            $commandScriptBlock = $CommandScript # Already bound via -c flag

            # 1. Create In-Session Variable (Existing)
        try {
            Write-Verbose "Attempting to create global variable '$commandVarName' from script block."
            Set-Variable -Name $commandVarName -Value $commandScriptBlock -Scope Global -Force -Option AllScope -ErrorAction Stop
            # Keep confirmation minimal for now, add file info later
            Write-Host "Successfully created global variable '$commandVarName'."

        } catch {
            Write-Error "Failed to create global variable '$commandVarName'. Error: $($_.Exception.Message)"
            # Decide if failure to create variable should prevent saving? Let's 'break' for now.
            break
        }

        # --- Logic for Saving Command to CSV ---
        try {
            # 2. Determine Target Command CSV File
            $targetCommandFile = $null
            $groupNameForMsg = $null # For user message
            if ($PSBoundParameters.ContainsKey('Group')) {
                $groupNameForMsg = $Group # Keep original casing for message
                $targetCommandFile = Join-Path $commandDataDir "pp_commands_$($Group.ToLower()).csv"
            } else {
                $targetCommandFile = $defaultCommandFile # Use default file path defined earlier
            }
            Write-Debug "Target command file: $targetCommandFile"

            # 3. Prepare Command Record for CSV (Using Index, Path, CustomName columns)
            $commandContentString = $commandScriptBlock.ToString()
            $commandRecord = [PSCustomObject]@{
                Index      = 0 # Placeholder - Index isn't managed on simple append yet
                Path       = $commandContentString # Store command content string in 'Path' column
                CustomName = $commandVarName       # Store variable name in 'CustomName' column
            }

            # 4. Check if File Exists and Append/Create
            # Note: Export-Csv handles file creation and headers automatically if -Append is not used first time.
            # To handle headers correctly AND append, we check existence.
            $fileExists = Test-Path $targetCommandFile
            if (-not $fileExists) {
                Write-Verbose "Command file '$targetCommandFile' not found, creating with headers."
                # Ensure directory exists (already done by Step 2 check, but safe)
                if (-not (Test-Path $commandDataDir)) { New-Item -Path $commandDataDir -ItemType Directory -Force | Out-Null }
                # Create file with headers by exporting the first record without -Append
                @($commandRecord) | Export-Csv -Path $targetCommandFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop
            } else {
                # File exists, append the new record
                # TODO: Add duplicate name check? For now, just append.
                Write-Verbose "Appending command '$($commandRecord.CustomName)' to '$targetCommandFile'."
                $commandRecord | Export-Csv -Path $targetCommandFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Append -Force -ErrorAction Stop
            }

            # 5. Output Confirmation Message for Saving
            $groupMsg = if ($groupNameForMsg) { " to group '$groupNameForMsg'" } else { "" }
            # Mask user home dir in output path
            $userHome = ''
            try { $userHome = [Environment]::GetFolderPath('UserProfile') } catch {} # Avoid error if profile path fails
            $maskedFile = $targetCommandFile
            if (-not [string]::IsNullOrEmpty($userHome)) {
               $maskedFile = $targetCommandFile -replace [regex]::Escape($userHome), "~"
            }
            Write-Host "Command '$commandVarName' saved$groupMsg (File: '$maskedFile')."

        } catch {
            Write-Error "Failed to save command '$commandVarName' to file '$targetCommandFile'. Error: $($_.Exception.Message)"
            # Optionally 'break' here if saving fails
        }
        # --- END ADDED SECTION ---
        } elseif ($PSCmdlet.ParameterSetName -eq 'Default' -or $PSCmdlet.ParameterSetName -eq 'AddDefault' -or $PSCmdlet.ParameterSetName -eq 'AddWithName') {

        # --- Check for Path Reinterpretation as Name ---
        if ($PSCmdlet.ParameterSetName -eq 'AddDefault' -and
            $PSBoundParameters.ContainsKey('Path') -and
            $Path -ne $PWD.Path -and
            -not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue) -and
            (Test-IsValidVariableName -Name $Path) ) {

            # *** Reinterpret Path as Name for Current Directory ***
            Write-Debug "Reinterpreting provided argument '$Path' as custom name for current directory (Group: '$Group')."
            $isReinterpretingPathAsName = $true
            $customNameToStore = $Path
            $resolvedPathToAdd = $PWD.Path

            # Optional: Double-check the name validity
            if (-not (Test-IsValidVariableName -Name $customNameToStore)) {
                 Write-Error "Invalid custom name derived from argument: '$customNameToStore'."
                 break
            }

        } else {
            # *** Standard Path and Name Determination ***
            $isReinterpretingPathAsName = $false

            # 1. Determine Custom Name (if AddWithName set was used)
                    Write-Verbose "DEBUG: About to check name. ParameterSet is '$($PSCmdlet.ParameterSetName)'"

            if ($PSCmdlet.ParameterSetName -eq 'AddWithName') {
                # Only try to validate and use $Name if the AddWithName set was matched
                if (-not (Test-IsValidVariableName -Name $Name)) {
                    Write-Error "Invalid custom name provided: '$Name'. Names must start with a letter or underscore..."
                    break # Exit Add command
                }
                $customNameToStore = $Name
                Write-Debug "Using Custom Name '$customNameToStore' from parameter (AddWithName set)."
            } elseif ($PSCmdlet.ParameterSetName -eq 'AddDefault' -or $PSCmdlet.ParameterSetName -eq 'Default') {
                # For AddDefault or Default sets, no positional name is expected
                $customNameToStore = '' # Ensure it's reset or empty
                Write-Debug "No custom name expected for $($PSCmdlet.ParameterSetName) set."
            } else {
                 # Should ideally not be reached due to outer elseif, but for safety:
                 Write-Warning "Unexpected parameter set '$($PSCmdlet.ParameterSetName)' within path name determination."
                 $customNameToStore = ''
            }

            # 2. Resolve Path (using the bound $Path value, which might be default $PWD or user-provided)
            try {
                $resolvedPathToAdd = (Resolve-Path -LiteralPath $Path -ErrorAction Stop).ProviderPath
                # Basic check after resolution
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
                $groupMsg = if ($PSBoundParameters.ContainsKey('Group')) { " to group '$Group'" } else { " to your saved paths" }
                # Adjust description if path was reinterpreted
                $pathDesc = if ($isReinterpretingPathAsName) { 
                    "(Current Directory)" 
                } else { 
                    # Ensure $userHome is valid and not empty before replacing
                    $userHome = [Environment]::GetFolderPath('UserProfile')
                    if (-not [string]::IsNullOrEmpty($userHome)) {
                        $maskedPath = $resolvedPathToAdd -replace [regex]::Escape($userHome), "~"
                    } else {
                        $maskedPath = $resolvedPathToAdd
                    }
                    "'$maskedPath'" 
                }
                $nameMsg = if ($customNameToStore) { " with name '$customNameToStore'" } else { "" }
                $userHome = [Environment]::GetFolderPath('UserProfile')
                $fileMsgBase = if ($PSBoundParameters.ContainsKey('Group')) { $targetDataFile } else { $dataFile }
                $maskedFile = $fileMsgBase -replace [regex]::Escape($userHome), "~"

                Write-Host "Added: $pathDesc$nameMsg$groupMsg (File: '$maskedFile')"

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
                Write-Warning $warningMessage
            }
        } # End Add/Update Logic
    } else {
        Write-Warning "Unrecognized parameter set for 'Add' command: $($PSCmdlet.ParameterSetName)"
    }break
    } # End 'add' case
    'list' {
        if ($ListCommands) {
            # --- Logic for Listing Commands ---
            Write-Host "`n--- Listing Saved Commands ---" -ForegroundColor Cyan
    
            # 1. Determine Target Command File(s) based on -g or -a flags
            $groupToList = $null
            $targetCommandFile = $null
            # Check if the new flag was used
            if ($PSBoundParameters.ContainsKey('CommandGroupFilter')) {
                $groupToList = $CommandGroupFilter.ToLower()
                $targetCommandFile = Join-Path $commandDataDir "pp_commands_$($groupToList).csv"
                Write-Host "Group: $CommandGroupFilter`n" -ForegroundColor Green 
            } else {
                # No command group filter provided, use default
                $targetCommandFile = $defaultCommandFile
                Write-Debug "Listing default command group."
            }
    
            $targetCommandFile = $null
            if ($groupToList) {
                 $targetCommandFile = Join-Path $commandDataDir "pp_commands_$($groupToList).csv"
            } else {
                 $targetCommandFile = $defaultCommandFile
            }
    
             # 2. Read the CSV file
            if (-not (Test-Path $targetCommandFile)) {
                $groupMsg = if ($PSBoundParameters.ContainsKey('CommandGroupName')) { "group '$CommandGroupName'" } else { 'default storage' }
                Write-Host "No commands found in $groupMsg (File '$targetCommandFile' not found)."
                # --- ADD Clear Globals ---
                $global:LastListedPaths = $null
                $global:PowerPathLastListedSourceFile = $null
                $global:LastListSource = $null
                # --- End Add ---
                break # Exit list command
            }

            try {
                # Read raw data (might have incorrect/no Index from file)
                $commandDataRaw = Import-Csv -Path $targetCommandFile -ErrorAction Stop
            } catch {
                Write-Warning "Failed to read command file '$targetCommandFile'. Error: $($_.Exception.Message)"
                # --- ADD Clear Globals ---
                $global:LastListedPaths = $null
                $global:PowerPathLastListedSourceFile = $null
                $global:LastListSource = $null
                # --- End Add ---
                break # Exit list command
            }

            if ($null -eq $commandDataRaw -or $commandDataRaw.Count -eq 0) {
                $groupMsg = if ($PSBoundParameters.ContainsKey('CommandGroupName')) { "group '$CommandGroupName'" } else { 'default storage' }
                Write-Host "No commands found in $groupMsg."
                # --- ADD Clear Globals ---
                $global:LastListedPaths = $null
                $global:PowerPathLastListedSourceFile = $null
                $global:LastListSource = $null
                # --- End Add ---
                break # Exit list command
            }

            # 3. Process data for display AND global storage (Assign correct 1-based index)
            $processedCommandData = [System.Collections.Generic.List[object]]::new()
            $currentIndex = 1
            # Ensure we iterate even if there's only one row ($commandDataRaw might not be an array)
            foreach ($row in @($commandDataRaw)) {
                # Check if expected columns exist on the current row object
                $props = $row.PSObject.Properties.Name
                if (($props -contains 'Path') -and ($props -contains 'CustomName')) {
                    $processedCommandData.Add([PSCustomObject]@{
                        Index      = $currentIndex # Use the sequential 1-based index for display/removal
                        Path       = $row.Path       # Command content string
                        CustomName = $row.CustomName # Variable name
                        # Add other properties if needed by remove/rename? None needed for now.
                    })
                    $currentIndex++
                } else {
                    Write-Warning "Skipping row in '$targetCommandFile' due to missing 'Path' or 'CustomName' column."
                }
            }

            # Store this processed list (with correct indices) globally
            $global:LastListedPaths = $processedCommandData
            $global:LastListSource = 'powerpath_commands' # Use a distinct source name
            $global:PowerPathLastListedSourceFile = $targetCommandFile
            Write-Debug "Stored $($processedCommandData.Count) commands from $targetCommandFile in global:LastListedPaths"


            # 4. Format and Display Commands
            Write-Host " Index  Name                 Command Content"
            Write-Host " -----  -------------------- ----------------------------------"
            # $i = 1 # Counter no longer needed here
            foreach ($commandRow in $processedCommandData) { # MODIFIED: Loop through processed data
                $indexStr = $commandRow.Index.ToString().PadLeft(6) # Use Index property from object
                $nameStr = ($commandRow.CustomName).PadRight(20)
                $contentStr = $commandRow.Path
                # Simple truncation for display if too long
                if ($contentStr.Length -gt 60) { $contentStr = $contentStr.Substring(0, 57) + "..." }

                Write-Host "$indexStr $nameStr $contentStr"
                # $i++ # Counter no longer needed here
            }
            Write-Host "" # Footer Space
    
            # --- End NEW Command Listing Logic ---
    
        } else {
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
}
    'remove' {
        if ($Index -le 0) { Write-Error "Invalid index"; break }
        
        # ---=== PRE-CHECKS ===---
        # 1. Check if the last list operation was actually 'powerpath list'
        $validSources = @('powerpath', 'powerpath_commands') # Define valid sources
        if ($global:LastListSource -notin $validSources) {
            Write-Error "Cannot remove item. Last list source was '$($global:LastListSource)' (expected 'powerpath' or 'powerpath_commands'). Run 'pp list' or 'pp list -lc' first."
            break # Use break for consistency
        }
        # Store whether we're removing a path or command
        $removalType = $global:LastListSource
        Write-Debug "Removal type: $removalType"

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
        
            # --- Determine Variable Name and Remove Associated Global Variable ---
            $varNameToRemove = $null # Initialize
            $removedItemDisplay = "[Name Error]" # Fallback for final message
        
            # Determine name based on removal type
            if ($removalType -eq 'powerpath_commands') {
                $varNameToRemove = $mappingToRemove.CustomName
                $removedItemDisplay = "'$($varNameToRemove)'" # Use CustomName for display
                Write-Debug "Identified command variable name from CustomName: '$varNameToRemove'"
            } elseif ($removalType -eq 'powerpath') {
                # For paths, first try VariableInfo.Name
                if ($mappingToRemove.PSObject.Properties.Name -contains 'VariableInfo' -and $null -ne $mappingToRemove.VariableInfo -and $mappingToRemove.VariableInfo.PSObject.Properties.Name -contains 'Name' -and -not [string]::IsNullOrWhiteSpace($mappingToRemove.VariableInfo.Name)) {
                    $varNameToRemove = $mappingToRemove.VariableInfo.Name
                    $removedItemDisplay = "'$($varNameToRemove)'" # Use Variable Name for display
                    Write-Debug "Identified path variable name from VariableInfo.Name: '$varNameToRemove'"
                }
                # If VariableInfo didn't work, try CustomName as fallback for paths
                elseif (-not [string]::IsNullOrWhiteSpace($mappingToRemove.CustomName)) {
                     $varNameToRemove = $mappingToRemove.CustomName
                     $removedItemDisplay = "'$($varNameToRemove)' (CustomName)" # Indicate it was custom name
                     Write-Warning "Using CustomName as fallback variable name for path Index $Index."
                }
                # If still no name, try deriving from path (last resort)
                 elseif (-not [string]::IsNullOrWhiteSpace($mappingToRemove.Path)) {
                     $derivedVarInfo = Get-PowerPathVariableInfo -Path $mappingToRemove.Path -PathIndex $mappingToRemove.Index -CustomName $null # Call function to derive
                     if ($derivedVarInfo -and -not [string]::IsNullOrWhiteSpace($derivedVarInfo.Name)) {
                          $varNameToRemove = $derivedVarInfo.Name
                          $removedItemDisplay = "'$($mappingToRemove.Path)' (Derived Name: $varNameToRemove)" # Show path and derived name
                          Write-Warning "Could not find VariableInfo.Name or CustomName for path Index $Index. Using derived name '$varNameToRemove'."
                     }
                 }
            }
        
            # Now, only if we successfully determined a name, try to remove the variable
            if (-not [string]::IsNullOrWhiteSpace($varNameToRemove)) {
                if (Test-IsValidVariableName -Name $varNameToRemove) { # Ensure name is valid before using with Get/Remove-Variable
                     $existingVar = Get-Variable -Scope Global -Name $varNameToRemove -ErrorAction SilentlyContinue
                     if ($null -ne $existingVar) {
                         # For paths, maybe retain the original check comparing value? For commands, definitely remove if exists.
                         # Let's simplify: Remove if it exists for both types for now.
                         Write-Debug "Removing global variable '$varNameToRemove'."
                         Remove-Variable -Scope Global -Name $varNameToRemove -Force -ErrorAction SilentlyContinue
                     } else {
                         Write-Debug "Global variable '$varNameToRemove' not found, no need to remove."
                     }
                } else {
                     Write-Warning "Determined variable name '$varNameToRemove' is invalid. Skipping removal."
                }
            } else {
                 Write-Warning "Could not determine a variable name for index $Index to remove."
            }
            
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
            # Determine item type for message
            $itemType = if ($removalType -eq 'powerpath_commands') { 'command' } else { 'path' }
            # Determine group name from file path
            $groupName = $null
            $fileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile)
            if ($fileNameNoExt -match '^pp_(?:list|commands)_(.+)$') { $groupName = $Matches[1] }
            # Construct and write message
            Write-Host "Removed index $Index ($itemType $removedItemDisplay) from $(if ($groupName) { "group '$groupName'" } else { 'default list' })"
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
        $validSources = @('powerpath', 'powerpath_commands') # Define valid sources
        if ($global:LastListSource -notin $validSources) {
            Write-Error "Cannot rename item. Last list source was '$($global:LastListSource)' (expected 'powerpath' or 'powerpath_commands'). Run 'pp list' or 'pp list -lc' first."
            break # Use break for consistency
        }
        # Store whether we're renaming a path or command
        $renameType = $global:LastListSource # Using renameType now
        Write-Debug "Rename type: $renameType"

        # 2. Check if the list and source file info exist 
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0 -or -not $global:PowerPathLastListedSourceFile) { # UPDATED Check
            Write-Error "No valid 'powerpath list' data found. Run 'pp list' again."
            return
        }

        # Get the source file and the list content from globals
        $targetDataFile = $global:PowerPathLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)

        # --- Name Conflict Validation ---
        Write-Debug "Validating new name '$NewName'..."

        # A. Check if $NewName conflicts with any names *already defined* in the target list (excluding the item being renamed)
        $otherMappings = $mappings | Where-Object { $_.Index -ne $Index }
        $conflictingItem = $null

        if ($renameType -eq 'powerpath_commands') {
            # For commands, check against CustomName only
            $conflictingItem = $otherMappings | Where-Object { $_.CustomName -eq $NewName } -ErrorAction SilentlyContinue
            if ($conflictingItem) {
                Write-Error "New name '$NewName' conflicts with existing command CustomName at Index $($conflictingItem.Index)."
                break
            }
            Write-Debug "- Passed conflict check against other command CustomNames."
        } elseif ($renameType -eq 'powerpath') {
            # For paths, check against CustomName AND derived VariableInfo.Name
            # Check CustomName first
            $conflictingItem = $otherMappings | Where-Object { $_.CustomName -eq $NewName } -ErrorAction SilentlyContinue
            if ($conflictingItem) {
                Write-Error "New name '$NewName' conflicts with existing path CustomName at Index $($conflictingItem.Index)."
                break
            }
            # Check derived names
            # Use VariableInfo directly if it exists from the list ($mappings should have it)
            $conflictingDerivedItem = $otherMappings | Where-Object {
                $_.PSObject.Properties.Name -contains 'VariableInfo' -and
                $null -ne $_.VariableInfo -and
                $_.VariableInfo.PSObject.Properties.Name -contains 'Name' -and
                $_.VariableInfo.Name -eq $NewName
            } -ErrorAction SilentlyContinue

            if ($conflictingDerivedItem) {
                # Use .PSObject.Properties to safely access Index even if $conflictingDerivedItem is an array
                $conflictingIndex = ($conflictingDerivedItem | Select-Object -First 1).Index
                Write-Error "New name '$NewName' conflicts with variable name derived from path at Index $conflictingIndex."
                break
            }
            Write-Debug "- Passed conflict check against other path CustomNames and derived names."
        }

        # B. Check if $NewName conflicts with existing Global PS or Env variables
        $globalVarExists = Get-Variable -Scope Global -Name $NewName -ErrorAction SilentlyContinue
        $envVarExists = $null -ne [Environment]::GetEnvironmentVariable($NewName)
        if ($globalVarExists) {
            Write-Warning "New name '$NewName' may conflict with an existing PowerShell Global variable."
            # break # Optional: make this a fatal error
        }
        if ($envVarExists) {
            Write-Warning "New name '$NewName' may conflict with an existing Environment variable."
            # break # Optional: make this a fatal error
        }
        Write-Debug "- Passed conflict check against global/environment variables."

        # Check Index is valid AFTER checking names
        if ($Index -gt $mappings.Count) { Write-Error "Index out of range (List contains $($mappings.Count) items)."; break }
        Write-Debug "- Index $Index is within range."
        # --- End Name Conflict Validation ---

        try {
            # Check Value Before Removal
            # --- Determine Old Mapping & Handle Old Variable ---
            $oldMapping = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
            if ($null -eq $oldMapping) { Write-Error "Could not find mapping for index $Index."; break }

            $oldVarName = $null
            $oldValue = $oldMapping.Path # Store path OR command content string for later

            # Determine the OLD variable name based on type
            if ($renameType -eq 'powerpath_commands') {
                # For commands, CustomName is the source
                $oldVarName = $oldMapping.CustomName
                Write-Debug "Rename: Identified OLD command variable name from CustomName: '$oldVarName'"
            } elseif ($renameType -eq 'powerpath') {
                # For paths, VariableInfo.Name is the primary source (assume it exists)
                if ($oldMapping.PSObject.Properties.Name -contains 'VariableInfo' -and $null -ne $oldMapping.VariableInfo -and -not [string]::IsNullOrWhiteSpace($oldMapping.VariableInfo.Name)) {
                    $oldVarName = $oldMapping.VariableInfo.Name
                    Write-Debug "Rename: Identified OLD path variable name from VariableInfo.Name: '$oldVarName'"
                }
                # Fallback to CustomName for paths only if VariableInfo failed AND CustomName exists
                elseif (-not [string]::IsNullOrWhiteSpace($oldMapping.CustomName)) {
                    $oldVarName = $oldMapping.CustomName
                    Write-Warning "Rename: Using CustomName '$oldVarName' as fallback OLD variable name for path Index $Index."
                }
            }

            # Remove the old global variable only if we found a valid name
            if (-not [string]::IsNullOrWhiteSpace($oldVarName) -and (Test-IsValidVariableName -Name $oldVarName)) {
                $varToRemove = Get-Variable -Scope Global -Name $oldVarName -ErrorAction SilentlyContinue
                if ($null -ne $varToRemove) {
                    Write-Debug "Removing existing global variable '$oldVarName'."
                    Remove-Variable -Scope Global -Name $oldVarName -Force -ErrorAction SilentlyContinue
                } else { Write-Debug "Old global variable '$oldVarName' not found." }
            } else {
                Write-Warning "Could not determine or validate old variable name ('$oldVarName') for Index $Index. Skipping removal."
                $oldVarName = $null # Ensure null for message fallback if needed later
            }
            # --- End Handle Old Variable ---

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

            # --- Conditional Post-Save Actions ---
if ($renameType -eq 'powerpath') {
    # --- Cache Invalidation --- (Keep original logic)
    $groupNameForInvalidation = if ($targetDataFile -ne $dataFile) { [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_' } else { 'default' }
    if ($global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
        Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to rename operation."
        $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
    }
    # --- End Cache Invalidation ---

    # --- Update Path Variables --- (Keep original loop, use $reindexedMappings)
    Write-Debug "Updating path variables after rename..."
    foreach ($mapping in $reindexedMappings) { # Use $reindexedMappings (which is $updatedData)
        $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
        $mappingObj = [PSCustomObject]@{ Path = $mapping.Path; VariableInfo = $varInfo }
        Set-PowerPathGlobalVariable -Mapping $mappingObj # Creates/updates variables, including the NEW one
    }
    # --- End Update Path Variables ---

    # Update $global:powerpathMappings only if it was the default list being modified
    if ($targetDataFile -eq $dataFile) {
         $global:powerpathMappings = $reindexedMappings
    }

} elseif ($renameType -eq 'powerpath_commands') {
     # --- Create NEW Command Variable ---
     Write-Debug "Setting NEW command variable '$NewName'."
     # $oldValue was stored earlier and holds the command string from the original mapping
     if (-not [string]::IsNullOrWhiteSpace($NewName) -and (Test-IsValidVariableName -Name $NewName)) {
          if (-not [string]::IsNullOrWhiteSpace($oldValue)) { # $oldValue holds command string
              try {
                  $scriptBlock = [ScriptBlock]::Create($oldValue)
                  Set-Variable -Scope Global -Name $NewName -Value $scriptBlock -Force -Option AllScope -ErrorAction Stop
                  Write-Debug "Successfully set new command variable '$NewName'."
              } catch { Write-Warning "Failed to set new command variable '$NewName'. Error: $($_.Exception.Message)"}
          } else { Write-Warning "Cannot set new command variable '$NewName' because original command content was empty."}
     } else { Write-Warning "New name '$NewName' is invalid. Cannot set new variable."}
     # --- End Create NEW Command Variable ---
}
# --- End Conditional Post-Save Actions ---

            # Output success message
            $oldNameForMsg = if($oldVarName){ "'$oldVarName'" } else { "(Name Unknown)" } # Use determined $oldVarName
Write-Host "Renamed $itemType index $Index ($oldNameForMsg) to '$NewName' in $(if ($groupName) { "group '$groupName'" } else { 'default list' })"
# --- End Output Message ---
        } catch {
            Write-Error "Failed to rename entry. Error: $($_.Exception.Message)"
        }
    }
    'help' {
        Show-Help
        exit 0
    }

}