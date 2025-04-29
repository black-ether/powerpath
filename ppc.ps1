<#
.SYNOPSIS
Wrapper script for pp.ps1 providing simplified syntax for common operations
like adding commands with conditions ('add') and listing commands ('ls').

.DESCRIPTION
Handles two main syntaxes via Parameter Sets:
1. (Default 'Add' Set) ppc {scriptblock} <name> [-g <group>] [-when <condition>]
   - Wraps 'pp add -c ...' and optionally 'pp set -n -when ...'
2. ('List' Set) ppc ls [-a] [<groupname>]
   - Wraps 'pp ls -lc', 'pp ls -lc -a', 'pp ls -lc -cg <groupname>', or 'pp ls -lc -a -cg <groupname>'

Uses Invoke-Expression to call pp.ps1 to work around parameter binding
issues when pp.ps1 is called programmatically via splatting.

.PARAMETER ScriptBlock
(Add Set) The script block for the command being added. (Positional: 0)

.PARAMETER Name
(Add Set) The name to assign to the new command. (Positional: 1)

.PARAMETER Group
(Add Set, Optional) The name of the group to associate the command with. Alias: -g.

.PARAMETER When
(Add Set, Optional) A string representing a script block (e.g., '{$true}') that defines
the condition for the 'pp set -n -when' command.

.PARAMETER ListAction
(List Set) The command keyword 'ls'. (Positional: 0)

.PARAMETER All
(List Set, Optional) List all commands, including those non-available based on 'when' condition. Maps to 'pp ls -lc -a'. Alias: -a.

.PARAMETER ListFilterGroup
(List Set, Optional) The group name to filter the list by. (Positional: 1)

.EXAMPLE
ppc { Write-Host "Hello" } hw
ppc { Get-ChildItem } listTemp -g FileUtils -when { Test-Path $env:TEMP }
ppc ls
ppc ls -a
ppc ls FileUtils
ppc ls -a FileUtils

.NOTES
Relies on pp.ps1 being accessible in the PATH or the same directory.
Propagates -Verbose and -Debug flags to the underlying pp.ps1 call.
#>
[CmdletBinding(SupportsShouldProcess=$false, DefaultParameterSetName='Add')] # Default to Add syntax
param(
    # --- Parameter Set 'Add' (Default) ---
    [Parameter(Mandatory=$true, Position=0, ParameterSetName='Add', HelpMessage="The script block for the command.")]
    [scriptblock]$ScriptBlock,

    [Parameter(Mandatory=$true, Position=1, ParameterSetName='Add', HelpMessage="The name of the command.")]
    [string]$Name,

    [Parameter(Mandatory=$false, ParameterSetName='Add', HelpMessage="Optional group name for add/set.")]
    [Alias('g')]
    [string]$Group, # Used only by Add set logic

    [Parameter(Mandatory=$false, ParameterSetName='Add', HelpMessage="Optional condition script block (as a string) for 'pp set -when'. Ex: '{ Test-Path C:\ }'")]
    [string]$When, # Used only by Add set logic

    # --- Parameter Set 'List' ---
    [Parameter(Mandatory=$true, Position=0, ParameterSetName='List', HelpMessage="The command keyword 'ls'.")]
    [ValidateSet('ls', IgnoreCase = $true)] # Ensures this parameter only accepts 'ls' for this set
    [string]$ListAction, # Captures the 'ls' keyword when this set is active

    [Parameter(Mandatory=$false, Position=1, ParameterSetName='List', HelpMessage="Optional group name to filter the list.")]
    [string]$ListFilterGroup, # Captures the optional group name when 'ls' set is active

    # ADDED: Switch parameter for the -a flag
    [Parameter(Mandatory=$false, ParameterSetName='List', HelpMessage="List all commands, including non-available based on 'when' condition.")]
    [Alias('a')]
    [switch]$All # Captures the -a flag for the List set
)

# --- Script Body ---

# Determine which parameter set was activated by PowerShell based on input arguments
$activatedSet = $PSCmdlet.ParameterSetName
Write-Verbose "Activated Parameter Set: $activatedSet"

# Prepare common arguments string (for -Debug, -Verbose propagation)
$commonArgs = ""
if ($PSBoundParameters.ContainsKey('Debug') -and $PSBoundParameters['Debug'].IsPresent) { $commonArgs += " -Debug" }
if ($PSBoundParameters.ContainsKey('Verbose') -and $PSBoundParameters['Verbose'].IsPresent) { $commonArgs += " -Verbose" }

# Execute logic based on the activated parameter set
switch ($activatedSet) {
    'Add' {
        # --- Execute logic for the 'Add' parameter set ---
        # (Code remains the same as the previous working version)

        # Construct 'pp add' string
        $addCommandString = "pp add -c { $($ScriptBlock.ToString()) } -n '$($Name -replace "'","''")'"
        if ($PSBoundParameters.ContainsKey('Group')) { $addCommandString += " -g '$($Group -replace "'","''")'" }
        $addCommandString += $commonArgs
        Write-Verbose "Executing add command via Invoke-Expression: $addCommandString"
        try { Invoke-Expression $addCommandString; Write-Verbose "'pp add' command invoked successfully for '$Name'." } catch { Write-Error "Failed to invoke 'pp add -c' for command '$Name'. Error originating from pp.ps1: $_"; return }

        # Construct and execute 'pp set' string if -When was used
        if ($PSBoundParameters.ContainsKey('When')) {
            $setCommandString = "pp set -n '$($Name -replace "'","''")' -when '$($When -replace "'","''")'"
            if ($PSBoundParameters.ContainsKey('Group')) { $setCommandString += " -g '$($Group -replace "'","''")'" }
            $setCommandString += $commonArgs
            Write-Verbose "Executing set command via Invoke-Expression: $setCommandString"
            try { Invoke-Expression $setCommandString; Write-Verbose "'pp set' command invoked successfully for '$Name'." } catch { Write-Error "Failed to invoke 'pp set -n -when' for command '$Name'. Error originating from pp.ps1: $_" }
        }
        Write-Verbose "ppc script 'Add' sequence completed for command '$Name'."

    } # End 'Add' case

    'List' {
        # --- Execute logic for the 'List' parameter set ---

        # Base command string
        $lsCommandString = "pp ls -lc"

        # MODIFIED: Check if the -a switch was provided
        if ($All.IsPresent) { # $All is the [switch] parameter variable
            $lsCommandString += " -a"
        }

        # Check if group filter was provided (remains the same)
        if ($PSBoundParameters.ContainsKey('ListFilterGroup')) {
            $lsCommandString += " -cg '$($ListFilterGroup -replace "'","''")'"
        }

        # Append common arguments (remains the same)
        $lsCommandString += $commonArgs

        # Execute the command string (remains the same)
        Write-Verbose "Executing ls command via Invoke-Expression: $lsCommandString"
        try {
            Invoke-Expression $lsCommandString
        } catch {
            Write-Error "Failed to invoke 'pp ls'. Error originating from pp.ps1: $_"
        }
        Write-Verbose "ppc script 'List' sequence completed."

    } # End 'List' case

    Default {
        # This case should ideally not be reached
        Write-Error "Error: Could not determine parameter set. Arguments provided were not matched."
        Write-Host "Use 'ppc' with no arguments for usage help."
    }
} # End switch ($activatedSet)

# Optional final message
# Write-Verbose "ppc script finished execution."