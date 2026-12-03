function Test-IsValidVariableName {
    param([string]$Name)
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_-]*$')
}
function Get-PowerPathVariableInfo {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][int]$PathIndex,
        [Parameter()][string]$CustomName
    )
    if (-not [string]::IsNullOrWhiteSpace($CustomName)) {
        if (Test-IsValidVariableName -Name $CustomName) {
            return [PSCustomObject]@{ Name = $CustomName; Type = 'Custom' }
        }
    }
    $folderName = Split-Path -Leaf $Path
    if ([string]::IsNullOrWhiteSpace($folderName) -or $folderName -eq '\' -or $folderName -eq '/') {
        $folderName = "Path_$PathIndex"
    }
    if ([string]::IsNullOrWhiteSpace($folderName)) {
        $folderName = "$PathIndex"
    }
    if (Test-IsValidVariableName -Name $folderName) {
        return [PSCustomObject]@{ Name = $folderName; Type = 'FolderName' }
    }
    return [PSCustomObject]@{ Name = "$PathIndex"; Type = 'Index' }
}
function Split-PowerPathCsvLine {
    param([AllowEmptyString()][string]$Line)
    # Quote-aware single-line CSV splitter (header inspection and field-count
    # checks only - ConvertFrom-Csv remains the authority for row parsing).
    $fields = [System.Collections.Generic.List[string]]::new()
    $sb = [System.Text.StringBuilder]::new()
    $inQuotes = $false
    $unterminated = $false
    $i = 0
    $len = $Line.Length
    while ($i -lt $len) {
        $ch = $Line[$i]
        if ($inQuotes) {
            if ($ch -eq '"') {
                if ($i + 1 -lt $len -and $Line[$i + 1] -eq '"') { [void]$sb.Append('"'); $i += 2; continue }
                $inQuotes = $false; $i++; continue
            }
            [void]$sb.Append($ch); $i++; continue
        } else {
            if ($ch -eq '"') { $inQuotes = $true; $i++; continue }
            if ($ch -eq ',') { $fields.Add($sb.ToString()); [void]$sb.Clear(); $i++; continue }
            [void]$sb.Append($ch); $i++; continue
        }
    }
    if ($inQuotes) { $unterminated = $true }
    $fields.Add($sb.ToString())
    return [PSCustomObject]@{ Fields = $fields.ToArray(); UnterminatedQuote = $unterminated }
}
function Test-PowerPathDataFile {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [ValidateSet('Paths', 'Commands')][string]$Kind = 'Paths'
    )
    # Phase 5 validation contract. States:
    #   Missing - no such file (a normal, writable state)
    #   Empty   - whitespace-only content, or header-only with the expected
    #             column(s) present (a valid, empty data file)
    #   Valid   - parses as CSV and the expected column(s) are present
    #   Damaged - content that cannot be parsed as CSV, or that lacks the
    #             expected column(s) (for path files: 'Path'; for command
    #             files: 'CommandScript' and 'CustomName')
    $expected = if ($Kind -eq 'Paths') { @('Path') } else { @('CommandScript', 'CustomName') }
    $result = [PSCustomObject]@{ FilePath = $FilePath; Kind = $Kind; State = 'Missing'; Reason = 'File does not exist.'; Columns = @() }
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        return $result
    }
    $content = $null
    try {
        $content = Get-Content -LiteralPath $FilePath -Raw -Encoding UTF8 -ErrorAction Stop
    } catch {
        $result.State = 'Damaged'; $result.Reason = "File could not be read: $($_.Exception.Message)"
        return $result
    }
    if ([string]::IsNullOrWhiteSpace($content)) {
        $result.State = 'Empty'; $result.Reason = 'File is empty or whitespace only.'
        return $result
    }
    $rows = $null
    try {
        $rows = @($content | ConvertFrom-Csv -Delimiter ',' -ErrorAction Stop)
    } catch {
        $result.State = 'Damaged'; $result.Reason = "CSV parse failed: $($_.Exception.Message)"
        return $result
    }
    $columns = @()
    if ($rows.Count -gt 0) {
        $columns = @($rows[0].PSObject.Properties.Name)
    } else {
        $firstLine = @($content -split "`r`n|`n|`r" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
        if ($firstLine.Count -gt 0) {
            $columns = @((Split-PowerPathCsvLine -Line $firstLine[0]).Fields | ForEach-Object { $_.Trim() })
        }
    }
    $result.Columns = $columns
    $missing = @($expected | Where-Object { $columns -notcontains $_ })
    if ($missing.Count -gt 0) {
        $result.State = 'Damaged'; $result.Reason = "Missing expected column(s): $($missing -join ', ')."
        return $result
    }
    if ($rows.Count -eq 0) {
        $result.State = 'Empty'; $result.Reason = 'Header only; no data rows.'
        return $result
    }
    $result.State = 'Valid'; $result.Reason = 'OK'
    return $result
}
function Get-PowerPathBackupFiles {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $dir = Split-Path -Path $FilePath -Parent
    if ([string]::IsNullOrEmpty($dir)) { $dir = '.' }
    $name = [System.IO.Path]::GetFileName($FilePath)
    return @(Get-ChildItem -LiteralPath $dir -Filter "$name.bak-*" -File -ErrorAction SilentlyContinue | Sort-Object Name)
}
function Get-PowerPathNewestBackup {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $backups = @(Get-PowerPathBackupFiles -FilePath $FilePath)
    if ($backups.Count -gt 0) { return $backups[$backups.Count - 1].FullName }
    return $null
}
function Backup-PowerPathDataFile {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [int]$Keep = 10
    )
    # Timestamped snapshot alongside the data file; newest $Keep retained.
    # Skips the copy when the newest backup is already byte-identical, so
    # unchanged sessions do not churn the rotation. Never throws.
    try {
        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return }
        $backups = @(Get-PowerPathBackupFiles -FilePath $FilePath)
        if ($backups.Count -gt 0) {
            $newest = $backups[$backups.Count - 1]
            $sameHash = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256 -ErrorAction Stop).Hash -eq
                        (Get-FileHash -LiteralPath $newest.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
            if ($sameHash) { return }
        }
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
        $backupPath = "$FilePath.bak-$stamp"
        $n = 0
        while (Test-Path -LiteralPath $backupPath) { $n++; $backupPath = "$FilePath.bak-$stamp-$n" }
        Copy-Item -LiteralPath $FilePath -Destination $backupPath -ErrorAction Stop
        $backups = @(Get-PowerPathBackupFiles -FilePath $FilePath)
        if ($backups.Count -gt $Keep) {
            $backups | Select-Object -First ($backups.Count - $Keep) | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    } catch {
        Write-Verbose "PowerPath backup of '$FilePath' failed: $($_.Exception.Message)"
    }
}
function Register-PowerPathSessionBackup {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    # Returns $true exactly once per session per file (the caller then snapshots).
    if ($null -eq $global:PowerPath_SessionBackups) { $global:PowerPath_SessionBackups = @{} }
    $key = $FilePath
    try { $key = [System.IO.Path]::GetFullPath($FilePath) } catch { }
    if ($global:PowerPath_SessionBackups.ContainsKey($key)) { return $false }
    $global:PowerPath_SessionBackups[$key] = $true
    return $true
}
function Invoke-PowerPathSessionBackup {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [ValidateSet('Paths', 'Commands')][string]$Kind = 'Paths'
    )
    # Validate first, snapshot second (Jojo's session-backup design): only a
    # file that validates (Valid or Empty) is snapshotted, once per session.
    if (-not (Register-PowerPathSessionBackup -FilePath $FilePath)) { return }
    $state = Test-PowerPathDataFile -FilePath $FilePath -Kind $Kind
    if ($state.State -eq 'Valid' -or $state.State -eq 'Empty') {
        Backup-PowerPathDataFile -FilePath $FilePath
    }
}
function Write-PowerPathDamagedFileWarning {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string]$Reason = ''
    )
    # Once per session per file - pp loads the default file at startup and
    # again inside list/add, and one alert per session is the signal.
    if ($null -eq $global:PowerPath_DamagedWarned) { $global:PowerPath_DamagedWarned = @{} }
    $key = $FilePath
    try { $key = [System.IO.Path]::GetFullPath($FilePath) } catch { }
    if ($global:PowerPath_DamagedWarned.ContainsKey($key)) { return }
    $global:PowerPath_DamagedWarned[$key] = $true
    $msg = "PowerPath data file '$FilePath' looks damaged and was treated as empty."
    if (-not [string]::IsNullOrWhiteSpace($Reason)) { $msg += " ($Reason)" }
    $newest = Get-PowerPathNewestBackup -FilePath $FilePath
    if ($newest) {
        $msg += " The newest good backup is '$newest' - copy it over the damaged file to restore your bookmarks."
    } else {
        $msg += " No backup of this file exists yet."
    }
    Write-Warning $msg
}
function Assert-PowerPathFileWritable {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [ValidateSet('Paths', 'Commands')][string]$Kind = 'Paths'
    )
    # Phase 5 refuse-to-overwrite gate for data files: a Damaged file is
    # never modified. The damaged content is preserved aside (once per distinct
    # content) and the refusal names the newest good backup, if any. -Kind
    # defaults to 'Paths' (the original call sites are unchanged); command
    # mutations pass -Kind 'Commands' (Command WS3 guard parity).
    $state = Test-PowerPathDataFile -FilePath $FilePath -Kind $Kind
    if ($state.State -ne 'Damaged') { return $true }
    $preservedPath = $null
    try {
        $hash = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256 -ErrorAction Stop).Hash
        $dir = Split-Path -Path $FilePath -Parent
        if ([string]::IsNullOrEmpty($dir)) { $dir = '.' }
        $name = [System.IO.Path]::GetFileName($FilePath)
        $existing = @(Get-ChildItem -LiteralPath $dir -Filter "$name.damaged-*" -File -ErrorAction SilentlyContinue |
            Where-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash -eq $hash } | Select-Object -First 1)
        if ($existing.Count -gt 0) {
            $preservedPath = $existing[0].FullName
        } else {
            $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
            $preservedPath = "$FilePath.damaged-$stamp"
            Copy-Item -LiteralPath $FilePath -Destination $preservedPath -ErrorAction Stop
        }
    } catch {
        $preservedPath = $null
    }
    $msg = "Refusing to modify '$FilePath': the file looks damaged ($($state.Reason)) and overwriting it could destroy your bookmarks."
    if ($preservedPath) { $msg += " The damaged file has been preserved as '$preservedPath'." }
    $newest = Get-PowerPathNewestBackup -FilePath $FilePath
    if ($newest) {
        $msg += " To recover, copy the newest good backup '$newest' over '$FilePath', then run the command again."
    } else {
        $msg += " No backup of this file exists; repair or replace the file manually, then run the command again."
    }
    Write-Error $msg
    return $false
}
function Resolve-PowerPathRowIndices {
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Rows)
    # Phase 5 healing rule (E4-08/E4-12/E4-13), shared by Get-PowerPathMappings
    # and by remove/rename's snapshot verification so both sides always use the
    # same lens. Annotates each raw CSV row (file order) in place with:
    #   EffectiveIndex - the index the row answers to, or $null if the row does
    #                    not participate (no 'Path' column, empty Path, or a
    #                    duplicate Path - first occurrence wins, as before)
    #   IndexHealed    - $true when EffectiveIndex was assigned by healing
    # Participating rows keep a valid stored Index (>= 1) exactly as stored -
    # duplicates included (R6 semantics are preserved). Every other
    # participating row is healed to its 1-based position among the
    # participating rows, or the smallest unused positive integer when that
    # position is already taken by a stored index.
    $participating = [System.Collections.Generic.List[object]]::new()
    $seenPaths = @{}
    foreach ($row in $Rows) {
        $eff = $null
        $healed = $false
        if ($null -ne $row -and $row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path) -and -not $seenPaths.ContainsKey($row.Path)) {
            $seenPaths[$row.Path] = $true
            $participating.Add($row)
            if ($row.PSObject.Properties.Name -contains 'Index' -and $row.Index -match '^\d+$' -and ([int]$row.Index) -ge 1) {
                $eff = [int]$row.Index
            } else {
                $healed = $true
            }
        }
        $row | Add-Member -NotePropertyName EffectiveIndex -NotePropertyValue $eff -Force
        $row | Add-Member -NotePropertyName IndexHealed -NotePropertyValue $healed -Force
    }
    $usedIndices = @{}
    foreach ($row in $participating) {
        if ($null -ne $row.EffectiveIndex) { $usedIndices[[int]$row.EffectiveIndex] = $true }
    }
    $position = 0
    foreach ($row in $participating) {
        $position++
        if ($row.IndexHealed) {
            $candidate = $position
            if ($usedIndices.ContainsKey($candidate)) {
                $candidate = 1
                while ($usedIndices.ContainsKey($candidate)) { $candidate++ }
            }
            $row.EffectiveIndex = $candidate
            $usedIndices[$candidate] = $true
        }
    }
    return $Rows
}
function Get-PowerPathMappings {
    param([string]$FilePath = $Global:PowerPath_DataFile)
    $mappings = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path $FilePath)) {
        return $mappings
    }
    # Phase 5 (E4-04): a Damaged file is surfaced loudly and treated as empty -
    # never silently - and is never snapshotted. A healthy file is snapshotted
    # once per session (the loader normally does this at shell startup; this
    # covers sessions where the loader did not run).
    $fileState = Test-PowerPathDataFile -FilePath $FilePath -Kind 'Paths'
    if ($fileState.State -eq 'Damaged') {
        Write-PowerPathDamagedFileWarning -FilePath $FilePath -Reason $fileState.Reason
        return $mappings
    }
    if (Register-PowerPathSessionBackup -FilePath $FilePath) {
        Backup-PowerPathDataFile -FilePath $FilePath
    }
    try {
        $fileContent = Get-Content $FilePath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if (![string]::IsNullOrWhiteSpace($fileContent)) {
            $csvData = @($fileContent | ConvertFrom-Csv -Delimiter ',' -ErrorAction Stop)
            if ($null -ne $csvData -and $csvData -isnot [array]) {
                $csvData = @($csvData)
            }
            if ($null -ne $csvData -and $csvData.Count -gt 0) {
                # Phase 5: indices are resolved through the shared healing
                # lens - rows with a missing/non-numeric/zero stored Index get
                # a usable positional number (flagged IndexHealed) instead of
                # displaying as 0 and being untargetable.
                $null = Resolve-PowerPathRowIndices -Rows $csvData
                # Phase 5 (E4-06/E4-07): warn - never reject - on rows whose raw
                # shape is suspicious: more fields than the header (an unquoted
                # comma shifting the columns) or a truncated final line. The
                # line<->row mapping is only attempted when the non-empty line
                # count and the parsed row count line up exactly; otherwise the
                # file is left alone rather than risk a wrong or false warning.
                # Row numbers in the messages are file line numbers (header = 1).
                # Each warning fires once per session per row.
                try {
                    $rawLines = @($fileContent -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    if ($rawLines.Count -ge 2 -and $csvData.Count -eq ($rawLines.Count - 1)) {
                        $headerCount = (Split-PowerPathCsvLine -Line $rawLines[0]).Fields.Count
                        if ($null -eq $global:PowerPath_SuspiciousWarned) { $global:PowerPath_SuspiciousWarned = @{} }
                        for ($li = 1; $li -lt $rawLines.Count; $li++) {
                            $lineInfo = Split-PowerPathCsvLine -Line $rawLines[$li]
                            $warnKind = $null
                            $warnText = $null
                            if ($lineInfo.Fields.Count -gt $headerCount) {
                                $warnKind = 'extra-fields'
                                $warnText = "Row $($li + 1) in '$FilePath' has $($lineInfo.Fields.Count) fields but the header has $headerCount - extra values are ignored and the columns may be shifted (an unquoted comma in a value is the usual cause). It was read as path '$($csvData[$li - 1].Path)'."
                            } elseif ($li -eq ($rawLines.Count - 1) -and ($lineInfo.Fields.Count -lt $headerCount -or $lineInfo.UnterminatedQuote)) {
                                $warnKind = 'truncated-tail'
                                $quoteNote = if ($lineInfo.UnterminatedQuote) { ' and an unterminated quote' } else { '' }
                                $warnText = "The last row (row $($li + 1)) in '$FilePath' looks truncated - it has $($lineInfo.Fields.Count) of $headerCount fields$quoteNote. It was read as path '$($csvData[$li - 1].Path)'; check the end of the file."
                            }
                            if ($null -ne $warnKind) {
                                # Key includes the raw line: repeat loads of the same
                                # file stay quiet, but a different corruption at the
                                # same row still warns.
                                $warnKey = "$FilePath|$($li + 1)|$warnKind|$($rawLines[$li])"
                                if (-not $global:PowerPath_SuspiciousWarned.ContainsKey($warnKey)) {
                                    $global:PowerPath_SuspiciousWarned[$warnKey] = $true
                                    Write-Warning $warnText
                                }
                            }
                        }
                    }
                } catch { }
                foreach ($row in $csvData) {
                    if ($null -ne $row.EffectiveIndex) {
                        $customName = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                        $varInfo = Get-PowerPathVariableInfo -Path $row.Path -PathIndex $row.EffectiveIndex -CustomName $customName
                        $mappings.Add([PSCustomObject]@{
                            Index      = $row.EffectiveIndex
                            Path       = $row.Path
                            CustomName = $customName
                            VariableInfo = $varInfo
                            IndexHealed = $row.IndexHealed
                        })
                    }
                }
            }
        }
    } catch {
        Write-Error "Failed to read or parse '$FilePath'. Error: $($_.Exception.Message)"
    }
    return $mappings
}
function New-PowerPathTempPath {
    param([Parameter(Mandatory = $true)][string]$TargetPath)
    $dir = Split-Path -Path $TargetPath -Parent
    if ([string]::IsNullOrEmpty($dir)) { $dir = '.' }
    $name = [System.IO.Path]::GetFileName($TargetPath)
    return (Join-Path -Path $dir -ChildPath "$name.tmp-$([guid]::NewGuid().ToString('N'))")
}
function Complete-PowerPathAtomicSwap {
    param(
        [Parameter(Mandatory = $true)][string]$TempPath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )
    # File.Move with overwrite is an atomic same-volume rename (rename(2) on
    # Unix; MoveFileEx REPLACE_EXISTING on Windows), for both the first-write
    # and replace cases. A reader never sees a torn file. (File.Replace with a
    # null backup path throws on .NET Core, so it is not used.)
    [System.IO.File]::Move($TempPath, $TargetPath, $true)
}
function Write-PowerPathLinesAtomic {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter()][AllowEmptyCollection()][string[]]$Lines = @()
    )
    $tempPath = New-PowerPathTempPath -TargetPath $Path
    try {
        if ($Lines.Count -gt 0) {
            $Lines | Set-Content -Path $tempPath -Encoding UTF8 -Force -ErrorAction Stop
        } else {
            New-Item -Path $tempPath -ItemType File -Force -ErrorAction Stop | Out-Null
        }
        Complete-PowerPathAtomicSwap -TempPath $tempPath -TargetPath $Path
    } catch {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
        throw
    }
}
function Set-PowerPathGlobalVariable {
    param(
        [Parameter(Mandatory = $true)][PSCustomObject]$Mapping,
        [Parameter()][string]$Source = "powerpath script"
    )
    if ($null -eq $Mapping -or $null -eq $Mapping.VariableInfo -or [string]::IsNullOrEmpty($Mapping.VariableInfo.Name)) {
        return
    }
    $varName = $Mapping.VariableInfo.Name
    $Path = $Mapping.Path
    $existingVar = Get-Variable -Scope Global -Name $varName -ErrorAction SilentlyContinue
    if (-not $existingVar -or $existingVar.Value -eq $Path) {
        try {
            Set-Variable -Scope Global -Name $varName -Value $Path -Force -ErrorAction Stop
        } catch { }
    }
}
function Invoke-CommandTracked {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [ValidateNotNull()]
        [PSCustomObject]$CommandInfo,
        [Parameter(Mandatory=$false)]
        [bool]$CaptureOutput = $true,
        [Parameter(Mandatory=$false)]
        [switch]$Strict
    )
    $result = $CommandInfo | Select-Object *
    $result | Add-Member -MemberType NoteProperty -Name Status -Value 'Failure' -Force 
    $result | Add-Member -MemberType NoteProperty -Name StartTime -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name EndTime -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name Duration -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name Output -Value $null -Force
    $result | Add-Member -MemberType NoteProperty -Name ErrorRecord -Value $null -Force
    if (-not $result.PSObject.Properties.Name.Contains('RuntimeIndex')) {
        $result | Add-Member -MemberType NoteProperty -Name RuntimeIndex -Value 1 -Force
    }
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $result.StartTime = Get-Date
    $capturedOutput = if ($CaptureOutput) { @() } else { $null }
    $powershellError = $null
    try {
        if ([string]::IsNullOrWhiteSpace($result.CommandString)) {
            throw "CommandString cannot be null or empty."
        }
        $scriptBlock = [ScriptBlock]::Create($result.CommandString)
        $Error.Clear()
        # Strict mode only: start the step from a clean native exit code, so a
        # non-zero native exit during THIS step is observable afterwards (the
        # global $LASTEXITCODE otherwise keeps whatever an earlier step or an
        # earlier run left behind). Default mode never touches it.
        if ($Strict) { $global:LASTEXITCODE = 0 }
        Write-Verbose "Executing: $($result.CommandString)"
        if ($CaptureOutput) {
            $capturedOutput = & $scriptBlock 2>&1
        } else {
            & $scriptBlock 2>&1 | Out-Null
        }
        $powershellError = @($Error) 
        if ($? -and $powershellError.Count -eq 0) {
            $result.Status = 'Success'
            Write-Verbose "Command Success (Index: $($result.OriginalIndex))"
        } else {
            $result.Status = 'Failure' 
            if ($powershellError.Count -gt 0) {
                 $result.ErrorRecord = $powershellError | Where-Object { $null -ne $_.Exception  } | Select-Object -First 1
                 if($null -eq $result.ErrorRecord) {
                    $result.ErrorRecord = $powershellError[0]
                 }
                 Write-Verbose "Command Failure (Index: $($result.OriginalIndex)). Error: $($result.ErrorRecord.Exception.Message)"
            } else {
                 $result.ErrorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.Exception]::new("Command failed (`$?=false`) but `$Error was empty."),
                        "CommandImplicitFailure",
                        [System.Management.Automation.ErrorCategory]::NotSpecified,
                        $result.CommandString
                    )
                 Write-Verbose "Command Failure (Index: $($result.OriginalIndex)). `$?=false` but `$Error was empty."
            }
        }
        # --- Strict mode (opt-in via -Strict): soft failures count as failures ---
        # Runs only after the default verdict above, and only flips a Success.
        # With -Strict off this block never executes and the default behaviour
        # is exactly as before. Two extra signals are checked:
        #   1. ErrorRecords in the captured output. The step runs with 2>&1, so
        #      Write-Error / non-terminating errors land in the captured output
        #      as ErrorRecord objects; they do NOT surface in this function's
        #      $Error check above (verified empirically - that is why the
        #      default verdict reports them as Success today).
        #   2. A non-zero $LASTEXITCODE at the end of the step (the step was
        #      started from a clean 0 above, so this is this step's own last
        #      native exit code; a later native success in the same step
        #      overwrites an earlier failure - last native exit wins).
        if ($Strict -and $result.Status -eq 'Success') {
            $strictErrorRecord = $null
            if ($CaptureOutput -and $null -ne $capturedOutput) {
                $strictErrorRecord = @($capturedOutput) | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | Select-Object -First 1
            }
            $strictNativeFailed = ($null -ne $global:LASTEXITCODE -and $global:LASTEXITCODE -ne 0)
            if ($null -ne $strictErrorRecord -or $strictNativeFailed) {
                $result.Status = 'Failure'
                if ($null -ne $strictErrorRecord) {
                    $result.ErrorRecord = $strictErrorRecord
                    Write-Verbose "Command Failure (Index: $($result.OriginalIndex)). Strict mode: error record in step output: $($strictErrorRecord.Exception.Message)"
                } else {
                    $result.ErrorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.Exception]::new("Native command exited with code $global:LASTEXITCODE (strict mode)."),
                        "CommandNativeExitFailure",
                        [System.Management.Automation.ErrorCategory]::NotSpecified,
                        $result.CommandString
                    )
                    Write-Verbose "Command Failure (Index: $($result.OriginalIndex)). Strict mode: native exit code $global:LASTEXITCODE."
                }
            }
        }
    } catch {
        Write-Verbose "Caught Exception during execution attempt (Index: $($result.OriginalIndex)). Error: $($_.Exception.Message)"
        $result.Status = 'Failure'
        if ($null -eq $result.ErrorRecord) {
             $result.ErrorRecord = $_
        }
    } finally {
        $stopwatch.Stop()
        $result.EndTime = Get-Date
        $result.Duration = $stopwatch.Elapsed
        if ($CaptureOutput) {
            $result.Output = $capturedOutput
        }
    }
    return $result
}
function Set-PowerPathList {
    param (
        [System.Collections.Generic.List[object]]$reindexedMappings,
        [string]$targetDataFile,
        [switch]$Group
    )
    try {
        # Atomic save (Phase 5): export to a temp file in the same directory,
        # then swap it into place — an interrupted save can never tear the CSV.
        $tempDataFile = New-PowerPathTempPath -TargetPath $targetDataFile
        try {
            $reindexedMappings | Select-Object Index, Path, CustomName |
                Export-Csv -Path $tempDataFile -NoTypeInformation -Encoding UTF8 -Delimiter ',' -Force -ErrorAction Stop
            Complete-PowerPathAtomicSwap -TempPath $tempDataFile -TargetPath $targetDataFile
        } catch {
            Remove-Item -LiteralPath $tempDataFile -Force -ErrorAction SilentlyContinue
            throw
        }
        $mappingsForGlobalCache = [System.Collections.Generic.List[object]]::new()
        foreach ($mapping in $reindexedMappings) {
            $varInfo = Get-PowerPathVariableInfo -Path $mapping.Path -PathIndex $mapping.Index -CustomName $mapping.CustomName
            $mappingObj = [PSCustomObject]@{
                Path         = $mapping.Path
                VariableInfo = $varInfo
            }
            Set-PowerPathGlobalVariable -Mapping $mappingObj
            $cacheObj = [PSCustomObject]@{
                Index        = $mapping.Index
                Path         = $mapping.Path
                CustomName   = $mapping.CustomName
                VariableInfo = $varInfo 
            }
            $mappingsForGlobalCache.Add($cacheObj)
        }
        if (-not $Group) {
            $global:powerpathMappings = $mappingsForGlobalCache
            Write-Debug "Updated global:powerpathMappings cache for default list." 
        }
    } catch {
        Write-Error "Failed to export/update: $($_.Exception.Message)"
    }
}
function Update-MasterList {
    param(
        [Parameter(Mandatory=$true)]
        [string]$StorageDirectory 
    )
    $masterFile = Join-Path -Path $StorageDirectory -ChildPath "pp_masterlist.csv" 
    $groupData = Get-ChildItem -Path $StorageDirectory -Filter "pp_list*.csv" | 
        Where-Object { 
            $_.Name -ne 'pp_masterlist.csv' -and 
            ($_.Name -eq 'pp_list.csv' -or $_.Name -like 'pp_list_*') 
        } |
        ForEach-Object {
            if ($_.Name -eq 'pp_list.csv') {
                $groupName = 'default'
            } else {
                $groupName = $_.BaseName.Substring("pp_list_".Length)
            }
            $mappings = Get-PowerPathMappings -FilePath $_.FullName
            [PSCustomObject]@{
                GroupName = $groupName
                PathCount = $mappings.Count
            }
        }
    $sortedGroups = $groupData | Sort-Object {
        if ($_.GroupName -eq 'default') { "0" } else { $_.GroupName }
    }
    # Atomic save (Phase 5): temp file in the same directory, then swap.
    $tempMasterFile = New-PowerPathTempPath -TargetPath $masterFile
    try {
        $sortedGroups | Export-Csv -Path $tempMasterFile -NoTypeInformation -Force -ErrorAction Stop
        Complete-PowerPathAtomicSwap -TempPath $tempMasterFile -TargetPath $masterFile
    } catch {
        Remove-Item -LiteralPath $tempMasterFile -Force -ErrorAction SilentlyContinue
        throw
    }
    $sortedGroups | Format-Table -AutoSize -Property @(
        @{Label="Group"; Expression={$_.GroupName}}
        @{Label="Paths"; Expression={$_.PathCount}}
    )
}
function Get-FolderSize {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$Path = (Get-Location).Path
    )
    try {
        $fso = New-Object -ComObject Scripting.FileSystemObject
        $folder = $fso.GetFolder($Path)
        $sizeBytes = $folder.Size
        if ($sizeBytes -lt 1KB) {
            $sizeKB = $sizeBytes / 1KB
            $sizeStr = "{0:N2} KB" -f $sizeKB
        } 
        elseif ($sizeBytes -lt 1MB) {
            $sizeKB = [math]::Round($sizeBytes / 1KB)
            $sizeStr = "{0} KB" -f $sizeKB
        } 
        elseif ($sizeBytes -lt 1GB) {
            $sizeMB = [math]::Round($sizeBytes / 1MB)
            $sizeStr = "{0} MB" -f $sizeMB
        } 
        else {
            $sizeGB = [math]::Round($sizeBytes / 1GB)
            $sizeStr = "{0} GB" -f $sizeGB
        }
        return $sizeStr
    }
    catch {
        Write-Warning "Failed to get size for folder '$Path'. Error: $($_.Exception.Message)"
        return "Error"
    }
}
function Format-FileSize {
    param (
        [long]$Size
    )
    if ($Size -ge 1TB) { "{0:N2} TB" -f ($Size / 1TB) }
    elseif ($Size -ge 1GB) { "{0:N2} GB" -f ($Size / 1GB) }
    elseif ($Size -ge 1MB) { "{0:N2} MB" -f ($Size / 1MB) }
    elseif ($Size -ge 1KB) { "{0:N0} KB" -f ($Size / 1KB) }
    else { "{0:N0} B" -f $Size }
}
function Format-PowerPathCommandRow {
    [CmdletBinding()] # Keep binding for potential future use (e.g., Write-Debug)
    param(
        [Parameter(Mandatory=$true)][int]$Index,
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][string]$CommandScript,
        [Parameter(Mandatory=$false)][string]$ConditionValue = $null,
        [Parameter(Mandatory=$true)][int]$RowNumber # Keep for potential manual odd/even logic later
        # ColorMode and ColorConfig parameters are removed
    )
    # $b[${c1}m${indexContent}$e
    $b = "$([char]0x1b)" 
    $e = "$([char]0x1b)[0m" 
    $IndexName = "1;37m" 
    $Cmdvar = "7;30;46m"
    $runif = "7;30;42m"

    # --- Construct the output lines (No Color Logic) ---
    $outputLines = [System.Collections.Generic.List[string]]::new()

    # Line 1: Index and Name
    $line1Content = "$b[${IndexName}[{0,1}] {1} $e" -f $Index, $Name
    $outputLines.Add($line1Content)

    # Line 2: CommandScript (Indented)
    $line2Content = " $b[$Cmdvar {0,30} $e" -f $CommandScript
    $outputLines.Add($line2Content)

    # Line 3: Condition (Indented, optional)
    $hasCondition = (-not [string]::IsNullOrWhiteSpace($ConditionValue))
    if ($hasCondition) {
        $line3Content = " $b[$runif Condition:{0}$e" -f $ConditionValue
        $outputLines.Add($line3Content)
    }

    # --- Join lines (NO trailing newline for tight spacing) ---
    return $outputLines -join [System.Environment]::NewLine
}
function Format-PowerPathListRow {
    param(
        [Parameter(Mandatory=$true)]
        [int]$Index,
        [Parameter(Mandatory=$true)]
        [string]$Name,
        [Parameter(Mandatory=$true)]
        [string]$Size,
        [Parameter(Mandatory=$true)]
        [string]$Path,
        [Parameter(Mandatory=$true)]
        [int]$RowNumber,
        [Parameter(Mandatory=$true)]
        [int]$ColorMode, 
        [Parameter(Mandatory=$false)]
        [psobject]$ColorConfig,
        [bool]$ShowSize = ($null -eq $ColorConfig -or $ColorConfig.DisplaySize)
    )
    $b = "$([char]0x1b)" 
    $e = "$([char]0x1b)[0m" 
    $showPathColumn = $null -eq $ColorConfig -or $ColorConfig.DisplayPath
    $indexWidth = 2
    $nameWidth = 13
    $sizeWidth = 7
    $pathWidth = 10
    switch ($ColorMode) {
        1 { 
             $parts = @(
            "{0,$indexWidth} " -f $Index
            "{0,-$nameWidth}" -f $Name
        )
        if ($ShowSize) { $parts += "{0,-$sizeWidth} " -f $Size }
        if ($showPathColumn) { $parts += "{0}" -f $Path } 
        return $parts -join "  " 
        }
        default { 
            if ($ShowSize) { $parts += "{0,-$sizeWidth}" -f $Size }
            if ($showPathColumn) { $parts += "{0}" -f $Path } 
            return $parts -join "  " 
        }
        2 { 
            Write-Debug "DEBUG: Format-PowerPathListRow entered Mode 2." 
            if (-not $ColorConfig -or -not $ColorConfig.SimpleColors) {
                Write-Warning "SimpleColors configuration missing."
                break
            }
            $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
            $colorCode = $ColorConfig.SimpleColors.$rowType
            Write-Debug "DEBUG: Format-PowerPathListRow Mode 2: RowType='$rowType', ColorCode='$colorCode'" 
            if (-not $colorCode) { Write-Warning "Color code for '$rowType' missing in SimpleColors."; $colorCode = '' } 
            $indexPart = "{0,$indexWidth}" -f $Index
            $namePart = "{0,-$nameWidth}  " -f $Name
            $parts = @($indexPart, $namePart)
            if ($ShowSize) { $parts += "{0,-$sizeWidth}" -f $Size }
            if ($showPathColumn) { $parts += "{0,-$pathWidth}" -f $Path }
            $content = $parts -join " | "
            return "$b[${colorCode}m$content$e"
        }
        3 { 
            if (-not $ColorConfig -or -not $ColorConfig.AdvancedColors) {
                Write-Warning "AdvancedColors configuration missing."
                break
            }
            $rowType = if ($RowNumber % 2 -eq 0) { 'EvenRow' } else { 'OddRow' }
            $colors = $ColorConfig.AdvancedColors.$rowType
            if (-not $colors) {
                Write-Warning "Color object for '$rowType' missing in AdvancedColors."
                break
            }
            $c1 = $colors.PSObject.Properties['Index'].Value 
            $c2 = $colors.PSObject.Properties['Name'].Value  
            $c4 = $colors.PSObject.Properties['Path'].Value  
            $indexProperty = $colors.PSObject.Properties['Index']
            $c1 = if ($null -ne $indexProperty) { $indexProperty.Value } else { $null }
            $nameProperty = $colors.PSObject.Properties['Name']
            $c2 = if ($null -ne $nameProperty) { $nameProperty.Value } else { $null }
            $c3 = $null 
            if ($ShowSize) {
                $sizeProperty = $colors.PSObject.Properties['Size']
                if ($null -ne $sizeProperty) {
                    $c3 = $sizeProperty.Value
                }
            }            
            $c4 = $null 
            if ($showPathColumn) {
                $pathProperty = $colors.PSObject.Properties['Path']
                if ($null -ne $pathProperty) {
                    $c4 = $pathProperty.Value
                }
            }
            $parts = @()
            $indexContent = "{0,$indexWidth} " -f $Index
            $parts += if ($c1) { "$b[${c1}m${indexContent}$e" } else { $indexContent }
            $nameContent = " {0,-$nameWidth}  " -f $Name
            $parts += if ($c2) { "$b[${c2}m${nameContent}$e" } else { $nameContent }
            if ($ShowSize) {
                $sizeContent = "  {0,-$sizeWidth}" -f $Size
                $parts += if ($c3) { "$b[${c3}m${sizeContent}$e" } else { $sizeContent }
            }
            if ($showPathColumn) {
                $pathContent = " {0,-$pathWidth}" -f $Path
                $userHome = [Environment]::GetFolderPath('UserProfile')
                $maskedPath = $pathContent -replace [regex]::Escape($userHome), "~"
                $parts += if ($c4) { "$b[${c4}m${maskedPath}  $e" } else { $maskedPath }
            }
            return $parts -join "" 
            }
    }
    $sizePart = if ($ShowSize) { "  {0,-$sizeWidth}" -f $Size }
    return "{0,$indexWidth}  {1,-$nameWidth}{2} {3}" -f $Index, $Name, $sizePart, $Path
}
function Update-PowerPathLoaderScript {
    param(
        [Parameter(Mandatory=$true)]
        [string]$StorageDirParam,
        [Parameter(Mandatory=$true)]
        [string]$LoaderScriptPathParam
    )
    $loaderContent = @'
# POWERPATH Loader Script - Automatically generated/updated by powerpath.ps1
. (Join-Path -Path $PSScriptRoot -ChildPath 'pp_globals.ps1')
$ErrorActionPreference = 'SilentlyContinue'
# Enumerate all CSV files including groups. The path-loading pass itself runs
# further below, after the loader helper functions are defined (a pass at this
# point would fail on every row: the helpers do not exist yet in the script).
$csvFiles = Get-ChildItem -Path $Global:PowerPath_StorageDir -Filter "pp_list*.csv" | Sort-Object Name
function Set-PowerPathGlobalCommandVariableFromLoader {
    param([string]$VarName, [string]$CommandContent, [string]$SourceFile = 'Unknown Command File') # Added SourceFile for context
    if (-not (Test-IsValidVariableNameLoader -Name $VarName)) {
         Write-Warning "Skipping command: Invalid variable name '$VarName' found in '$SourceFile'."
         return
    }
    if ([string]::IsNullOrWhiteSpace($CommandContent)) {
         Write-Warning "Skipping command '$VarName': Command content is empty in '$SourceFile'."
         return
    }
    # --- Conflict Check (Similar to path version, but checking variable type) ---
    $existingVar = Get-Variable -Name $VarName -Scope Global -ErrorAction SilentlyContinue
    $envVarExists = [Environment]::GetEnvironmentVariable($VarName) -ne $null
    $conflict = $false
    if ($existingVar) {
        # Check if it's already the exact scriptblock we intend to set or if it's not a scriptblock
        if ($existingVar.Value -isnot [ScriptBlock] -or $existingVar.Value.ToString() -ne $CommandContent) {
             # Conflict: Exists but is not the scriptblock we want (different content or different type)
             Write-Warning "POWERPATH Command variable '$VarName' conflicts with existing PowerShell variable (Type: '$($existingVar.Value.GetType().Name)'). Skipping load from '$SourceFile'."
             $conflict = $true
        } else {
             # It exists and is the same scriptblock content, no action needed
             Write-Verbose "Skipping command variable '$VarName': Already exists with same content."
             return
        }
    }
    if ($envVarExists) {
        # We still load the PS variable but warn about potential ENV var conflict
        Write-Warning "POWERPATH Command variable '$VarName' conflicts with environment variable '$VarName'. This may cause unexpected behavior."
    }
    if ($conflict) { return } # Do not proceed if PS variable conflict exists
    # --- End Conflict Check ---
    # Create new scriptblock variable
    try {
        # Create the script block from the stored string content
        $scriptBlock = [ScriptBlock]::Create($CommandContent)
        # Set the global variable
        Set-Variable -Scope Global -Name $VarName -Value $scriptBlock -Force -Option AllScope -Description 'PowerPathCommandVar' -ErrorAction Stop
        # Use Write-Verbose for successful load messages
        Write-Verbose "Loaded command variable '$VarName' from '$SourceFile' with description." # Optional: Update verbose message
    } catch {
         Write-Warning "Failed to set POWERPATH command variable '$VarName' from '$SourceFile'. Error: $($_.Exception.Message)"
    }
}
function Test-IsValidVariableNameLoader { 
    param([string]$Name) 
    return (![string]::IsNullOrEmpty($Name)) -and ($Name -match '^[a-zA-Z_][a-zA-Z0-9_-]*$')
}
function Get-PowerPathVariableInfoLoader {
    param([string]$Path, [int]$PathIndex, [string]$CustomName)
    if (-not [string]::IsNullOrWhiteSpace($CustomName) -and (Test-IsValidVariableNameLoader -Name $CustomName)) { 
        return $CustomName 
    }
    $folderName = Split-Path -Leaf $Path
    if ([string]::IsNullOrWhiteSpace($folderName) -or $folderName -eq '\' -or $folderName -eq '/') { 
        $folderName = "Path_$PathIndex" 
    }
    if (Test-IsValidVariableNameLoader -Name $folderName) { 
        return $folderName 
    } else { 
        return "$PathIndex" 
    }
}
function Set-PowerPathGlobalVariableFromLoader {
    param([string]$Path, [string]$VarName)
    if (-not [string]::IsNullOrWhiteSpace($VarName)) {
        # Check for existing variable with different path
        $existingVar = Get-Variable -Name $VarName -Scope Global -ErrorAction SilentlyContinue
        $envVarExists = [Environment]::GetEnvironmentVariable($VarName) -ne $null
        $psConflict = $false
        $envConflict = $false
        if ($existingVar) {
            if ($existingVar.Value -eq $Path) { 
                return  # Same path, no action
            } else {
                $psConflict = $true
            }
        }
        if ($envVarExists) {
            $envConflict = $true
        }
        # Show warnings if conflicts found
        if ($psConflict -or $envConflict) {
            if ($psConflict) {
                Write-Warning "POWERPATH variable '$VarName' conflicts with existing PowerShell variable (Current value: '$($existingVar.Value)'). Skipping."
            }
            if ($envConflict) {
                Write-Warning "POWERPATH variable '$VarName' conflicts with environment variable. This may cause unexpected behavior."
            }
            return
        }
        # Create new variable
        try {
            Set-Variable -Scope Global -Name $VarName -Value $Path -Force -ErrorAction Stop
        } catch { }
        #  Write-Warning "Failed to set POWERPATH variable '$VarName'"
    }
}
function Test-PowerPathDataFileLoader {
    param([string]$FilePath, [string]$Kind = 'Paths')
    # Backup-gate validation only (the module's Test-PowerPathDataFile is the
    # full contract): returns 'Missing', 'Empty', 'Valid' or 'Damaged'.
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return 'Missing' }
    try {
        $content = Get-Content -LiteralPath $FilePath -Raw -Encoding UTF8 -ErrorAction Stop
    } catch { return 'Damaged' }
    if ([string]::IsNullOrWhiteSpace($content)) { return 'Empty' }
    $rows = $null
    try { $rows = @($content | ConvertFrom-Csv -Delimiter ',' -ErrorAction Stop) } catch { return 'Damaged' }
    $columns = @()
    if ($rows.Count -gt 0) {
        $columns = @($rows[0].PSObject.Properties.Name)
    } else {
        $firstLine = @($content -split "`r`n|`n|`r" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
        if ($firstLine.Count -gt 0) { $columns = @(($firstLine[0] -replace '"', '') -split ',' | ForEach-Object { $_.Trim() }) }
    }
    $expected = if ($Kind -eq 'Paths') { @('Path') } else { @('CommandScript', 'CustomName') }
    foreach ($col in $expected) { if ($columns -notcontains $col) { return 'Damaged' } }
    if ($rows.Count -eq 0) { return 'Empty' }
    return 'Valid'
}
function Backup-PowerPathDataFileLoader {
    param([string]$FilePath, [int]$Keep = 10)
    # Timestamped snapshot alongside the data file; newest $Keep retained;
    # skipped when the newest backup is already byte-identical. Never throws.
    try {
        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return }
        $dir = Split-Path -Path $FilePath -Parent
        $name = [System.IO.Path]::GetFileName($FilePath)
        $backups = @(Get-ChildItem -LiteralPath $dir -Filter "$name.bak-*" -File -ErrorAction SilentlyContinue | Sort-Object Name)
        if ($backups.Count -gt 0) {
            $newest = $backups[$backups.Count - 1]
            if ((Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $newest.FullName -Algorithm SHA256).Hash) { return }
        }
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
        $backupPath = "$FilePath.bak-$stamp"
        $n = 0
        while (Test-Path -LiteralPath $backupPath) { $n++; $backupPath = "$FilePath.bak-$stamp-$n" }
        Copy-Item -LiteralPath $FilePath -Destination $backupPath -ErrorAction Stop
        $backups = @(Get-ChildItem -LiteralPath $dir -Filter "$name.bak-*" -File -ErrorAction SilentlyContinue | Sort-Object Name)
        if ($backups.Count -gt $Keep) {
            $backups | Select-Object -First ($backups.Count - $Keep) | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}
function Invoke-PowerPathLoaderBackup {
    param([string]$FilePath, [string]$Kind = 'Paths')
    try {
        $state = Test-PowerPathDataFileLoader -FilePath $FilePath -Kind $Kind
        if ($state -eq 'Valid' -or $state -eq 'Empty') {
            Backup-PowerPathDataFileLoader -FilePath $FilePath
        }
    } catch { }
}
# --- Session backups (Phase 5) ---
# Validate first, snapshot second: each data file that validates is copied to
# a timestamped backup (newest 10 kept); a damaged file is never snapshotted
# and its existing backups are left untouched. Silent by design - pp reports
# the damage when the file is actually used.
foreach ($backupCsvFile in $csvFiles) {
    Invoke-PowerPathLoaderBackup -FilePath $backupCsvFile.FullName -Kind 'Paths'
}
$backupCommandFiles = Get-ChildItem -Path $Global:PowerPath_CommandDataDir -Filter "pp_*.csv" -File -ErrorAction SilentlyContinue | Sort-Object Name
foreach ($backupCommandFile in $backupCommandFiles) {
    Invoke-PowerPathLoaderBackup -FilePath $backupCommandFile.FullName -Kind 'Commands'
}
# --- Load Commands ---
Write-Verbose "Loading PowerPath Commands from '$Global:PowerPath_CommandDataDir'..." # Added directory path to message
$commandCsvFiles = Get-ChildItem -Path $Global:PowerPath_CommandDataDir -Filter "pp_*.csv" -File -ErrorAction SilentlyContinue | Sort-Object Name # Added -File parameter
if ($null -eq $commandCsvFiles -or $commandCsvFiles.Count -eq 0) { # Check Count explicitly
    Write-Verbose "No PowerPath command files found matching 'pp_*.csv' in '$Global:PowerPath_CommandDataDir'."
} else {
    Write-Verbose "Found $($commandCsvFiles.Count) command file(s)."
    foreach ($commandCsvFile in $commandCsvFiles) {
        $cmdFilePath = $commandCsvFile.FullName
        Write-Verbose "Processing command file: $($commandCsvFile.Name)"
        # Use Import-Csv directly inside try/catch for better error handling per file
        try {
            $commandCsvData = Import-Csv -Path $cmdFilePath -ErrorAction Stop
            if ($null -ne $commandCsvData) {
                # Handle case where CSV has rows but might be empty after filtering/processing
                $rowCount = 0
                foreach ($commandRow in $commandCsvData) {
                    $rowCount++
                    # Check if required columns CustomName and Path (holding command content) exist and have values
                    if ($commandRow.PSObject.Properties['CustomName'] -and `
                        $commandRow.PSObject.Properties['CommandScript'] -and `
                        -not [string]::IsNullOrWhiteSpace($commandRow.CustomName) -and `
                        -not [string]::IsNullOrWhiteSpace($commandRow.CommandScript)) { # Check columns have content
                        $cmdName = $commandRow.CustomName
                        $cmdContent = $commandRow.CommandScript
                        # Call the new function to set the command variable
                        Set-PowerPathGlobalCommandVariableFromLoader -VarName $cmdName -CommandContent $cmdContent -SourceFile $commandCsvFile.Name
                    } else {
                        # Corrected variable interpolation and removed HTML tags
                        Write-Warning "Skipping row $($rowCount) in '$($commandCsvFile.Name)': Missing or empty 'CustomName' or 'CommandScript' column."
                    }
                }
                # Corrected variable interpolation and removed HTML tags/extra characters
                Write-Verbose "Processed $($rowCount) row(s) from '$($commandCsvFile.Name)'."
            } else {
                # Corrected variable interpolation
                Write-Verbose "No data rows found in '$($commandCsvFile.Name)'."
            }
        } catch {
            # Error message seems fine, just ensuring context
            Write-Warning "Failed to read or process command file '$($commandCsvFile.Name)'. Error: $($_.Exception.Message)"
        }
    }
}
foreach ($csvFile in $csvFiles) {
    $powerpathDataFile = $csvFile.FullName
    if (Test-Path $powerpathDataFile) {
        try {
            $fileContent = Get-Content $powerpathDataFile -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($fileContent)) {
                $csvData = $fileContent | ConvertFrom-Csv -ErrorAction Stop
                if ($null -ne $csvData) {
                    $i = 1
                    foreach ($row in $csvData) {
                        if ($row.PSObject.Properties.Name -contains 'Path' -and -not [string]::IsNullOrWhiteSpace($row.Path)) {
                            # Phase 5: per-row isolation - a row that cannot be
                            # processed is skipped with a warning naming the row;
                            # following rows still load. (Previously one bad row
                            # aborted the rest of the file, silently.)
                            try {
                                $index = $i
                                if ($row.PSObject.Properties.Name -contains 'Index' -and $row.Index -match '^\d+$' -and ([int]$row.Index) -ge 1) { $index = [int]$row.Index }
                                $customNameValue = if ($row.PSObject.Properties.Name -contains 'CustomName') { $row.CustomName } else { '' }
                                $resolvedVarName = Get-PowerPathVariableInfoLoader -Path $row.Path -PathIndex $index -CustomName $customNameValue
                                Set-PowerPathGlobalVariableFromLoader -Path $row.Path -VarName $resolvedVarName
                            } catch {
                                Write-Warning "Skipping row $i in '$($csvFile.Name)': could not load the bookmark for path '$($row.Path)'. Error: $($_.Exception.Message)"
                            }
                            $i++
                        }
                    }
                }
            }
        } catch { }
    }
}
# --- End Load Commands ---
$ErrorActionPreference = 'Continue'
'@
try {
    if (-not (Test-Path $StorageDirParam -PathType Container)) { 
         Write-Warning "Loader Update: Storage directory '$StorageDirParam' not found. Attempting to create."
         New-Item -Path $StorageDirParam -ItemType Directory -Force -ErrorAction Stop | Out-Null
    }
    # Atomic save (Phase 5): write the generated loader to a temp file in the
    # same directory, then swap — a torn loader would break every new shell.
    $tempLoaderPath = New-PowerPathTempPath -TargetPath $LoaderScriptPathParam
    try {
        Set-Content -Path $tempLoaderPath -Value $loaderContent -Encoding UTF8 -NoNewline -ErrorAction Stop
        Complete-PowerPathAtomicSwap -TempPath $tempLoaderPath -TargetPath $LoaderScriptPathParam
    } catch {
        Remove-Item -LiteralPath $tempLoaderPath -Force -ErrorAction SilentlyContinue
        throw
    }
    Write-Verbose "Loader script updated successfully at '$LoaderScriptPathParam'" 
} catch {
     Write-Warning "Failed to update PowerPath loader script at '$LoaderScriptPathParam'. Error: $($_.Exception.Message)"
}
}
function Resolve-AmbiguousRunInput {
    param(
        [Parameter(Mandatory=$true)]
        [string]$InputName
    )
    Write-Warning "Ambiguous Input: '$InputName' matches BOTH a command list file ('pp_commands_$InputName.csv') and a defined command variable (`$$InputName`)"
    while ($true) {
        $choice = Read-Host "Which do you want to run? (Enter 'L' for List file, 'C' for Command variable, or 'S' to Skip)"
        switch ($choice.Trim().ToUpper()) {
            'L' { return 'list' }
            'C' { return 'command' }
            'S' { return 'skip' }
            default { Write-Host "Invalid choice '$choice'. Please enter L, C, or S." -ForegroundColor Red }
        }
    }
}
function Format-SingleCommandOutputLine {
    param(
        [Parameter(Mandatory=$true)]
        [PSCustomObject]$Result
    )
    $statusIndicator = switch ($Result.Status) {
        'Success'          { "🟢" }
        'Failure'          { "🔴" }
        'Skipped'          { "⚪" } 
        'SkippedCondition' { "⚪" } 
        default            { "❓" }
    }
    $durationString = if ($Result.Status -match 'Success|Failure') {
                       if ($null -ne $Result.Duration) { " ($($Result.Duration.TotalSeconds.ToString('N3'))s)" } else { "" }
                   } else { "" }
    $outputLineBase = "$statusIndicator$durationString > $($Result.CommandString)"
    $hasCondition = $false
    $conditionOutputInfo = $null 
    if ($Result.PSObject.Properties.Name -contains 'ConditionString' -and -not [string]::IsNullOrWhiteSpace($Result.ConditionString)) {
         $hasCondition = $true
         $condStr = $Result.ConditionString
         $condResult = if ($Result.PSObject.Properties.Name -contains 'ConditionResult') { $Result.ConditionResult } else { $null }
         $condEvalError = if ($Result.PSObject.Properties.Name -contains 'ConditionEvalError') { $Result.ConditionEvalError } else { $null }
         $conditionStatusText = ""
         $conditionColor = "Gray"
         $reason = $null
         if ($null -ne $condEvalError) {
             $conditionStatusText = "C=ERR"
             $conditionColor = "Yellow"
             $reason = $condEvalError -replace '^PARALLEL-WARN:\s*' -replace 'Condition evaluation FAILED.*?Error:\s*'
         } elseif ($null -ne $condResult) {
             $conditionStatusText = if ($condResult) { "C=T" } else { "C=F" }
             $conditionColor = if ($condResult) { "Green" } else { "Red" }
         } else {
             $conditionStatusText = "C=?" 
         }
         $conditionOutputInfo = @{
             StatusText = $conditionStatusText
             Color      = $conditionColor
             Script     = $condStr
             Reason     = $reason
         }
    }
    Write-Host $outputLineBase -NoNewline
    # --- Append Condition/Error/Skip details (still with -NoNewline) ---
    $summaryLineHadContinuation = $false # Track if we added anything after the base line
    if ($hasCondition) {
        Write-Host " | " -NoNewline
        Write-Host $conditionOutputInfo.StatusText -ForegroundColor $conditionOutputInfo.Color -NoNewline
        Write-Host " [ $($conditionOutputInfo.Script) ]" -NoNewline
        if ($null -ne $conditionOutputInfo.Reason) {
            Write-Host " (Error: $($conditionOutputInfo.Reason))" -ForegroundColor Yellow -NoNewline
        }
        $summaryLineHadContinuation = $true
    } elseif ($Result.Status -eq 'Failure' -and $null -ne $Result.ErrorRecord) {
        $errorMsg = try { ($Result.ErrorRecord.Exception.Message).Trim() } catch { $Result.ErrorRecord.ToString() }
        # Simplified error message appending
        Write-Host " - Error: $errorMsg" -NoNewline -ForegroundColor Red
         $summaryLineHadContinuation = $true
    } elseif ($Result.Status -eq 'Skipped') { # This implies Skipped due to BreakOnError, as SkippedCondition is handled by $hasCondition
        Write-Host " - Skipped (BreakOnError)" -NoNewline -ForegroundColor Gray
        $summaryLineHadContinuation = $true
    }
    # --- End appending details ---

    # --- NEW: Check for command output ---
    $hasOutputToPrint = $false
    if ($null -ne $Result.Output) {
        # Check if it's an array with items or a single item that converts to a non-empty string
        if (($Result.Output -is [array] -and $Result.Output.Count -gt 0) -or `
            (-not ($Result.Output -is [array]) -and -not [string]::IsNullOrWhiteSpace($Result.Output.ToString())) ) {
            $hasOutputToPrint = $true
        }
    }
    # --- End checking output ---

    # --- NEW: Check for and prepare command output ---
    $outputToPrint = $null
    if ($null -ne $Result.Output) {
        $outputString = ($Result.Output | Out-String -Stream).Trim()
        if (-not [string]::IsNullOrEmpty($outputString)) {
             $outputToPrint = $outputString
        }
    }
    # --- End preparing output ---

    # First, ensure the summary line is terminated with a newline if it had continuations or if we have output to print.
    if ($summaryLineHadContinuation -or $hasOutputToPrint) {
        Write-Host "" # Finish the summary line.
    }

    # Now, print the captured output if we determined it exists
    if ($hasOutputToPrint) {
        # Indentation logic similar to the list run fix
        if ($Result.Output -is [array]) {
             $Result.Output | ForEach-Object { Write-Host "    $_" } # Indent array lines
        } else {
             Write-Host "`n    $($Result.Output)" # Indent single line/object
        }

    }

}
function Test-CommandConditionFromDefaultCsv {
    param(
        [Parameter(Mandatory=$true)]
        [string]$CommandName, 
        [Parameter(Mandatory=$true)]
        [string]$DefaultCsvPath, 
        [ref]$ConditionErrorMsg
    )
    $conditionString = $null
    if (Test-Path -LiteralPath $DefaultCsvPath -PathType Leaf) {
        try {
            $defaultCommands = Import-Csv -LiteralPath $DefaultCsvPath -ErrorAction SilentlyContinue 
            if ($null -ne $defaultCommands) {
                $csvEntry = $defaultCommands | Where-Object { $_.CustomName -ceq $CommandName } 
                if ($null -ne $csvEntry -and $csvEntry.PSObject.Properties.Name -contains 'Condition') {
                    $conditionString = $csvEntry.Condition
                }
            }
        } catch {
            Write-Warning "Error reading or parsing default command CSV '$DefaultCsvPath' while checking condition for '$CommandName': $($_.Exception.Message)"
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($conditionString)) {
        Write-Verbose "Evaluating Condition from default CSV for '$CommandName': $conditionString"
        try {
            $condBlock = [ScriptBlock]::Create($conditionString)
            $conditionResult = $condBlock.InvokeReturnAsIs()
            $run = [bool]$conditionResult
            Write-Verbose "Condition from default CSV result for '$CommandName': $run"
            return $run 
        } catch {
            $errorMessage = "Condition evaluation FAILED (from default CSV) for '$CommandName'. Condition: '$conditionString'. Error: $($_.Exception.Message)."
            Write-Warning $errorMessage
            $ConditionErrorMsg.Value = $errorMessage 
            return $false 
        }
    } else {
        return $true 
    }
}
Export-ModuleMember -Function Invoke-CommandTracked, Get-PowerPathMappings, Get-PowerPathVariableInfo, Set-PowerPathGlobalVariable, Test-IsValidVariableName, Set-PowerPathList, Update-MasterList, Get-FolderSize, Format-FileSize, Format-PowerPathListRow, Update-PowerPathLoaderScript, Resolve-AmbiguousRunInput, Format-SingleCommandOutputLine, Test-CommandConditionFromDefaultCsv, Format-PowerPathCommandRow, New-PowerPathTempPath, Complete-PowerPathAtomicSwap, Write-PowerPathLinesAtomic, Split-PowerPathCsvLine, Test-PowerPathDataFile, Get-PowerPathBackupFiles, Get-PowerPathNewestBackup, Backup-PowerPathDataFile, Register-PowerPathSessionBackup, Invoke-PowerPathSessionBackup, Write-PowerPathDamagedFileWarning, Assert-PowerPathFileWritable, Resolve-PowerPathRowIndices
