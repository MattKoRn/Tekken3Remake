# Real engine, hidden supervisor, one session per save folder.
param(
    [Parameter(Mandatory=$true)][string]$Godot,
    [Parameter(Mandatory=$true)][string]$Project,
    [Parameter(Mandatory=$true)][string]$SaveFolder,
    [switch]$Competitive,
    [switch]$Graphical,
    [switch]$Recovery,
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
    # Preflight runs only read-only checkpoint inspection. Stop is handled above.
    if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) { throw 'Godot executable missing. Run Setup.bat -NoLaunch.' }
    if (-not (Test-Path -LiteralPath (Join-Path $Project 'project.godot') -PathType Leaf)) { throw 'Game project missing. Run Setup.bat -NoLaunch.' }
    if (-not $Recovery) {
        $cache = Join-Path $Project '.godot'
        $importKey = Join-Path $cache 'tekken_setup_import.key'
        $smokeKey = Join-Path $cache 'tekken_setup_smoke.key'
        if ((Test-Path -LiteralPath (Join-Path $cache 'tekken_setup_import.inprogress')) -or
            -not (Test-Path -LiteralPath $importKey -PathType Leaf) -or
            -not (Test-Path -LiteralPath $smokeKey -PathType Leaf)) { throw 'Installation has not completed validation. Run Setup.bat -NoLaunch.' }
        $expected = [IO.File]::ReadAllText($importKey).Trim()
        if ($expected -notmatch '^[0-9A-Fa-f]{64} = [Guid]::NewGuid().ToString('N')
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
 -or $expected -ne [IO.File]::ReadAllText($smokeKey).Trim()) { throw 'Installation validation stamps disagree. Run Setup.bat -NoLaunch.' }
        $manifest = Join-Path $Project 'imported\manifest.json'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw 'Converted game manifest missing. Run Setup.bat -NoLaunch.' }
        $verifiedAt = (Get-Item -LiteralPath $smokeKey).LastWriteTimeUtc
        $changed = Get-ChildItem -LiteralPath $Project -Recurse -File -Filter '*.gd' | Where-Object {
            $_.FullName -notlike "$cache\*" -and $_.LastWriteTimeUtc -gt $verifiedAt
        } | Select-Object -First 1
        if ($changed -or (Get-Item -LiteralPath (Join-Path $Project 'project.godot')).LastWriteTimeUtc -gt $verifiedAt) { throw 'Scripts changed after validation. Run Setup.bat -NoLaunch.' }
    }
    $healthLog = Join-Path $logFolder ('checkpoint-health-' + [Guid]::NewGuid().ToString('N') + '.log')
    $healthArgs = @('--headless','--path','.','--rendering-method','gl_compatibility','--log-file',$healthLog,'--script','res://app/neat_checkpoint_health.gd','--',"--neat-save-dir=$SaveFolder")
    if (-not $Recovery) { $healthArgs += '--neat-health-only' }
    $ErrorActionPreference = 'Continue'
    $healthOutput = @(& $Godot @healthArgs 2>&1 | ForEach-Object { "$_" })
    $healthCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $healthText = $healthOutput -join [Environment]::NewLine
    $healthOK = ($healthCode -eq 0 -and $healthText -match 'NEAT_HEALTH_OK:' -and $healthText -notmatch 'SCRIPT ERROR:|Parse Error:|Compile Error:')
    if ($Recovery -or -not $healthOK) {
        if (Test-Path -LiteralPath $healthLog -PathType Leaf) {
            Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\notepad.exe') -ArgumentList ('"' + $healthLog + '"')
        }
        Show-Notice ("Checkpoint inspection " + $(if ($healthOK) { 'completed.' } else { 'blocked training.' }) + "`nNo brain files changed.`nReport: " + $healthLog) $(if ($healthOK) { 64 } else { 48 })
        exit $(if ($healthOK) { 0 } else { 2 })
    }
    # Only this session's token can stop it.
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
