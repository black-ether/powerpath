# PowerPath (`pp`)

**PowerPath (`pp`)** is a lightweight, zero-dependency PowerShell CLI utility for managing persistent path bookmarks and automating complex, conditional command workflows. 

It bridges the gap between passive filesystem navigation and active script orchestration—turning saved paths and PowerShell `[scriptblock]` definitions into persistent global variables (`$MyProject`, `$BuildScript`) and executable, multi-threaded task pipelines.

---

## ✨ Key Features

* **Persistent Path Bookmarks:** Save frequently visited directories or files and access them instantly across PowerShell sessions via auto-generated global variables.
* **Command & ScriptBlock Bookmarks:** Store complex PowerShell commands or pipelines as named global scriptblocks (`-c { ... }`) organized into logical workflow groups.
* **Conditional Execution (`set`):** Attach dynamic PowerShell boolean expressions or reusable command predicates (`-when`) to commands so they execute only when specific conditions are met.
* **Multi-Threaded Batch Runner (`run`):** Execute single commands, entire workflow lists, or multiple CSV files sequentially or in parallel (`-pll`), complete with iteration loops (`-i`), fail-fast error handling (`-b`), and real-time telemetry.
* **Runspace Variable Bridge (`-gva`):** Automatically captures your current session's global variables (including your saved PowerPath directories) and injects them into isolated parallel runspaces.

---

## 📋 Prerequisites

* **PowerShell 7.0+** (Required for `ForEach-Object -Parallel` support in `pp run -pll`).
* Windows, Linux, or macOS.

---

## 🚀 Quick Start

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

---

## 🛠️ Command & Flag Reference

### 1. `pp add` — Bookmark Paths & Commands

Saves a filesystem path or a PowerShell `[scriptblock]` to persistent CSV storage and registers it as a global variable in your session.

#### Syntax
```powershell
# Add Path (Default / Current Directory)
pp add [[-Path] <string>] [-Group <string>]

# Add Path with Custom Name
pp add [-Path] <string> [-Name] <string> [-Group <string>]

# Add Command ScriptBlock
pp add -Name <string> -CommandScript <scriptblock> [-Group <string>]
```

#### Flags & Parameters

| Parameter | Alias | Type | Required | Description |
| :--- | :--- | :--- | :--- | :--- |
| `-Path` | `-p` | `string` | No* | Target directory or file path. Defaults to the current working directory (`$PWD.Path`). *Note: If you pass an unquoted string that doesn't exist on disk (e.g., `pp add mydir`), `pp` interprets it as a custom name for `$PWD`.* |
| `-Name` | `-N` | `string` | Yes (Commands / Named Paths) | The custom variable name to assign (e.g., `-N web` creates `$web`). Must follow valid PowerShell variable naming rules. |
| `-CommandScript` | `-c` | `scriptblock` | Yes (Commands) | A PowerShell scriptblock enclosed in curly braces `{ ... }` containing the command(s) to bookmark. |
| `-Group` | `-g` | `string` | No | Organizes the bookmark into a separate group CSV (`pp_list_<group>.csv` for paths, `pp_commands_<group>.csv` for commands). |

#### Examples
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

---

### 2. `pp list` (or `pp ls`) — View Saved Bookmarks

Displays saved path bookmarks or saved command bookmarks. Use `-ShowSize` (`-s`) to calculate and display file and folder sizes. Running `pp list` caches the displayed index numbers in memory so you can reference them with `pp remove` or `pp rename`.

#### Syntax
```powershell
# List Paths
pp list [-Group <string>] [-All] [-ColorMode <1|2|3>] [-ShowSize]

# List Commands
pp list -ListCommands [-CommandGroupFilter <string>] [-All]
```

#### Flags & Parameters

| Parameter | Alias | Type | Description |
| :--- | :--- | :--- | :--- |
| `-Group` | `-g` | `string` | Displays path bookmarks belonging to the specified group. |
| `-All` | `-a` | `switch` | When listing paths, updates and displays the master list across all groups. When used with `-lc`, lists commands from **all** command group CSV files instead of just the default file. |
| `-ListCommands` | `-lc` | `switch` | Switches the listing mode from filesystem paths to saved command scriptblocks (including their `Condition` expressions, if set). |
| `-CommandGroupFilter` | `-cg` | `string` | Used with `-lc` to display commands from a specific command group (e.g., `pp ls -lc -cg ci`). |
| `-ColorMode` | — | `int` (`1`, `2`, `3`) | Sets the terminal color theme for path listings and persists the choice to `.config\pp_settings.json`. |
| `-ShowSize` | `-s` | `switch` | Calculates and displays file and folder sizes for this listing. |

#### Examples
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

---

### 3. `pp set` — Configure Conditional Execution

Attaches, updates, or clears a boolean condition (`-when`) on a bookmarked command. During `pp run`, the condition is evaluated right before execution—if it evaluates to `$false`, the command is safely skipped (`SkippedCondition`).

#### Syntax
```powershell
pp set -Name <string> -Condition <string> [-Group <string>]
```

#### Flags & Parameters

