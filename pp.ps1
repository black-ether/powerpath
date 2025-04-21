[CmdletBinding(DefaultParameterSetName = 'Default')]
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
    [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'RunCommand')]
    [Parameter(Mandatory = $false, Position = 0, ParameterSetName = 'Default')]
    [ValidateSet('Add', 'List', 'Remove', 'Rename','Run', 'Help', 'ls', IgnoreCase = $true)]
    [string]$Command,

    # --- Path Parameter ---
    [Parameter(Mandatory = $false, Position = 1, ParameterSetName = 'AddDefault')]
    [Parameter(Mandatory = $true, Position = 1, ParameterSetName = 'AddWithName')]
    [Alias('p')]
    [string]$Path = $PWD.Path,

    [Parameter(Mandatory = $true, Position = 2, ParameterSetName = 'AddWithName')]
    [Parameter(Mandatory = $true, ParameterSetName = 'AddCommand')] 
    [Alias("N")] 
    [string]$Name,

    # --- Group Parameter ---
    [Parameter(Mandatory = $true, ParameterSetName = 'AddCommand')] # Mandatory FOR AddCommand set
    [Alias('c')]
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
    [Alias('lc')]
    [switch]$ListCommands,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
    [Alias('cg')]
    [string]$CommandGroupFilter,

    [Parameter(Mandatory = $false, ParameterSetName = 'List')]
    [ValidateSet(1, 2, 3)]
    [int]$ColorMode,

     # --- GroupName Parameter (for Run command) ---
     [Parameter(Mandatory = $false, ParameterSetName = 'RunCommand')]
     [ValidateNotNullOrEmpty()]
     [Alias('cmd')]
     [string[]]$CmdListName, 

     # --- BreakOnError Switch (for Run command) ---
     [Parameter(Mandatory = $false, ParameterSetName = 'RunCommand')]
     [Alias('b')]
     [switch]$BreakOnError,

     [Parameter(Mandatory = $false, ParameterSetName = 'RunCommand')]
     [Alias('pll')]
     [switch]$Parallel,

     [Parameter(Mandatory = $false, ParameterSetName = 'RunCommand')]
     [Alias('gva')]
     [switch]$GlobalVariableAccess,

    # --- Help Switch Parameter ---
    [Parameter(Mandatory = $true, ParameterSetName = 'HelpSwitch')]
    [Alias('h')]
    [switch]$Help,

    # --- Remaining Arguments ---
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RemainingArgs
)
$helpModuleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Lib\help'
$helpModulePath = Join-Path -Path $helpModuleDir -ChildPath 'PP.Help.psm1'
Import-Module -Name $helpModulePath -Force

# --- 1. Handle Help Switch FIRST ---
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
                 $result.ErrorRecord = $powershellError | Where-Object { $_.Exception -ne $null } | Select-Object -First 1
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


