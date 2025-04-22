# pp_globals.ps1
# Defines core paths and constants for the PowerPath toolset.
# Should be dot-sourced VERY EARLY by pp.ps1 and pp_loader.ps1.

# Determine the directory where the script SOURCING this file resides.
# $MyInvocation.MyCommand.Path points to the caller (pp.ps1 or pp_loader.ps1)
try {
    $sourcingScriptPath = $MyInvocation.MyCommand.Path
    # Define the core Storage Directory based on the caller's location
    $Global:PowerPath_StorageDir = Split-Path -Path $sourcingScriptPath -Parent -ErrorAction Stop
} catch {
    Write-Error "PowerPath Globals Error: Could not determine the script's storage directory from `$MyInvocation.MyCommand.Path ('$($MyInvocation.MyCommand.Path)')"
    return # Stop processing this file if base path fails
}

# Basic check if the determined directory seems valid
if (-not (Test-Path -LiteralPath $Global:PowerPath_StorageDir -PathType Container)) {
    Write-Error "PowerPath Globals Error: Determined Storage Directory '$($Global:PowerPath_StorageDir)' is not a valid directory."
    return
}

# Define other core paths using the Global Storage Directory
$Global:PowerPath_DataFile = Join-Path -Path $Global:PowerPath_StorageDir -ChildPath "pp_list.csv"
$Global:PowerPath_LoaderScriptPath = Join-Path -Path $Global:PowerPath_StorageDir -ChildPath "pp_loader.ps1"
$Global:PowerPath_CommandDataDir = Join-Path -Path $Global:PowerPath_StorageDir -ChildPath 'data/commands' # Use forward slash for consistency? Or keep backslash? Stick to user's original for now.
$Global:PowerPath_DefaultCommandFile = Join-Path -Path $Global:PowerPath_CommandDataDir -ChildPath "pp_commands.csv"
$Global:PowerPath_MasterFile = Join-Path -Path $Global:PowerPath_StorageDir -ChildPath "pp_masterlist.csv"

# Define Application Name Constant
if (-not (Test-Path variable:Global:PowerPath_AppName)) {
    try {
        Set-Variable -Name 'Global:PowerPath_AppName' -Value 'PowerPath' -Option ReadOnly, AllScope -Description 'Application name used for PowerPath' -ErrorAction Stop
        Write-Verbose "Defined Global:PowerPath_AppName" # Optional verbose message
    } catch {
        # This catch is less likely now, but good practice
        Write-Warning "Failed to set initial Global:PowerPath_AppName. Error: $($_.Exception.Message)"
    }
}

# Optional: Add a verbose message if run with -Verbose on the sourcing script
# Write-Verbose "PowerPath Global Paths Initialized: StorageDir = '$($Global:PowerPath_StorageDir)'"