# Use the real engine directly, never the optional console wrapper.
param(
    [Parameter(Mandatory=$true)][string]$Godot,
    [Parameter(Mandatory=$true)][string]$Project,
    [Parameter(Mandatory=$true)][string]$SaveFolder,
    [switch]$Competitive,
    [switch]$Graphical
)
$ErrorActionPreference = 'Stop'
$SaveFolder = [IO.Path]::GetFullPath($SaveFolder)
Set-Location -LiteralPath $Project
New-Item -ItemType Directory -Path $SaveFolder -Force | Out-Null
$lockPath = Join-Path $SaveFolder 'neat_session.lock'
$sessionLock = $null
try {
    # Never truncate or delete a lock file. The OS releases the exclusive handle
    # when the owning launcher exits, including after a crash.
    try {
        $sessionLock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    } catch {
        Write-Host 'Another NEAT session owns this save directory. Close it first.' -ForegroundColor Yellow
        exit 2
    }
    # Catch older shortcuts/direct launches and orphaned children with an explicit
    # save argument before starting another process. Manual launches are not locked.
    try {
        $running = @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {
            $_.CommandLine -and $_.CommandLine -like '*--neat-save-dir=*' -and
            $_.Name -ieq [IO.Path]::GetFileName($Godot) -and
            $_.CommandLine.IndexOf($SaveFolder, [StringComparison]::OrdinalIgnoreCase) -ge 0
        })
        if ($running.Count -gt 0) {
            Write-Host 'An existing Godot NEAT process uses this save directory. Close it first.' -ForegroundColor Yellow
            exit 2
        }
    } catch {
        Write-Warning 'Could not inspect old direct launches; the refreshed shortcut lock is active.'
    }
    $logFolder = Join-Path $SaveFolder 'neat_logs'
    New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
    $mode = if ($Competitive) { 'Competitive VS Training' } elseif ($Graphical) { 'Graphical Arcade Auto-Play' } else { 'Headless Arcade Auto-Play' }
    $entry = if ($Competitive) { 'res://app/neat_headless.gd' } else { 'res://app/neat_arcade_headless.gd' }
    $supervise = -not $Competitive
    $failures = 0
    $restarts = 0
    $code = 0
    Write-Host "Tekken 3 NEAT $mode | Normal speed (60 Hz)"
    Write-Host 'One session per save folder. Ctrl+C to stop; completed matches are saved normally.'
    do {
        $log = Join-Path $logFolder ('neat-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.log')
        $arguments = if ($Graphical) {
            @('--path', '.', '--log-file', $log, '--', '--neat-arcade', "--neat-save-dir=$SaveFolder")
        } else {
            @('--headless', '--path', '.', '--rendering-method', 'gl_compatibility', '--log-file', $log, '--script', $entry, '--', "--neat-save-dir=$SaveFolder")
        }
        Write-Host "Log: $log"
        $started = Get-Date
        # Native output piping waits for GUI executables in Windows PowerShell.
        $ErrorActionPreference = 'Continue'
        & $Godot @arguments 2>&1 | ForEach-Object { Write-Host $_ }
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        # Normal close, unsafe persistence, and Ctrl+C never restart.
        if ($code -eq 0 -or $code -eq 2 -or $code -eq -1073741510 -or $code -eq 3221225786 -or -not $supervise) { break }
        if (((Get-Date) - $started).TotalMinutes -ge 10) { $failures = 0 }
        $failures++
        if ($failures -ge 5) {
            Write-Host 'Five consecutive short failures; stopping to protect progression.' -ForegroundColor Red
            break
        }
        $restarts++
        if ($restarts -ge 12) {
            Write-Host 'Session restart limit reached; stopping to protect progression.' -ForegroundColor Red
            break
        }
        $delay = [int][Math]::Min(120, 15 * [Math]::Pow(2, $failures - 1))
        Write-Host "Arcade exited $code; recovery $restarts/11 in $delay seconds. Prior log: $log"
        Start-Sleep -Seconds $delay
    } while ($supervise)
    if ($code -ne 0) {
        Write-Host "NEAT stopped with code $code. See $log."
        Read-Host 'Press Enter to close' | Out-Null
    }
    exit $code
} finally {
    if ($null -ne $sessionLock) { $sessionLock.Dispose() }
}
