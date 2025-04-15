function Show-Help {
    # ANSI Escape Codes & Styles
    $b = "$([char]0x1b)"      # ANSI Escape character
    $e = "$([char]0x1b)[0m"    # ANSI Reset code
    $hl = "1;37;41m" # Style for Title background (Bold White on Blue)
    $h1 = "1;30;43m"             # Style for H1 headers (Bold Green)
    $h2 = "1;37;44m"           # Style for H2 headers/parameters (Bold Cyan)
    $cmd = "1;33m"              # Style for Commands/Paths (Yellow)
    $param = "1;33m"            # Style for Parameters (Bright Blue)
    $note = "90m"             # Style for Notes (Bright Black/Gray)
    $index = "1;37m"           
    $name = "93m"             # Style for Variable names (Bright Yellow)
    $code = "37m"             # Style for Code examples/literals (White) # Added for consistency

    # --- Help Output ---
    Write-Host "" # Start with a blank line

    # Use a Here-String for the main content block
    Write-Host @"
$b[${hl} PowerPath - File/Folder Path Manager$e | Version RED.1
=================================================================
$b[${h1}DESCRIPTION:$e
    Manages persistent file/folder path bookmarks for your PowerShell sessions.

    Bookmarks are stored in `.csv` files (e.g., $b[${cmd}pp_list.csv$e, $b[${cmd}pp_list_groupname.csv$e)
    in the script's root directory. These are loaded as global variables
    (e.g., $b[${name}`$MyPath$e) when the companion script $b[${cmd}pp_loader.ps1$e is sourced into
    your profile or session.

    $b[${note}Key Features:$e
    * Variables persist across PowerShell sessions (if loader is sourced).
    * Variable names are automatically derived from the file/folder name.
        ($b[${note}Special chars handled; may default to index. Use $b[${cmd}pp rename$e.$e)
    * Checks for existing global variables to prevent overwrites; warns if a name
        is already taken.

=================================================================
$b[${h1}SUBCOMMANDS:$e

    $b[${h2}pp add$e [FLAGS|ARGS]$e 
        Adds a file or folder path bookmark.
        - $b[${cmd}pp add$e                     : Adds the $b[${note}current directory$e to the default list.
        - $b[${cmd}pp add <filename>$e          : Adds a file from the current directory.
                                       $b[${note}Use quotes for names with spaces: "my file.txt"$e
        - $b[${cmd}pp add "<fullpath>"$e        : Adds the specified file or folder path.
        - $b[${cmd}pp add -g <group>$e          : Adds the current directory to a $b[${code}specific group$e.
        - $b[${cmd}pp add <"path"> -g <group>$e : Adds the specified path to a $b[${code}specific group$e.
        $b[${note}Note:$e File/folder names with unsupported characters might initially get an
              index number (e.g., $b[${name}`$2$e) as variable name. Use $b[${cmd}pp rename$e.

    $b[${h2}pp list$e [FLAGS|ARGS]$e 
        Lists saved bookmarks.
        - $b[${cmd}pp list$e                    : Shows bookmarks in the $b[${note}default group$e.
        - $b[${cmd}pp list -g <group>$e         : Shows bookmarks in a $b[${code}specific group$e.
        - $b[${cmd}pp list -a$e                 : Lists all available $b[${note}groups$e and entry counts.
        - $b[${param}pp ls -colormode <1|2|3>$e   : Sets output color scheme (1: None, 2: Simple, 3: Advanced).
                                  $b[${note}Customize colors in $b[${code}.config/pp_settings.json$e.$e

    $b[${h2}pp remove <index>$e
        Removes the bookmark at the specified $b[${index}<index>$e number.
        $b[${note}Important:$e This operates on the group that was $b[${note}*last listed*$e using $b[${cmd}pp list$e.

    $b[${h2}pp rename <index> <newname>$e
        Renames the bookmark variable at $b[${index}<index>$e to $b[${name}<newname>$e.
        $b[${note}Important:$e This also operates on the group that was $b[${note}*last listed*$e.

=================================================================
$b[${h1}USAGE EXAMPLES:$e
    $b[${note}# Add current folder to default list$e
    $b[${cmd}pp add$e

    $b[${note}# Add a specific folder$e
    $b[${cmd}pp add "F:\China"$e $b[${note}# Creates a variable like $b[${name}`$china$e$e

    $b[${note}# Add a file, potentially needing rename if name has unsupported chars$e
    $b[${cmd}pp add "C:\Music\[Les Misérables | Do You Hear the People Sing").mp3"$e $b[${note}# Might become $b[${name}`$2$e$e

    $b[${note}# Rename the entry at index $b[${index}2$e (from last list) to $b[${name}`$8964$e$e
    $b[${cmd}pp rename$e $b[${index}2$e $b[${name}8964$e

    $b[${note}# Interact with other tools using the created variables$e
    $b[${cmd}es `$china content:truth$e $b[${note}# Search "truth" in F:\China with Everything (es.exe)$e
    $b[${cmd}rg -i freedom `$china$e $b[${note}# Search "freedom" in F:\China with Ripgrep (rg.exe)$e
    $b[${cmd}sls "justice" -Path (gci -Recurse -Include *.txt,*.py -File -Path `$china).FullName$e $b[${note}# Search "justice" in specific files within F:\China$e
    $b[${cmd}ii `$8964$e $b[${note}# Invoke-Item on the file now referenced by $b[${name}`$8964$e$e

=================================================================
$b[${h1}CONFIGURATION & CUSTOMIZATION:$e
    Output appearance, including colors and displayed information (size, path),
    can be customized in the $b[${cmd}.config/pp_settings.json$e file located in the
    script's root directory.

    $b[${note}Key Settings:$e
    * $b[${param}ColorMode:$e $b[${index}1$e (None), $b[${index}2$e (Simple), $b[${index}3$e (Advanced). Controls which color set to use.
    * $b[${param}DisplaySize:$e $b[${code}`$true$e/$b[${code}`$false$e. Show file/folder size in list output.
    * $b[${param}DisplayPath:$e $b[${code}`$true$e/$b[${code}`$false$e. Show full path in list output.
    * $b[${param}SimpleColors:$e Defines 'EvenRow' and 'OddRow' background/foreground colors.
    * $b[${param}AdvancedColors:$e Defines specific colors for 'Index', 'Name', 'Size',
    and 'Path' columns for both even and odd rows.

    $b[${note}Colors use ANSI codes (e.g., "1;31" for bold red text). Combine up to$e
    $b[${note}three codes separated by semicolons (;). Refer to ANSI color code charts online.$e
    
=================================================================
MIT License (c) 2025 Black-Ether (JoJo)

"@ # Ensure this @" is at the start of the line
    Write-Host "" # End with a blank line
}
function Show-MinimalHelp {
    # ANSI Escape Codes & Styles
    $b = "$([char]0x1b)"   # ANSI Escape character
    $e = "$([char]0x1b)[0m"   # ANSI Reset code
    $hl = "1;37;41m" # Style for Title background
    $h1 = "1;30;43m"        # Style for H1 headers
    $h2 = "1;37;44m"        # Style for H2 headers/parameters
    $cmd = "1;33m"           # Style for Commands/Paths
    $param = "1;33m"         # Style for Parameters
    $note = "90m"            # Style for Notes
    $index = "1;37m"
    $name = "93m"            # Style for Variable names
    # --- Help Output ---
    Write-Host "" # Start with a blank line

    # Use a Here-String for the main content block
    Write-Host @"
$b[${hl} PowerPath - File/Folder Path Manager$e | Version RED.1
=================================================================
$b[${h1}DESCRIPTION:$e
    Manages persistent file/folder path bookmarks.

$b[${h1}SUBCOMMANDS:$e

    $b[${h2}pp add$e [FLAGS|ARGS]$e ➕
        Adds a file or folder path bookmark.
        - $b[${cmd}pp add$e                   : Adds current directory (default list).
        - $b[${cmd}pp add <filename>$e        : Adds file from current directory.
        - $b[${cmd}pp add <"fullpath">$e      : Adds specified path.
        - $b[${cmd}pp add -g <group>$e        : Adds current directory to group.
        - $b[${cmd}pp add <path> -g <group>$e : Adds specified path to group.
        $b[${note}Note:$e May get index number (e.g., $b[${name}`$2$e); use $b[${cmd}pp rename$e.

    $b[${h2}pp list$e [FLAGS|ARGS]$e 📄
        Lists saved bookmarks.
        - $b[${cmd}pp ls$e            : Shows default group bookmarks.
        - $b[${cmd}pp ls -g <group>$e$b$e : Shows bookmarks in a specific group.
        - $b[${cmd}pp ls -a$e         : Lists all available groups.
        - $b[${cmd}pp ls -colormode <1|2|3>$e : Sets the list output color scheme 
                                    (1: None, 2: Simple, 3: Advanced.)

    $b[${h2}pp remove$e <index> ➖
        Removes the bookmark at the specified $b[${index}<index>$e.
        $b[${note}Important:$e Operates on the group last listed via $b[${cmd}pp list$e.

    $b[${h2}pp rename$e <index> <newname> ✏️
        Renames the bookmark variable at $b[${index}<index>$e to $b[${name}<newname>$e.
        $b[${note}Important:$e Also operates on the group last listed.

(Use 'pp -help web' to open the official GitHub page.) 
=================================================================
MIT License (c) 2025 Black-Ether (JoJo)
"@
}
Export-ModuleMember -Function Show-Help, Show-MinimalHelp