| Parameter | Alias | Type | Required | Description |
| :--- | :--- | :--- | :--- | :--- |
| `-Name` | `-N` | `string` | Yes | The exact `CustomName` (case-sensitive) of the target command bookmark. |
| `-Condition` | `-when` | `string` | Yes | A PowerShell expression returning a truthy/falsy value, or a reference to another PowerPath command variable using `{$VarName}` syntax. Pass an empty string `""` to clear an existing condition. |
| `-Group` | `-g` | `string` | No | Specifies the command group containing the target command. Omit if the command is in the default list. |

#### Examples
```powershell
# Only run 'DeployProd' if the current git branch is 'main'
pp set -N "DeployProd" -g "deploy" -when '(git branch --show-current) -eq "main"'

# Use another PowerPath command variable ($IsDockerRunning) as a reusable predicate
pp add -N "IsDockerRunning" -c { [bool](Get-Process "Docker Desktop" -ErrorAction SilentlyContinue) }
pp set -N "StartContainers" -when '{$IsDockerRunning}'

# Remove/clear a condition from a command
pp set -N "DeployProd" -g "deploy" -when ""
```

---

### 4. `pp run` — Execute Commands & Automation Workflows

Executes a single command variable, a named command group, multiple comma-separated lists, or a direct path to a `.csv` command file.

#### Syntax
```powershell
pp run [[-CmdListName] <string[]>] [-BreakOnError] [-Parallel] [-GlobalVariableAccess] [-RunTimeIteration <int>]
```

#### Flags & Parameters

| Parameter | Alias | Type | Description |
| :--- | :--- | :--- | :--- |
| `-CmdListName` | `-cmd` | `string[]` | One or more command list names, command variable names, or direct `.csv` file paths (supports arrays or comma-separated strings like `-cmd "build,test"`). Can also be passed positionally (`pp run deploy`). |
| `-BreakOnError` | `-b` | `switch` | **Fail-Fast Mode:** Immediately halts execution if any command fails. Remaining commands in the current list and any subsequent lists are marked as `Skipped` (`⚪`). Works across both sequential and parallel runs. |
| `-Parallel` | `-pll` | `switch` | Executes commands within a list concurrently using `ForEach-Object -Parallel` (with a throttle limit of `10` threads) and displays an indeterminate progress bar. |
| `-GlobalVariableAccess` | `-gva` | `switch` | Captures your current session's non-constant global variables (including your PowerPath path bookmarks like `$api` and command predicates) and injects them into parallel worker runspaces. |
| `-RunTimeIteration` | `-i` | `int` | Repeats the execution of the specified command(s) or list(s) $N$ times (`>= 1`). Useful for stress-testing, polling, or multi-pass builds. |

#### Input Resolution & Ambiguity Handling
When you run `pp run -cmd <target>`, PowerPath resolves `<target>` in the following order:
1. **Direct CSV Path:** Checks if `<target>` points to an existing `.csv` file.
2. **Command Variable:** Checks for a global variable named `$<target>` created by `pp add -c`.
3. **Command Group List:** Checks for `pp_commands_<target>.csv` in the command data directory.
4. **Ambiguity Prompt:** If both a command variable and a command list share the same name, `pp` interactively prompts you to choose which one to run.

#### Telemetry & Status Indicators
At the end of a list execution, `pp run` outputs a deterministic summary report sorted by original index:
* 🟢 **Success:** Command completed without terminating errors (displays execution duration in seconds).
* 🔴 **Failure:** Command threw an error (displays execution duration and error summary).
* ⚪ **Skipped / SkippedCondition:** Command was bypassed due to `-BreakOnError` or because its `-when` condition evaluated to `$false` (`C=F`) or failed to evaluate (`C=ERR`).

#### Examples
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

---

### 5. `pp rename` & `pp remove` — Manage Existing Entries

Both commands operate on the **most recently listed view** (`pp list` for paths, or `pp list -lc` for commands).

#### Syntax
```powershell
pp rename [-Index] <int> [-NewName] <string>
pp remove [-Index] <int>
```

#### Parameters

| Parameter | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `-Index` | `int` | Yes | The `1`-based index number shown in the output of your last `pp list` or `pp list -lc` command. |
| `-NewName` | `string` | Yes (`rename`) | The new valid variable name to assign to the path or command. |

#### Examples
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

---

### 6. `pp help` — Built-in Documentation

| Command / Flag | Alias | Description |
| :--- | :--- | :--- |
| `pp` | — | Displays minimal quick-reference usage instructions. |
| `pp help` / `pp -h` | `-Help` | Displays the full built-in help documentation in the terminal. |
| `pp -h web` | — | Opens the GitHub repository in your default web browser. |

---

## ⚙️ Configuration & Storage Architecture

PowerPath stores all data in plain, human-readable CSV and JSON files so you can version-control or back up your workflows easily:

* **Configuration (`.config/pp_settings.json`):** Controls `ColorMode` (`1`–`3`), `DisplayPath` (`true`/`false`), and custom ANSI escape codes for `SimpleColors` and `AdvancedColors`.
* **Path Storage:** Stored as `pp_list.csv` (default) and `pp_list_<group>.csv` with columns `Index,Path,CustomName`.
* **Command Storage:** Stored in the `data/commands/` subdirectory as `pp_commands.csv` (default) and `pp_commands_<group>.csv` with columns `Index,CommandScript,CustomName,Condition`.

---

## 📄 License

Copyright 2025 Black-Ether (JoJo). Licensed under the **Apache License, Version 2.0**.