switch ($Command.ToLower()) {
    'add' {
        Write-Debug "DEBUG: Add command detected. Set: $($PSCmdlet.ParameterSetName)"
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
    } 
    'list' {
        Write-Debug "DEBUG: List command detected. Set: $($PSCmdlet.ParameterSetName)"
        if ($ListCommands) {


        # This block determines WHICH files to process and puts them in $filesToProcess

        [System.Collections.Generic.List[System.IO.FileInfo]]$filesToProcess = @() # Use a list to hold FileInfo objects

        if ($PSBoundParameters.ContainsKey('CommandGroupFilter')) {
            # --- Handle -cg parameter: Find the SPECIFIC group file ---
            $groupToList = $CommandGroupFilter.ToLower()
            $specificFile = Join-Path $commandDataDir "pp_commands_$($groupToList).csv"
            Write-Host "Processing Group: $CommandGroupFilter" -ForegroundColor Green
            # Try to get the specific file object
            try {
                 $fileInfo = Get-Item -Path $specificFile -ErrorAction Stop
                 if ($fileInfo -is [System.IO.FileInfo]) {
                     $filesToProcess.Add($fileInfo) # Add the SINGLE file object
                     Write-Debug "Targeting specific file: $($fileInfo.FullName)"
                 }
            } catch {
                 # Handle case where the specific group file doesn't exist
                 Write-Host "Command file for group '$CommandGroupFilter' not found or inaccessible: '$specificFile'" -ForegroundColor Yellow
                 $global:LastListedPaths = $null
                 $global:PowerPathLastListedSourceFile = $null
                 $global:LastListSource = $null
                 break # Exit list command
            }
        } else {
            # --- Handle NO -cg parameter: Find ALL *.csv files ---
            Write-Debug "Listing commands from all files in '$commandDataDir'."
            $foundFiles = @(Get-ChildItem -Path $commandDataDir -Filter *.csv -File -ErrorAction SilentlyContinue)
            if ($null -eq $foundFiles -or $foundFiles.Count -eq 0) {
                # Handle case where NO *.csv files are found at all
                 Write-Host "No command files (*.csv) found in '$commandDataDir'." -ForegroundColor Yellow
                 $global:LastListedPaths = $null
                 $global:PowerPathLastListedSourceFile = $null
                 $global:LastListSource = $null
                 break # Exit list command
            }
            if ($null -ne $foundFiles) { # Check if $foundFiles is not null
                foreach ($item in $foundFiles) {
                    if ($item -is [System.IO.FileInfo]) {
                        # Only add items that are actually FileInfo objects
                        $filesToProcess.Add($item)
                    } else {
                        # Optionally log if Get-ChildItem returned something unexpected
                        Write-Warning "Get-ChildItem potentially returned a non-FileInfo object: $($item.GetType().FullName). Skipping item."
                    }
                }
            }
            Write-Debug "Found $($filesToProcess.Count) potential command files."
        }
           
            # --- main command processing logic ---
        # 3. Process data for display AND global storage
        $processedCommandData = [System.Collections.Generic.List[object]]::new()
        $currentIndex = 1
        $processedFilePaths = [System.Collections.Generic.List[string]]::new() # Keep track of successfully processed files

        # Loop through all the files identified earlier (either all CSVs or just the specific group CSV)
        foreach ($fileInfo in $filesToProcess) {
            $currentFilePath = $fileInfo.FullName
            Write-Debug "Attempting to process file: $currentFilePath"

            # Skip empty files before trying to import to avoid errors
            if ($fileInfo.Length -eq 0) {
                Write-Debug "Skipping empty file: $currentFilePath"
                continue # Go to the next file in $filesToProcess
            }

            $commandDataRaw = $null # Reset for each file
            try {
                # Read the CSV content
                # Use -ErrorAction Stop to catch parsing errors in the Catch block
                $commandDataRaw = Import-Csv -Path $currentFilePath -ErrorAction Stop

                # Check if import resulted in null/empty (e.g., only headers)
                if ($null -eq $commandDataRaw) {
                    Write-Debug "Skipping file with no data rows: $currentFilePath"
                    continue # Go to the next file
                }

                # If we successfully imported data, add this file's path to our list of processed files
                $processedFilePaths.Add($currentFilePath)

            } catch {
                # Catch errors during Import-Csv (e.g., file not found, access denied, malformed CSV)
                Write-Warning "Failed to read or parse CSV file '$currentFilePath'. Error: $($_.Exception.Message)"
                continue # Skip this file and proceed to the next
            }

            # Ensure iteration works correctly even if CSV has only one data row
            foreach ($row in @($commandDataRaw)) {
                # Validate that required columns exist AND contain non-whitespace data
                $props = $row.PSObject.Properties.Name
                if (($props -contains 'Path') -and ($props -contains 'CustomName') `
                    -and (-not [string]::IsNullOrWhiteSpace($row.Path)) `
                    -and (-not [string]::IsNullOrWhiteSpace($row.CustomName))) {

                    # Create the command object, add the sequential index and the SourceFile
                    $processedCommandData.Add([PSCustomObject]@{
                        Index      = $currentIndex           # Use the sequential 1-based index across all files
                        Path       = $row.Path.Trim()        # Command content string (Trim potential whitespace)
                        CustomName = $row.CustomName.Trim()   # Variable name (Trim potential whitespace)
                        SourceFile = $currentFilePath       # <<-- ADDED SourceFile Property
                    })
                    $currentIndex++ # Increment index ONLY when a valid command is added
                } else {
                    # Report skipped rows due to missing/empty required data
                    $missing = @()
                    if (-not ($props -contains 'Path') -or [string]::IsNullOrWhiteSpace($row.Path)) { $missing += "'Path'" }
                    if (-not ($props -contains 'CustomName') -or [string]::IsNullOrWhiteSpace($row.CustomName)) { $missing += "'CustomName'" }
                    Write-Warning "Skipping row in '$currentFilePath' due to missing or empty required column(s): $($missing -join ', ')."
                }
            }
        } # End foreach ($fileInfo in $filesToProcess)

        # --- Check if *any* valid commands were found across all processed files ---
        if ($processedCommandData.Count -eq 0) {
            # Construct a message indicating the scope (specific group or all files)
            $scopeMsg = if ($PSBoundParameters.ContainsKey('CommandGroupFilter')) { "group '$CommandGroupFilter'" } else { 'any *.csv command file' }
            Write-Host "No valid commands found in $scopeMsg within '$commandDataDir'." -ForegroundColor Yellow
            # Clear globals since nothing was listed
            $global:LastListedPaths = $null
            $global:PowerPathLastListedSourceFile = $null
            $global:LastListSource = $null
            break # Exit list command
        }

        # --- Update Global Variables ---
        # Store the accumulated, indexed list (now including SourceFile)
        $global:LastListedPaths = $processedCommandData
        $global:LastListSource = 'powerpath_commands' # Source name indicates command listing
        # Store all *successfully* processed file paths, joined by a semicolon
        $global:PowerPathLastListedSourceFile = $processedFilePaths -join ';'
        Write-Debug "Stored $($processedCommandData.Count) commands from $($processedFilePaths.Count) file(s) in global:LastListedPaths"
        Write-Debug "Processed source file(s): $($global:PowerPathLastListedSourceFile)"

        # 4. Format and Display Commands
            # --- Command Listing Logic ---
            Write-Host "`n--- Saved Commands ---" -ForegroundColor Cyan
            Write-Host ""
        # Define approximate column widths for formatting
        $indexWidth = 6
        $nameWidth = 20
        $listWidth = 15  # Adjust width for the new List column as needed
        $contentDisplayWidth = 50 # Adjust remaining width for Command Content display

        # Create header strings using calculated padding
        $headerLine1 = "{0} {1} {2} {3}" -f `
            "Index".PadRight($indexWidth), `
            "Name".PadRight($nameWidth), `
            "List".PadRight($listWidth), `
            "Command Content"
        $headerLine2 = "{0} {1} {2} {3}" -f `
            "".PadRight($indexWidth, '-'), `
            "".PadRight($nameWidth, '-'), `
            "".PadRight($listWidth, '-'), `
            "".PadRight($contentDisplayWidth, '-') # Use content display width for dashes

        Write-Host $headerLine1
        Write-Host $headerLine2
        
        # Loop through the processed command data
        foreach ($commandRow in $processedCommandData) {

            # --- Calculate List Name from SourceFile ---
            $listName = '(Error)' # Default value in case SourceFile is missing/invalid
            if ($commandRow.PSObject.Properties.Match('SourceFile').Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($commandRow.SourceFile)) {
                $fileName = [System.IO.Path]::GetFileNameWithoutExtension($commandRow.SourceFile)

                # Check for default file name (handle future rename)
                if ($fileName -eq 'pp_commands' -or $fileName -eq 'MasterCommands') {
                     $listName = 'MasterCommands'
                }
                # Check for grouped file name pattern
                elseif ($fileName -match '^pp_commands_(.+)$') {
                     $listName = $Matches[1] # Use the captured group name
                } else {
                     # Handle unexpected file names, maybe just show the raw filename?
                     $listName = $fileName # Fallback to filename if pattern doesn't match
                     Write-Debug "Could not determine list name from unexpected filename pattern: $fileName"
                }
            }
            # --- End Calculate List Name ---

            # Format existing columns
            $indexStr = $commandRow.Index.ToString().PadLeft($indexWidth)
            $nameStr = $commandRow.CustomName.PadRight($nameWidth)
            $contentStr = $commandRow.Path

            # Format the NEW List column
            $listNameStr = $listName.PadRight($listWidth)

            # Simple truncation for Command Content display
            if ($contentStr.Length -gt $contentDisplayWidth) {
                 $contentStr = $contentStr.Substring(0, $contentDisplayWidth - 2) + "..."
            }

            # Output the row INCLUDING the new $listNameStr
            Write-Host "$indexStr $nameStr $listNameStr $contentStr"
        }
        Write-Host "" # Footer Space
        # --- end main command processing logic ---

    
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
        Write-Debug "DEBUG: Remove command detected. Set: $($PSCmdlet.ParameterSetName)"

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
        # $targetDataFile = $global:PowerPathLastListedSourceFile
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)
        
        # Check Index validity against the retrieved list
        if ($Index -gt $mappings.Count) { Write-Error "Index $Index out of range. List contains $($mappings.Count) items."; break } # Improved message

        # Find the specific item to remove from the list based on Index
        $mappingToRemove = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        if ($null -eq $mappingToRemove) { Write-Error "Could not find item for index $Index in the last listed results."; break } # Improved message, Safety check

        # ---=== Determine the Correct Target Data File ===---
        # Initialize variable to hold the single target file path
        $targetDataFile = $null

        if ($removalType -eq 'powerpath_commands') {
            # --- Handling Command Removal ---
            # Check if the mapping object has the SourceFile property we added earlier
            if ($mappingToRemove.PSObject.Properties.Name -contains 'SourceFile' -and (-not [string]::IsNullOrWhiteSpace($mappingToRemove.SourceFile))) {
                 # Get the specific file path from the mapping object
                 $targetDataFile = $mappingToRemove.SourceFile
                 Write-Debug "Targeting specific command file based on SourceFile property: $targetDataFile"

                 # Extra Check: Ensure the determined file actually exists before proceeding
                 if (-not (Test-Path $targetDataFile -PathType Leaf)) {
                     Write-Error "The source file '$targetDataFile' for index $Index no longer exists or is not a file. Cannot remove command."
                     break
                 }
            } else {
                 # This should not happen if 'pp ls -lc' ran correctly, but added as a safeguard
                 Write-Error "Could not determine the source file for command index $Index. The 'SourceFile' property is missing or empty in the last list results. Please run 'pp ls -lc' again."
                 break
            }
        } elseif ($removalType -eq 'powerpath') {
             # --- Handling Path Removal (Original Logic) ---
             # Use the single path stored in the global (as set by 'pp ls')
             $targetDataFile = $global:PowerPathLastListedSourceFile
             Write-Debug "Targeting path list file: $targetDataFile"

             # Extra Check: Ensure the path list file exists
             if (-not (Test-Path $targetDataFile -PathType Leaf)) {
                  Write-Error "The source path list file '$targetDataFile' could not be found or is not a file. Cannot remove path."
                  break
             }
        } else {
             # This case should be caught by the initial $validSources check, but included for robustness
             Write-Error "Internal error: Unknown removal type '$removalType'."
             break
        }
        # ---=== End Target Data File Determination ===---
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
            $pathToRemove = $mappingToRemove.Path
            $nameToRemove = $mappingToRemove.CustomName
            Write-Debug "Details identified for removal: Path='$pathToRemove', CustomName='$nameToRemove' from File='$targetDataFile'"
    
            # --- Read, Filter, Re-index (if needed), and Save the specific Target File Conditionally ---
            try {
                # Read the current content ONLY from the specific target file
                $targetFileContent = @() # Default to empty array
                if (Test-Path $targetDataFile -PathType Leaf) {
                    try {
                        $importedData = Import-Csv -Path $targetDataFile -ErrorAction Stop
                        if ($null -ne $importedData) { $targetFileContent = @($importedData) }
                    } catch {
                        Write-Error "Remove: Failed to read or parse target file '$targetDataFile'. Error: $($_.Exception.Message)"
                        break # Exit if file cannot be read/parsed
                    }
                } else {
                    Write-Warning "Remove: Target file '$targetDataFile' not found or is not a file. Assuming empty."
                    # If file doesn't exist, content remains empty, save logic below will effectively clear/create empty.
                }

                # Filter the content read *FROM THE FILE*, excluding the row where Path AND CustomName match
                $contentToSave = $targetFileContent | Where-Object { -not ($_.Path -eq $pathToRemove -and $_.CustomName -eq $nameToRemove) }

                # --- Now, prepare and save based on type ---

                # Local variable for re-indexed data, needed ONLY if saving paths AND updating path vars/map later
                $reindexedContentToSave = $null

                # Prepare content for Set-Content based on type
                $csvContent = [System.Collections.Generic.List[string]]::new()

                if ($removalType -eq 'powerpath') {
                    # --- Re-index and Format for PATH file (Index, Path, CustomName) ---
                    $reindexedContentToSave = [System.Collections.Generic.List[object]]::new()
                    $currentIndex = 1
                    foreach ($item in $contentToSave) { # Use $contentToSave (filtered items)
                        $props = @{ Index = $currentIndex; Path = $item.Path; CustomName = $item.CustomName }
                        $reindexedContentToSave.Add([PSCustomObject]$props)
                        $currentIndex++
                    }
                    Write-Debug "Remove: Saving $($reindexedContentToSave.Count) re-indexed path items back to $targetDataFile."

                    $csvContent.Add('"Index","Path","CustomName"') # Header includes Index
                    $reindexedContentToSave | ForEach-Object {
                        $escapedPath = if ($null -ne $_.Path) { $_.Path -replace '"','""' } else { '' }
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}","{2}"' -f $_.Index, $escapedPath, $escapedName)) # Format includes Index
                    }

                } elseif ($removalType -eq 'powerpath_commands') {
                    # --- Format for COMMAND file (Path, CustomName) ---
                    Write-Debug "Remove: Saving $($contentToSave.Count) command items back to $targetDataFile."
                    $csvContent.Add('"Path","CustomName"') # Header is only Path, CustomName
                    # Use $contentToSave directly, selecting only needed properties
                    $contentToSave | Select-Object -Property Path, CustomName | ForEach-Object {
                        $escapedPath = if ($null -ne $_.Path) { $_.Path -replace '"','""' } else { '' }
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}"' -f $escapedPath, $escapedName)) # Format excludes Index
                    }
                    # NOTE: $reindexedContentToSave remains $null in this branch

                } else {
                    Write-Error "Remove: Cannot determine save format for unknown type '$removalType'."
                    break # Exit if type is somehow invalid
                }

                # Write the content array to the file, overwriting completely
                if ($csvContent.Count -gt 0) { # Check if there's anything to write (at least a header)
                    $csvContent | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                } else {
                    # Handle case where list might be empty AND type was unknown? Should have header.
                    Write-Warning "No CSV content generated for $targetDataFile. Ensuring file is empty."
                    Clear-Content -Path $targetDataFile -ErrorAction SilentlyContinue
                }
                # --- End Re-index and Conditional Save ---

            # This catch handles errors from the file read/filter/reindex/save process
            } catch {
                Write-Error "Remove: Failed during file processing or saving for '$targetDataFile'. Error: $($_.Exception.Message)"
                break
            }
            # --- END OF REPLACEMENT BLOCK ---


              # --- Post-Save Actions (Cache Invalidation, Variable Updates) ---
            if ($removalType -eq 'powerpath') {
                # --- Cache Invalidation --- (Assuming $dataFile is defined)
                if (-not (Test-Path variable:dataFile)) { Write-Warning "Variable 'dataFile' needed for cache invalidation not found." }
                $groupNameForInvalidation = if ($targetDataFile -ne $dataFile) { [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_' } else { 'default' }
                if ($global:PowerPathSizeCache -is [System.Collections.IDictionary] -and $global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
                    Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to remove operation."
                    $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
                }
                # --- End Cache Invalidation ---

                # --- Update Path Variables ---
                # This ensures remaining variables reflect correct indices after removal
                Write-Debug "Updating path variables after remove using re-indexed data..."
                if ($null -ne $reindexedContentToSave) { # Use the list re-indexed during the save step
                    foreach ($mapping in $reindexedContentToSave) { # <-- Use $reindexedContentToSave
                        $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                        $mappingObj = [PSCustomObject]@{ Path = $mapping.Path; VariableInfo = $varInfo }
                        Set-PowerPathGlobalVariable -Mapping $mappingObj # Update/Create variables
                    }
                } else { Write-Warning "Remove: Re-indexed content for variable update was null (This shouldn't happen for paths)." }
                # --- End Update Path Variables ---

                # --- Update Global Map Cache ---
                # Update $global:powerpathMappings only if it was the default list being modified
                if (($null -ne $dataFile) -and ($targetDataFile -eq $dataFile)) {
                    if ($null -ne $reindexedContentToSave){
                        $global:powerpathMappings = $reindexedContentToSave # <-- Use $reindexedContentToSave
                        Write-Debug "Updated global:powerpathMappings for default list."
                    } else { Write-Warning "Remove: Re-indexed content for global map update was null."}
                }
                # --- End Update Global Map Cache ---

            } elseif ($removalType -eq 'powerpath_commands') {
                # No specific post-save actions needed for command removal besides removing the old variable (done earlier)
                Write-Debug "No post-save variable actions required for command removal."
            }
            # --- End Post-Save Actions ---

            $groupName = if ($targetDataFile -ne $dataFile) { 
                [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_','' 
            }
            # Determine item type for message
            $itemType = if ($removalType -eq 'powerpath_commands') { 'command' } else { 'path' }
            # Determine group name from file path
            $groupName = $null
        $fileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile)
        if ($fileNameNoExt -eq 'pp_commands' -or $fileNameNoExt -eq 'pp_list') {
             # This is the default file, no group name
             $groupName = $null
        } elseif ($fileNameNoExt -match '^pp_(?:list|commands)_(.+)$') {
             # File has a group suffix
             $groupName = $Matches[1]
        } # Else: Could be an unexpected filename, groupName remains null

        # Construct the group part of the message
        $groupMsg = if ($null -ne $groupName) { "group '$groupName'" } else { 'default list' }

        # Construct and write message (using $groupMsg)
        Write-Host "Removed index $Index ($itemType $removedItemDisplay) from $groupMsg"
        } catch {
            Write-Error "Failed to remove path. Error: $($_.Exception.Message)"
        }
    }
    'rename' {
        Write-Debug "DEBUG: Rename command detected. Set: $($PSCmdlet.ParameterSetName)"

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

            # ---=== Determine the Correct Target Data File ===---
            # Initialize variable to hold the single target file path
            $targetDataFile = $null

            if ($renameType -eq 'powerpath_commands') {
                # --- Handling Command Rename ---
                if ($oldMapping.PSObject.Properties.Name -contains 'SourceFile' -and (-not [string]::IsNullOrWhiteSpace($oldMapping.SourceFile))) {
                    $targetDataFile = $oldMapping.SourceFile
                    Write-Debug "Rename: Targeting specific command file based on SourceFile property: $targetDataFile"
                    if (-not (Test-Path $targetDataFile -PathType Leaf)) {
                        Write-Error "Rename: The source file '$targetDataFile' for index $Index no longer exists or is not a file. Cannot rename command."
                        break
                    }
                } else {
                    Write-Error "Rename: Could not determine the source file for command index $Index. The 'SourceFile' property is missing or empty. Please run 'pp ls -lc' again."
                    break
                }
            } elseif ($renameType -eq 'powerpath') {
                # --- Handling Path Rename (Original Logic) ---
                $targetDataFile = $global:PowerPathLastListedSourceFile # Use the global variable which should hold the single path list file
                Write-Debug "Rename: Targeting path list file: $targetDataFile"
                if (-not (Test-Path $targetDataFile -PathType Leaf)) {
                    Write-Error "Rename: The source path list file '$targetDataFile' could not be found or is not a file. Cannot rename path."
                    break
                }
            } else {
                Write-Error "Rename: Internal error: Unknown rename type '$renameType'."
                break
            }
            # ---=== End Target Data File Determination ===---

            $oldVarName = $null
            $oldValue = $oldMapping.Path # Store path OR command content string for later

            # Determine the OLD variable name based on type
            if ($renameType -eq 'powerpath_commands') {
                # For commands, CustomName is the source
                $oldVarName = $oldMapping.CustomName
                Write-Debug "Rename: Identified OLD command variable name from CustomName: '$oldVarName'"
            } elseif ($renameType -eq 'powerpath') {
                # For paths, VariableInfo.Name is the primary source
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

            $pathToMatch = $oldMapping.Path.Trim()
            $customNameToMatch = $oldMapping.CustomName.Trim()
            Write-Debug "Rename: Attempting to find row in '$targetDataFile' with Path='$pathToMatch' and CustomName='$customNameToMatch' to update CustomName to '$NewName'."

        # --- Read, Modify Row, and Save the specific Target File ---

            try {
                # Read the specific target file content
                $targetFileContent = @() # Default to empty array
                if (Test-Path $targetDataFile -PathType Leaf) {
                    try {
                        $importedData = Import-Csv -Path $targetDataFile -ErrorAction Stop
                        if ($null -ne $importedData) { $targetFileContent = @($importedData) }
                    } catch {
                        Write-Error "Rename: Failed to read/parse target file '$targetDataFile'. Error: $($_.Exception.Message)"
                        break
                    }
                } else {
                    Write-Warning "Rename: Target file '$targetDataFile' not found. Cannot perform rename within file."
                    # Depending on desired behavior, maybe break or allow variable rename only? Let's break for safety.
                    break
                }
            
                # Iterate through the file content and create the updated list
                $updatedFileContent = [System.Collections.Generic.List[object]]::new()
                $updatePerformed = $false
                foreach ($row in $targetFileContent) {
                    # Check if the current row is the one we need to rename
                    # Apply Trim() to the comparison values from the row
                    if ($row.Path.Trim() -eq $pathToMatch -and $row.CustomName.Trim() -eq $customNameToMatch) {
                        # Found the row - add it with the NEW CustomName
                        $updatedFileContent.Add([PSCustomObject]@{
                            Path       = $row.Path # Keep original Path (or Trimmed?) Let's keep original for now.
                            CustomName = $NewName  # Apply the NEW CustomName
                        })
                        $updatePerformed = $true
                        Write-Debug "Rename: Found matching row and updated CustomName in memory."
                    } else {
                        # Not the row to rename - add it unchanged
                        $updatedFileContent.Add($row)
                    }
                }

                # Check if we actually found and updated the intended row in the file
                if (-not $updatePerformed) {
                    # Use the variables in the warning message
                    Write-Warning "Rename: Could not find the exact row (Path='$pathToMatch', CustomName='$customNameToMatch') within '$targetDataFile'. File not modified. Variable rename might still occur."
                    # Decide whether to proceed with variable rename or break. Let's proceed for now.
                }
            
                # Save the potentially modified file content back using Set-Content (Manual CSV)
                # --- Re-index and Save the Target File ---
                $reindexedContentToSave = [System.Collections.Generic.List[object]]::new()
                $currentIndex = 1
                # Sort? Maybe sort by Path for paths, or keep original order for commands? Let's keep original for now.
                foreach ($item in $updatedFileContent) {
                    $props = @{
                        Index       = $currentIndex
                        Path        = $item.Path
                        CustomName  = $item.CustomName
                    }
                    # Add SourceFile if present on original item? Only useful for in-memory stuff AFTER save, not needed IN the file.
                    # if ($item.PSObject.Properties.Name -contains 'SourceFile') { $props.SourceFile = $item.SourceFile }
                    $reindexedContentToSave.Add([PSCustomObject]$props)
                    $currentIndex++
                }

                Write-Debug "Saving $($reindexedContentToSave.Count) items back to $targetDataFile."

                # Prepare content for Set-Content based on type
                $csvContent = [System.Collections.Generic.List[string]]::new()
                if ($renameType -eq 'powerpath') { # Or $removalType for remove command
                    # Save Index, Path, CustomName for path lists
                    $csvContent.Add('"Index","Path","CustomName"')
                    $reindexedContentToSave | ForEach-Object {
                        $escapedPath = $_.Path -replace '"','""'
                        $escapedName = $_.CustomName -replace '"','""'
                        $csvContent.Add(('"{0}","{1}","{2}"' -f $_.Index, $escapedPath, $escapedName))
                    }
                } elseif ($renameType -eq 'powerpath_commands') { # Or $removalType
                    # Save only Path, CustomName for command lists
                    $csvContent.Add('"Path","CustomName"')
                    # No need for $reindexedContentToSave here, can use $contentToSave directly
                    $contentToSave | Select-Object Path, CustomName | ForEach-Object {
                        $escapedPath = $_.Path -replace '"','""'
                        $escapedName = $_.CustomName -replace '"','""'
                        $csvContent.Add(('"{0}","{1}"' -f $escapedPath, $escapedName))
                    }
                } else {
                    Write-Error "Cannot determine save format for unknown type '$renameType'." # Or $removalType
                    # Handle error, maybe break
                }

                # Write the content array to the file, overwriting completely (only if $csvContent was populated)
                if ($csvContent.Count -gt 0) {
                    $csvContent | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                } else {
                    # This case might happen if the filtered list was empty AND it was a command rename?
                    # Ensure file is empty or has just header if needed. Set-Content with just header works.
                    Write-Debug "No content to save for $targetDataFile (or unknown type). Ensure file state is correct."
                    # Maybe explicitly write empty/header here depending on requirements for empty files
                    if ($csvContent.Count -eq 1) { # Only header present
                        $csvContent | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                    } else { # No header, likely means error or empty list - ensure file is empty?
                        Clear-Content -Path $targetDataFile -ErrorAction SilentlyContinue
                    }
                }
                # --- End Re-index and Save ---
            
            } catch {
                 Write-Error "Rename: Failed during file processing or saving for '$targetDataFile'. Error: $($_.Exception.Message)"
                 break
            }
            # --- Conditional Post-Save Actions ---
            # --- Save the Target File Conditionally ---
            # This block saves the $updatedFileContent (which holds the modified list for the specific file)
            try {
                # Local variable for the re-indexed data needed ONLY if saving paths AND updating path vars/map later
                # Declare it here so it's available after this try block if needed
                $reindexedContentToSave = $null

                if ($renameType -eq 'powerpath') {
                    # --- Re-index and Save PATH file (Index, Path, CustomName) using Set-Content ---
                    # Re-index the updated content specifically for path saving & post-actions
                    $reindexedContentToSave = [System.Collections.Generic.List[object]]::new()
                    $currentIndex = 1
                    foreach ($item in $updatedFileContent) { # Use updatedFileContent from the read/modify step
                        $props = @{ Index = $currentIndex; Path = $item.Path; CustomName = $item.CustomName }
                        $reindexedContentToSave.Add([PSCustomObject]$props)
                        $currentIndex++
                    }

                    Write-Debug "Rename: Saving $($reindexedContentToSave.Count) re-indexed path items back to $targetDataFile."
                    $csvContent = [System.Collections.Generic.List[string]]::new()
                    $csvContent.Add('"Index","Path","CustomName"') # Header includes Index
                    $reindexedContentToSave | ForEach-Object {
                        $escapedPath = if ($null -ne $_.Path) { $_.Path -replace '"','""' } else { '' }
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}","{2}"' -f $_.Index, $escapedPath, $escapedName)) # Format includes Index
                    }
                    if ($csvContent.Count -gt 0) { # Should be at least 1 (header) if saving
                        $csvContent | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                    } else {
                         # This case should not be reachable if $updatedFileContent was not empty, as header is added
                         Write-Warning "No path content generated for $targetDataFile. Clearing file."
                         Clear-Content -Path $targetDataFile -ErrorAction SilentlyContinue
                    }

                } elseif ($renameType -eq 'powerpath_commands') {
                    # --- Save COMMAND file (Path, CustomName) using Export-Csv ---
                    # Select only the required columns from the updated, file-specific content
                    $contentToSave = $updatedFileContent | Select-Object -Property Path, CustomName

                    Write-Debug "Rename: Saving $($contentToSave.Count) command items back to $targetDataFile using Export-Csv."
                    # Use Export-Csv, ensuring NoTypeInformation and Force
                    $contentToSave | Export-Csv -Path $targetDataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop
                    # NOTE: $reindexedContentToSave remains $null in this branch

                } else {
                    # This case should be caught earlier, but included for safety
                    Write-Error "Rename: Cannot determine save format for unknown type '$renameType'."
                    break # Exit if type is somehow invalid
                }
            } catch {
                # Catch errors specifically from the Re-indexing, Set-Content or Export-Csv operations
                Write-Error "Rename: Failed during file saving for '$targetDataFile'. Error: $($_.Exception.Message)"
                break # Exit the main try block if saving failed
            }
            # --- End Conditional Save ---

            # --- Conditional Post-Save Actions ---
            # These actions happen AFTER the file has been successfully saved.

            if ($renameType -eq 'powerpath') {
                # $reindexedContentToSave was calculated during the save step for paths

                # --- Cache Invalidation --- (Ensure $dataFile is defined earlier in your script)
                # Example: $dataFile = Join-Path -Path $storageDir -ChildPath "pp_list.csv"
                if (-not (Test-Path variable:dataFile)) { Write-Warning "Variable 'dataFile' needed for cache invalidation not found." }
                $groupNameForInvalidation = if ($targetDataFile -ne $dataFile) { [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_' } else { 'default' }
                # Check if $global:PowerPathSizeCache exists and is a hashtable before using ContainsKey/Remove
                if ($global:PowerPathSizeCache -is [System.Collections.IDictionary] -and $global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
                    Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to rename operation."
                    $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
                }
                # --- End Cache Invalidation ---

                # --- Update Path Variables ---
                Write-Debug "Updating path variables after rename using re-indexed data..."
                if ($null -ne $reindexedContentToSave) { # Ensure the list exists (it should if renameType is powerpath)
                    foreach ($mapping in $reindexedContentToSave) { # <-- Use $reindexedContentToSave
                        # Get variable info (name etc.) based on updated file content
                        # Ensure Get-PowerPathVariableInfo and Set-PowerPathGlobalVariable functions exist
                        $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                        $mappingObj = [PSCustomObject]@{ Path = $mapping.Path; VariableInfo = $varInfo }
                        # Update/Create the actual global variable (e.g., $new12, $test3)
                        Set-PowerPathGlobalVariable -Mapping $mappingObj
                    }
                } else { Write-Warning "Rename: Re-indexed content for variable update was null (This shouldn't happen for paths)." }
                # --- End Update Path Variables ---

                # Update $global:powerpathMappings only if it was the default list being modified
                if (($null -ne $dataFile) -and ($targetDataFile -eq $dataFile)) { # Check $dataFile exists
                    if ($null -ne $reindexedContentToSave){
                         $global:powerpathMappings = $reindexedContentToSave # <-- Use $reindexedContentToSave
                         Write-Debug "Updated global:powerpathMappings for default list."
                    } else { Write-Warning "Rename: Re-indexed content for global map update was null (This shouldn't happen for paths)."}
                }

             } elseif ($renameType -eq 'powerpath_commands') {
                 # --- Create NEW Command Variable ---
                 # This block uses $NewName (parameter) and $oldValue (from $oldMapping.Path)
                 Write-Debug "Setting NEW command variable '$NewName'."
                 if (-not [string]::IsNullOrWhiteSpace($NewName) -and (Test-IsValidVariableName -Name $NewName)) {
                     if (-not [string]::IsNullOrWhiteSpace($oldValue)) {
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

            # --- Final Success Message ---
            # Determine group name from file path
            $groupName = $null
            $fileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile)
            if ($fileNameNoExt -eq 'pp_commands' -or $fileNameNoExt -eq 'pp_list') {
                $groupName = $null # Indicate default list
            } elseif ($fileNameNoExt -match '^pp_(?:list|commands)_(.+)$') {
                $groupName = $Matches[1]
            }
            $groupMsg = if ($null -ne $groupName) { "group '$groupName'" } else { 'default list' }

            # Determine item type for message
            $itemType = if ($renameType -eq 'powerpath_commands') { 'command' } else { 'path' }
            $oldNameForMsg = if($oldVarName){ "'$oldVarName'" } else { "(Name Unknown)" } # $oldVarName determined earlier
            Write-Host "Renamed $itemType index $Index ($oldNameForMsg) to '$NewName' in $groupMsg"
            # --- End Output Message ---
        } catch {
            Write-Error "Rename: An unexpected error occurred: $($_.Exception.Message)"
            break
        }
    }
    'run' {
        # -------------------------------------------------------------
        # Command Object Structure (Blueprint)
        # -------------------------------------------------------------
        # This defines the standard object structure we will use to store
        # the outcome of executing each command.
        #
        # [PSCustomObject]@{
        #     OriginalIndex   = $index # Integer: 1-based index from the original CSV
        #     ListName        = $listName # String: Name of the command list
        #     CommandString   = $commandString # String: The actual command executed
        #     CustomName      = $customName # String: User-defined name or CommandString
        #     RuntimeIndex    = 1 # Integer: Which iteration this is (for future -Repeat feature, defaults to 1)
        #     Status          = 'NotRun' | 'Success' | 'Failure' | 'Skipped' # String: Execution outcome
        #     StartTime       = $null # DateTime: When execution started
        #     EndTime         = $null # DateTime: When execution finished
        #     Duration        = $null # TimeSpan: Total execution time
        #     Output          = $null # String[] or String: Captured StdOut/StdErr
        #     ErrorRecord     = $null # System.Management.Automation.ErrorRecord: Error details if Status='Failure'
        #     ExecutedInParallel = $false # Boolean: Whether it ran via ForEach-Object -Parallel
        # }
        # -------------------------------------------------------------
        $allListNames = @()
        $allCommandsForReport = @{} 
        $failedIndicesByList = @{} 

        # --- Logic to collect and flatten list names ---
        if ($PSBoundParameters.ContainsKey('CmdListName')) {
            foreach ($item in $CmdListName) {
                $allListNames += $item -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
            }
        }
        elseif ($RemainingArgs -and $RemainingArgs.Count -gt 0) {
            # Fallback
            Write-Warning "Using positional argument '$($RemainingArgs[0])' for command list name(s). Consider using the -cmd parameter."
            $allListNames += $RemainingArgs[0] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        }

        # Ensure we have names to process
        if ($allListNames.Count -eq 0) {
            Write-Error "Missing mandatory parameter/argument: List Name(s) for 'run' command. Use -cmd <name1>,<name2> or provide a name positionally."
            return
        }

        # Remove duplicates
        $uniqueListNames = $allListNames | Select-Object -Unique
        Write-Debug "Effective list names to process: $($uniqueListNames -join ', ')"

        # --- Grand Total Initializations ---
        $grandTotalListsProcessed = 0
        $grandTotalCommandsSucceeded = 0
        $grandTotalCommandsFailed = 0
        $grandTotalCommandsSkipped = 0
        $grandTotalExecutionTime = [timespan]::Zero

        # --- TEMPORARY TEST FOR STEP 1: Create and view a sample Result Object ---
        Write-Host "`n--- [TEMPORARY] Testing Result Object Definition ---" -ForegroundColor Yellow
        $sampleResultObject = [PSCustomObject]@{
            OriginalIndex      = 1
            ListName           = 'SampleList'
            CommandString      = 'Get-Process notepad'
            CustomName         = 'Check Notepad Process'
            Status             = 'Success' # Example status
            StartTime          = (Get-Date).AddSeconds(-5) # Example time
            EndTime            = Get-Date # Example time
            Duration           = (Get-Date) - (Get-Date).AddSeconds(-5) # Example duration
            Output             = @("Process 'notepad' found.", "Handles: 123") # Example output
            ErrorRecord        = $null # Example: no error
            ExecutedInParallel = $false # Example
        }
        $sampleResultObject | Format-List
        Write-Host "--- [TEMPORARY] End of Test ---`n" -ForegroundColor Yellow
        # Read-Host "Press Enter to continue script execution..." # Optional: Pause script here during testing
        # --- END OF TEMPORARY TEST CODE --- REMOVE THIS BLOCK BEFORE STEP 2 ---

        foreach ($listName in $uniqueListNames) {
            Write-Host "--- Processing command list: '$listName' ---" -ForegroundColor Cyan

            $commandsCsvFileName = "pp_commands_$($listName).csv"
            $commandsFolder = Join-Path -Path $PSScriptRoot -ChildPath "data" | Join-Path -ChildPath "commands" #
            $commandsCsvPath = Join-Path -Path $commandsFolder -ChildPath $commandsCsvFileName


            if (-not (Test-Path -Path $commandsCsvPath -PathType Leaf)) {
                Write-Error "Command list file not found: '$commandsCsvPath'. Skipping list '$listName'."
                $grandTotalListsProcessed++
                $allCommandsForReport[$listName] = @() 
                $failedIndicesByList[$listName] = [System.Collections.Generic.List[int]]::new() 
                continue
            }

            Write-Debug "Run command detected. List: '$listName', BreakOnError: $BreakOnError, Parallel: $Parallel"

            # Initialize counters for this list
            $listSucceededCount = 0
            $listFailedCount = 0
            $listTotalCommands = 0
            $listSkippedCount = 0
            $sync = $null
            $currentListCommandsForReport = @() 
            $currentListFailedIndices = [System.Collections.Generic.List[int]]::new()

            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

            try {
                # --- Step 1: Import CSV ---
                $rawCommandsFromCsv = Import-Csv -LiteralPath $commandsCsvPath -ErrorAction Stop
                $originalCommandCount = $rawCommandsFromCsv.Count

                # --- Step 1a: Capture all original paths for reporting ---
                $currentListCommandsForReport = $rawCommandsFromCsv | Select-Object -ExpandProperty Path
                $allCommandsForReport[$listName] = $currentListCommandsForReport

                # --- Step 2: Filter out empty/whitespace commands ---
                $commandsToRun = $rawCommandsFromCsv | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Path) }
                $listTotalCommands = $commandsToRun.Count

                # --- Step 3: Calculate and report skipped/remaining counts ---
                $listSkippedCount = $originalCommandCount - $listTotalCommands
                if ($listSkippedCount -gt 0) {
                    Write-Warning "Skipped $listSkippedCount empty/whitespace command entries in list '$listName'."
                }
                # Issue warning if no valid commands are left, but DO NOT use an else block
                if ($listTotalCommands -eq 0) {
                    Write-Warning "No valid commands to execute in list '$listName'."
                }
                $globalVars = @()

                # Variable Capture
                if ($GlobalVariableAccess) {
                    $globalVars = Get-Variable -Scope Global | Where-Object {
                        $_.Options -notmatch 'Constant|ReadOnly' -and
                        $_.Name -notmatch '^(psculture|psuisulture|psversiontable|error|host|pid|home|_|args|this)$'
                    }
                    Write-Debug "Captured $($globalVars.Count) global variables for GVA"
                    if ($globalVars.Count -gt 100) {
                        Write-Warning "Cloning $($globalVars.Count) variables may impact performance"
                    }
                }

                if ($Parallel) {
                    ##### --- Parallel Execution Logic ---#####
                    $sync = [Hashtable]::Synchronized(@{
                        Break = $false
                        Errors = [System.Collections.Concurrent.ConcurrentBag[object]]::new()
                        SuccessCount = 0
                        FailedCount = 0
                    })

                    # Create context object BEFORE parallel execution
                    $parallelContext = [PSCustomObject]@{
                        GlobalVariableAccess = $GlobalVariableAccess
                        BreakOnError = $BreakOnError
                        Sync = $sync
                        GlobalVars = if ($GlobalVariableAccess) {
                            # Re-capture inside the parallel block's setup phase might be more reliable
                            Get-Variable -Scope Global | Where-Object { $_.Options -notmatch 'Constant|ReadOnly' -and $_.Name -notmatch '^(psculture|psuisulture|psversiontable|error|host|pid|home|_|args|this)$' }
                        } else { $null }
                    }
                    Write-Debug "Starting parallel execution for list '$listName' with $listTotalCommands commands"

                    # Add index to command objects before starting parallel execution
                    Remove-Variable script:i -ErrorAction SilentlyContinue
                    $script:i = 0; $commandsToRunWithIndex = $commandsToRun | Select-Object *, @{Name='OriginalIndex'; Expression={$script:i++; $script:i}}

                    $commandsToRunWithIndex | ForEach-Object -Parallel {
                        $threadContext = $using:parallelContext
                        $localListName = $using:listName
                        $commandIndex = $_.OriginalIndex

                        # --- GVA Injection ---
                        if ($threadContext.GlobalVariableAccess) {
                            if ($null -ne $threadContext.GlobalVars) {
                                Write-Debug "Injecting $($threadContext.GlobalVars.Count) variables into parallel thread for list '$localListName'"
                                $threadContext.GlobalVars | ForEach-Object {
                                    try {
                                        Set-Variable -Name $_.Name -Value $_.Value -Scope Global -Force -ErrorAction Stop
                                    } catch {
                                        Write-Warning "Failed to inject variable '$($_.Name)' into parallel thread. Error: $($_.Exception.Message)"
                                    }
                                }
                            } else {
                                Write-Debug "GVA enabled but no GlobalVars found in context for list '$localListName'"
                            }
                        }

                        # --- Use context variables ---
                        $commandString = $_.Path # 'Path' column holds the command
                        $customName = if (-not [string]::IsNullOrWhiteSpace($_.CustomName)) { $_.CustomName } else { $commandString }

                        if ($threadContext.Sync.Break -and $threadContext.BreakOnError) {
                            Write-Host "#$($commandIndex) [List:'$localListName'] Skipping due to prior break signal: $customName"
                            return
                        }

                        try {
                            $scriptBlock = [ScriptBlock]::Create($commandString)
                            $output = $null
                            $elapsedTime = $null

                            $elapsedTime = Measure-Command {$output = & $scriptBlock 2>&1}

                            $output | ForEach-Object { Write-Output $_ }

                            if (-not $? -or ($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })) {
                                $errorDetail = ($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | Select-Object -First 1).Exception.Message
                                throw "Command failed: $commandString. Detail: $errorDetail"
                            }

                            # Format the elapsed time
                            $timeString = "{0:N3}s" -f $elapsedTime.TotalSeconds
                            Write-Host "#$($commandIndex) [List:'$localListName'] Success: ($timeString) $commandString"
                            $threadContext.Sync.SuccessCount++
                        }
                        catch {
                            # --- Increment Failure Counter (Parallel) ---
                            $threadContext.Sync.FailedCount++
                            $errorMsg = "#$($commandIndex) [List:'$localListName'] Error: $customName`nCommand: $commandString`nDetails: $($_.Exception.Message)"
                            $threadContext.Sync.Errors.Add($errorMsg) # Store index within the error message
                            Write-Host "#$($commandIndex) [List:'$localListName'] Error executing: $customName" # Report error immediately

                            if ($threadContext.BreakOnError) {
                                $threadContext.Sync.Break = $true
                                Write-Host "Critical error detected in list '$localListName'. Signalling stop."
                            }
                        }
                    } -ThrottleLimit 10 

                    # --- Added: Populate failed indices from error messages AFTER parallel run ---
                    if (-not $sync.Errors.IsEmpty) {
                        Write-Host "=== Errors Summary (List: '$listName') ===" -ForegroundColor Yellow
                        foreach ($err in $sync.Errors) {
                            Write-Host "- $err" -ForegroundColor Red
                            # Extract index from error message
                            if ($err -match '^#(\d+)\s') {
                                $failedIndex = [int]$matches[1]
                                if (-not $currentListFailedIndices.Contains($failedIndex)) {
                                    $currentListFailedIndices.Add($failedIndex)
                                }
                            }
                        }
                        Write-Host "==========================================" -ForegroundColor Yellow
                    }

                    # Assign parallel counts to list-level counters for the finally block
                    $listSucceededCount = $sync.SuccessCount
                    $listFailedCount = $sync.FailedCount

                    # --- Added: Mark remaining commands as failed if break occurred ---
                    if ($sync.Break -and $BreakOnError) {
                         Write-Error "Execution terminated early for list '$listName' due to critical error(s) and BreakOnError setting."
                         $startIndexToMarkFailed = $listSucceededCount + $listFailedCount + 1
                         for ($i = $startIndexToMarkFailed; $i -le $listTotalCommands; $i++) {
                              if (-not $currentListFailedIndices.Contains($i)) {
                                   $currentListFailedIndices.Add($i)
                              }
                         }
                    } else {
                         # Avoid double completion message if no errors occured
                         if ($sync.Errors.IsEmpty) {
                             Write-Host "Parallel command execution completed successfully for list '$listName'."
                         } else {
                             Write-Host "Parallel command execution completed with errors for list '$listName'."
                         }
                    }
                 } ##### --- End Parallel Execution Logic ---#####
                else {
                    ##### --- Sequential Execution ---#####
                    Write-Debug "Starting sequential execution for list '$listName' with $listTotalCommands commands"
                    $listHadErrors = $false
                    $breakOccurred = $false # --- Added: Track if break happened
                    $cmdIndex = 0 # Initialize index counter for sequential loop
                    foreach ($cmdInfo in $commandsToRun) {
                        $cmdIndex++ # Increment index (1-based for display)
                        $commandString = $cmdInfo.Path
                        $customName = if (-not [string]::IsNullOrWhiteSpace($cmdInfo.CustomName)) { $cmdInfo.CustomName } else { $commandString }
                    
                        if (-not [string]::IsNullOrWhiteSpace($commandString)) {
                            try {
                                $scriptBlock = [ScriptBlock]::Create($commandString)
                                $output = $null
                                $elapsedTime = $null
    
                                $elapsedTime = Measure-Command {$output = & $scriptBlock 2>&1}
    
                                # Output all results including errors
                                $output | ForEach-Object { Write-Output $_ }
                                $hasError = -not $? -or ($output | Where-Object {
                                    $_ -is [System.Management.Automation.ErrorRecord]
                                })
                                if ($hasError) {
                                    $errorDetail = ($output | Where-Object {
                                        $_ -is [System.Management.Automation.ErrorRecord]
                                    } | Select-Object -First 1).Exception.Message
                                    throw "Command failed: $commandString. Detail: $errorDetail"
                                }
    
                                # Format the elapsed time
                                $timeString = "{0:N3}s" -f $elapsedTime.TotalSeconds
                                # --- Modified Success Log ---
                                Write-Host "#$($cmdIndex) [List:'$listName'] Success: ($timeString) $commandString"
                                # --- Increment Success Counter (Sequential) ---
                                $listSucceededCount++
    
                            } #Success log
                            catch {
                                # --- Increment Failure Counter (Sequential) ---
                                $listFailedCount++
                                $listHadErrors = $true
                                # --- Added: Add index to failed list ---
                                $currentListFailedIndices.Add($cmdIndex) 
                                # --- Modified Error Log ---
                                $errorMsg = "#$($cmdIndex) [List:'$listName'] Error executing: $customName`nCommand: $commandString`nDetails: $($_.Exception.Message)"
                                Write-Host $errorMsg -ForegroundColor Red
    
                                if ($BreakOnError) {
                                    Write-Error "Execution halted due to error in list '$listName' and -b flag."
                                    $breakOccurred = $true # --- Added: Mark break
                                    break # Exit foreach command loop
                                } else {
                                    Write-Warning "Continuing to next command within list '$listName' despite error."
                                }
                            }
                        } else {
                                Write-Warning "#$($cmdIndex) Skipping empty command string (CustomName: '$customName') in list '$listName'"
                                # --- Added: Track skipped index as failed for simplicity in report (limitation) ---
                                if (-not $currentListFailedIndices.Contains($cmdIndex)) { $currentListFailedIndices.Add($cmdIndex) }
                        }
                    } # End foreach command in list
                    
                    # --- Added: Mark remaining commands as failed if break occurred ---
                    if ($breakOccurred) {
                         $startIndexToMarkFailed = $cmdIndex + 1 # Start from the one after the loop broke
                         for ($i = $startIndexToMarkFailed; $i -le $listTotalCommands; $i++) {
                              if (-not $currentListFailedIndices.Contains($i)) {
                                   $currentListFailedIndices.Add($i)
                              }
                         }
                    }

                    if ($GlobalVariableAccess) {
                        Remove-Variable globalVars -ErrorAction SilentlyContinue
                        [System.GC]::Collect()
                        Write-Debug "GVA cleanup possibly completed after list '$listName' (sequential)"
                    }

                    if (-not ($listHadErrors -and $BreakOnError)) {
                        if ($listHadErrors) {
                            Write-Host "Finished sequential execution for list '$listName' with errors."
                        } else {
                            Write-Host "Finished sequential execution successfully for list '$listName'."
                        }
                    }
                } ##### --- End Sequential Execution ---#####
            }
            catch {
                 Write-Error "Failed to process command list '$listName': $($_.Exception.Message)"
                 # This catch block handles errors like failing to Import-Csv
                 $allCommandsForReport[$listName] = $currentListCommandsForReport # Store whatever was loaded, likely empty/null
                 # --- Added: Store empty failed list for this list ---
                 $failedIndicesByList[$listName] = $currentListFailedIndices # Store the empty list
                 if ($BreakOnError) {
                     Write-Error "Execution halted due to error processing list '$listName' and -b flag."
                     $stopwatch.Stop() 
                     # --- Accumulate totals before exiting ---
                     $grandTotalListsProcessed++
                     $grandTotalExecutionTime += $stopwatch.Elapsed 
                     if ($uniqueListNames.Count -gt 1) {
                         Write-Host "`n--- Grand Summary Report (Execution Halted) ---" -ForegroundColor Yellow
                         Write-Host "Total Command Lists Processed: $grandTotalListsProcessed" -ForegroundColor Yellow
                         $totalTimeString = "{0:N3}s" -f $grandTotalExecutionTime.TotalSeconds
                         Write-Host "Total Execution Time       : $totalTimeString" -ForegroundColor Yellow
                         Write-Host "Total Commands Succeeded   : $grandTotalCommandsSucceeded" -ForegroundColor Yellow
                         Write-Host "Total Commands Failed      : $grandTotalCommandsFailed" -ForegroundColor Yellow
                         if ($grandTotalCommandsSkipped -gt 0) {
                             Write-Host "Total Commands Skipped     : $grandTotalCommandsSkipped" -ForegroundColor Yellow
                         }
                         Write-Host "=====================================================" -ForegroundColor Yellow
                     }
                     # --- Modified: Command Status Report before exiting on error ---
                     Write-Host "`n--- Command Status Report (Execution Halted) ---" -ForegroundColor Magenta
                     foreach ($reportListName in $allCommandsForReport.Keys) {
                         Write-Host "Command List: [$reportListName]" -ForegroundColor Magenta
                         $reportCmdIndex = 0
                         $listFailures = $failedIndicesByList[$reportListName] # Get potentially empty list
                         if ($null -ne $allCommandsForReport[$reportListName]) {
                             foreach ($reportCommand in $allCommandsForReport[$reportListName]) {
                                 $reportCmdIndex++
                                 $statusIndicator = if ($listFailures -contains $reportCmdIndex) { "🔴" } else { "🟢" }
                                 Write-Host "$statusIndicator#$($reportCmdIndex) > $reportCommand"
                             }
                         } else {
                             Write-Host " (No commands loaded for this list due to earlier error)"
                         }
                     }
                     Write-Host "-----------------------------------------------------" -ForegroundColor Magenta
                     return # Exit the 'run' block entirely
                 } else {
                     Write-Warning "Continuing to next list despite error processing '$listName'."
                 }
            }
            finally {
                $stopwatch.Stop() # Stop timer for this list processing
                $totalListExecutionTime = $stopwatch.Elapsed.TotalSeconds # Get seconds for list summary
                $totalListTimeString = "{0:N3}s" -f $totalListExecutionTime

                # --- Modified Final Output for List ---
                Write-Host "---" # Separator line
                # Calculate potentially skipped commands if break occurred
                $executedCommands = $listSucceededCount + $listFailedCount
                $skippedMessage = ""
                # Reset listSkippedCount for calculation
                $listSkippedCount = 0
                # --- Updated condition to check recorded failed indices count vs listFailedCount ---
                $breakSignalled = ($Parallel -and $null -ne $sync -and $sync.Break) -or (!$Parallel -and $breakOccurred)
                if ($breakSignalled -and $BreakOnError) {
                    # Count actual failures tracked vs total commands
                    $actualFailures = $currentListFailedIndices.Count
                    $actualSuccesses = $listTotalCommands - $actualFailures
                    $listSkippedCount = $listTotalCommands - $actualSuccesses - $listFailedCount
                    $listSkippedCount = $listTotalCommands - $executedCommands

                    # Ensure counts align if possible, prioritizing tracked failures
                    if ($currentListFailedIndices.Count -gt $listFailedCount) {
                         $listFailedCount = $currentListFailedIndices.Count
                         $executedCommands = $listSucceededCount + $listFailedCount
                         $listSkippedCount = $listTotalCommands - $executedCommands
                    }
                    if ($listSkippedCount -gt 0) {
                       $skippedMessage = ", $listSkippedCount skipped"
                    } else {
                       $listSkippedCount = 0
                       $skippedMessage = ""
                    }

                }

                Write-Host "Total Execution Time: $totalListTimeString" -ForegroundColor Cyan
                Write-Host "Total Commands : $listSucceededCount succeeded, $listFailedCount failed$skippedMessage" -ForegroundColor Cyan # Use updated counts
                Write-Host "Command list [$listName] processing complete!" -ForegroundColor Cyan
                Write-Host ""

                # --- Accumulate Grand Totals ---
                $grandTotalListsProcessed++
                $grandTotalCommandsSucceeded += $listSucceededCount
                $grandTotalCommandsFailed += $listFailedCount
                $grandTotalCommandsSkipped += $listSkippedCount
                $grandTotalExecutionTime += $stopwatch.Elapsed

                # --- Added: Store the final failed indices list ---
                $failedIndicesByList[$listName] = $currentListFailedIndices
            }
        }# End foreach list

        Write-Host "" # Add a blank line before final summary

        # --- Conditionally Display Grand Summary Report ---
        if ($uniqueListNames.Count -gt 1) {
            Write-Host "==================== FINAL SUMMARY ====================" -ForegroundColor Green
            Write-Host "Total Command Lists Processed: $grandTotalListsProcessed" -ForegroundColor Green
            $grandTotalTimeString = "{0:N3}s" -f $grandTotalExecutionTime.TotalSeconds # Format total time
            Write-Host "Total Execution Time       : $grandTotalTimeString" -ForegroundColor Green
            Write-Host "Total Commands Succeeded   : $grandTotalCommandsSucceeded" -ForegroundColor Green
            Write-Host "Total Commands Failed      : $grandTotalCommandsFailed" -ForegroundColor Green # Uses accumulated (potentially adjusted) counts
            if ($grandTotalCommandsSkipped -gt 0) {
                Write-Host "Total Commands Skipped     : $grandTotalCommandsSkipped" -ForegroundColor Yellow
            }
            # Recalculate attempted based on accumulated totals
            $grandTotalAttempted = $grandTotalCommandsSucceeded + $grandTotalCommandsFailed + $grandTotalCommandsSkipped 
            Write-Host "Total Commands Attempted   : $grandTotalAttempted" -ForegroundColor Green
            Write-Host "=====================================================" -ForegroundColor Green
            Write-Host "" # Add a blank line after final summary
        }

        # --- Modified: Command Status Report Section with Indicators ---
        Write-Host "--- Command Status Report ---" -ForegroundColor Magenta
        foreach ($reportListName in $allCommandsForReport.Keys | Sort-Object) { # Sort keys for consistent order
            Write-Host "Command List: [$reportListName]" -ForegroundColor Magenta
            $reportCmdIndex = 0
            # Safely get the list of failures, default to empty list if key not found
            $listFailures = $failedIndicesByList.Item($reportListName)
            if ($null -eq $listFailures) { $listFailures = @() } 

            if ($null -ne $allCommandsForReport[$reportListName]) { # Check if list commands were loaded
                 if ($allCommandsForReport[$reportListName].Count -eq 0 -and -not (Test-Path (Join-Path (Join-Path $PSScriptRoot "data" "commands") "pp_commands_$($reportListName).csv"))) {
                     Write-Host " (List file not found)"
                 } elseif ($allCommandsForReport[$reportListName].Count -eq 0) {
                     Write-Host " (List was empty)"
                 } else {
                     foreach ($reportCommand in $allCommandsForReport[$reportListName]) {
                         $reportCmdIndex++
                         $statusIndicator = if ($listFailures -contains $reportCmdIndex) { "🔴" } else { "🟢" }
                         Write-Host "$statusIndicator#$($reportCmdIndex) > $reportCommand"
                     }
                 }
            } else {
                 Write-Host " (No commands loaded for this list due to critical processing error)"
            }
        }
        Write-Host "-----------------------------" -ForegroundColor Magenta

    }# End 'run' case

    'help' {
        Show-Help
        exit 0
    }

}