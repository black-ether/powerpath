# ✨ PowerPath CLI Tools: Better Navigation, Better Bookmarks, Better Trees. ✨

**(Placeholder for Badges: License, Build Status, Version etc.)**

Tired of typing `cd`, `ls`, and dealing with long, messy paths in the CLI?PowerPath Tools offers a suite of three intuitive scripts (`asd`, `dsa`, `powerpath`) designed to significantly speed up your command-line navigation and path management workflow.

Whether you're a developer, sysadmin, or just someone who spends time in the terminal, these tools provide a faster, more convenient way to interact with your file system.

## 🚀 Key Features

* **⚡ Intuitive Fast Navigation:** Combine listing and changing directories with simple index numbers using `asd`.
* **📚 Persistent Path Bookmarks:** Save frequently used file or folder paths with `powerpath` and access them instantly via custom `$variable` names — even across sessions.
* **⚙️ Command & ScriptBlock Workflows:** Store reusable PowerShell commands as named global scriptblocks (`-c { ... }`) organized into logical groups with conditional execution (`-when`).
* **🔄 Multi-Threaded Batch Runner (`pp run`):** Execute single commands or entire pipelines sequentially or in parallel (`-pll`), with global variable access (`-gva`), fail-fast handling (`-b`), and telemetry.
* **🌲 Enhanced Tree View:** Explore directory structures with `dsa`, featuring depth control, advanced filtering, size display, and temporary indexed variables (`$1`, `$2`...) for quick command use within a session.
* **🎨 Fully Customizable:** All three tools support ANSI color customization to suit your style.
* **📦 Lightweight & Zero-Dependency:** Pure PowerShell scripts — just clone and add them to your profile.
* **🎯 Effortlessly Simple:** Simple commands that enhance, rather than replace, your existing workflow.

## 🛠️ The Tools


 1. **`PowerPath` (`pp`) (Persistent Path & Command Workflow Manager):** A smart bookmark manager and workflow automation runner. Save frequently used paths and commands/scriptblocks as persistent global variables (`$MyProject`, `$BuildScript`). Execute single commands or entire multi-threaded task pipelines with conditional execution (`pp set`) and a parallel batch runner (`pp run`).
 
