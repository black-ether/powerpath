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

     [Parameter(Mandatory = $false, ParameterSetName = 'RunCommand')]
     [Alias('i')]
     [int]$RunTimeIteration,

    # --- Help Switch Parameter ---
    [Parameter(Mandatory = $true, ParameterSetName = 'HelpSwitch')]
    [Alias('h')]
    [switch]$Help,

    # --- Remaining Arguments ---
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RemainingArgs
)

#region #---Script Initialization and Configuration---# 
. (Join-Path -Path $PSScriptRoot -ChildPath 'pp_globals.ps1')
$script:StopPPRun = $false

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
#endregion #---Script Initialization and Configuration---# 

#region #---Import Modules---# 
$helpModuleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Lib\help'
$helpModulePath = Join-Path -Path $helpModuleDir -ChildPath 'PP.Help.psm1'
$executionModuleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Lib\PowerPath'
$executionModulePath = Join-Path -Path $executionModuleDir -ChildPath 'PP.Execution.psm1'
Import-Module -Name $helpModulePath -Force -ErrorAction Continue
Import-Module -Name $executionModulePath -Force -Scope Global -ErrorAction Stop
#endregion #---Import Modules---#

#region #---Parameter Parsing and Initial Behavior---# 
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
#endregion #---Parameter Parsing and Initial Behavior---#

#region #---Global State Initialization and Directory Setup---#
$global:powerpathMappings = Get-PowerPathMappings
if (-not (Test-Path variable:global:PowerPathSizeCache)) {
    Write-Debug "Initializing GLOBAL PowerPathSizeCache for the first time in this session."
    $global:PowerPathSizeCache = @{}
}
# Ensure data directory exists if adding command data
if ($Command -eq 'Add' -and $PSCmdlet.ParameterSetName -eq 'AddCommand') {
    # For adding commands, ensure the command data directory exists
    if (-not (Test-Path $Global:PowerPath_CommandDataDir)) {
        try {
            Write-Verbose "Creating data directory: $Global:PowerPath_CommandDataDir"
            New-Item -Path $Global:PowerPath_CommandDataDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Error "Failed create directory '$Global:PowerPath_CommandDataDir'. Error: $($_.Exception.Message)"
            exit 1 # Stop if we can't create the needed directory
        }
    }
}

# Update Loader Script (Keep original condition for now - may need changes later)
if (($Command -in 'add', 'remove', 'rename') -and (-not ($env:PP_IS_NESTED_RUN -eq 'true'))) {
    Write-Debug "DEBUG: Calling global:Update-PowerPathLoaderScript (Top Level)"
    Update-PowerPathLoaderScript -StorageDirParam $Global:PowerPath_StorageDir -LoaderScriptPathParam $Global:PowerPath_LoaderScriptPath
}
#endregion #---Global State Initialization and Directory Setup---#

