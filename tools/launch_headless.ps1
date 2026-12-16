# Real engine, hidden supervisor, one session per save folder.
param(
    [Parameter(Mandatory=$true)][string]$Godot,
    [Parameter(Mandatory=$true)][string]$Project,
    [Parameter(Mandatory=$true)][string]$SaveFolder,
    [switch]$Competitive,
    [switch]$Graphical,
    [switch]$Stop
)
$ErrorActionPreference = 'Stop'
$SaveFolder = [IO.Path]::GetFullPath($SaveFolder)
$lockPath = Join-Path $SaveFolder 'neat_session.lock'
$logFolder = Join-Path $SaveFolder 'neat_logs'
$controlPath = Join-Path $logFolder 'active-session.txt'
$sessionLock = $null
$stopFile = $null
$ownsControl = $false
$transcribing = $false
function Show-Notice([string]$Message, [int]$Icon = 64) {
    try {
        $shell = New-Object -ComObject WScript.Shell
        [void]$shell.Popup($Message, 0, 'Tekken 3 NEAT', $Icon)
    } catch { Write-Warning $Message }
}
try {
    Set-Location -LiteralPath $Project
    New-Item -ItemType Directory -Path $SaveFolder, $logFolder -Force | Out-Null
    if ($Stop) {
        if (-not (Test-Path -LiteralPath $controlPath -PathType Leaf)) {
            Show-Notice 'No session launched by the refreshed shortcuts is active.'
            exit 0
        }
        # Do not act on stale metadata left by a crashed supervisor.
        $probe = $null
        try { $probe = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException] {}
        if ($null -ne $probe) {
            $probe.Dispose()
            Show-Notice 'No active supervised training session.'
            exit 0
        }
        $active = [IO.File]::ReadAllText($controlPath).Trim()
        if ($active -notmatch '^[0-9a-f]{32}$') { throw 'Invalid session control token.' }
        [IO.File]::WriteAllText((Join-Path $logFolder ('stop-' + $active + '.request')), 'stop')
        Show-Notice 'Stop requested. Arcade closes normally; competitive training finishes its current match or batch first.'
        exit 0
    }
    # Do not truncate or delete the exclusive lock file.
    try {
        $sessionLock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    } catch {
        Show-Notice 'Another NEAT session owns this save directory. Stop it before starting another.' 48
        exit 2
    }
    try {
        $running = @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {
            $_.CommandLine -and $_.CommandLine -like '*--neat-save-dir=*' -and
            $_.Name -ieq [IO.Path]::GetFileName($Godot) -and
            $_.CommandLine.IndexOf($SaveFolder, [StringComparison]::OrdinalIgnoreCase) -ge 0
        })
        if ($running.Count -gt 0) {
            Show-Notice 'An existing Godot NEAT process uses this save directory. Close it before starting another.' 48
            exit 2
        }
    } catch {
        Write-Warning 'Could not inspect old direct launches; the refreshed shortcut lock is active.'
    }
    # Only this session's token can stop it. No checkpoint or loot data is read.
    $token = [Guid]::NewGuid().ToString('N')
    $stopFile = Join-Path $logFolder ('stop-' + $token + '.request')
    [IO.File]::WriteAllText($controlPath, $token)
    $ownsControl = $true
    try {
        Start-Transcript -LiteralPath (Join-Path $logFolder ('launcher-' + $token + '.log')) -Force | Out-Null
        $transcribing = $true
    } catch { Write-Warning 'Launcher transcript unavailable; engine logs remain enabled.' }
    $mode = if ($Competitive) { 'Competitive VS Training' } elseif ($Graphical) { 'Graphical Arcade Auto-Play' } else { 'Headless Arcade Auto-Play' }
    $entry = if ($Competitive) { 'res://app/neat_headless.gd' } else { 'res://app/neat_arcade_headless.gd' }
    $supervise = -not $Competitive
    $failures = 0
    $restarts = 0
    $code = 0
    Write-Host "Tekken 3 NEAT $mode | Normal speed (60 Hz)"
    Write-Host 'One session per save folder. Close the game or use Stop Training; completed matches are saved normally.'
    do {
        if (Test-Path -LiteralPath $stopFile -PathType Leaf) { $code = 0; break }
        $log = Join-Path $logFolder ('neat-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.log')
        $arguments = if ($Graphical) {
            @('--path', '.', '--log-file', $log, '--', '--neat-arcade', "--neat-save-dir=$SaveFolder", "--neat-stop-file=$stopFile")
        } else {
            @('--headless', '--path', '.', '--rendering-method', 'gl_compatibility', '--log-file', $log, '--script', $entry, '--', "--neat-save-dir=$SaveFolder", "--neat-stop-file=$stopFile")
        }
        Write-Host "Log: $log"
        $started = Get-Date
        # Piping the real GUI-subsystem executable waits for its exit without
        # using a console wrapper or hiding its actual game window.
        $ErrorActionPreference = 'Continue'
        & $Godot @arguments 2>&1 | ForEach-Object { Write-Host $_ }
        $code = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        # Godot may return zero despite fatal GDScript load errors.
        if (Test-Path -LiteralPath $log -PathType Leaf) {
            $fatal = Select-String -LiteralPath $log -Pattern 'SCRIPT ERROR:.*Parse Error|Parse Error:|Compile Error:|Failed to load script|Failed to compile' -Quiet
            if ($fatal) {
                $code = 2
                Write-Host 'Script compilation failure: automatic restart disabled.'
            }
        }
        if ((Test-Path -LiteralPath $stopFile -PathType Leaf) -or $code -eq 0 -or $code -eq 2 -or $code -eq -1073741510 -or $code -eq 3221225786 -or -not $supervise) { break }
        if (((Get-Date) - $started).TotalMinutes -ge 10) { $failures = 0 }
        $failures++
        if ($failures -ge 5) {
            Write-Host 'Five consecutive short failures; stopping to protect progression.'
            break
        }
        $restarts++
        if ($restarts -ge 12) {
            Write-Host 'Session restart limit reached; stopping to protect progression.'
            break
        }
        $delay = [int][Math]::Min(120, 15 * [Math]::Pow(2, $failures - 1))
        Write-Host "Arcade exited $code; recovery $restarts/11 in $delay seconds. Prior log: $log"
        for ($elapsed = 0; $elapsed -lt $delay; $elapsed++) {
            if (Test-Path -LiteralPath $stopFile -PathType Leaf) { $code = 0; break }
            Start-Sleep -Seconds 1
        }
    } while ($supervise)
    if ($code -ne 0) {
        Write-Host "NEAT stopped with code $code. See $log."
        if (-not (Test-Path -LiteralPath $stopFile -PathType Leaf)) {
            Show-Notice "Training stopped with code $code. See the log: $log" 48
        }
    }
    exit $code
} catch {
    Show-Notice ("NEAT launcher error: " + $_.Exception.Message + "`nLogs: " + $logFolder) 48
    exit 1
} finally {
    if ($transcribing) { try { Stop-Transcript | Out-Null } catch {} }
    if ($ownsControl) {
        Remove-Item -LiteralPath $controlPath -Force -ErrorAction SilentlyContinue
        if ($null -ne $stopFile) { Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue }
    }
    if ($null -ne $sessionLock) { $sessionLock.Dispose() }
}
