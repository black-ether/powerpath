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