function Show-Help {
    $b = "$([char]0x1b)" # ANSI Escape character
    $e = "$([char]0x1b)[0m" # ANSI Reset code
    $h1 = "1;92m" # Style for H1 headers (Bold Green)
    $h2 = "1;96m" # Style for H2 headers/parameters (Bold Cyan)
    $hl = "1;37;41m" # Style for Title background (Bold White text on Blue background)
    $cfgPath = try { Get-DSAColorConfigPath } catch { "$HOME\.config\dsa_colors.psd1" } # Get config path or default

    Write-Host ""
    Write-Host @"
$b[${hl} DSA - Directory Structure Analyzer$e  | Version RED.1
=================================================================
$b[${h1}DESCRIPTION:$e
    Displays a feature-rich, customizable tree view of a directory structure.
    Supports color customization, file/folder filtering (by extension or pattern),
    sorting, grouping, size display, counts, index generation, and summary statistics.

$b[${h1}PARAMETERS$e
    $b[${h2}-Path <path>, -p <path>$e      Directory Path to analyze (Default: Current Directory).
    $b[${h2}-All, -a$e                     Show hidden files and folders.
    $b[${h2}-Level, -l <num>$e             Set recursion depth limit. (Default: 0 = current folder only,
                                    e.g., -l 2 shows current + 2 levels deep).
    $b[${h2}-DirectoryOnly, -d$e           Hide files, showing only directories.
    $b[${h2}-Index, -i$e                   Show index numbers [1], [2]... and generate temporary, session-only
                                 global variables (`$1`, `$2`...) for quick access to items.
                                 Checks for existing global variables; warns and skips if a name is taken.
                                 Variables are cleared when the PowerShell session ends.
    $b[${h2}-ShowSize, -s$e                Display file and folder sizes.
    $b[${h2}-ShowFolderFileCount, -f$e     Show the count of files/subfolders within each directory.
    $b[${h2}-Exclude, -e <ext1,ext2>$e     Exclude files with specific extensions (comma-separated, no spaces).
    $b[${h2}-ExcludeFolder, -x <pattern>$e Exclude folders matching a pattern (e.g., '*_cache', 'node_modules').
                                 Uses the -like operator for matching.
    $b[${h2}-GroupBy, -gb <dma|dmd>$e      Group root level folders. Supports:
                                    'dma': Date Modified Ascending
                                    'dmd': Date Modified Descending
    $b[${h2}-SortBy, -sp <sortArgs>$e      Advanced sorting (comma-separated, no spaces). Options:
                                    df: Directory First        ff: File First
                                    s:  Size Ascending         sd: Size Descending
                                    n:  Name Ascending         nd: Name Descending
                                    dc: Date Created Asc.     dcd: Date Created Desc.
                                    dm: Date Modified Asc.     dmd: Date Modified Desc.
                                    la: Date Accessed Asc.     lad: Date Accessed Desc.
                                    t:  Type (Ext) Asc.        td: Type (Ext) Desc.
                                    fp: Full Path Asc.        fpd: Full Path Desc.
                                    Can also use advanced Sort-Object syntax (see examples).
    $b[${h2}-ShowPathInfo, -n$e            Show summary statistics (path, total files/folders, size, exclusions)
                                 at the end of the output.
    $b[${h2}-Color, -c <element code>$e    Customize colors/styles using ANSI codes. Specify element and code
                                 as a two-item array. Can be used multiple times.
                                 Example: -c @('files','96') -c @('indexN','93')
    $b[${h2}-ResetColors, -r$e             Reset color settings to their default values.
    $b[${h2}-Help, -h$e                    Show this help message.

$b[${h1}CONFIGURABLE COLOR ELEMENTS (-c):$e
    Use $b[${h2}-c @('element', 'code')$e to set colors. Supported elements:
    $b[${h2}meta$e      : Path, footer text, size/file counts.
    $b[${h2}group$e     : Group header text (when using -gb).
    $b[${h2}folderM$e   : Main (root level) folders.
    $b[${h2}folderS$e   : Sub-level folders.
    $b[${h2}files$e     : File names.
    $b[${h2}indexN$e    : Index numbers (inside brackets).
    $b[${h2}indexB$e    : Index brackets `[]`.
    $b[${h2}lines$e     : Tree connecting lines.

    Color Code Examples:
    dsa -c @('files', '96')                  # Set file color to Bright Cyan (96)
    dsa -c @('meta', '2;3;90')             # Dim, italic gray for meta text
    dsa -c @('indexN', '37;44') @('indexB', '37;44') # White text on blue bg for index


$b[${h1}EXAMPLES:$e
    # Basic listing
    dsa

    # Show hidden, level 3 depth, only dirs, show size, show summary, exclude txt/exe
    dsa -a -l 3 -d -s -n -e txt,exe

    # Show hidden, index items, exclude all folders end with _cache, sort by size descending
    dsa -a -i -x *_cache -sp sd

    # Group by modification date (desc), sort directories first then by name descending
    dsa -gb dmd -sp df,nd

    # Set file color to green and index numbers to yellow for this run
    dsa -c @('files', '92') -c @('indexN', '93')

    # Reset colors to default
    dsa -r

    # Support Advanced  `Sort-Object` syntax : 
    dsa -sp @(@{Expression='PSIsContainer'; Descending=`$true}, @{Expression='CalculatedSize'; Descending=`$true}, 'Name')

            ├── asd.ps1
            ├── dsa.ps1
            ├── pp.ps1
            ├── pp_loader.ps1
            ├── .config
            │   ├── asd_settings.json
            │   ├── dsa_colors.psd1
            │   └── pp_settings.json
            └── Lib
                ├── ConfigHelper.psm1
                └── visual_utils
                    ├── DisplayHelper.psm1
                    └── visual_utils.psd1

$b[${h1}CONFIGURATION:$e
    Customize persistent colors and styles in the config file.
    Default location: $cfgPath
    See GitHub page /black-ether for more details.
=================================================================
MIT License (c) 2025 Black-Ether (JoJo)

"@
}
Export-ModuleMember -Function Show-Help