# Module file: .\Lib\visual_utils\StorageDisplay.psm1

# Internal Helper Functions
function Get-FolderSizeCOM {
    param(
        [Parameter(Mandatory=$true)]
        [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
        [string]$LiteralPath
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container -ErrorAction SilentlyContinue)) {
        return
    }
    $fso = $null
    try {
        $fso = New-Object -ComObject Scripting.FileSystemObject
        return $fso.GetFolder($LiteralPath).Size
    } catch {
        Write-Warning "Error getting folder size for '$LiteralPath': $($_.Exception.Message)"
        return $null
    } finally {
        if ($null -ne $fso) {
            try { [System.Runtime.InteropServices.Marshal]::ReleaseComObject($fso) | Out-Null } catch {}
        }
    }
}

function Get-FolderSizeBytes {
    param (
        [Parameter(Mandatory = $false)]
        [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
        [string]$LiteralPath
    )

    $robocopyOutput = robocopy $LiteralPath NULL /L /NJH /BYTES /S /NC /NFL /NDL /MT:12

    $bytesLine = $robocopyOutput | Where-Object { $_ -match "Bytes\s*:" }

    if ($bytesLine -match "Bytes\s*:\s*(\d+)") {
        return [long]$matches[1]
    } else {
        throw "Robocopy could not determine folder size."
    }
}

function Format-Bytes {
    param([long]$Bytes)
    if ($Bytes -lt 1KB) { "{0:N0} B" -f $Bytes }
    elseif ($Bytes -lt 1MB) { "{0:N1} KB" -f ($Bytes / 1KB) }
    elseif ($Bytes -lt 1GB) { "{0:N1} MB" -f ($Bytes / 1MB) }
    else { "{0:N1} GB" -f ($Bytes / 1GB) }
}

function New-ProgressBarString {
    param(
        [Parameter(Mandatory=$true)][double]$Percentage,
        [int]$BarLength = 10,
        [char]$FilledChar = '█',
        [char]$EmptyChar = '░'
    )
    $safePercent = [Math]::Max(0, [Math]::Min(100, $Percentage))
    $filledCount = [Math]::Floor($safePercent * ($BarLength / 100.0))
    if ($safePercent -eq 100) { $filledCount = $BarLength }
    $filledCount = [int]([Math]::Max(0, [Math]::Min($BarLength, $filledCount))) # Cast to int after final check
    $emptyCount = $BarLength - $filledCount

    # Create strings (relies on counts being >= 0, ensured by clamping)
    $filled = New-Object System.String($FilledChar, $filledCount)
    $empty = New-Object System.String($EmptyChar, $emptyCount)
    return "$filled$empty"
}

# Writes formatted storage info (Drive, Folder, or File) to the host.
function Write-StorageInfo {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true, Position=0)][string]$Path,
        [int]$BarLength = 10,
        [System.ConsoleColor]$ForegroundColor = 'DarkGray'
    )

    process {
        try {
            $resolvedItem = Get-Item -LiteralPath $Path -ErrorAction Stop
            $resolvedPath = $resolvedItem.FullName

            # --- Drive Root ---
            if ($resolvedItem -is [System.IO.DirectoryInfo] -and $null -eq $resolvedItem.Parent) {
                $driveInfo = Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Root -eq $resolvedPath }
                if ($driveInfo) {
                    $total = $driveInfo.Used + $driveInfo.Free
                    if ($total -le 0) { Write-Warning "No storage info for drive '$($driveInfo.Name):'"; return }

                    $usedPercent = [Math]::Round(($driveInfo.Used / $total) * 100)
                    $barString = New-ProgressBarString -Percentage $usedPercent -BarLength $BarLength
                    $output = "{0}: {1} {2}% used ({3} free / {4} total)" -f $driveInfo.Name, $barString, $usedPercent, (Format-Bytes $driveInfo.Free), (Format-Bytes $total)
                } else {
                    Write-Warning "Could not get drive info for root path '$resolvedPath'" ; return
                }
            }
            # --- Folder ---
            elseif ($resolvedItem -is [System.IO.DirectoryInfo]) {
                $folderSizeBytes = Get-FolderSizeBytes -LiteralPath $resolvedPath
                if ($null -eq $folderSizeBytes) { return } # Warning already shown by helper

                $containingDrive = Get-PSDrive -Name $resolvedItem.PSDrive.Name -PSProvider FileSystem -ErrorAction SilentlyContinue
                if (-not $containingDrive) { Write-Warning "Could not find drive '$($resolvedItem.PSDrive.Name)' for path '$resolvedPath'" ; return }

                $folderSizeStr = Format-Bytes $folderSizeBytes
                $totalDrive = $containingDrive.Used + $containingDrive.Free

                if ($totalDrive -gt 0) {
                    $percentOfDrive = [Math]::Round(($folderSizeBytes / $totalDrive) * 100, 1)
                    $barString = New-ProgressBarString -Percentage $percentOfDrive -BarLength $BarLength
                    $output = " {0}  {1} {2}% of drive" -f $folderSizeStr.PadRight(10), $barString, $percentOfDrive
                } else {
                    $output = " Folder size: $folderSizeStr (Drive size unavailable)"
                }
            }
            # --- File ---
            else {
                 $output = " Item: $($resolvedItem.Name) ($(Format-Bytes $resolvedItem.Length))"
            }

            # Write the final output string
            Write-Host $output -ForegroundColor $ForegroundColor

        } catch {
            Write-Warning "Failed to process path '$Path': $($_.Exception.Message)"
        }
    }
}
Export-ModuleMember -Function Write-StorageInfo