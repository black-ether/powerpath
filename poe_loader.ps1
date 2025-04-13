# POWERPATH Loader Script - Automatically generated/updated by powerpath.ps1
$ErrorActionPreference = 'SilentlyContinue'
$powerpathStorageDir = $PSScriptRoot

# Process all CSV files including groups
$csvFiles = Get-ChildItem -Path $powerpathStorageDir -Filter "powerpath_paths*.csv" | Sort-Object Name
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