switch ($Command.ToLower()) {
    'add' {
        #region ADD COMMAND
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
                $targetCommandFile = Join-Path $Global:PowerPath_CommandDataDir "pp_commands_$($Group.ToLower()).csv"
            } else {
                $targetCommandFile = $Global:PowerPath_DefaultCommandFile # Use default file path defined earlier
            }
            Write-Debug "Target command file: $targetCommandFile"

            # 3. Prepare Command Record for CSV (Using Index, Path, CustomName columns)
            $commandContentString = $commandScriptBlock.ToString()
            $commandRecord = [PSCustomObject]@{
                Index            = 0
                CommandScript    = $commandContentString
                CustomName       = $commandVarName    # variable name in 'CustomName' column
            }

            # 4. Check if File Exists and Append/Create
            # Note: Export-Csv handles file creation and headers automatically if -Append is not used first time.
            # To handle headers correctly AND append, we check existence.
            $fileExists = Test-Path $targetCommandFile
            if (-not $fileExists) {
                Write-Verbose "Command file '$targetCommandFile' not found, creating with headers."
                # Ensure directory exists (already done by Step 2 check, but safe)
                if (-not (Test-Path $Global:PowerPath_CommandDataDir)) { New-Item -Path $Global:PowerPath_CommandDataDir -ItemType Directory -Force | Out-Null }
                @($commandRecord) | Export-Csv -Path $targetCommandFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop
            } else {
                # File exists, append the new record
                Write-Verbose "Command file '$targetCommandFile' exists. Checking for existing command '$($commandRecord.CustomName)'..."
                $wasOverwrite = $false # Flag to track if we overwrote
                try {
                    # Import existing data
                    $existingData = Import-Csv -Path $targetCommandFile -ErrorAction Stop
            
                    # Find if the CustomName already exists (case-insensitive)
                    $foundIndex = -1
                    for ($i = 0; $i -lt $existingData.Count; $i++) {
                        if ($existingData[$i].CustomName -eq $commandRecord.CustomName) {
                            $foundIndex = $i
                            break
                        }
                    }
            
                    if ($foundIndex -ge 0) {
                        # --- Overwrite existing entry ---
                        Write-Verbose "Found existing command '$($commandRecord.CustomName)' at index $foundIndex. Overwriting."
                        $existingData[$foundIndex].CommandScript = $commandRecord.CommandScript
            
                        # Write the entire modified data back, overwriting the file
                        $existingData | Export-Csv -Path $targetCommandFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop
                        $wasOverwrite = $true
                    } else {
                        # --- Append new entry ---
                        Write-Verbose "Command '$($commandRecord.CustomName)' not found. Appending."
                        $commandRecord | Export-Csv -Path $targetCommandFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Append -Force -ErrorAction Stop
                        $wasOverwrite = $false
                    }
                } catch {
                    # Catch errors during import/export specific to the update/append logic
                    Write-Error "Failed to read or update command file '$targetCommandFile' when checking for duplicates. Error: $($_.Exception.Message)"
                    throw $_
                }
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
            $actionVerb = if ($wasOverwrite) { "Overwritten" } else { "Saved" }
            Write-Host "Command '$commandVarName' $actionVerb$groupMsg (File: '$maskedFile')."
        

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
            $targetDataFile = Join-Path $Global:PowerPath_StorageDir "pp_list_$($Group.ToLower()).csv"
            $mappings = [System.Collections.Generic.List[object]]@(Get-PowerPathMappings -FilePath $targetDataFile)
        } else {
            $targetDataFile = $Global:PowerPath_DataFile
            if ($null -eq $global:powerpathMappings) {
                $global:powerpathMappings = [System.Collections.Generic.List[object]]::new()
            }
            $mappings = [System.Collections.Generic.List[object]]@(Get-PowerPathMappings -FilePath $targetDataFile) # Or use $Global:PowerPath_DataFile, since they are equal here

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
                Set-PowerPathList -reindexedMappings $reindexedMappings -targetDataFile $targetDataFile -Group:$PSBoundParameters.ContainsKey('Group')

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
                $fileMsgBase = if ($PSBoundParameters.ContainsKey('Group')) { $targetDataFile } else { $Global:PowerPath_DataFile }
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

            # Check if a NEW name was provided 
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
                Set-PowerPathList -reindexedMappings $reindexedMappings -targetDataFile $targetDataFile -Group:$PSBoundParameters.ContainsKey('Group')

            } else {
                Write-Warning $warningMessage
            }
        } # End Add/Update Logic
    } else {
        Write-Warning "Unrecognized parameter set for 'Add' command: $($PSCmdlet.ParameterSetName)"
    }break
    #endregion ADD COMMAND
    } 
    'list' {
        #region LIST COMMAND
        Write-Debug "DEBUG: List command detected. Set: $($PSCmdlet.ParameterSetName)"
        if ($ListCommands) {
        # This block determines WHICH files to process and puts them in $filesToProcess
        [System.Collections.Generic.List[System.IO.FileInfo]]$filesToProcess = @() # Use a list to hold FileInfo objects

        if ($PSBoundParameters.ContainsKey('CommandGroupFilter')) {
            # --- Handle -cg parameter: Find the SPECIFIC group file ---
            $groupToList = $CommandGroupFilter.ToLower()
            $specificFile = Join-Path $Global:PowerPath_CommandDataDir "pp_commands_$($groupToList).csv"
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
            Write-Debug "Listing commands from all files in '$Global:PowerPath_CommandDataDir'."
            $foundFiles = @(Get-ChildItem -Path $Global:PowerPath_CommandDataDir -Filter *.csv -File -ErrorAction SilentlyContinue)
            if ($null -eq $foundFiles -or $foundFiles.Count -eq 0) {
                # Handle case where NO *.csv files are found at all
                 Write-Host "No command files (*.csv) found in '$Global:PowerPath_CommandDataDir'." -ForegroundColor Yellow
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
                if (($props -contains 'CommandScript') -and ($props -contains 'CustomName') `
                    -and (-not [string]::IsNullOrWhiteSpace($row.CommandScript)) `
                    -and (-not [string]::IsNullOrWhiteSpace($row.CustomName))) {

                    # Create the command object, add the sequential index and the SourceFile
                    $processedCommandData.Add([PSCustomObject]@{
                        Index      = $currentIndex           # Use the sequential 1-based index across all files
                        CommandScript       = $row.CommandScript.Trim()        # Command content string (Trim potential whitespace)
                        CustomName = $row.CustomName.Trim()   # Variable name (Trim potential whitespace)
                        SourceFile = $currentFilePath       # <<-- ADDED SourceFile Property
                    })
                    $currentIndex++ # Increment index ONLY when a valid command is added
                } else {
                    # Report skipped rows due to missing/empty required data
                    $missing = @()
                    if (-not ($props -contains 'CommandScript') -or [string]::IsNullOrWhiteSpace($row.CommandScript)) { $missing += "'CommandScript'" }
                    if (-not ($props -contains 'CustomName') -or [string]::IsNullOrWhiteSpace($row.CustomName)) { $missing += "'CustomName'" }
                    Write-Warning "Skipping row in '$currentFilePath' due to missing or empty required column(s): $($missing -join ', ')."
                }
            }
        } # End foreach ($fileInfo in $filesToProcess)

        # --- Check if *any* valid commands were found across all processed files ---
        if ($processedCommandData.Count -eq 0) {
            # Construct a message indicating the scope (specific group or all files)
            $scopeMsg = if ($PSBoundParameters.ContainsKey('CommandGroupFilter')) { "group '$CommandGroupFilter'" } else { 'any *.csv command file' }
            Write-Host "No valid commands found in $scopeMsg within '$Global:PowerPath_CommandDataDir'." -ForegroundColor Yellow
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
            $contentStr = $commandRow.CommandScript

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
            Update-MasterList -StorageDirectory $Global:PowerPath_StorageDir
            break
        }

        $targetDataFile = if ($Group) {
            Join-Path $Global:PowerPath_StorageDir "pp_list_$($Group.ToLower()).csv"
        } else {
            $Global:PowerPath_DataFile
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
         #endregion LIST COMMAND
    }
}
    'remove' {
        #region REMOVE COMMAND
        Write-Debug "DEBUG: Remove command detected. Set: $($PSCmdlet.ParameterSetName)"

        if ($Index -le 0) { Write-Error "Invalid index"; break }

        # ---=== PRE-CHECKS ===---
        # 1. Check if the last list operation was actually 'powerpath list' or 'powerpath list -lc'
        $validSources = @('powerpath', 'powerpath_commands') # Define valid sources
        if ($null -eq $global:LastListSource -or $global:LastListSource -notin $validSources) { # Added $null check
            Write-Error "Cannot remove item. Last list source was '$($global:LastListSource)' (expected 'powerpath' or 'powerpath_commands'). Run 'pp list' or 'pp list -lc' first."
            break
        }
        # Store whether we're removing a path or command
        $removalType = $global:LastListSource
        Write-Debug "Removal type: $removalType"

        # 2. Check if the list and source file info exist
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0 -or ($removalType -eq 'powerpath' -and (-not $global:PowerPathLastListedSourceFile))) {
            Write-Error "No valid list data found from the previous 'pp list' command. Run 'pp list' or 'pp list -lc' again."
            break # Changed from return to break for consistency
        }
        # Get the list content from globals
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)

        # Check Index validity against the retrieved list
        if ($Index -gt $mappings.Count) { Write-Error "Index $Index out of range. List contains $($mappings.Count) items."; break }

        # Find the specific item to remove from the list based on Index
        $mappingToRemove = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        if ($null -eq $mappingToRemove) { Write-Error "Could not find item for index $Index in the last listed results."; break }

        # --- Get key details from the mapping to remove ---
        $nameToRemove = $null # Initialize
        if ($mappingToRemove.PSObject.Properties.Name -contains 'CustomName') {
            $nameToRemove = $mappingToRemove.CustomName
        } else {
            # This is unlikely if List commands populate CustomName, but good safeguard
            Write-Error "Remove Error: Mapping object for Index $Index is missing 'CustomName' property."
            break
        }

        $contentToRemove = $null # Will hold path string or scriptblock string
        if ($removalType -eq 'powerpath_commands') {
            # For commands, the 'content' to match is the script block string
            if ($mappingToRemove.PSObject.Properties.Name -contains 'CommandScript') {
                $contentToRemove = $mappingToRemove.CommandScript
            } else {
                Write-Error "Remove Error: Command mapping object for '$nameToRemove' (Index $Index) is missing 'CommandScript' property."
                break
            }
        } else { # Assumes 'powerpath'
            # For paths, the 'content' to match is the file system path string
            if ($mappingToRemove.PSObject.Properties.Name -contains 'Path') {
                $contentToRemove = $mappingToRemove.Path
            } else {
                Write-Error "Remove Error: Path mapping object for '$nameToRemove' (Index $Index) is missing 'Path' property."
                break
            }
        }
        # Initial Debug Log - uses correctly derived values
        Write-Debug "Details identified for removal: Content='$contentToRemove', CustomName='$nameToRemove'"
        # --- End Get key details ---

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
            # Use the single path list file stored in the global (as set by 'pp ls')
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

        # Wrap core logic in Try/Catch for better error handling
        try {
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
                elseif (-not [string]::IsNullOrWhiteSpace($mappingToRemove.Path)) { # CORRECT: Use .Path for paths
                    $derivedVarInfo = Get-PowerPathVariableInfo -Path $mappingToRemove.Path -PathIndex $mappingToRemove.Index -CustomName $null # CORRECT: Use .Path
                    if ($derivedVarInfo -and -not [string]::IsNullOrWhiteSpace($derivedVarInfo.Name)) {
                        $varNameToRemove = $derivedVarInfo.Name
                        $removedItemDisplay = "'$($mappingToRemove.Path)' (Derived Name: $varNameToRemove)" # CORRECT: Use .Path
                        Write-Warning "Could not find VariableInfo.Name or CustomName for path Index $Index. Using derived name '$varNameToRemove'."
                    }
                }
            }

            # Now, only if we successfully determined a name, try to remove the variable
            if (-not [string]::IsNullOrWhiteSpace($varNameToRemove)) {
                $existingVar = Get-Variable -Scope Global -Name $varNameToRemove -ErrorAction SilentlyContinue
                    if ($null -ne $existingVar) {
                        Write-Debug "Removing global variable '$varNameToRemove'."
                        Remove-Variable -Scope Global -Name $varNameToRemove -Force -ErrorAction SilentlyContinue
                    } else {
                        Write-Debug "Global variable '$varNameToRemove' not found, no need to remove."
                    }
            } else {
                Write-Warning "Could not determine a variable name for index $Index to remove."
            }
            # --- End Variable Removal ---

            # --- Read, Filter, Re-index (if needed), and Save the specific Target File Conditionally ---
            try {
                # Read the current content ONLY from the specific target file
                $targetFileContent = @() # Default to empty array
                if (Test-Path $targetDataFile -PathType Leaf) {
                    try {
                        # Use -Delimiter ',' explicitly if needed, though usually auto-detected
                        $importedData = Import-Csv -Path $targetDataFile -ErrorAction Stop
                        if ($null -ne $importedData) { $targetFileContent = @($importedData) }
                    } catch {
                        Write-Error "Remove: Failed to read or parse target file '$targetDataFile'. Error: $($_.Exception.Message)"
                        # Use 'continue' to skip to the next top-level command in the switch, or 'return'/'exit' if fatal
                        break
                    }
                } else {
                    # If file doesn't exist, there's nothing to remove from it. Content remains empty.
                    Write-Warning "Remove: Target file '$targetDataFile' not found or is not a file. Assuming empty."
                }

                # Filter the content read *FROM THE FILE*, excluding the row where content AND CustomName match
                # CORRECTED: Use $contentToRemove variable defined earlier
                $contentToSave = $targetFileContent | Where-Object {
                    $match = $false
                    if ($removalType -eq 'powerpath_commands') {
                        # Compare CommandScript content
                        if ($_.PSObject.Properties.Name -contains 'CommandScript' -and $_.CommandScript -eq $contentToRemove) { $match = $true }
                    } else { # Assumes 'powerpath'
                        # Compare Path content
                        if ($_.PSObject.Properties.Name -contains 'Path' -and $_.Path -eq $contentToRemove) { $match = $true }
                    }
                    # Ensure CustomName also matches before excluding the row
                    -not ($match -and $_.CustomName -eq $nameToRemove)
                }

                # Local variable for re-indexed data, needed ONLY if saving paths AND updating path vars/map later
                $reindexedContentToSave = $null # Reset before conditional population

                # Prepare content for Set-Content based on type
                $csvContent = [System.Collections.Generic.List[string]]::new()

                if ($removalType -eq 'powerpath') {
                    # --- Re-index and Format for PATH file (Index, Path, CustomName) ---
                    $reindexedContentToSave = [System.Collections.Generic.List[object]]::new()
                    $currentIndex = 1
                    # CORRECT: Sort the filtered content ($contentToSave) before re-indexing
                    foreach ($item in ($contentToSave | Sort-Object Path)) {
                        $props = @{ Index = $currentIndex; Path = $item.Path; CustomName = $item.CustomName }
                        $reindexedContentToSave.Add([PSCustomObject]$props)
                        $currentIndex++
                    }
                    Write-Debug "Remove: Saving $($reindexedContentToSave.Count) re-indexed path items back to $targetDataFile."

                    $csvContent.Add('"Index","Path","CustomName"') # Header includes Index
                    $reindexedContentToSave | ForEach-Object {
                        # Handle potential $null values during replacement
                        $escapedPath = if ($null -ne $_.Path) { $_.Path -replace '"','""' } else { '' }
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}","{2}"' -f $_.Index, $escapedPath, $escapedName)) # Format includes Index
                    }

                } elseif ($removalType -eq 'powerpath_commands') {
                    # --- Format for COMMAND file (CommandScript, CustomName) ---
                    Write-Debug "Remove: Saving $($contentToSave.Count) command items back to $targetDataFile."
                    $csvContent.Add('"CommandScript","CustomName"') # CORRECTED Header
                    # Use $contentToSave directly, selecting only needed properties
                    # No re-indexing or sorting typically needed/meaningful for commands by name
                    $contentToSave | Select-Object -Property CommandScript, CustomName | ForEach-Object {
                        # Handle potential $null values during replacement
                        $escapedContent = if ($null -ne $_.CommandScript) { $_.CommandScript -replace '"','""' } else { '' } # Use CommandScript
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}"' -f $escapedContent, $escapedName)) # Format excludes Index
                    }
                    # NOTE: $reindexedContentToSave remains $null in this branch, which is correct

                } else {
                    # This check is redundant due to earlier checks but good practice
                    Write-Error "Remove: Cannot determine save format for unknown type '$removalType'."
                    break
                }

                # Write the content array to the file, overwriting completely
                # Use try/catch for the critical file write operation
                try {
                    # Ensure directory exists before writing (important if file didn't exist)
                    $targetDir = Split-Path -Path $targetDataFile -Parent
                    if (-not (Test-Path -Path $targetDir -PathType Container)) {
                        Write-Debug "Creating directory: $targetDir"
                        New-Item -Path $targetDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
                    }

                    if ($csvContent.Count -gt 0) { # Check if there's anything to write (at least a header)
                        Write-Debug "Writing $($csvContent.Count) lines to $targetDataFile"
                        $csvContent | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                    } else {
                        # This case means the file was empty or only contained the item we removed
                        Write-Warning "Resulting content for $targetDataFile is empty. Ensuring file is empty or has only header."
                        # Write just the header back if it was a known type, otherwise clear
                        if($removalType -eq 'powerpath') {
                            '"Index","Path","CustomName"' | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                        } elseif ($removalType -eq 'powerpath_commands') {
                            '"CommandScript","CustomName"' | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                        } else {
                            Clear-Content -Path $targetDataFile -ErrorAction SilentlyContinue # Fallback, clear unknown
                        }
                    }
                } catch {
                    Write-Error "Remove: Failed to write content to '$targetDataFile'. Error: $($_.Exception.Message)"
                    break # Exit if file cannot be written
                }
                # --- End Re-index and Conditional Save ---

            # This catch handles errors from the file read/filter/reindex/save process
            } catch {
                Write-Error "Remove: Failed during file processing or saving for '$targetDataFile'. Error: $($_.Exception.Message)"
                break # Exit switch case on critical file processing error
            }
            # --- END OF FILE PROCESSING BLOCK ---

            # --- Post-Save Actions (Cache Invalidation, Variable Updates) ---
            if ($removalType -eq 'powerpath') {
                # --- Cache Invalidation --- 
                if ($PSBoundParameters.ContainsKey('Debug') -and (-not (Test-Path variable:Global:PowerPath_DataFile))) { Write-Warning "Variable 'Global:PowerPath_DataFile' needed for cache invalidation not found." }
                if ($null -ne $Global:PowerPath_DataFile) { # Example using script scope
                    $groupNameForInvalidation = if ($targetDataFile -ne $Global:PowerPath_DataFile) { [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_' } else { 'default' }
                    if ($global:PowerPathSizeCache -is [System.Collections.IDictionary] -and $global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
                        Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to remove operation."
                        $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
                    }
                } 

                # --- Update Path Variables ---
                # This ensures remaining variables reflect correct indices after removal
                Write-Debug "Updating path variables after remove using re-indexed data..."
                if ($null -ne $reindexedContentToSave) { # Use the list re-indexed during the save step
                    foreach ($mapping in $reindexedContentToSave) {
                        try { # Add inner try/catch for robustness
                            $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                            $mappingObj = [PSCustomObject]@{ Path = $mapping.Path; VariableInfo = $varInfo }
                            Set-PowerPathGlobalVariable -Mapping $mappingObj # Update/Create variables
                        } catch {
                            Write-Warning "Remove: Failed to update global variable for Index $($mapping.Index) ('$($mapping.CustomName)' / '$($mapping.Path)'). Error: $($_.Exception.Message)"
                        }
                    }
                } else { Write-Warning "Remove: Re-indexed content for variable update was null (This shouldn't happen for paths if items remained)." }

                # --- Update Global Map Cache ---
                # Update $global:powerpathMappings only if it was the default list being modified
                if ($null -ne $Global:PowerPath_DataFile -and ($targetDataFile -eq $Global:PowerPath_DataFile)) { 
                    if ($null -ne $reindexedContentToSave){
                        # Create a new list from the reindexed objects, ensuring VariableInfo is populated
                        $updatedGlobalMappings = [System.Collections.Generic.List[object]]::new()
                        $reindexedContentToSave | ForEach-Object {
                            $varInfo = Get-PowerPathVariableInfo -Path $_.Path -PathIndex $_.Index -CustomName $_.CustomName
                            $updatedGlobalMappings.Add([PSCustomObject]@{ Index=$_.Index; Path=$_.Path; CustomName=$_.CustomName; VariableInfo=$varInfo })
                        }
                        $global:powerpathMappings = $updatedGlobalMappings
                        Write-Debug "Updated global:powerpathMappings for default list."
                    } else { Write-Warning "Remove: Re-indexed content for global map update was null."}
                }
                # --- End Update Global Map Cache ---

            } elseif ($removalType -eq 'powerpath_commands') {
                # No specific post-save actions needed for command removal besides removing the old variable (done earlier)
                Write-Debug "No post-save variable actions required for command removal."
            }
            # --- End Post-Save Actions ---

            # --- Final Success Message ---
            # Determine group name from file path for message
            $groupName = $null
            $fileNameNoExt = [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile)
            if ($fileNameNoExt -eq 'pp_commands' -or $fileNameNoExt -eq 'pp_list') {
                # Default file, no group name needed in message context
                $groupName = $null
            } elseif ($fileNameNoExt -match '^pp_(?:list|commands)_(.+)$') {
                # File has a group suffix
                $groupName = $Matches[1]
            } # Else: Could be an unexpected filename, groupName remains null

            # Construct the group part of the message
            $groupMsg = if ($null -ne $groupName) { "from group '$groupName'" } else { 'from default list' }
            # Determine item type for message (already determined earlier)
            $itemType = if ($removalType -eq 'powerpath_commands') { 'command' } else { 'path' }

            # Construct and write message (using $groupMsg)
            Write-Host "Removed index $Index ($itemType $removedItemDisplay) $groupMsg"
            # --- End Final Success Message ---

        # This is the main Try block's catch
        } catch {
            # General catch for errors during the main removal process (after pre-checks)
            # Specific errors should ideally be caught and handled within sub-blocks
            Write-Error "Failed to remove item at index $Index. Error: $($_.Exception.Message)"
            # Consider logging $PSItem.ScriptStackTrace here if debugging complex issues
        }
        #endregion REMOVE COMMAND
    }
    'rename' {
        #region RENAME COMMAND
        Write-Debug "DEBUG: Rename command detected. Set: $($PSCmdlet.ParameterSetName)"

        # --- Initial Parameter Validation ---
        if ($Index -le 0) { Write-Error "Invalid index '$Index'. Must be positive."; break }
        if (-not (Test-IsValidVariableName -Name $NewName)) { Write-Error "Invalid new variable name '$NewName'. Check naming rules."; break } # Use break for consistency
        if ($NewName -match '^\d+$') { Write-Error "Invalid new name '$NewName'. Cannot be purely numeric."; break }

        # ---=== PRE-CHECKS ===---
        # 1. Check if the last list operation was valid
        $validSources = @('powerpath', 'powerpath_commands')
        if ($null -eq $global:LastListSource -or $global:LastListSource -notin $validSources) {
            Write-Error "Cannot rename item. Last list source was '$($global:LastListSource)' (expected 'powerpath' or 'powerpath_commands'). Run 'pp list' or 'pp list -lc' first."
            break
        }
        $renameType = $global:LastListSource
        Write-Debug "Rename type: $renameType"

        # 2. Check if the list data exists
        if ($null -eq $global:LastListedPaths -or $global:LastListedPaths.Count -eq 0) {
            Write-Error "No valid list data found from the previous 'pp list' command. Run 'pp list' or 'pp list -lc' again."
            break
        }
        # Check required file info exists for paths
        if ($renameType -eq 'powerpath' -and (-not $global:PowerPathLastListedSourceFile)) {
            Write-Error "No source file path found for the last 'pp list' command. Run 'pp list' again."
            break
        }

        # Get the list content from globals
        $mappings = [System.Collections.Generic.List[object]]@($global:LastListedPaths)

        # Check Index validity AFTER getting mappings
        if ($Index -gt $mappings.Count) { Write-Error "Index $Index out of range. List contains $($mappings.Count) items."; break }

        # Find the specific item to rename
        $oldMapping = $mappings | Where-Object { $_.Index -eq $Index } | Select-Object -First 1
        if ($null -eq $oldMapping) { Write-Error "Could not find item for index $Index in the last listed results."; break }

        # --- Name Conflict Validation ---
        Write-Debug "Validating new name '$NewName'..."
        $otherMappings = $mappings | Where-Object { $_.Index -ne $Index }
        $conflictingItem = $null

        if ($renameType -eq 'powerpath_commands') {
            # For commands, check against CustomName only
            $conflictingItem = $otherMappings | Where-Object { $_.PSObject.Properties.Name -contains 'CustomName' -and $_.CustomName -eq $NewName } -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($conflictingItem) {
                Write-Error "New name '$NewName' conflicts with existing command CustomName at Index $($conflictingItem.Index)."
                break
            }
            Write-Debug "- Passed conflict check against other command CustomNames."
        } elseif ($renameType -eq 'powerpath') {
            # For paths, check against CustomName AND derived VariableInfo.Name
            $conflictingItem = $otherMappings | Where-Object { $_.PSObject.Properties.Name -contains 'CustomName' -and $_.CustomName -eq $NewName } -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($conflictingItem) {
                Write-Error "New name '$NewName' conflicts with existing path CustomName at Index $($conflictingItem.Index)."
                break
            }
            $conflictingDerivedItem = $otherMappings | Where-Object {
                $_.PSObject.Properties.Name -contains 'VariableInfo' -and
                $null -ne $_.VariableInfo -and
                $_.VariableInfo.PSObject.Properties.Name -contains 'Name' -and
                $_.VariableInfo.Name -eq $NewName
            } -ErrorAction SilentlyContinue | Select-Object -First 1

            if ($conflictingDerivedItem) {
                $conflictingIndex = $conflictingDerivedItem.Index
                Write-Error "New name '$NewName' conflicts with variable name derived from path at Index $conflictingIndex."
                break
            }
            Write-Debug "- Passed conflict check against other path CustomNames and derived names."
        }

        # Check against Global/Env variables
        $globalVarExists = Get-Variable -Scope Global -Name $NewName -ErrorAction SilentlyContinue
        $envVarExists = $null -ne [Environment]::GetEnvironmentVariable($NewName)
        if ($globalVarExists) { Write-Warning "New name '$NewName' may conflict with an existing PowerShell Global variable." }
        if ($envVarExists) { Write-Warning "New name '$NewName' may conflict with an existing Environment variable." }
        Write-Debug "- Passed conflict check against global/environment variables."
        Write-Debug "- Index $Index is within range."
        # --- End Name Conflict Validation ---

        # Wrap core rename logic in Try/Catch
        try {
            # --- Get Key Details from Old Mapping (BEFORE Removing Variable) ---
            $customNameToMatch = $null
            if ($oldMapping.PSObject.Properties.Name -contains 'CustomName') {
                $customNameToMatch = $oldMapping.CustomName # Store original CustomName
            } else { Write-Error "Rename Error: Item at index $Index is missing 'CustomName' property."; break }

            $contentToMatch = $null # Will hold original path string or scriptblock string
            $oldValue = $null       # Will hold original content for setting new variable (commands) or comparison
            if ($renameType -eq 'powerpath_commands') {
                if ($oldMapping.PSObject.Properties.Name -contains 'CommandScript') {
                    $contentToMatch = $oldMapping.CommandScript
                    $oldValue = $contentToMatch # For commands, oldValue IS the content
                } else { Write-Error "Rename Error: Command object for '$customNameToMatch' (Index $Index) is missing 'CommandScript' property."; break }
            } else { # Assumes 'powerpath'
                if ($oldMapping.PSObject.Properties.Name -contains 'Path') {
                    $contentToMatch = $oldMapping.Path
                    $oldValue = $contentToMatch # For paths, oldValue IS the content (path string)
                } else { Write-Error "Rename Error: Path object for '$customNameToMatch' (Index $Index) is missing 'Path' property."; break }
            }
            Write-Debug "Rename: Original content to match: '$contentToMatch'"
            Write-Debug "Rename: Original CustomName to match: '$customNameToMatch'"
            # --- End Get Key Details ---

            # ---=== Determine the Correct Target Data File ===---
            $targetDataFile = $null
            if ($renameType -eq 'powerpath_commands') {
                if ($oldMapping.PSObject.Properties.Name -contains 'SourceFile' -and (-not [string]::IsNullOrWhiteSpace($oldMapping.SourceFile))) {
                    $targetDataFile = $oldMapping.SourceFile
                    Write-Debug "Rename: Targeting specific command file based on SourceFile property: $targetDataFile"
                    if (-not (Test-Path $targetDataFile -PathType Leaf)) {
                        Write-Error "Rename: The source command file '$targetDataFile' for index $Index no longer exists or is not a file. Cannot rename."
                        break
                    }
                } else {
                    Write-Error "Rename: Could not determine the source file for command index $Index. 'SourceFile' property missing/empty. Run 'pp ls -lc' again."
                    break
                }
            } elseif ($renameType -eq 'powerpath') {
                $targetDataFile = $global:PowerPathLastListedSourceFile
                Write-Debug "Rename: Targeting path list file: $targetDataFile"
                if (-not (Test-Path $targetDataFile -PathType Leaf)) {
                    Write-Error "Rename: The source path list file '$targetDataFile' could not be found or is not a file. Cannot rename."
                    break
                }
            } else {
                Write-Error "Rename: Internal error: Unknown rename type '$renameType'."
                break
            }
            # ---=== End Target Data File Determination ===---

            # --- Handle Old Variable ---
            $oldVarName = $null
            # Determine the OLD variable name based on type
            if ($renameType -eq 'powerpath_commands') {
                $oldVarName = $oldMapping.CustomName # Commands use CustomName for variable
            } elseif ($renameType -eq 'powerpath') {
                # Paths use VariableInfo.Name primarily
                if ($oldMapping.PSObject.Properties.Name -contains 'VariableInfo' -and $null -ne $oldMapping.VariableInfo -and -not [string]::IsNullOrWhiteSpace($oldMapping.VariableInfo.Name)) {
                    $oldVarName = $oldMapping.VariableInfo.Name
                } elseif (-not [string]::IsNullOrWhiteSpace($oldMapping.CustomName)) { # Fallback to CustomName for paths
                    $oldVarName = $oldMapping.CustomName
                    Write-Warning "Rename: Using CustomName '$oldVarName' as fallback OLD variable name for path Index $Index."
                }
                # Derivation fallback is less reliable for finding variable name, handled if needed during add/list
            }
            Write-Debug "Rename: Identified OLD variable name as '$($oldVarName -replace "'","''")'" # Escape potential single quotes

            # Remove the old global variable only if we found a valid name
            if (-not [string]::IsNullOrWhiteSpace($oldVarName)) {        
                $varToRemove = Get-Variable -Scope Global -Name $oldVarName -ErrorAction SilentlyContinue
                if ($null -ne $varToRemove) {
                    Write-Debug "Removing existing global variable '$oldVarName'."
                    Remove-Variable -Scope Global -Name $oldVarName -Force -ErrorAction SilentlyContinue
                } else {
                    Write-Debug "Old global variable '$oldVarName' not found."
                }
            } else {
                Write-Warning "Could not determine old variable name for Index $Index. Skipping removal."
            }
            # --- End Handle Old Variable ---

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
                    # This condition shouldn't be reached due to earlier Test-Path, but safeguard.
                    Write-Error "Rename: Target file '$targetDataFile' not found before read attempt. Cannot perform rename."
                    break
                }

                # Iterate through the file content and create the updated list
                $updatedFileContent = [System.Collections.Generic.List[object]]::new()
                $updatePerformed = $false
                foreach ($row in $targetFileContent) {
                    # Determine the current row's content (Path or CommandScript)
                    $currentRowContent = $null
                    if ($renameType -eq 'powerpath_commands') {
                        if ($row.PSObject.Properties.Name -contains 'CommandScript') { $currentRowContent = $row.CommandScript }
                    } else { # 'powerpath'
                        if ($row.PSObject.Properties.Name -contains 'Path') { $currentRowContent = $row.Path }
                    }

                    # Check if the current row's content AND original name match the item to rename
                    if (($null -ne $currentRowContent -and $currentRowContent -eq $contentToMatch) -and `
                        ($row.PSObject.Properties.Name -contains 'CustomName' -and $row.CustomName -eq $customNameToMatch)) {

                        # Found the row - create a new object with the NEW CustomName and correct content property
                        $props = @{ CustomName = $NewName } # Apply the NEW CustomName
                        if ($renameType -eq 'powerpath_commands') {
                            $props.CommandScript = $currentRowContent # Keep original script block content
                        } else { # Must be 'powerpath' type
                            $props.Path = $currentRowContent # Keep original path content
                            # Add Index property later if re-indexing paths
                        }
                        $updatedFileContent.Add([PSCustomObject]$props)
                        $updatePerformed = $true
                        Write-Debug "Rename: Found matching row, created updated object in memory with new CustomName."

                    } else {
                        # Not the row to rename - add it unchanged
                        $updatedFileContent.Add($row)
                    }
                } # End foreach ($row in $targetFileContent)

                # Check if we actually found and updated the intended row in the file
                if (-not $updatePerformed) {
                    Write-Warning "Rename: Could not find the exact row (Content='$contentToMatch', CustomName='$customNameToMatch') within '$targetDataFile'. File not modified. Variable rename might still occur."
                    # Depending on desired strictness, you might 'break' here if file modification is mandatory
                }

                # --- Re-index (Paths Only) and Save the Target File Conditionally ---
                # Local variable for re-indexed data, needed ONLY if saving paths AND updating path vars/map later
                $reindexedContentToSave = $null # Reset before conditional population

                # Prepare content for Set-Content based on type
                $csvContent = [System.Collections.Generic.List[string]]::new()

                if ($renameType -eq 'powerpath') {
                    # --- Re-index and Format for PATH file (Index, Path, CustomName) ---
                    $reindexedContentToSave = [System.Collections.Generic.List[object]]::new()
                    $currentIndex = 1
                    # CORRECT: Sort the UPDATED content ($updatedFileContent) before re-indexing
                    foreach ($item in ($updatedFileContent | Sort-Object Path)) { # Assumes items have .Path
                        # Ensure item has required properties before accessing
                        $itemPath = if ($item.PSObject.Properties.Name -contains 'Path') { $item.Path } else { Write-Warning "Missing Path on Index $currentIndex during path reindex"; '' }
                        $itemCustName = if ($item.PSObject.Properties.Name -contains 'CustomName') { $item.CustomName } else { '' }
                        $props = @{ Index = $currentIndex; Path = $itemPath; CustomName = $itemCustName }
                        $reindexedContentToSave.Add([PSCustomObject]$props)
                        $currentIndex++
                    }
                    Write-Debug "Rename: Saving $($reindexedContentToSave.Count) re-indexed path items back to $targetDataFile."

                    $csvContent.Add('"Index","Path","CustomName"') # Header includes Index
                    $reindexedContentToSave | ForEach-Object {
                        # Handle potential $null values during replacement
                        $escapedPath = if ($null -ne $_.Path) { $_.Path -replace '"','""' } else { '' }
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}","{2}"' -f $_.Index, $escapedPath, $escapedName)) # Format includes Index
                    }

                } elseif ($renameType -eq 'powerpath_commands') {
                    # --- Format for COMMAND file (CommandScript, CustomName) ---
                    # Use $updatedFileContent directly. No re-indexing needed.
                    # Select only needed properties AFTER ensuring they exist
                    $commandsToSave = @()
                    foreach($item in $updatedFileContent) {
                        $cmdScript = if($item.PSObject.Properties.Name -contains 'CommandScript') { $item.CommandScript } else { Write-Warning "Missing CommandScript during command save prep"; $null }
                        $custName = if($item.PSObject.Properties.Name -contains 'CustomName') { $item.CustomName } else { Write-Warning "Missing CustomName during command save prep"; $null }
                        if ($null -ne $cmdScript -and $null -ne $custName) {
                            $commandsToSave += [PSCustomObject]@{ CommandScript = $cmdScript; CustomName = $custName }
                        }
                    }

                    Write-Debug "Rename: Saving $($commandsToSave.Count) command items back to $targetDataFile."
                    $csvContent.Add('"CommandScript","CustomName"') # CORRECTED Header
                    $commandsToSave | ForEach-Object { # Iterate through the filtered/selected objects
                        # Handle potential $null values during replacement
                        $escapedContent = if ($null -ne $_.CommandScript) { $_.CommandScript -replace '"','""' } else { '' }
                        $escapedName = if ($null -ne $_.CustomName) { $_.CustomName -replace '"','""' } else { '' }
                        $csvContent.Add(('"{0}","{1}"' -f $escapedContent, $escapedName)) # Format excludes Index
                    }
                    # NOTE: $reindexedContentToSave remains $null in this branch, which is correct

                } else {
                    Write-Error "Rename: Cannot determine save format for unknown type '$renameType'."
                    break
                }

                # Write the content array to the file, overwriting completely
                # Use try/catch for the critical file write operation
                try {
                    # Ensure directory exists before writing
                    $targetDir = Split-Path -Path $targetDataFile -Parent
                    if (-not (Test-Path -Path $targetDir -PathType Container)) {
                        Write-Debug "Creating directory: $targetDir"
                        New-Item -Path $targetDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
                    }

                    if ($csvContent.Count -gt 0) { # Check if there's anything to write (at least a header)
                        Write-Debug "Writing $($csvContent.Count) lines to $targetDataFile"
                        $csvContent | Set-Content -Path $targetDataFile -Encoding UTF8 -Force -ErrorAction Stop
                    } else {
                        # This case means the updated list was empty
                        Write-Warning "Resulting content for $targetDataFile is empty. Clearing file."
                        Clear-Content -Path $targetDataFile -ErrorAction SilentlyContinue
                    }
                } catch {
                    Write-Error "Rename: Failed to write content to '$targetDataFile'. Error: $($_.Exception.Message)"
                    break # Exit if file cannot be written
                }
                # --- End Re-index and Conditional Save ---

            # This catch handles errors from the file read/filter/reindex/save process
            } catch {
                Write-Error "Rename: Failed during file processing or saving for '$targetDataFile'. Error: $($_.Exception.Message)"
                break
            }
            # --- END OF FILE PROCESSING BLOCK ---

            # --- Conditional Post-Save Actions ---
            # These actions happen AFTER the file has been successfully saved.

            if ($renameType -eq 'powerpath') {
                # $reindexedContentToSave was calculated during the save step for paths

                # --- Cache Invalidation --- 
                if ($PSBoundParameters.ContainsKey('Debug') -and (-not (Test-Path variable:Global:PowerPath_DataFile))) { Write-Warning "Variable 'Global:PowerPath_DataFile' needed for cache invalidation not found." }
                if ($null -ne $Global:PowerPath_DataFile) { 
                    $groupNameForInvalidation = if ($targetDataFile -ne $Global:PowerPath_DataFile) { [System.IO.Path]::GetFileNameWithoutExtension($targetDataFile) -replace 'pp_list_' } else { 'default' }
                    if ($global:PowerPathSizeCache -is [System.Collections.IDictionary] -and $global:PowerPathSizeCache.ContainsKey($groupNameForInvalidation)) {
                        Write-Debug "Invalidating size cache for group '$groupNameForInvalidation' due to rename operation."
                        $global:PowerPathSizeCache.Remove($groupNameForInvalidation)
                    }
                }

                # --- Update Path Variables ---
                Write-Debug "Updating path variables after rename using re-indexed data..."
                if ($null -ne $reindexedContentToSave) { # Ensure the list exists
                    foreach ($mapping in $reindexedContentToSave) {
                        try { # Add inner try/catch for robustness
                            $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
                            $mappingObj = [PSCustomObject]@{ Path = $mapping.Path; VariableInfo = $varInfo }
                            Set-PowerPathGlobalVariable -Mapping $mappingObj
                        } catch {
                            Write-Warning "Rename: Failed to update global variable for Index $($mapping.Index) ('$($mapping.CustomName)' / '$($mapping.Path)'). Error: $($_.Exception.Message)"
                        }
                    }
                } else { Write-Warning "Rename: Re-indexed content for variable update was null (This shouldn't happen for paths)." }

                # --- Update Global Map Cache ---
                if ($null -ne $Global:PowerPath_DataFile -and ($targetDataFile -eq $Global:PowerPath_DataFile)) { 
                    if ($null -ne $reindexedContentToSave){
                        # Create a new list from the reindexed objects, ensuring VariableInfo is populated
                        $updatedGlobalMappings = [System.Collections.Generic.List[object]]::new()
                        $reindexedContentToSave | ForEach-Object {
                            try { # Add inner try/catch
                                $varInfo = Get-PowerPathVariableInfo -Path $_.Path -PathIndex $_.Index -CustomName $_.CustomName
                                $updatedGlobalMappings.Add([PSCustomObject]@{ Index=$_.Index; Path=$_.Path; CustomName=$_.CustomName; VariableInfo=$varInfo })
                            } catch { Write-Warning "Rename: Failed to get VariableInfo for global map update for Index $($_.Index)." }
                        }
                        $global:powerpathMappings = $updatedGlobalMappings
                        Write-Debug "Updated global:powerpathMappings for default list."
                    } else { Write-Warning "Rename: Re-indexed content for global map update was null."}
                }
                # --- End Update Global Map Cache ---

            } elseif ($renameType -eq 'powerpath_commands') {
                # --- Create NEW Command Variable ---
                # CORRECTED: Uses $oldValue which was derived from CommandScript earlier
                Write-Debug "Setting NEW command variable '$NewName'."
                if (-not [string]::IsNullOrWhiteSpace($NewName) -and (Test-IsValidVariableName -Name $NewName)) {
                    if (-not [string]::IsNullOrWhiteSpace($oldValue)) { # $oldValue holds the original CommandScript string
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
            $groupMsg = if ($null -ne $groupName) { "in group '$groupName'" } else { 'in default list' }

            # Determine item type for message
            $itemType = if ($renameType -eq 'powerpath_commands') { 'command' } else { 'path' }
            # Use $customNameToMatch (original custom name) for the message
            $oldNameForMsg = if(-not [string]::IsNullOrEmpty($customNameToMatch)){ "'$customNameToMatch'" } else { "(Original Name Unknown)" }
            Write-Host "Renamed $itemType index $Index ($oldNameForMsg) to '$NewName' $groupMsg"
            # --- End Output Message ---

        # This is the main Try block's catch
        } catch {
            Write-Error "Rename: An unexpected error occurred: $($_.Exception.Message)"
            # Optionally add stack trace for debugging: Write-Error ($PSItem | Format-List -Force | Out-String)
            break
        }
        #endregion RENAME COMMAND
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
        #region RUN COMMAND
        $inputsToResolve = @()
        if ($PSBoundParameters.ContainsKey('CmdListName')) {
            foreach ($item in $CmdListName) {
                $inputsToResolve += $item -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
            }
        }
        elseif ($RemainingArgs -and $RemainingArgs.Count -gt 0) {
            Write-Warning "Using positional argument '$($RemainingArgs[0])' for command list name(s) or CSV path(s). Consider using the -cmd parameter."
            $inputsToResolve += $RemainingArgs[0] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        }

        if ($inputsToResolve.Count -eq 0) {
            Write-Error "Missing mandatory parameter/argument: List Name(s) or CSV Path(s) for 'run' command. Use -cmd <name_or_path1>,<name_or_path2> or provide one positionally."
            return
        }

        # --- Determine Iteration Count ---
        $iterationCount = 1 # Default
        if ($PSBoundParameters.ContainsKey('RunTimeIteration')) {
            if ($RunTimeIteration -ge 1) {
                $iterationCount = $RunTimeIteration
                Write-Verbose "Command iteration count set to $iterationCount."
            } else {
                Write-Warning "Invalid -RunTimeIteration value ($RunTimeIteration). Must be 1 or greater. Defaulting to 1."
                # Keep $iterationCount = 1
            }
        }
        # --- End Determine Iteration Count ---

        $csvFilesToProcess = [System.Collections.Generic.List[string]]::new()
        $commandsFolder = Join-Path -Path $PSScriptRoot -ChildPath "data" | Join-Path -ChildPath "commands" # Define folder for resolving names

        foreach ($item in ($inputsToResolve | Select-Object -Unique)) {
            $resolvedPath = $null
            $isDirectPath = $false

            # Check if $item is a direct path to an existing FILE first
            if (Test-Path -LiteralPath $item -PathType Leaf -IsValid) {
                 try {
                     # If it exists as a file, try to resolve its full path
                     $resolvedPath = (Resolve-Path -LiteralPath $item -ErrorAction Stop).ProviderPath
                     $isDirectPath = $true
                 } catch {
                     Write-Verbose "Path '$item' exists but could not be resolved. Error: $($_.Exception.Message). Skipping."
                     # $resolvedPath remains null
                 }
            }

            # If it wasn't resolved as a direct file path, try treating it as a predefined list name
            if (-not $isDirectPath) {
                 $constructedPath = Join-Path -Path $commandsFolder -ChildPath "pp_commands_$($item).csv"
                 if (Test-Path -LiteralPath $constructedPath -PathType Leaf) {
                     # The constructed path exists, use it directly (already absolute or relative to script root)
                     $resolvedPath = $constructedPath
                 }
            }

            # Add the path if successfully resolved and not already added
            if (( $null -ne $resolvedPath ) -and (-not $csvFilesToProcess.Contains($resolvedPath))) {
                 $csvFilesToProcess.Add($resolvedPath)
            } elseif ( $null -eq $resolvedPath) { # Only warn if resolution failed entirely
                 Write-Warning "Could not resolve '$item' as a direct CSV file path or as a predefined list name in '$commandsFolder'. Skipping."
            }
        }

        if ($csvFilesToProcess.Count -eq 0) {
            Write-Error "No valid command lists or CSV files found to process."
            return
        }
        # --- END MODIFIED SECTION ---


        # --- STEP 3A: Initialize new master results collection ---
        $allResultsByList = @{}

        foreach ($commandsCsvPath in $csvFilesToProcess) {
            $listName = [System.IO.Path]::GetFileNameWithoutExtension($commandsCsvPath).Replace('pp_commands_', '')

            Write-Host "--- Processing command list/file: '$listName' (Source: '$commandsCsvPath') ---" -ForegroundColor Cyan # Slightly updated message

            if ($script:StopPPRun) {
                Write-Host "Skipping list/file '$listName' because BreakOnError was triggered earlier." -ForegroundColor Yellow
                break
            }

            if (-not (Test-Path -Path $commandsCsvPath -PathType Leaf)) {
                Write-Error "Command list file not found: '$commandsCsvPath'. Skipping list '$listName'."
                $allCommandsForReport[$listName] = @() 
                $failedIndicesByList[$listName] = [System.Collections.Generic.List[int]]::new() 
                continue
            }

            Write-Debug "Run command detected. List: '$listName', BreakOnError: $BreakOnError, Parallel: $Parallel"

            $listTotalCommands = 0
            $listSkippedCount = 0
            $sync = $null
            $currentListResults = [System.Collections.Generic.List[PSCustomObject]]::new()
            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

            try {
                # --- Step 1: Import CSV ---
                $rawCommandsFromCsv = Import-Csv -LiteralPath $commandsCsvPath -ErrorAction Stop
                $originalCommandCount = $rawCommandsFromCsv.Count

                Write-Verbose "Processing $($rawCommandsFromCsv.Count) rows from $commandsCsvPath"
                $commandsToProcess = @(
                $rawCommandsFromCsv | ForEach-Object -Begin { $script:csvIdx = 0 } -Process {
                $script:csvIdx++ 
                $commandPath = $_.CommandScript 
                $customName = $_.CustomName 

                # Filter out empty/whitespace command paths here
                if (-not [string]::IsNullOrWhiteSpace($commandPath)) {
                    # Create the CommandInfo object expected by Invoke-CommandTracked
                    [PSCustomObject]@{
                        OriginalIndex      = $script:csvIdx   
                        ListName           = $listName         
                        CommandString      = $commandPath
                        CustomName         = if (-not [string]::IsNullOrWhiteSpace($customName)) { $customName } else { $commandPath }
                        RuntimeIndex       = 1  
                        ExecutedInParallel = $false
                    }
                } else {
                    Write-Verbose "Skipping empty command path at original index $script:csvIdx"}
                } #end rawCommandsFromCsv
            ) # end commandsToProcess
            
                $listTotalCommands = $commandsToProcess.Count 
                Write-Verbose "Prepared $($listTotalCommands) valid commands to process for list '$listName'."

                # --- Calculate skipped counts  ---
                $listSkippedCount = $originalCommandCount - $listTotalCommands # Initial skips are from empty lines
                if ($listSkippedCount -gt 0) {
                    Write-Warning "Skipped $listSkippedCount empty/whitespace command entries in list '$listName'."
                }
                # Issue warning if no valid commands are left (logic remains the same)
                if ($listTotalCommands -eq 0) {
                    Write-Warning "No valid commands found in '$commandsCsvPath'. Skipping iterations for this file."
                }else {

                # Variable Capture
                $globalVars = @()
                if ($GlobalVariableAccess) {
                    $globalVars = Get-Variable -Scope Global | Where-Object {
                        $_.Options -notmatch 'Constant|ReadOnly' -and
                        $_.Name -notmatch '^(psculture|psuisulture|psversiontable|error|host|pid|home|_|args|this)$'
                    }
                    Write-Debug "Captured $($globalVars.Count) global variables for GVA"
                    if ($globalVars.Count -gt 100) {
                        Write-Verbose "Cloning $($globalVars.Count) variables may impact performance"
                    }
                }

            foreach ($iter in 1..$iterationCount) {

                if ($script:StopPPRun) {
                    Write-Warning "Skipping iteration $iter for '$listName' due to BreakOnError trigger."
                    break # Exit the iteration loop for this file
                }
                Write-Host "--- Starting Iteration $iter/$iterationCount for '$listName' ---" -ForegroundColor Gray

                # ---  Parallel Execution ---      #
                if ($Parallel) {
                    Write-Debug "Starting parallel execution for list '$listName' with $($commandsToProcess.Count) commands using Invoke-CommandTracked"
        
                    # --- Setup for Parallel Execution ---
                    $sync = [Hashtable]::Synchronized(@{ Break = $false })
        
                    # Create context object - use $globalVars captured *before* this if block
                    $parallelContext = [PSCustomObject]@{
                        GlobalVariableAccess = $GlobalVariableAccess
                        BreakOnError         = $BreakOnError
                        Sync                 = $sync
                        GlobalVars           = if ($GlobalVariableAccess) { $globalVars } else { $null }
                    }

                    $commandsToProcess | ForEach-Object { $_.ExecutedInParallel = $true }
                    
                    # --- Display Progress Bar Before Parallel Execution ---
                    $progressParams = @{
                        Activity = "Parallel Processing List: '$listName'"
                        Status   = "Executing $($commandsToProcess.Count) commands..."
                        Id       = 1 # Use a consistent ID for this progress bar
                        PercentComplete = -1 # Indicates indeterminate (marquee) style if supported, or 0
                    }
                    Write-Progress @progressParams
                    # --- End Progress Bar Setup ---

                    # --- Execute in Parallel ---
                    $collectedResults = $commandsToProcess | ForEach-Object -Parallel {
                        # --- Inside the Parallel Thread ---
                        $threadContext = $using:parallelContext
                        $cmdInfo = $_ # The current CommandInfo object
                        
                        # --- Import necessary module ---
                        try {
                            Import-Module -Name $using:executionModulePath -Force -Scope Global -ErrorAction Stop
                        } catch {
                            Write-Warning "Failed to import PP.Execution module in parallel thread (Path: $($using:executionModulePath)). Error: $($_.Exception.Message)"
                        }
                        # --- End Module Import ---

                        # --- GVA Injection (Same logic as before) ---
                        if ($threadContext.GlobalVariableAccess) {
                            if ($null -ne $threadContext.GlobalVars) {
                                $threadContext.GlobalVars | ForEach-Object {
                                    try {
                                        Set-Variable -Name $_.Name -Value $_.Value -Scope Global -Force -ErrorAction Stop
                                    } catch {
                                        Write-Warning "Failed to inject variable '$($_.Name)' into parallel thread. Error: $($_.Exception.Message)"
                                    }
                                }
                            }
                        }
        
                        # --- Check for Break Signal ---
                        if ($threadContext.Sync.Break -and $threadContext.BreakOnError) {
                            # Create and return a 'Skipped' result object if break was signalled
                            $skippedResult = $cmdInfo | Select-Object * # Clone base info
                            $skippedResult.Status = 'Skipped'
                            # Add default null values for runtime fields for consistency
                            $skippedResult | Add-Member -MemberType NoteProperty -Name StartTime -Value $null -Force -ErrorAction SilentlyContinue
                            $skippedResult | Add-Member -MemberType NoteProperty -Name EndTime -Value $null -Force -ErrorAction SilentlyContinue
                            $skippedResult | Add-Member -MemberType NoteProperty -Name Duration -Value $null -Force -ErrorAction SilentlyContinue
                            $skippedResult | Add-Member -MemberType NoteProperty -Name Output -Value $null -Force -ErrorAction SilentlyContinue
                            $skippedResult | Add-Member -MemberType NoteProperty -Name ErrorRecord -Value $null -Force -ErrorAction SilentlyContinue
        
                            return $skippedResult
                        }

                        # Check if Error exists and should be displayed
                        if ($singleResult.Status -eq 'Failure' -and $null -ne $singleResult.ErrorRecord) {
                            Write-Host "  Error:" -ForegroundColor Red 
                            ($singleResult.ErrorRecord | Out-String).TrimEnd() | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
                        }

                        $singleResult = Invoke-CommandTracked -CommandInfo $cmdInfo -CaptureOutput $true
        

                        # --- Return the result object from the thread ---
                        return $singleResult
                        # --- End of Parallel Thread ---
                    } -ThrottleLimit 10
                    # --- Remove Progress Bar After Parallel Execution ---
                    Write-Progress @progressParams -Completed

                    # --- Post-Parallel Processing ---
                    # Add collected results to the main list for this listName
                    if ($null -ne $collectedResults) {
                        # Ensure we handle both single object and array returns correctly by iterating
                        foreach ($item in $collectedResults) { # Loop works for single items or arrays
                             if ($null -ne $item) { # Add a null check for safety
                                 $currentListResults.Add($item)
                             }
                        }
                    }
                    # Sort results by OriginalIndex as parallel execution order is not guaranteed
                    $currentListResults = $currentListResults | Sort-Object OriginalIndex
                } else {
                    #---------------------------------#
                    # --- Sequential Execution ---    #
                    #---------------------------------#
                    Write-Debug "Starting sequential execution for list '$listName' with $($commandsToProcess.Count) commands using Invoke-CommandTracked"
                    $breakSignalled = $false # Flag to track if BreakOnError was triggered

                foreach ($cmdInfo in $commandsToProcess) {

                    $currentCmdInfoForIter = $cmdInfo | Select-Object * # Shallow clone
                    $currentCmdInfoForIter.RuntimeIndex = $iter # Set based on the OUTER iteration loop variable
                
                    # Print Header
                    $headerText = "`e[1;37;44m[$($cmdInfo.OriginalIndex)] Command > [$($cmdInfo.CustomName)]:`e[0m" # `e[0m resets formatting
                    Write-Host $headerText
                    # 1. EXECUTE THE COMMAND FIRST to get the result
                    $singleResult = Invoke-CommandTracked -CommandInfo $currentCmdInfoForIter -CaptureOutput $true # Pass the one with correct RuntimeIndex
                    

                    # 2. Add the result object to our list for this command list
                    $currentListResults.Add($singleResult)
                    
                    # 3. --- Combined Real-time Logging ---
                    $hasOutput = $null -ne $singleResult.Output -and $singleResult.Output.Length -gt 0
                    $hasError = $singleResult.Status -eq 'Failure' -and $null -ne $singleResult.ErrorRecord

                    $hasOutput = $null -ne $singleResult.Output -and $singleResult.Output.Length -gt 0
                    $hasError = $singleResult.Status -eq 'Failure' -and $null -ne $singleResult.ErrorRecord

                    # Print Output, if any, indented
                    if ($hasOutput) {
                        if ($singleResult.Output -is [array]) {
                            $singleResult.Output | ForEach-Object { Write-Host "    $_" } # Indent array lines
                        } else {
                            Write-Host "    $($singleResult.Output)" # Indent single line
                        }
                    }

                    # Print Error, if any, indented
                    if ($hasError) {
                        # Write-Host "  Error:" -ForegroundColor Red
                        ($singleResult.ErrorRecord | Out-String).TrimEnd() -split '[\r\n]' | ForEach-Object { Write-Host "    $_" -ForegroundColor Red } # Indent error lines
                    }

                    # Print Final Status Line
                    $indicator = switch ($singleResult.Status) {
                        'Success' { "🟢" }
                        'Failure' { "🔴" }
                        default   { "?" }
                    }
                    $durationStr = $singleResult.Duration.TotalSeconds.ToString('N3')
                    $logLine = "$indicator [$($singleResult.CommandString)] ${durationStr}s"
                    $logColor = if ($singleResult.Status -eq 'Failure') { 'Red' } else { 'Gray' } 
                    Write-Host $logLine -ForegroundColor $logColor

                    Write-Host ""
                    # --- End Combined Real-time Logging ---

                    # --- Handle BreakOnError  ---
                    if ($singleResult.Status -eq 'Failure' -and $BreakOnError) {
                        # Write-Host "BreakOnError triggered globally for command: $($cmdInfo.CommandString)" -ForegroundColor Red
                        $breakSignalled = $true
                        $script:StopPPRun = $true # Set the global flag
                        break # Exit inner loop
                    }
                } # End foreach ($cmdInfo in $commandsToProcess)

                    # --- Handle Skipped Commands After Break ---
                    if ($breakSignalled) {
                        # Find the index of the command that caused the break
                        $lastExecutedIndex = $currentListResults[-1].OriginalIndex

                        Write-Verbose "Marking remaining commands as skipped due to BreakOnError after index $lastExecutedIndex."

                        # Find commands in the original list that were not executed
                        $skippedCommands = $commandsToProcess | Where-Object { $_.OriginalIndex -gt $lastExecutedIndex }

                        foreach ($skippedCmdInfo in $skippedCommands) {
                            # Create a 'Skipped' result object
                            $skippedResult = $skippedCmdInfo | Select-Object * # Clone base info
                            $skippedResult.Status = 'Skipped'
                            # Add default null values for runtime fields for consistency
                            $skippedResult | Add-Member -MemberType NoteProperty -Name StartTime -Value $null -Force
                            $skippedResult | Add-Member -MemberType NoteProperty -Name EndTime -Value $null -Force
                            $skippedResult | Add-Member -MemberType NoteProperty -Name Duration -Value $null -Force
                            $skippedResult | Add-Member -MemberType NoteProperty -Name Output -Value $null -Force
                            $skippedResult | Add-Member -MemberType NoteProperty -Name ErrorRecord -Value $null -Force

                            $currentListResults.Add($skippedResult)
                            Write-Verbose ("Marked command #$($skippedResult.OriginalIndex) ('$($skippedResult.CustomName)') as Skipped.")
                        }
                    }

                    # --- GVA Cleanup  ---
                    if ($GlobalVariableAccess) {
                        Remove-Variable globalVars -ErrorAction SilentlyContinue
                        [System.GC]::Collect()
                        Write-Debug "GVA cleanup possibly completed after list '$listName' (sequential)"
                    }

                    #---------------------------------------#
                    # --- End Sequential Execution ---      #
                    #---------------------------------------#
                }
            } # End outer loop for list iterations foreach ($iter in 1..$iterationCount)
        } # end else block
    } # 'try' block closing brace 
            catch {

                if ($BreakOnError) {
                     Write-Error "Execution halted due to error processing list '$listName' and -b flag."
                     $stopwatch.Stop() 
                     $script:StopPPRun = $true
                     
                     break # Exit the 'run' block entirely
                 } else {
                     Write-Warning "Continuing to next list despite error processing '$listName'."
                 }
            }
            finally {
                $stopwatch.Stop() # Stop timer for this list processing
                $totalListExecutionTime = $stopwatch.Elapsed.TotalSeconds
                $totalListTimeString = "{0:N3}s" -f $totalListExecutionTime
            
                # --- STEP 3D: Calculate final counts from $currentListResults ---
                # Default counts to zero in case $currentListResults is empty/null (e.g., CSV load failed)
                $actualSuccessCount = 0
                $actualFailureCount = 0
                $actualSkippedCount = 0
                if ($null -ne $currentListResults) {
                    # Use Where-Object and Count for accurate counts based on Status property
                    $actualSuccessCount = ($currentListResults | Where-Object { $_.Status -eq 'Success' }).Count
                    $actualFailureCount = ($currentListResults | Where-Object { $_.Status -eq 'Failure' }).Count
                    $actualSkippedCount = ($currentListResults | Where-Object { $_.Status -eq 'Skipped' }).Count
                }
                # $actualTotalProcessed = $currentListResults.Count # Could use this for verification if needed
            
                # --- Updated Per-List Summary Output ---
                Write-Host "---" # Separator line
                Write-Host "Total Execution Time: $totalListTimeString" -ForegroundColor Cyan
            
                # Create the skipped message based on the new count
                $skippedMessage = if ($actualSkippedCount -gt 0) { ", $actualSkippedCount skipped" } else { "" }
                # Display the summary using the newly calculated counts
                Write-Host "Total Commands : $actualSuccessCount succeeded, $actualFailureCount failed$skippedMessage" -ForegroundColor Cyan
                Write-Host "Command list [$listName] processing complete!" -ForegroundColor Cyan
                Write-Host ""

                # --- STEP 3D: Store the entire results list for this listName ---
                $allResultsByList[$listName] = $currentListResults
            } 
        }# End foreach list

        Write-Host "--- Command Status Report ---" -ForegroundColor Cyan

        # Check if any results were collected at all
        if ($null -eq $allResultsByList -or $allResultsByList.Count -eq 0) {
            Write-Host " (No command lists were processed or no results were generated)"
        } else {
            # Iterate through the list names for which we have results stored
            foreach ($reportListName in $allResultsByList.Keys | Sort-Object) {

                $listResults = $allResultsByList[$reportListName] # Get the list of result objects for this list

                # Handle cases where the list might have been processed but yielded no results
                if ($null -eq $listResults) {
                    Write-Host " (Internal state error: Result list is null for '$reportListName')"
                    continue # Skip to the next list name
                }
                if ($listResults.Count -eq 0) {
                    Write-Host "Command List: [$reportListName]" -ForegroundColor Magenta # Still print header even if empty
                    Write-Host " (List was empty or contained no valid commands to execute)"
                    continue # Skip to the next list name
                }

                # --- MODIFICATION START: Group results and loop by iteration ---

                # Group the results by the RuntimeIndex property
                $groupedResults = $listResults | Group-Object -Property RuntimeIndex | Sort-Object -Property @{Expression={$_.Name -as [int]}}

                # Loop through each group (each group represents one full iteration)
                foreach ($iterGroup in $groupedResults) {
                    $currentIter = $iterGroup.Name # The RuntimeIndex for this group

                    # Construct the header conditionally based on the overall iterationCount
                    # Assumes $iterationCount variable from the start of 'run' block is accessible here
                    $headerSuffix = if ($iterationCount -gt 1) { " x$currentIter" } else { "" }
                    $header = "Command List: [$reportListName]$headerSuffix"
                    Write-Host $header -ForegroundColor Magenta

                    # Get the actual result objects for this specific iteration
                    $resultsForThisIteration = $iterGroup.Group

                    # Iterate through the result objects for THIS iteration ONLY
                    foreach ($result in $resultsForThisIteration) {
                        # Determine status indicator (logic is the same as before)
                        $statusIndicator = switch ($result.Status) {
                            'Success' { "🟢" }
                            'Failure' { "🔴" }
                            'Skipped' { "⚪" }
                            default   { "❓" }
                        }

                        # Format the output line (logic is the same as before - uses OriginalIndex)
                        $durationString = if ($null -ne $result.Duration) { " ($($result.Duration.TotalSeconds.ToString('N3'))s)" } else { "" }
                        # --- Use OriginalIndex for the # display ---
                        $outputLine = "$statusIndicator#$($result.OriginalIndex)$durationString > $($result.CommandString)"

                        # Add error details if it failed (logic is the same as before)
                        if ($result.Status -eq 'Failure' -and $null -ne $result.ErrorRecord) {
                            $errorMsg = ($result.ErrorRecord.Exception.Message)[0] # Show first line of error
                            $outputLine += " - Error: $errorMsg"
                        } elseif ($result.Status -eq 'Skipped') {
                            $outputLine += " - Skipped"
                        }

                        Write-Host $outputLine
                    } # End foreach ($result in $resultsForThisIteration)

                } # End foreach ($iterGroup in $groupedResults)

                # --- MODIFICATION END ---

            } # End foreach ($reportListName in $allResultsByList.Keys | Sort-Object)
        } # End else (results exist)
        Write-Host "-----------------------------" -ForegroundColor Cyan
        #endregion RUN COMMAND
    }
    'help' {
        Show-Help
        exit 0
    }
}