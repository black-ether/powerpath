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

    $sRoot = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) ''

    # --- Help Output ---
    Write-Host "" # Start with a blank line

    # Use a Here-String for the main content block
    Write-Host @"
$b[${hl} PowerPath - Path & Command Bookmark Manager$e | Version RED.1
=================================================================
$b[${h1}DESCRIPTION:$e
    Manages persistent file/folder path bookmarks for your PowerShell sessions.

    Bookmarks are stored in `.csv` files (e.g., $b[${cmd}pp_list.csv$e, $b[${cmd}pp_list_groupname.csv$e)
    in the script's root directory. These are loaded as global variables
    (e.g., $b[${name}`$MyPath$e) when the companion script $b[${cmd}pp_loader.ps1$e is sourced into
    your profile or session.

    $b[${note}Two kinds of bookmarks:$e
    * $b[${code}Path bookmarks$e ($b[${cmd}pp_list.csv$e) point at files and folders.
    * $b[${code}Command bookmarks$e ($b[${cmd}data\commands\pp_commands.csv$e) store PowerShell
      scriptblocks that run on demand or as a workflow.

    $b[${note}Key Features:$e
    * Variables persist across PowerShell sessions (if loader is sourced).
    * Variable names are automatically derived from the file/folder name.
        ($b[${note}Special chars handled; may default to index. Use $b[${cmd}pp rename$e.$e)
    * Command variables use the name given with $b[${param}-N$e and can carry a
      condition predicate ($b[${cmd}pp set -when$e).
    * Commands run individually or as sequential/parallel workflows ($b[${cmd}pp run$e).
    * Checks for existing global variables to prevent overwrites; warns if a name
        is already taken.

=================================================================
$b[${h1}SUBCOMMANDS:$e

    $b[${h2}pp add$e [FLAGS|ARGS]$e 
        Adds a file or folder path bookmark.
        - $b[${cmd}pp add$e                     : Adds the $b[${note}current directory$e to the default list.
                                                  saved in $b[${cmd}pp_list.csv$e.
        - $b[${cmd}pp add <filename>$e          : Adds a file from the current directory.
                                       $b[${note}Use quotes for names with spaces: "my file.txt"$e
        - $b[${cmd}pp add "<fullpath>"$e        : Adds the specified file or folder path.
        - $b[${cmd}pp add -g <group>$e          : Adds the current directory to a $b[${code}specific group$e.
        - $b[${cmd}pp add <"path"> -g <group>$e : Adds the specified path to a $b[${code}specific group$e.
        - $b[${cmd}pp add -N <name> -c { <scriptblock> }$e [-g <group>] : Adds a command bookmark.
                                      Creates the global variable $b[${name}`$<name>$e and stores the
                                      scriptblock in $b[${cmd}pp_commands[_group].csv$e. A condition can be
                                      attached afterwards with $b[${cmd}pp set -when$e.
        $b[${note}Note:$e File/folder names with unsupported characters might initially get an
              index number (e.g., $b[${name}`$2$e) as variable name. Use $b[${cmd}pp rename$e.

    $b[${h2}pp list$e [FLAGS|ARGS]$e 
        Lists saved bookmarks.
        - $b[${cmd}pp list$e                    : Shows bookmarks in the $b[${note}default group$e.
        - $b[${cmd}pp list -g <group>$e         : Shows bookmarks in a $b[${code}specific group$e.
        - $b[${cmd}pp list -a$e                 : Lists all available $b[${note}groups$e and entry counts.
        - $b[${param}pp ls -colormode <1|2|3>$e   : Sets output color scheme (1: None, 2: Simple, 3: Advanced).
                                  $b[${note}Customize colors in $b[${code}.config/pp_settings.json$e.$e
        Commands ($b[${param}-lc$e):
        - $b[${cmd}pp ls -lc$e                  : Lists command bookmarks in the default file.
        - $b[${cmd}pp ls -lc -cg <group>$e      : Lists command bookmarks in a specific group.
        - $b[${cmd}pp ls -lc -a$e               : Lists command bookmarks from all files.
        $b[${note}Command rows show their condition status when one is set.$e

    $b[${h2}pp remove <index>$e
        Removes the bookmark at the specified $b[${index}<index>$e number.
        $b[${note}Important:$e This operates on the group that was $b[${note}*last listed*$e using $b[${cmd}pp list$e.

    $b[${h2}pp rename <index> <newname>$e
        Renames the bookmark variable at $b[${index}<index>$e to $b[${name}<newname>$e.
        $b[${note}Important:$e This also operates on the group that was $b[${note}*last listed*$e.

    $b[${h2}pp set -N <name> [-g <group>] -when '<expr>'$e
        Attaches a condition predicate to a command bookmark; an empty string clears it.
        The predicate runs before each execution, and a false or error result skips that
        command. It may reference bookmark variables.

    $b[${h2}pp run -cmd <target>[,<target>...] [FLAGS]$e
        Runs command bookmarks and/or command lists. A target resolves in this order:
        direct CSV path, then the $b[${name}`$<target>$e command variable, then
        $b[${cmd}pp_commands_<target>.csv$e; a match of more than one kind prompts you.
        - $b[${param}-b$e   : Stop the remaining items after a failure.
        - $b[${param}-pll$e : Run a list's commands in parallel (throttled).
        - $b[${param}-gva$e : Expose the caller's globals to the scriptblocks.
        - $b[${param}-i N$e : Repeat the whole run N times.

=================================================================
$b[${h1}STORAGE & GROUPS:$e
    $b[${cmd}pp_list.csv$e                        default path bookmarks
    $b[${cmd}pp_list_<group>.csv$e                    path group
    $b[${cmd}data\commands\pp_commands.csv$e           default command bookmarks
    $b[${cmd}pp_commands_<group>.csv$e                 command group (in data\commands\)
    $b[${cmd}pp_masterlist.csv$e                   derived group index; rebuilt by pp ls -a
    $b[${cmd}.config\pp_settings.json$e            colors and display settings

=================================================================
$b[${h1}USAGE EXAMPLES:$e
    $b[${note}# Add current folder to default list$e
    $b[${cmd}pp add$e

    $b[${note}# Add a specific folder$e
    $b[${cmd}pp add "F:\China"$e $b[${note}# Creates a variable like $b[${name}`$china$e$e

    $b[${note}# Add a specific folder to group$e
    $b[${cmd}pp add Taiwan -g country $e $b[${note}# Add `Taiwan` (exist in current dir) to `country` group.

    $b[${note}# Add a file, potentially needing rename if name has unsupported chars$e
    $b[${cmd}pp add "C:\Music\[Les Misérables | Do You Hear the People Sing").mp3"$e $b[${note}# Might become $b[${name}`$2$e$e

    $b[${note}# Rename the entry at index $b[${index}2$e (from last list) to $b[${name}`$8964$e$e
    $b[${cmd}pp rename$e $b[${index}2$e $b[${name}8964$e

    $b[${note}# Interact with other tools using the created variables$e
    $b[${cmd}es `$china content:truth$e $b[${note}# Search "truth" in F:\China with Everything (es.exe)$e
    $b[${cmd}rg -i freedom `$china$e $b[${note}# Search "freedom" in F:\China with Ripgrep (rg.exe)$e
    $b[${cmd}sls "justice" -Path (gci -Recurse -Include *.txt,*.py -File -Path `$china).FullName$e $b[${note}# Search "justice" in specific files within F:\China$e
    $b[${cmd}ii `$8964$e $b[${note}# Invoke-Item on the file now referenced by $b[${name}`$8964$e$e

    $b[${note}# Add a command bookmark (creates the global variable $b[${name}`$checkgit$e)$e
    $b[${cmd}pp add -N CheckGit -c { git status -s }$e

    $b[${note}# Attach a condition to a command$e
    $b[${cmd}pp set -N CheckGit -when '(git branch --show-current) -eq `"main`"'$e
    $b[${cmd}pp ls -lc$e

    $b[${note}# Run a workflow in parallel and repeat it$e
    $b[${cmd}pp run -cmd deploy -pll -b -i 3$e

=================================================================
$b[${h1}CONFIGURATION & CUSTOMIZATION:$e
    Output appearance, including colors and displayed information (size, path),
    can be customized in the $b[${cmd}.config/pp_settings.json$e file located in the
    script's root directory.

    $b[${note}Key Settings:$e
    * $b[${param}ColorMode:$e $b[${index}1$e (None), $b[${index}2$e (Simple), $b[${index}3$e (Advanced). Controls which color set to use.
    * $b[${param}DisplaySize:$e $b[${code}`$true$e/$b[${code}`$false$e. Show/hide file/folder size in list output. Per-run override: $b[${cmd}pp ls -ds 0$e (off) / $b[${cmd}-ds 1$e (on); the value is saved back to the config.
    * $b[${param}DisplayPath:$e $b[${code}`$true$e/$b[${code}`$false$e. Show/hide full path in list output.
    * $b[${param}SimpleColors:$e Defines 'EvenRow' and 'OddRow' background/foreground colors.
    * $b[${param}AdvancedColors:$e Defines specific colors for 'Index', 'Name', 'Size',
    and 'Path' columns for both even and odd rows.

    $b[${note}Colors use ANSI codes (e.g., "1;31" for bold red text). Combine up to$e
    $b[${note}three codes separated by semicolons (;). Refer to ANSI color code charts online.$e

$b[${cmd}Script Root - $sRoot $e
$b[${cmd}(Visit the official GitHub page with 'pp -h web'.)$e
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
    $note = "90m"            # Style for Notes
    $index = "1;37m"
    $name = "93m"            # Style for Variable names
    # --- Help Output ---
    Write-Host "" # Start with a blank line

    # Use a Here-String for the main content block
    Write-Host @"
$b[${hl} PowerPath - Path & Command Bookmark Manager$e | Version RED.1
=================================================================
$b[${h1}DESCRIPTION:$e
    A convenient bookmark manager for file/folder paths and reusable commands.

$b[${h1}SUBCOMMANDS:$e

    $b[${h2}pp add$e [FLAGS|ARGS]$e ➕
        Adds a file or folder path bookmark.
        - $b[${cmd}pp add$e                   : Adds current directory (`$PWD) to the default list.
        - $b[${cmd}pp add <name>$e            : Adds `$PWD with custom <name> (*).
        - $b[${cmd}pp add <filename>$e        : Adds file from current directory.
        - $b[${cmd}pp add <"path">$e          : Adds specified path w/ default name (quotes if spaces).
        - $b[${cmd}pp add "<path>" <name>$e   : Adds specified path with custom <name>.
        - $b[${cmd}pp add -g <group>$e        : Adds current directory to group.
        - $b[${cmd}pp add -N <name> -c { <scriptblock> }$e : Adds a command bookmark (creates `$<name>).

    $b[${h2}pp list$e [FLAGS|ARGS]$e 📋
        Lists saved bookmarks.
        - $b[${cmd}pp ls$e            : Shows default group bookmarks.
        - $b[${cmd}pp ls -g <group>$e$b$e : Shows bookmarks in a specific group.
        - $b[${cmd}pp ls -a$e         : Lists all available groups.
        - $b[${cmd}pp ls -lc$e$b$e    : Shows command bookmarks (-cg <group>, -a).

    $b[${h2}pp set$e -N <name> [-g <group>] -when '<expr>' 🎯
        Attaches a condition to a command bookmark; "" clears it.

    $b[${h2}pp run$e -cmd <name|list|file.csv>[,...] [-b] [-pll] [-gva] [-i N] ▶️
        Runs command bookmarks and lists; -pll runs them in parallel.

    $b[${h2}pp remove$e <index> ➖
        Removes the bookmark at the specified $b[${index}<index>$e.

    $b[${h2}pp rename$e <index> <newname> ✏️
        Renames the bookmark variable at $b[${index}<index>$e to $b[${name}<newname>$e.

$b[${cmd}(Use 'pp -h' for more detailed help.)$e
=================================================================
MIT License (c) 2025 Black-Ether (JoJo)
"@
}
Export-ModuleMember -Function Show-Help, Show-MinimalHelp
