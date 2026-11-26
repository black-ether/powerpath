function Show-Help {
    $b = "$([char]0x1b)" # ANSI code beginning
    $e = "$([char]0x1b)[0m" # ANSI Reset code
    $h1 = "1;92m"
    $h2 = "1;96m"
    $hl = "1;37;41m"
    $h3 = "1;7;37;31m"
    $t1 = "1;93;41m"
    $h4 = "1;9;31m"
    $h5 = "1;31m"

    $configPath = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) '.config/dsa_settings.psd1'

    Write-Host ""
    Write-Host @"
$b[${hl} DSA - Directory Structure Analyzer$e  | Version RED.1
=================================================================
$b[${h1}DESCRIPTION:$e
    A powerful 'tree' alternative with a unique index system, 
    flexible sorting & filtering plus theme customization.

$b[${h1}PARAMETERS$e
    $b[${h2}-Path <path>, -p <path>$e          Directory Path to analyze (Default: Current Directory).
    $b[${h2}-All, -a$e                         Show hidden files and folders.
    $b[${h2}-Level, -l <num>$e                 Set recursion depth limit. (Default: 0 = current folder only,
                                     e.g.,      -l 2 shows current + 2 levels deep).
    $b[${h2}-DirectoryOnly, -d$e               Hide files, showing only directories.
    $b[${h2}-Index, -i$e                       Show index numbers [1], [2],... and generate temporary, session-only
                                     global variables (`$1', `$2'...) for quick access to items. These variables also
                                     support 'asd' index navigation.
                                     Checks for existing global variables; warns and skips if a name is taken.
                                     Variables are cleared when the PowerShell session ends.

    $b[${h2}-ShowSize, -s$e                    Display file and folder sizes.
    $b[${h2}-ShowFolderFileCount, -f$e         Show the count of files/subfolders within each directory.
    $b[${h2}-ShowMetaData, -sm $e              Display LastWriteTime for each file/folder.
    $b[${h2}-ShowPathInfo, -n$e                Show summary statistics (path, total files/folders, size, exclusions)
                                     at the end of the output.
    
    $b[${h2}-ExcludeFiles, -xf <pattern>$e     Exclude files by name using **regex**. (e.g., \.log$, "\.(exe|bat)$", "[^\x00-\x7F]")
    $b[${h2}-ExcludeDir, -xd <pattern>$e       Exclude directories by name using **wildcards**. (e.g., *_cache, node_modules).
    $b[${h2}-ExcludeDirReg, -xdr <pattern>$e   Exclude directories by name using **regex** (e.g., "^(?!love$).*").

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

    $b[${h2}-JSON, -j $e         JSON output.

    $b[${h2}-Color, -c <element code>$e    Customize colors/styles using ANSI codes. Specify element and code
                                 as a two-item array. Can be used multiple times.
                                 Example: -c @('files','96') -c @('indexN','93')
    $b[${h2}-ResetColors, -r$e             Reset color settings to their default values.
    $b[${h2}-Help, -h$e                    Show this help message.

$b[${h1}CONFIGURABLE ELEMENTS (-c):$e
    Use $b[${h2}-c @('element', "code")$e to set colors. Supported elements:
    $b[${h2}meta$e      : Path, footer text, size/file counts.
    $b[${h2}group$e     : Group header text (when using -gb).
    $b[${h2}folderM$e   : Main (root level) folders.
    $b[${h2}folderS$e   : Sub-level folders.
    $b[${h2}files$e     : File names.
    $b[${h2}indexN$e    : Index numbers (inside brackets).
    $b[${h2}indexB$e    : Index brackets `[]`.
    $b[${h2}lines$e     : Branches (lines connecting to folders).

    additional elements:
    $b[${h2}slash$e : (true/false) Forward slash next to opened folders.

    Color Code Examples:
    dsa -c @('files', '96')                  # Set file color to Bright Cyan (96)
    dsa -c @('meta', '2;3;90')             # Dim, italic gray for meta text
    dsa -c @('indexN', '37;44') @('indexB', '37;44') # White text on blue bg for index


$b[${h1}EXAMPLES:$e

    # level 3 depth, sort by data created ascending, 
    # filter out propaganda,TikTok folders, only keep TRUTH file
    ▶ dsa -l 3 -sp dc -xd propaganda,TikTok -xf "^(?!TRUTH$).*"

    $b[${hl} Why Communism is Evil/ $e
    │
    ├── $b[${t1} Beliefs/ $e
    │   ├── $b[${h4}History is violent struggle$e
    │   ├── $b[${h4}The world is a jungle$e
    │   ├── $b[${h4}People are just animals$e
    │   ├── $b[${h4}Life has no purpose$e
    │   ├── $b[${h4}No afterlife—so morals don’t matter$e
    │   └── $b[${h4}Communist spirit over human spirit$e
    └── $b[${t1} Actions/ $e
        ├── $b[${h3}1.Creating a Problem/$e
        │   └── $b[${h5}Creating Separation/$e
        │       ├── Class Struggle
        │       ├── Outside Enemy
        │       └── Spread Their Lies
        ├── $b[${h3}2.Solving that Problem/$e
        │   ├── $b[${h5}Killing and Torturing/$e
        │   │   ├── Take the Land
        │   │   ├── Eat the Rich
        │   │   ├── Smash Religion
        │   │   ├── Climb to the Top
        │   │   └── Coerce Other Free Countries
        │   └── (In the name of Liberation and the 'Greater Good')
        └── $b[${h3}3.Becoming the New Problem/$e
            ├── $b[${h5}Maintaining Their Power/$e
            │   ├── Censorship
            │   ├── "Education" (brainwash)
            │   ├── Border Control
            │   ├── Growing Paramilitary
            │   └── Minority Slaughter
            └── $b[${t1}Repeat Previous Steps$e

$b[${h1}CONFIGURATION:$e
    Customize persistent colors and styles in the config file.
    Config location: $configPath
    See GitHub page /black-ether for more details.
=================================================================
MIT License (c) 2025 Black-Ether (JoJo)

"@
}
Export-ModuleMember -Function Show-Help