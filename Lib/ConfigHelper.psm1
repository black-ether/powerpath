# .\Lib\ConfigHelper.psm1

function Get-ASDConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ScriptRoot, # Pass $PSScriptRoot from the main script

        [Parameter(Mandatory)]
        [System.Management.Automation.PSObject]$DefaultConfig, # Pass the default config structure

        # Pass command-line params that might override config
        [Parameter()]
        [int]$DisplayFilesParam = -1, # Use -1 to indicate "not specified"

        [Parameter()]
        [int]$DisplayDirsParam = -1,  # Use -1 to indicate "not specified"

        [Parameter()]
        [int]$DisplaySizeParam = -1  # Use -1 to indicate "not specified"
    )

    # --- Logic moved from asd.ps1 ---
    $configPath = Join-Path $ScriptRoot ".config\asd_settings.json"
    $configDir = Split-Path $configPath -Parent

    # Ensure config directory exists
    if (-not (Test-Path $configDir)) {
        try {
            New-Item -ItemType Directory -Path $configDir -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Warning "Failed to create config directory '$configDir'. Using default settings. Error: $($_.Exception.Message)"
            # Return defaults immediately if directory creation fails
             return [PSCustomObject]@{
                EffectiveConfig = $DefaultConfig
                NeedsSave       = $false
            }
        }
    }

    # Start with a deep copy of defaults
    $config = $DefaultConfig | ConvertTo-Json -Depth 5 | ConvertFrom-Json

    # Check if config file exists and is not empty
    if (Test-Path $configPath) {
        $rawJson = Get-Content $configPath -Raw -ErrorAction SilentlyContinue
        if (-not [string]::IsNullOrWhiteSpace($rawJson)) {
            try {
                # Attempt to parse the JSON
                $loadedConfig = $rawJson | ConvertFrom-Json -ErrorAction Stop

                # --- Merge Loaded Config over Defaults ---
                if ($loadedConfig.PSObject.Properties.Name -contains 'display' -and $null -ne $loadedConfig.display) {
                    $cDisp = $config.display
                    $lDisp = $loadedConfig.display

                    if ($lDisp.PSObject.Properties.Name -contains 'files'       -and $null -ne $lDisp.files)       { $cDisp.files = $lDisp.files }
                    if ($lDisp.PSObject.Properties.Name -contains 'directories' -and $null -ne $lDisp.directories) { $cDisp.directories = $lDisp.directories }
                    if ($lDisp.PSObject.Properties.Name -contains 'showBorder'  -and $null -ne $lDisp.showBorder)  { $cDisp.showBorder = [bool]$lDisp.showBorder }
                    if ($lDisp.PSObject.Properties.Name -contains 'showpath'    -and $null -ne $lDisp.showpath)    { $cDisp.showpath = [bool]$lDisp.showpath }     
                    if ($lDisp.PSObject.Properties.Name -contains 'showsize'    -and $null -ne $lDisp.showsize)    { $cDisp.showsize = [bool]$lDisp.showsize }     
                    if ($lDisp.PSObject.Properties.Name -contains 'counter'     -and $null -ne $lDisp.counter)     { $cDisp.counter = [bool]$lDisp.counter }       
                    if ($lDisp.PSObject.Properties.Name -contains 'layoutMode' -and -not [string]::IsNullOrWhiteSpace($lDisp.layoutMode) -and $lDisp.layoutMode -in 'auto','fixed') {
                        $cDisp.layoutMode = $lDisp.layoutMode
                    }
                    if ($lDisp.PSObject.Properties.Name -contains 'fixedColumns' -and $null -ne $lDisp.fixedColumns -and $lDisp.fixedColumns -match '^[1-4]$') {
                        $cDisp.fixedColumns = [int]$lDisp.fixedColumns
                    }
                    if ($lDisp.PSObject.Properties.Name -contains 'colors' -and $null -ne $lDisp.colors) {
                         if ($null -eq $cDisp.colors) { $cDisp.colors = $DefaultConfig.display.colors | ConvertTo-Json | ConvertFrom-Json }
                         $cColors = $cDisp.colors
                         $lColors = $lDisp.colors
                         if ($lColors.PSObject.Properties.Name -contains 'border' -and -not [string]::IsNullOrWhiteSpace($lColors.border)) { $cColors.border = $lColors.border }
                         if ($lColors.PSObject.Properties.Name -contains 'index'  -and -not [string]::IsNullOrWhiteSpace($lColors.index))  { $cColors.index = $lColors.index }
                         if ($lColors.PSObject.Properties.Name -contains 'folder' -and -not [string]::IsNullOrWhiteSpace($lColors.folder)) { $cColors.folder = $lColors.folder }
                         if ($lColors.PSObject.Properties.Name -contains 'file'   -and -not [string]::IsNullOrWhiteSpace($lColors.file))   { $cColors.file = $lColors.file }
                    }
                }
                # --- End Merging ---

            } catch {
                Write-Warning "Error parsing JSON config '$configPath'. Using default settings for this run. Error: $($_.Exception.Message)"
                # Config remains the default settings because merging failed - $config is already defaults
            }
        } else {
             Write-Warning "Config file '$configPath' is empty. Using default settings."
        }
    } # Else: Config file doesn't exist, $config remains defaults

    # --- Apply Command-Line Overrides ---
    $needsSave = $false
    if ($DisplayFilesParam -in 0,1) {
        if ($config.display.files -ne $DisplayFilesParam) {
            $config.display.files = $DisplayFilesParam
            $needsSave = $true
       }
    }
     if ($DisplayDirsParam -in 0,1) {
        if ($config.display.directories -ne $DisplayDirsParam) {
            $config.display.directories = $DisplayDirsParam
            $needsSave = $true
           }
    }
     if ($DisplaySizeParam -in 0,1) {
        $sizeBool = [bool]$DisplaySizeParam
        if ($config.display.showsize -ne $sizeBool) {
            $config.display.showsize = $sizeBool
            $needsSave = $true
           }
    }
    # --- End Apply Command-Line Overrides ---

    # Return the final config and whether it needs saving
    return [PSCustomObject]@{
        EffectiveConfig = $config
        NeedsSave       = $needsSave
    }
}


function Save-ASDConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ScriptRoot,

        [Parameter(Mandatory)]
        [System.Management.Automation.PSObject]$Configuration # The config object to save
    )

    $configPath = Join-Path $ScriptRoot ".config\asd_settings.json"
    $configDir = Split-Path $configPath -Parent

    # Ensure directory exists (belt-and-braces check)
     if (-not (Test-Path $configDir)) {
        try {
            New-Item -ItemType Directory -Path $configDir -Force -ErrorAction Stop | Out-Null
        } catch {
            Write-Error "Failed to create config directory '$configDir' while attempting to save. Save aborted. Error: $($_.Exception.Message)"
            return # Stop execution of this function
        }
    }

    # Save the config object
    try {
        $Configuration | ConvertTo-Json -Depth 5 | Out-File $configPath -Force -Encoding UTF8 -ErrorAction Stop
    } catch {
        Write-Warning "Failed to save updated configuration to '$configPath': $($_.Exception.Message)"
    }
}
Export-ModuleMember -Function Get-ASDConfiguration, Save-ASDConfiguration