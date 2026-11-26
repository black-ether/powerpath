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
$commandCsvFiles = Get-ChildItem -Path $Global:PowerPath_CommandDataDir -Filter "pp_*.csv" -File -ErrorAction SilentlyContinue | Sort-Object Name # Added -File parameter
if ($null -eq $commandCsvFiles -or $commandCsvFiles.Count -eq 0) { # Check Count explicitly
    Write-Verbose "No PowerPath command files found matching 'pp_*.csv' in '$Global:PowerPath_CommandDataDir'."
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
                        # Corrected variable interpolation and removed HTML tags
                        Write-Warning "Skipping row $($rowCount) in '$($commandCsvFile.Name)': Missing or empty 'CustomName' or 'CommandScript' column."
                    }
                }
                # Corrected variable interpolation and removed HTML tags/extra characters
                Write-Verbose "Processed $($rowCount) row(s) from '$($commandCsvFile.Name)'."
            } else {
                # Corrected variable interpolation
                Write-Verbose "No data rows found in '$($commandCsvFile.Name)'."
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