2. **`asd` (Auto-Switch Directory - Alternate `ls` & `cd`):** Your new best friend for navigating folders. `asd` lists directory contents with index numbers — just type `asd <index>` to jump into a folder or open a file. It merges listing and navigation into one smooth flow, making the CLI feel like a keyboard-driven file explorer. Supports standard `cd` syntax (`..`, `~`, `\`) and can even navigate/ open files using `powerpath` & `dsa` indices!

3. **`dsa` (Directory Structure Analyzer - A Better Tree Viewer):** A powerful replacement for the `tree` command. `dsa` visualizes directory structures with features like depth limiting, filtering, sorting, and indexed output (`dsa -i`). These indices generate session-only global variables (`$1`, `$2`, etc.), so you can reference deep paths in commands without typing or copy-pasting.

## 📋 Prerequisites

* **PowerShell 7.0+** (Recommended; required for `ForEach-Object -Parallel` support in `pp run -pll`).
* Windows, Linux, or macOS.

## 🛠️ Installation & Setup

No complex installation — just a few quick steps!

1.  **Clone or Download:** Get the script files and place the main folder somewhere accessible on your system.
```bash
git clone <your-repo-url> C:\path\to\powerpath
```
2.  **Environment Path (Recommended):** Add the directory containing `asd.ps1`, `dsa.ps1`, and `pp.ps1` (e.g., `C:\path\to\powerpath`) to your User or System Environment `Path` variable. This allows you to run the commands from anywhere.
3.  **PowerShell Profile Setup:** To enable persistent path variables from `powerpath`, _dot-source_ the loader script in your PowerShell profile (`$PROFILE`):

```powershell
# Example line to add to your Microsoft.PowerShell_profile.ps1
. C:\path\to\powerpath\pp_loader.ps1
```

4.  **Official PowerPath Aliases (Optional but recommended):** Define shorter aliases in your profile for even quicker access. Here’s an example setup:

```powershell
# --- PowerPath Suite Aliases ---
function qwe  { pp list }                         # Quick list of default group
function qwelsa { pp list -a }                      # List all groups
function qwels { pp list -g ($args -join ' ') }   # List specific group
function qwea  { pp add -g ($args -join ' ') }    # Add to specific group
function qwerm { pp remove @args }
function qwern { pp rename @args }
# --- End PowerPath Suite Aliases ---

# Make sure to source the loader *after* these functions
. C:\path\to\powerpath\pp_loader.ps1
```

This setup will allows you to just type `qwels <groupname>` instead of `pp list -g <groupname>` `qwea <newgroup>` instead of `pp add -g <newgroup>`  well the qwe part seem longer than pp but it's actually much faster to type on the keyboard and easy to reach than pp( which requires right hand) and qwe is in very close to asd and dsa, make the whole tool set in one place on the keyboard. 

## 💻 Command Reference

---

### `PowerPath` (`pp`): Path Bookmarks & Command Workflows 📚

**PowerPath (`pp`)** is a lightweight, zero-dependency PowerShell CLI utility for managing persistent path bookmarks and automating complex, conditional command workflows.

It bridges the gap between passive filesystem navigation and active script orchestration—turning saved paths and PowerShell `[scriptblock]` definitions into persistent global variables (`$MyProject`, `$BuildScript`) and executable, multi-threaded task pipelines.

**Variable Handling:**
* Variables are persistent across sessions (when `pp_loader.ps1` is sourced in your profile).
* Path bookmarks generate global variables (e.g., `$api`) accessible throughout PowerShell.
* Command bookmarks generate callable global scriptblocks (e.g., `&$BuildApp`).
* Checks for existing global variables before creating; warns and skips if a name is taken.
* Use `pp rename` to customize.

#### 🚀 Quick Start

```powershell
# 1. Bookmark your current directory
pp add

# 2. Bookmark a specific path with a custom variable name and group
pp add -p "C:\Projects\BackendAPI" -N "api" -g "work"
cd $api

# 3. Bookmark a reusable PowerShell command
pp add -N "BuildApp" -c { dotnet build --configuration Release } -g "deploy"

# 4. Add an execution condition to the command
pp set -N "BuildApp" -g "deploy" -when 'Test-Path ".\src\App.csproj"'

# 5. Run the workflow list in parallel with global variable access
pp run -cmd "deploy" -pll -gva -b
```

#### 🛠️ Subcommands & Flag Reference

##### 1. `pp add` — Bookmark Paths & Commands ➕

Saves a filesystem path or a PowerShell `[scriptblock]` to persistent CSV storage and registers it as a global variable in your session.

###### Syntax
```powershell
# Add Path (Default / Current Directory)
pp add [[-Path] <string>] [-Group <string>]

# Add Path with Custom Name
pp add [-Path] <string> [-Name] <string> [-Group <string>]

# Add Command ScriptBlock
pp add -Name <string> -CommandScript <scriptblock> [-Group <string>]
```

###### Flags & Parameters

| Parameter | Alias | Type | Required | Description |
| :--- | :--- | :--- | :--- | :--- |
| `-Path` | `-p` | `string` | No* | Target directory or file path. Defaults to the current working directory (`$PWD.Path`). *Note: If you pass an unquoted string that doesn't exist on disk (e.g., `pp add mydir`), `pp` interprets it as a custom name for `$PWD`.* |
| `-Name` | `-N` | `string` | Yes (Commands / Named Paths) | The custom variable name to assign (e.g., `-N web` creates `$web`). Must follow valid PowerShell variable naming rules. |
| `-CommandScript` | `-c` | `scriptblock` | Yes (Commands) | A PowerShell scriptblock enclosed in curly braces `{ ... }` containing the command(s) to bookmark. |
| `-Group` | `-g` | `string` | No | Organizes the bookmark into a separate group CSV (`pp_list_<group>.csv` for paths, `pp_commands_<group>.csv` for commands). |

###### Examples
```powershell
# Save current directory with an auto-generated variable name
pp add

# Save current directory with a custom variable name '$frontend'
pp add frontend

# Save a specific folder to the 'infra' group as '$k8s'
pp add -p "D:\DevOps\Kubernetes" -N "k8s" -g "infra"

# Bookmark a command into the default command list as '$CheckGit'
pp add -N "CheckGit" -c { git status -s }

# Bookmark a command into the 'ci' group (overwrites if 'RunTests' already exists in 'ci')
pp add -N "RunTests" -c { Invoke-Pester -Output Detailed } -g "ci"
```

##### 2. `pp list` (or `pp ls`) — View Saved Bookmarks 📄

Displays saved path bookmarks (with optional directory/file size calculation and ANSI color themes) or saved command bookmarks. Running `pp list` caches the displayed index numbers in memory so you can reference them with `pp remove` or `pp rename`.

###### Syntax
```powershell
# List Paths
pp list [-Group <string>] [-All] [-ColorMode <1|2|3>]

# List Commands
pp list -ListCommands [-CommandGroupFilter <string>] [-All]
```

###### Flags & Parameters

| Parameter | Alias | Type | Description |
| :--- | :--- | :--- | :--- |
| `-Group` | `-g` | `string` | Displays path bookmarks belonging to the specified group (alias: `qwels <group>`). |
| `-All` | `-a` | `switch` | When listing paths, updates and displays the master list across all groups (alias: `qwelsa`). When used with `-lc`, lists commands from **all** command group CSV files instead of just the default file. |
| `-ListCommands` | `-lc` | `switch` | Switches the listing mode from filesystem paths to saved command scriptblocks (including their `Condition` expressions, if set). |
| `-CommandGroupFilter` | `-cg` | `string` | Used with `-lc` to display commands from a specific command group (e.g., `pp ls -lc -cg ci`). |
| `-ColorMode` | — | `int` (`1`, `2`, `3`) | Sets the terminal color theme for path listings and persists the choice to `.config\pp_settings.json`. |

###### Examples
```powershell
# List default saved paths
pp ls

# List paths in the 'work' group using ColorMode 2
pp ls -g work -ColorMode 2

# List commands in the default command list
pp ls -lc

# List commands in the 'deploy' group
pp ls -lc -cg deploy

# List all saved commands across every group
pp ls -lc -a
```

##### 3. `pp set` — Configure Conditional Execution ⚙️

Attaches, updates, or clears a boolean condition (`-when`) on a bookmarked command. During `pp run`, the condition is evaluated right before execution—if it evaluates to `$false`, the command is safely skipped (`SkippedCondition`).

###### Syntax
```powershell
pp set -Name <string> -Condition <string> [-Group <string>]
```

###### Flags & Parameters

| Parameter | Alias | Type | Required | Description |
| :--- | :--- | :--- | :--- | :--- |
| `-Name` | `-N` | `string` | Yes | The exact `CustomName` (case-sensitive) of the target command bookmark. |
| `-Condition` | `-when` | `string` | Yes | A PowerShell expression returning a truthy/falsy value, or a reference to another PowerPath command variable using `{$VarName}` syntax. Pass an empty string `""` to clear an existing condition. |
| `-Group` | `-g` | `string` | No | Specifies the command group containing the target command. Omit if the command is in the default list. |

###### Examples
```powershell
# Only run 'DeployProd' if the current git branch is 'main'
pp set -N "DeployProd" -g "deploy" -when '(git branch --show-current) -eq "main"'

# Use another PowerPath command variable ($IsDockerRunning) as a reusable predicate
pp add -N "IsDockerRunning" -c { [bool](Get-Process "Docker Desktop" -ErrorAction SilentlyContinue) }
pp set -N "StartContainers" -when '{$IsDockerRunning}'

# Remove/clear a condition from a command
pp set -N "DeployProd" -g "deploy" -when ""
```

##### 4. `pp run` — Execute Commands & Automation Workflows 🚀

Executes a single command variable, a named command group, multiple comma-separated lists, or a direct path to a `.csv` command file.

###### Syntax
```powershell
pp run [[-CmdListName] <string[]>] [-BreakOnError] [-Parallel] [-GlobalVariableAccess] [-RunTimeIteration <int>]
```

###### Flags & Parameters

| Parameter | Alias | Type | Description |
| :--- | :--- | :--- | :--- |
| `-CmdListName` | `-cmd` | `string[]` | One or more command list names, command variable names, or direct `.csv` file paths (supports arrays or comma-separated strings like `-cmd "build,test"`). Can also be passed positionally (`pp run deploy`). |
| `-BreakOnError` | `-b` | `switch` | **Fail-Fast Mode:** Immediately halts execution if any command fails. Remaining commands in the current list and any subsequent lists are marked as `Skipped` (`⚪`). Works across both sequential and parallel runs. |
| `-Parallel` | `-pll` | `switch` | Executes commands within a list concurrently using `ForEach-Object -Parallel` (with a throttle limit of `10` threads) and displays an indeterminate progress bar. |
| `-GlobalVariableAccess` | `-gva` | `switch` | Captures your current session's non-constant global variables (including your PowerPath path bookmarks like `$api` and command predicates) and injects them into parallel worker runspaces. |
| `-RunTimeIteration` | `-i` | `int` | Repeats the execution of the specified command(s) or list(s) $N$ times (`>= 1`). Useful for stress-testing, polling, or multi-pass builds. |

###### Input Resolution & Ambiguity Handling
When you run `pp run -cmd <target>`, PowerPath resolves `<target>` in the following order:
1. **Direct CSV Path:** Checks if `<target>` points to an existing `.csv` file.
2. **Command Variable:** Checks for a global variable named `$<target>` created by `pp add -c`.
3. **Command Group List:** Checks for `pp_commands_<target>.csv` in the command data directory.
4. **Ambiguity Prompt:** If both a command variable and a command list share the same name, `pp` interactively prompts you to choose which one to run.

###### Telemetry & Status Indicators
At the end of a list execution, `pp run` outputs a deterministic summary report sorted by original index:
* 🟢 **Success:** Command completed without terminating errors (displays execution duration in seconds).
* 🔴 **Failure:** Command threw an error (displays execution duration and error summary).
* ⚪ **Skipped / SkippedCondition:** Command was bypassed due to `-BreakOnError` or because its `-when` condition evaluated to `$false` (`C=F`) or failed to evaluate (`C=ERR`).

###### Examples
```powershell
# Run a single bookmarked command variable
pp run -cmd CheckGit

# Run multiple command lists sequentially and stop immediately on any failure
pp run -cmd "lint,unit-tests,build" -b

# Run a command list in parallel while giving worker threads access to your global $Path variables
pp run -cmd "sync-repos" -pll -gva

# Run a command list 5 times sequentially, breaking if any iteration fails
pp run -cmd "health-check" -i 5 -b

# Execute commands directly from a custom CSV file
pp run -cmd ".\scripts\custom_pipeline.csv" -pll
```

##### 5. `pp rename` & `pp remove` — Manage Existing Entries ✏️➖

Both commands operate on the **most recently listed view** (`pp list` for paths, or `pp list -lc` for commands).

###### Syntax
```powershell
pp rename [-Index] <int> [-NewName] <string>
pp remove [-Index] <int>
```

###### Parameters

| Parameter | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `-Index` | `int` | Yes | The `1`-based index number shown in the output of your last `pp list` or `pp list -lc` command. |
| `-NewName` | `string` | Yes (`rename`) | The new valid variable name to assign to the path or command. |

###### Examples
```powershell
# Managing Paths:
pp ls -g work          # 1. List the 'work' group to view indices
pp rename 2 backend    # 2. Rename index 2 to '$backend'
pp remove 3            # 3. Remove index 3 and re-index the remaining paths

# Managing Commands:
pp ls -lc -cg deploy   # 1. List commands in the 'deploy' group
pp rename 1 BuildProd  # 2. Rename command index 1 to '$BuildProd'
pp remove 2            # 3. Remove command index 2
```

##### 6. `pp help` — Built-in Documentation ❓

| Command / Flag | Alias | Description |
| :--- | :--- | :--- |
| `pp` | — | Displays minimal quick-reference usage instructions. |
| `pp help` / `pp -h` | `-Help` | Displays the full built-in help documentation in the terminal. |
| `pp -h web` | — | Opens the GitHub repository in your default web browser. |

#### ⚙️ Configuration & Storage Architecture

PowerPath stores all data in plain, human-readable CSV and JSON files:

* **Configuration (`.config/pp_settings.json`):** Controls `ColorMode` (`1`–`3`), `DisplaySize` (`true`/`false`), `DisplayPath` (`true`/`false`), and custom ANSI escape codes for `SimpleColors` and `AdvancedColors`.
* **Path Storage:** Stored as `pp_list.csv` (default) and `pp_list_<group>.csv` with columns `Index,Path,CustomName`.
* **Command Storage:** Stored in the `data/commands/` subdirectory as `pp_commands.csv` (default) and `pp_commands_<group>.csv` with columns `Index,CommandScript,CustomName,Condition`.

##### Color Customization (`-colormode`)

Configure colors and styles using ANSI codes in `.config/pp_settings.json`. Combine up to three codes separated by semicolons (`;`). See the _ANSI Color Code_ section for more details.

```JSON
{
  "ColorMode": 2, // 1 = None, 2 = Simple (use SimpleColors), 3 = Advanced (use AdvancedColors)
  "DisplaySize": true, // Show size info for each entry (e.g., "109 MB")
  "DisplayPath": true, // Show full path for each entry
  "SimpleColors": { // "Cybersea" theme
    "EvenRow": "30;106", // Cyan text on black background
    "OddRow": "30;46;7"  // Cyan text on green background, inverse style
  },
  "AdvancedColors": { // "Primary Punch" theme – vibrant and bold
    "EvenRow": {
      "Index": "1;41",      // Bold white text on red background
      "Name": "30;1;43",    // Bold black text on yellow background
      "Size": "44;90",      // Dim gray text on blue background
      "Path": "44;90"       // Same as size – gray on blue
    },
    "OddRow": { // Slightly lighter tones for alternating rows
      "Index": "1;101",     // Bold white on light red
      "Name": "30;1;103",   // Bold black on light yellow
      "Size": "90;104",     // Dim gray on light blue
      "Path": "90;104"      // Matches size
    }
  }
}
```

---

### `asd`: Fast Directory Navigator ⚡

Combines `ls` and `cd` with indexed navigation.

(“asd” stands for Auto-Switch Directory—also just really fast to type.)

**How it works:**  
Run `asd` to list files and folders with index numbers.  
Then use `asd <index>` to `cd` into a directory or open a file by 🔢index. (using Invoke-Item -LiteralPath) 
Full cd replacement, supports standard `cd` syntax too: `asd ..`, `asd ~`, `asd -`, etc.

**Flags:**

- `asd -a`: Temporarily display _all_ items (including hidden).
- `asd -df <0|1>`: Persistently hide (`0`) or show (`1`) files.
- `asd -dd <0|1>`: Persistently hide (`0`) or show (`1`) directories.
- `asd -sort <mode>`: Sort output. Keys:
    - `dm`, `dmd`: Date Modified Ascending, Descending (Default)
    - `dc`, 'dcd': Date Created Ascending, Descending
    - `la`, `lad`: Last Access Ascending, Descending
    - `t`: File Extension `s`: Size (largest first, includes folders)
    - 'n', 'nd': Name Ascending, Descending
- `asd <pp_index>`: If the argument is an index from the last `pp list` output, `asd` will navigate into that bookmarked directory.

**Configuration:**

Customize persistent display settings and colors in `.config/asd_settings.json`.

JSON

```JSON
{
  "display": {
    "files": 1,          // 1 = show, 0 = hide
    "directories": 1,    // 1 = show, 0 = hide
    "layoutMode": "fixed", // Choose between auto/fixed
    "fixedColumns": 4,  // Control the columns been listed 
    "showBorder": true,  // Show borders
    "showpath": true,    // Show current path header
    "showsize": true,    // Show total size footer
    "counter": true,     // Show file/folder count in footer
    "colors": {          // Uses standard PowerShell color names
      "border": "Blue",
      "index": "DarkYellow",
      "folder": "Gray",
      "file": "Cyan"
    }
  }
}
```

---

### `dsa`: A Better Tree Viewer 🌲 -  Directory Structure Analyzer

A powerful `tree` alternative with a unique index system, flexible sorting & filtering plus theme customization.


**Unique Index Label:**

- The `-i` flag creates temporary, session-only global variables (`$1`, `$2`, etc.).
- Useful for referencing items with long names during the current session.
- Supports using `asd [index]` for quick directory changes or file access.
- These variables are cleared when the PowerShell session ends. (Use `pp add` to save them permanently.)
- Before creating, it checks for existing global variables to avoid conflicts—if a name is taken, it warns and skips it.

 **Flags:**
 
`Basic Usage`
	- `dsa`: List contents of the current directory (depth 0).
	- `dsa -p <path>`: Run `dsa` on a specified path instead of the current directory.
	- `dsa -i`: Show index numbers and generate temporary, session-only global variables (`$1`, `$2`, ...). Supports using `asd [index]` for quick directory changes or file access.
	- `dsa -j`: JSON output.
`Display Options`
	- `-a`: Display hidden files and folders.
	- `-l [int]`: Set recursion depth limit (e.g., `-l 2` for current directory + 2 levels deep). Default `0` shows only the current folder.
	- `-gb <str>`: Group by the root level folders. Currently supports 'dma' (data modified ascending) and 'dmd' (descending). (Corrected syntax for flag argument, improved sentence structure, and added parentheses for clarity)
`Additional info Display`
	- `-s`: Display file and folder sizes.
	- `-sm`: Display LastWriteTime for each file/folder.
	- `-n`: Show summary statistics at the end.
	- `-f`: Show file/folder counts per directory.
`Filtering & Sorting`
	- `-xf <pattern>`: Exclude files by name using **regex**.
	- `-xd <pattern>`: Exclude directories by name using **wildcards**.
	- `-xdr <pattern>`: Exclude directories by name using **regex** (regular expressions).
	- `-sp <sortArgs>`: Sorting options (comma-separated, no spaces):
		- `df`: Directory First
		- `ff`: File First
		- `s`: Size Ascending
		- `sd`: Size Descending
		- `n`: Name Ascending
		- `nd`: Name Descending
		- `dm`: Date Modified Ascending
		- `dmd`: Date Modified Descending
		- `dc`: Date Created Ascending
		- `dcd`: Date Created Descending
		- `la`: Date Accessed Ascending
		- `lad`: Date Accessed Descending
		- `fp`: Full Path Ascending
		- `fpd`: Full Path Descending
		- `t`: Type (Extension) Ascending
		- `td`: Type (Extension) Descending


if you're an advanced user, you can also use `Sort-Object` syntax directly, as shown below:```
```powershell
dsa -sp @(@{Expression='PSIsContainer'; Descending=$true}, @{Expression='CalculatedSize'; Descending=$true}, 'Name')
```

`Color Customization`
	-  `dsa -c @('element', "color code")`: Set custom ANSI colors for output elements (e.g., `dsa -c @('files','96') -c @('index','93')`). Supported elements:
		- `meta`: Path, footer, size/file counts
		- `group`: Group text when using -gb
		- `folderM`: Main folders
		- `folderS`: Sub level folders
		- `file`: files
		- `indexN`: Index numbers
		- `indexB`: Index brackets
		- `lines`: Connecting lines
		- `slash`: (true/false) Forward slash next to opened folders
		- `dsa -reset`: Reset color settings to default.
- 

🎨**Color Customization:**
You can customize the color and style of the tree with ANSI codes either through the `-c` flag or in the configuration file at `\.config\dsa_settings.psd1`.
```powershell

dsa -c @('meta', '2;3;90')  # Dim, italic gray for path, size, and footer

dsa -c @('indexN', '37;44', 'indexB', '37;44')  # White text on blue background for index numbers and brackets

```
For more details, see the **ANSI Color Code** section.

**Configuration:**

Customize persistent display settings and colors in `.config/dsa_settings.psd1`.
```psd1
@{
    'file' = '[90m'
    'folderM' = '[1;30;42m'
    'folderS' = '[92m'
    'group' = '[1;92m'
    'indexB' = '[37;44m'
    'indexN' = '[37;44m'
    'line' = '[2;90m'
    'meta' = '[2;90m'
    'slash' = true
}

```
**Usage Example:**
```
# Basic listing

▶ dsa
	  testtree
		├── file1.txt
		├── file2.txt
		├── folder1
		└── folder2

▶ dsa -j > tree.json

▶ dsa -i -l 1
	testtree
	├── [1] file1.txt
	├── [2] file2.txt
	├── [3] folder1
	│   ├── [4] sub-fodler1-file1.txt
	│   ├── [5] sub-folder1
	│   └── [6] sub-folder2
	├── [7] folder2
	└── [8] tree.json
	
▶ asd 8 # opens tree.json
▶ rm $8 # remove tree.json
▶ asd 5 # change current directory into sub-folder1



    # Show hidden, level 3 depth, only dirs, show size, show summary, exclude txt/exe

    dsa -a -l 3 -d -s -n -e txt,exe

  

    # Show hidden, index items, exclude .git folder and all folders end with _cache, sort by file first size descending

    dsa -a -i -x .git,*_cache -sp ff,sd

  

    # Group by modification date (desc), sort directories first then by name descending

    dsa -gb dmd -sp df,nd

  

    # Set file color to green and index numbers to yellow for this run

    dsa -c @('files', '92') -c @('indexN', '93')

  

    # Reset colors to default

    dsa -r

  

    # Support Advanced  `Sort-Object` syntax :

    dsa -sp @(@{Expression='PSIsContainer'; Descending=`$true}, @{Expression='CalculatedSize'; Descending=`$true}, 'Name')

	# Support Advanced
```
`screenshot placeholder`
### ANSI Color Code

|   |   |   |   |   |   |   |
|---|---|---|---|---|---|---|
|**Code**|**Style**|**FG Code**|**BG Code**|**Color**|**FG Bright**|**BG Bright**|
|0|Reset|30|40|Black|90|100|
|1|Bold|31|41|Red|91|101|
|2|Dim/Faint|32|42|Green|92|102|
|3|Italic|33|43|Yellow|93|103|
|4|Underline|34|44|Blue|94|104|
|5|Blinking|35|45|Magenta|95|105|
|6|Inverse|36|46|Cyan|96|106|
|7|Hidden|37|47|White|97|107|
|8|Strikethrough|39|49|Default Color|||

---
---

## 📂 Directory Tree View

```
PowerPath/

├── asd.ps1
├── dsa.ps1
├── pp.ps1
├── pp_loader.ps1
├── .config
│   ├── asd_settings.json
│   ├── dsa_settings.psd1
│   └── pp_settings.json
└── Lib
    ├── ConfigHelper.psm1
    └── visual_utils

```
(tree view by dsa)


## 🤝 Contributing & License



MIT License

Copyright (c) 2025 Black-Ether (JoJo)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.


---