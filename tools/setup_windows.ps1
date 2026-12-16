# Run from Setup.bat on Windows 10/11. No game data is downloaded.
param([switch]$SelfTest, [switch]$ForceConvert, [switch]$ForceImport, [switch]$NoLaunch)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'remake'
Set-Location -LiteralPath $root

function Install-Package([string]$Id) {
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        throw 'Windows Package Manager (winget) is required for automatic dependency installation. Install App Installer from Microsoft Store, then retry.'
    }
    & winget.exe install --id $Id --exact --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) { Write-Warning "winget returned $LASTEXITCODE for $Id; checking installed files." }
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' +
        [Environment]::GetEnvironmentVariable('Path','User') + ';' + $env:Path
}

function Find-Python {
    $candidates = @()
    $command = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($command -and $command.Source -notlike '*WindowsApps*') { $candidates += $command.Source }
    $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe')
    $candidates += (Join-Path $env:ProgramFiles 'Python312\python.exe')
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            & $candidate -c "import sys; sys.exit(0 if sys.version_info >= (3,10) else 1)"
            if ($LASTEXITCODE -eq 0) { return $candidate }
        }
    }
    return $null
}

# The fallback is the verified current 4.8 stable release. New stable 4.8 patches
# are discovered from the official GitHub releases API when available.
$godotCache = Join-Path $root '.tools\godot'
$godotFallback = '4.8-stable'
$godotApi = 'https://api.github.com/repos/godotengine/godot-builds/releases'
$godotHeaders = @{ 'User-Agent' = 'Tekken3Remake-Setup'; 'Accept' = 'application/vnd.github+json' }
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Get-GodotArchitecture {
    $arch = $env:PROCESSOR_ARCHITEW6432
    if (-not $arch) { $arch = $env:PROCESSOR_ARCHITECTURE }
    switch ($arch.ToUpperInvariant()) {
        'AMD64' { return 'win64' }
        'ARM64' { return 'windows_arm64' }
        'X86' { return 'win32' }
        default { throw "Unsupported Windows architecture: $arch" }
    }
}

function ConvertFrom-GodotVersionOutput([string]$Output) {
    # Accept the version line even if a warning appears before or after it.
    $match = [regex]::Match($Output, '(?im)^\s*(?:Godot(?: Engine)?\s+v?)?4\.8(?:\.(?<patch>\d+))?[.-]stable(?:[.\s]|$)[^\r\n]*')
    if (-not $match.Success -or $match.Value -match '(?i)(?:[.\s_-])mono(?:[.\s_-]|$)') { return $null }
    $patch = 0
    if ($match.Groups['patch'].Success) { $patch = [int]$match.Groups['patch'].Value }
    return [version]("4.8.$patch")
}

function Get-GodotConsole([string]$Path) {
    $dir = Split-Path -Parent $Path
    $stem = [IO.Path]::GetFileNameWithoutExtension($Path)
    foreach ($suffix in @('_console.exe', '.console.exe')) {
        $console = Join-Path $dir ($stem + $suffix)
        if (Test-Path -LiteralPath $console -PathType Leaf) { return $console }
    }
    return $Path
}

function Get-GodotVersion([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    foreach ($command in (@($Path) | Select-Object -Unique)) {
        $process = $null
        try {
            # Explicitly wait for the process and capture both streams, including
            # output from Windows GUI executables and console wrappers.
            $info = New-Object System.Diagnostics.ProcessStartInfo
            $info.FileName = $command
            $info.Arguments = '--version'
            $info.WorkingDirectory = Split-Path -Parent $command
            $info.UseShellExecute = $false
            $info.CreateNoWindow = $true
            $info.RedirectStandardOutput = $true
            $info.RedirectStandardError = $true
            $process = [System.Diagnostics.Process]::Start($info)
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $stderr = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(20000)) {
                $process.Kill()
                Write-Warning "Godot version probe timed out: $command"
                continue
            }
            if (-not $stdout.Wait(5000) -or -not $stderr.Wait(5000)) {
                Write-Warning "Godot version probe output did not close: $command"
                continue
            }
            $output = ($stdout.Result + [Environment]::NewLine + $stderr.Result).Trim()
            $version = ConvertFrom-GodotVersionOutput $output
            if ($process.ExitCode -eq 0 -and $null -ne $version) { return $version }
            Write-Warning "Godot version probe: $command (exit $($process.ExitCode)): $output"
        } catch {
            Write-Warning ("Godot version probe failed for " + $command + ": " + $_.Exception.Message)
        } finally {
            if ($process) { $process.Dispose() }
        }
    }
    return $null
}

function Find-ExtractedGodot([string]$Directory, [string]$Name) {
    # Official Windows ZIP layouts can contain a top-level directory.
    $matchesFound = @(Get-ChildItem -LiteralPath $Directory -Recurse -File -Filter $Name |
        Where-Object { $_.Name -eq $Name })
    if ($matchesFound.Count -ne 1) {
        $found = @(Get-ChildItem -LiteralPath $Directory -Recurse -File -Filter '*.exe' |
            Select-Object -ExpandProperty FullName) -join '; '
        throw "Expected exactly one $Name in the Godot archive; found $($matchesFound.Count). Executables: $found"
    }
    return $matchesFound[0].FullName
}

function Find-Godot([version]$Minimum) {
    $candidates = @()
    if (Test-Path -LiteralPath $godotCache) {
        $candidates += @(Get-ChildItem -LiteralPath $godotCache -Recurse -File -Filter 'Godot*.exe' |
            Where-Object { $_.Name -notlike '*console*' -and $_.DirectoryName -notlike '*.pending-*' } |
            Select-Object -ExpandProperty FullName)
    }
    foreach ($name in @('godot.exe','godot4.exe')) {
        $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue
        if ($cmd) { $candidates += $cmd.Source }
    }
    $packages = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path -LiteralPath $packages) {
        foreach ($package in @(Get-ChildItem -LiteralPath $packages -Directory -Filter 'GodotEngine.Godot_*')) {
            $candidates += @(Get-ChildItem -LiteralPath $package.FullName -Recurse -File -Filter 'Godot*.exe' |
                Where-Object { $_.Name -notlike '*console*' } | Select-Object -ExpandProperty FullName)
        }
    }
    $best = $null
    $bestVersion = $Minimum
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        $v = Get-GodotVersion $candidate
        if ($null -ne $v -and $v -ge $bestVersion) {
            $best = $candidate
            $bestVersion = $v
        }
    }
    return $best
}

function Ensure-Godot {
    $arch = Get-GodotArchitecture
    $tag = $godotFallback
    $minimum = [version]'4.8.0'
    $release = $null
    try {
        $releases = Invoke-RestMethod -Uri ($godotApi + '?per_page=100') -Headers $godotHeaders -TimeoutSec 20
        foreach ($item in $releases) {
            if ($item.draft -or $item.prerelease -or $item.tag_name -notmatch '^4\.8(?:\.(\d+))?-stable$') { continue }
            $patch = 0
            if ($Matches[1]) { $patch = [int]$Matches[1] }
            $v = [version]("4.8.$patch")
            if ($v -ge $minimum) {
                $minimum = $v
                $tag = $item.tag_name
                $release = $item
            }
        }
    } catch { Write-Warning 'Could not check for newer Godot patches; using the 4.8 stable fallback or an installed compatible version.' }

    $existing = Find-Godot $minimum
    if ($existing) {
        Write-Host "Using existing Godot: $existing"
        return $existing
    }

    $assetName = "Godot_v$($tag)_$arch.exe.zip"
    $exeName = "Godot_v$($tag)_$arch.exe"
    $url = "https://github.com/godotengine/godot-builds/releases/download/$tag/$assetName"
    $algorithm = 'SHA256'
    $hash = $null
    if ($release) {
        $asset = @($release.assets | Where-Object { $_.name -eq $assetName }) | Select-Object -First 1
        if ($asset -and $asset.digest -match '^sha256:([a-fA-F0-9]{64})$') { $hash = $Matches[1] }
    }
    if (-not $hash -and $tag -eq $godotFallback) {
        # Pinned SHA-512 checksums of the 4.8 stable Windows archives.
        $algorithm = 'SHA512'
        $hash = switch ($arch) {
            'win64' { '77434f7784af1cdec189904028a8ba1fe491c101d95eed480f9fe09d960eb33c06bd1115b03f5ad70a644315973b869296eb1cc9b8be45940b0acce4a0dd9b7a' }
            'win32' { 'e9fc3fed0c3b25e91495646f3c91e51b308a31b705f39b7fbe70f5e94158c93118e2b3077ff864beb61177481ab429b62536f4df65a6826280858caf496f4fdb' }
            'windows_arm64' { '70659cf711e03018328042e3f615d29d7b3bdac0077c482dac47c00057eec0d2e52a5c213f0b3e53edf79223b969ae0897ead6e2d4b35585ba2ec8c74bb88afc' }
        }
        $url = "https://github.com/godotengine/godot/releases/download/$tag/$assetName"
    }
    if (-not $hash) { throw "No verified checksum for $assetName; refusing to install an unverified engine." }

    New-Item -ItemType Directory -Path $godotCache -Force | Out-Null
    $destination = Join-Path $godotCache "$tag-$arch"
    $pending = Join-Path $godotCache ('.pending-' + [Guid]::NewGuid().ToString('N'))
    $zip = Join-Path $pending $assetName
    $unpacked = Join-Path $pending 'unpacked'
    New-Item -ItemType Directory -Path $pending -Force | Out-Null
    try {
        Write-Host "Downloading Godot $tag ($arch) from the official release..."
        $oldProgress = $ProgressPreference
        try {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $url -UseBasicParsing -OutFile $zip -TimeoutSec 600
        } finally { $ProgressPreference = $oldProgress }
        $actual = (Get-FileHash -LiteralPath $zip -Algorithm $algorithm).Hash
        if ($actual -ne $hash) { throw 'Godot archive checksum mismatch. Nothing was installed.' }
        Expand-Archive -LiteralPath $zip -DestinationPath $unpacked -Force
        $exe = Find-ExtractedGodot $unpacked $exeName
        $relativeExe = $exe.Substring($unpacked.Length).TrimStart([char[]]@([char]92, [char]47))
        Write-Host "Checking extracted Godot: $relativeExe"
        $v = Get-GodotVersion $exe
        if ($null -eq $v -or $v -ne $minimum) { throw "Downloaded Godot version check failed: expected $minimum, reported '$v'. See version probe output above." }
        # Never delete an existing installation. A broken directory is retained for diagnosis.
        if (Test-Path -LiteralPath $destination) {
            $destination = Join-Path $godotCache ("$tag-$arch-" + [Guid]::NewGuid().ToString('N'))
        }
        Move-Item -LiteralPath $unpacked -Destination $destination
        Write-Host "Installed Godot $v in $destination"
        return (Join-Path $destination $relativeExe)
    } finally {
        if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Recurse -Force }
    }
}


# The converter writes its manifest last. A compatible completed conversion
# can be reused without locating the original disc or installing Python.
function Get-ConverterVersion([string]$ProjectPath) {
    $reader = Get-Content -LiteralPath (Join-Path $ProjectPath 'platform\asset_catalog.gd') -Raw
    $match = [regex]::Match($reader, '(?m)^const CONVERTER_VERSION\s*:?=\s*(\d+)')
    if (-not $match.Success) { throw 'Could not determine required converter version.' }
    return [int]$match.Groups[1].Value
}

function Test-NonemptyFile([string]$Path) {
    $file = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    return ($null -ne $file -and -not $file.PSIsContainer -and $file.Length -gt 0)
}

function Test-ConvertedAssets([string]$Imported, [int]$Version) {
    try {
        $manifest = Get-Content -LiteralPath (Join-Path $Imported 'manifest.json') -Raw | ConvertFrom-Json
        if ($manifest.converter_version -ne $Version -or $manifest.source -notin @('jp_rev1','jp_orig','usa') -or
            $manifest.groups.core -ne $true -or $manifest.source_image_sha256 -notmatch '^[0-9a-fA-F]{64}$') { return $false }
        $required = @('tables\fight.json','tables\fighter.json','tables\pose.json','tables\camera.json','tables\ai.json','tables\flow.json','texture_index.json')
        foreach ($bank in (@(0..20) + @(99))) {
            $name = 'motion\divmot{0:D2}' -f $bank
            $required += @("$name.json.gz", "$name.poses.bin.gz")
        }
        foreach ($slot in 0..51) {
            $name = 'characters\costume_{0:D2}' -f $slot
            $required += @("$name\model.json", "$name\mesh.bin.gz")
        }
        foreach ($letter in 'abcdefgnijklmtu'.ToCharArray()) {
            $required += "stages\$letter\stage.json"
        }
        foreach ($relative in $required) {
            if (-not (Test-NonemptyFile (Join-Path $Imported $relative))) { return $false }
        }
        return $true
    } catch { return $false }
}

# Fingerprint file metadata instead of rereading gigabytes of media. Ignore
# Godot-generated outputs so that an import does not invalidate its own key.
function Get-ImportInputs([string]$ProjectPath, [string]$EnginePath) {
    $files = @(Get-ChildItem -LiteralPath $ProjectPath -File)
    foreach ($dir in @(Get-ChildItem -LiteralPath $ProjectPath -Directory)) {
        if ($dir.Name -in @('.godot','export')) { continue }
        $files += @(Get-ChildItem -LiteralPath $dir.FullName -Recurse -File)
    }
    $files = @($files | Where-Object {
        $_.Extension -notin @('.import','.translation','.uid','.md') -and $_.Name -ne '.gdignore'
    } | Sort-Object FullName)
    $engine = Get-Item -LiteralPath $EnginePath
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add("engine|$($engine.FullName)|$($engine.Length)|$($engine.LastWriteTimeUtc.Ticks)")
    $latest = [datetime]::MinValue
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($ProjectPath.Length).TrimStart([char[]]@([char]92,[char]47))
        $lines.Add("$relative|$($file.Length)|$($file.LastWriteTimeUtc.Ticks)")
        if ($file.LastWriteTimeUtc -gt $latest) { $latest = $file.LastWriteTimeUtc }
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($lines -join [Environment]::NewLine))
        $key = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')
    } finally { $sha.Dispose() }
    return @{ Key = $key; Latest = $latest }
}

function Get-ImportCache([string]$ProjectPath) {
    $cache = Join-Path $ProjectPath '.godot'
    if (-not (Test-NonemptyFile (Join-Path $cache 'global_script_class_cache.cfg'))) { return $null }
    $editor = Join-Path $cache 'editor'
    if (-not (Test-Path -LiteralPath $editor -PathType Container)) { return $null }
    $index = Get-ChildItem -LiteralPath $editor -File -Filter 'filesystem_cache*' |
        Where-Object { $_.Length -gt 0 } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
    $imported = Join-Path $cache 'imported'
    if (-not $index -or -not (Test-Path -LiteralPath $imported -PathType Container) -or
        -not (Get-ChildItem -LiteralPath $imported -File | Select-Object -First 1)) { return $null }
    return $index
}

function Test-ImportCurrent([string]$ProjectPath, [hashtable]$Inputs) {
    $cache = Get-ImportCache $ProjectPath
    if (-not $cache) { return $false }
    $interrupted = Join-Path $ProjectPath '.godot\tekken_setup_import.inprogress'
    if (Test-Path -LiteralPath $interrupted) { return $false }
    $stamp = Join-Path $ProjectPath '.godot\tekken_setup_import.key'
    if (Test-Path -LiteralPath $stamp -PathType Leaf) {
        return ((Get-Content -LiteralPath $stamp -Raw).Trim() -eq $Inputs.Key)
    }
    # Adopt an existing editor import from older installers if its index is
    # current. A smoke test still validates the scripts once.
    return ($cache.LastWriteTimeUtc -ge $Inputs.Latest)
}

function Write-SetupKey([string]$Path, [string]$Key) {
    $tempKey = $Path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($tempKey, $Key, [Text.Encoding]::ASCII)
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($tempKey, $Path, [NullString]::Value)
        } else {
            [IO.File]::Move($tempKey, $Path)
        }
    } finally {
        if (Test-Path -LiteralPath $tempKey) { Remove-Item -LiteralPath $tempKey -Force }
    }
}


# Launch the actual engine rather than relying on the console wrapper's exit
# status. Use a project-local working directory, explicit compatibility mode,
# and separate logs so Windows GUI executables cannot hide startup errors.
function Show-NeatScriptChecks([string]$Executable, [string]$ProjectPath) {
    Write-Host 'Checking NEAT script dependencies (parse only; no training or saves)...'
    $scripts = @(
        'core/ai/neat_value.gd','core/ai/neat_trial.gd','core/ai/neat_population.gd',
        'core/ai/neat_fighter_context.gd','core/ai/neat_opponent_model.gd','core/ai/neat_fighter_selector.gd',
        'app/neat_realtime_clock.gd','app/neat_loot.gd','app/neat_opponent.gd','app/neat_checkpoint_health.gd','app/neat_arcade.gd',
        'presentation/screens/neat_loot_view.gd','app/game.gd','app/neat_arcade_headless.gd','app/neat_headless.gd',
        'core/combat/combat.gd','core/fight/fight_state.gd','core/fight/fight_simulation.gd',
        'platform/save_store.gd','app/dev_options.gd','tests/neat_smoke.gd','tests/neat_loot_smoke.gd'
    )
    $failures = 0
    foreach ($script in $scripts) {
        $phase = 'check-' + [IO.Path]::GetFileNameWithoutExtension($script)
        # Standalone --check-only does not register autoload identifiers.
        # Check these scripts by loading (never instantiating) them after
        # normal project autoload startup; keep pure scripts on --check-only.
        if ($script -in @('presentation/screens/neat_loot_view.gd','app/game.gd','app/dev_options.gd')) {
            $arguments = '--script res://tests/neat_script_check.gd -- res://' + $script
        } else {
            $arguments = '--check-only --script res://' + $script
        }
        $check = Invoke-GodotSetup $Executable $ProjectPath $phase $arguments
        if ($check.ExitCode -ne 0 -or $check.ScriptFailure) {
            $failures++
            Write-Warning "Failing dependency: $script. Log: $($check.Log)"
            if ($failures -ge 4) { break }
        }
    }
    if ($failures -eq 0) { Write-Host 'Individual parser checks passed; review the original failing runtime log.' }
}

function Remove-OldSetupLogs([string]$Directory, [string]$Phase = '', [int]$Keep = 2, [string]$PreserveRun = '', [switch]$CollapseChecks) {
    if ($Keep -lt 0 -or -not (Test-Path -LiteralPath $Directory -PathType Container)) { return }
    $buckets = @{}
    foreach ($file in @(Get-ChildItem -LiteralPath $Directory -File -ErrorAction SilentlyContinue)) {
        if (-not ($file.Name -match '^(?<phase>.+)-(?<id>[0-9a-f]{32})\.(?:godot|stdout|stderr)\.log$')) { continue }
        $filePhase = $Matches['phase']
        $runKey = $filePhase + '-' + $Matches['id']
        if ($Phase -and $filePhase -ne $Phase) { continue }
        $bucketKey = if ($CollapseChecks -and $filePhase.StartsWith('check-')) { 'check' } else { $filePhase }
        if (-not $buckets.ContainsKey($bucketKey)) { $buckets[$bucketKey] = @{} }
        $runs = $buckets[$bucketKey]
        if (-not $runs.ContainsKey($runKey)) {
            $runs[$runKey] = @{ Key = $runKey; Files = New-Object 'System.Collections.Generic.List[IO.FileInfo]'; Latest = [datetime]::MinValue }
        }
        $runs[$runKey].Files.Add($file)
        if ($file.LastWriteTimeUtc -gt $runs[$runKey].Latest) { $runs[$runKey].Latest = $file.LastWriteTimeUtc }
    }
    foreach ($bucketKey in $buckets.Keys) {
        $runs = $buckets[$bucketKey]
        $ordered = @($runs.Values | Sort-Object @{ Expression = { $_.Latest }; Descending = $true }, @{ Expression = { $_.Key }; Descending = $true })
        $kept = 0
        $retained = @{}
        if ($PreserveRun -and $runs.ContainsKey($PreserveRun) -and $kept -lt $Keep) {
            $retained[$PreserveRun] = $true
            $kept++
        }
        foreach ($entry in $ordered) {
            if ($retained.ContainsKey($entry.Key)) { continue }
            if ($kept -lt $Keep) {
                $retained[$entry.Key] = $true
                $kept++
                continue
            }
            foreach ($item in $entry.Files) {
                try { Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop } catch {}
            }
        }
    }
}

function Invoke-GodotSetup([string]$Executable, [string]$ProjectPath, [string]$Phase, [string]$Arguments) {
    $logDir = Join-Path $root '.tools\setup-logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $prefix = Join-Path $logDir ($Phase + '-' + [Guid]::NewGuid().ToString('N'))
    $engineLog = $prefix + '.godot.log'
    $stdoutLog = $prefix + '.stdout.log'
    $stderrLog = $prefix + '.stderr.log'
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Executable
    $info.WorkingDirectory = $ProjectPath
    $info.Arguments = '--headless --path . --rendering-method gl_compatibility --log-file "' + $engineLog + '" ' + $Arguments
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    Write-Host "Godot $Phase log: $engineLog"
    $process = $null
    $exitCode = -1
    $output = ''
    $errors = ''
    try {
        $process = [System.Diagnostics.Process]::Start($info)
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        # Asset imports on slow computers may take a long time; wait for the
        # actual process to finish, not a detached console launcher.
        if ($Phase -eq 'smoke' -or $Phase.EndsWith('-smoke') -or $Phase.StartsWith('check-')) {
            if (-not $process.WaitForExit(120000)) {
                $process.Kill()
                throw "Godot $Phase timed out after 120 seconds."
            }
        } else { $process.WaitForExit() }
        if (-not $stdout.Wait(10000) -or -not $stderr.Wait(10000)) {
            throw 'Godot output streams did not close after the process exited.'
        }
        $output = $stdout.Result
        $errors = $stderr.Result
        $exitCode = $process.ExitCode
    } catch {
        $errors += [Environment]::NewLine + $_.Exception.Message
    } finally {
        if ($process) { $process.Dispose() }
        Set-Content -LiteralPath $stdoutLog -Value $output -Encoding UTF8
        Set-Content -LiteralPath $stderrLog -Value $errors -Encoding UTF8
        Remove-OldSetupLogs $logDir $Phase 2 ([IO.Path]::GetFileName($prefix))
    }
    $engineText = ''
    if (Test-Path -LiteralPath $engineLog -PathType Leaf) {
        $engineText = Get-Content -LiteralPath $engineLog -Raw
    }
    $combined = @($output,$errors,$engineText) -join [Environment]::NewLine
    # A script parse failure is fatal even when the editor reports exit 0.
    $scriptFailure = $combined -match '(?im)(?:SCRIPT ERROR:|Parse Error:|Failed to load script|Failed to compile|GDScript.*compilation failed|Compile Error:|Warning treated as error)'
    if ($exitCode -ne 0 -or $scriptFailure) {
        if ($scriptFailure -and $exitCode -eq 0) {
            Write-Warning "Godot $Phase reported script errors despite exit code 0. Logs: $prefix.*.log"
        } else {
            Write-Warning "Godot $Phase returned $exitCode. Logs: $prefix.*.log"
        }
        if ($scriptFailure) {
            # Show the first parser errors with their source locations. The last
            # lines of an import often contain only cascading dependent errors.
            $scriptLines = @($combined -split '\r?\n' | Where-Object { $_ -match '(?i)SCRIPT ERROR:|Parse Error:|Failed to load script|Failed to compile|Compile Error:|Warning treated as error|\bat:\s' } | Select-Object -Unique -First 60)
            foreach ($line in $scriptLines) { Write-Host $line }
        } else {
            $tail = @($combined -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -Last 35)
            foreach ($line in $tail) { Write-Host $line }
        }
    }
    return @{ ExitCode = $exitCode; ScriptFailure = $scriptFailure; Output = $combined; Log = $engineLog }
}

if ($SelfTest) {
    $cases = @(
        @{ Text = '4.8.stable.official.123abc'; Expected = '4.8.0' },
        @{ Text = "WARNING: startup message`n4.8.1.stable.official.123abc"; Expected = '4.8.1' },
        @{ Text = 'Godot Engine v4.8-stable'; Expected = '4.8.0' },
        @{ Text = '4.8.0.stable.official.123abc'; Expected = '4.8.0' },
        @{ Text = '4.8.beta1.official.123abc'; Expected = '' },
        @{ Text = '4.7.stable.official.123abc'; Expected = '' },
        @{ Text = '4.8.stable.mono.official.123abc'; Expected = '' },
        @{ Text = ''; Expected = '' }
    )
    foreach ($case in $cases) {
        $actual = [string](ConvertFrom-GodotVersionOutput $case.Text)
        if ($actual -ne $case.Expected) { throw "Version regression: '$($case.Text)' returned '$actual', expected '$($case.Expected)'" }
    }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('tekken-godot-test-' + [Guid]::NewGuid().ToString('N'))
    try {
        $nested = Join-Path $temp 'nested folder'
        New-Item -ItemType Directory -Path $nested -Force | Out-Null
        $name = 'Godot_v4.8-stable_win64.exe'
        $exe = Join-Path $nested $name
        $console = Join-Path $nested 'Godot_v4.8-stable_win64_console.exe'
        New-Item -ItemType File -Path $exe, $console | Out-Null
        if ((Find-ExtractedGodot $temp $name) -ne $exe) { throw 'Nested archive regression' }
        if ((Get-GodotConsole $exe) -ne $console) { throw 'Console wrapper regression' }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
    # Cache regression fixtures require neither a ROM nor Godot.
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('tekken-cache-test-' + [Guid]::NewGuid().ToString('N'))
    try {
        $fakeProject = Join-Path $temp 'remake'
        $fakeCache = Join-Path $fakeProject '.godot'
        $fakeEngine = Join-Path $temp 'godot.exe'
        New-Item -ItemType Directory -Path (Join-Path $fakeCache 'editor'), (Join-Path $fakeCache 'imported') -Force | Out-Null
        Set-Content -LiteralPath $fakeEngine -Value 'engine'
        $fakeScript = Join-Path $fakeProject 'example.gd'
        Set-Content -LiteralPath $fakeScript -Value 'extends Node'
        Set-Content -LiteralPath (Join-Path $fakeCache 'global_script_class_cache.cfg') -Value 'class cache'
        Set-Content -LiteralPath (Join-Path $fakeCache 'imported\fixture.ctex') -Value 'cache'
        Set-Content -LiteralPath (Join-Path $fakeCache 'editor\filesystem_cache10') -Value 'index'
        $inputs = Get-ImportInputs $fakeProject $fakeEngine
        if (-not (Test-ImportCurrent $fakeProject $inputs)) { throw 'Existing import adoption regression' }
        $key = Join-Path $fakeCache 'tekken_setup_import.key'
        Write-SetupKey $key $inputs.Key
        if (-not (Test-ImportCurrent $fakeProject (Get-ImportInputs $fakeProject $fakeEngine))) { throw 'Unchanged import regression' }
        $pending = Join-Path $fakeCache 'tekken_setup_import.inprogress'
        Write-SetupKey $pending 'interrupted fixture'
        if (Test-ImportCurrent $fakeProject $inputs) { throw 'Interrupted import incorrectly adopted' }
        Remove-Item -LiteralPath $pending
        Write-SetupKey $key $inputs.Key
        if (-not (Test-ImportCurrent $fakeProject $inputs)) { throw 'Atomic key replacement regression' }
        Add-Content -LiteralPath $fakeScript -Value '# changed'
        if (Test-ImportCurrent $fakeProject (Get-ImportInputs $fakeProject $fakeEngine)) { throw 'Changed script did not invalidate import' }
        Remove-Item -LiteralPath (Join-Path $fakeCache 'global_script_class_cache.cfg')
        if (Test-ImportCurrent $fakeProject $inputs) { throw 'Missing cache accepted' }
        if (Test-ConvertedAssets (Join-Path $fakeProject 'imported') 4) { throw 'Missing conversion accepted' }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
    # Log retention regression fixture: keep latest + 1 backup per phase.
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('tekken-log-test-' + [Guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $temp -Force | Out-Null
        $baseTime = (Get-Date).AddMinutes(-10)
        $specs = @(
            @{ Run = 'smoke-00000000000000000000000000000001'; Offset = 1 },
            @{ Run = 'smoke-00000000000000000000000000000002'; Offset = 2 },
            @{ Run = 'smoke-00000000000000000000000000000003'; Offset = 3 },
            @{ Run = 'check-a-00000000000000000000000000000001'; Offset = 4 },
            @{ Run = 'check-b-00000000000000000000000000000002'; Offset = 5 },
            @{ Run = 'check-c-00000000000000000000000000000003'; Offset = 6 }
        )
        foreach ($spec in $specs) {
            foreach ($stream in @('godot','stdout','stderr')) {
                $p = Join-Path $temp ($spec.Run + '.' + $stream + '.log')
                Set-Content -LiteralPath $p -Value 'fixture'
                (Get-Item -LiteralPath $p).LastWriteTimeUtc = $baseTime.AddSeconds($spec.Offset)
            }
        }
        Remove-OldSetupLogs $temp 'smoke' 2 'smoke-00000000000000000000000000000003'
        $smokeLeft = @(Get-ChildItem -LiteralPath $temp -File -Filter 'smoke-*.log')
        if ($smokeLeft.Count -ne 6 -or (Test-Path -LiteralPath (Join-Path $temp 'smoke-00000000000000000000000000000001.godot.log'))) {
            throw 'Per-phase setup log retention regression'
        }
        Remove-OldSetupLogs $temp '' 2 '' -CollapseChecks
        $checkLeft = @(Get-ChildItem -LiteralPath $temp -File -Filter 'check-*.log')
        if ($checkLeft.Count -ne 6 -or (Test-Path -LiteralPath (Join-Path $temp 'check-a-00000000000000000000000000000001.godot.log'))) {
            throw 'Collapsed check setup log retention regression'
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
    Write-Host 'Godot installer and incremental cache regression checks passed.'
    exit 0
}

try {
    Write-Host '=== Tekken 3 NEAT setup ==='
    if (-not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))) {
        throw 'Extract or clone the complete master branch before running Setup.bat.'
    }
    $documents = [Environment]::GetFolderPath('MyDocuments')
    if (-not $documents) { throw 'Could not locate your Windows Documents folder.' }
    $saveFolder = Join-Path $documents 'Tekken3'
    New-Item -ItemType Directory -Path $saveFolder -Force | Out-Null
    Write-Host "NEAT saves: $saveFolder"
    $assetVersion = Get-ConverterVersion $project
    $imported = Join-Path $project 'imported'
    $converted = $false
    if (-not $ForceConvert -and (Test-ConvertedAssets $imported $assetVersion)) {
        Write-Host 'Existing PlayStation conversion is valid; skipping ROM extraction and conversion.'
    } else {
        Write-Host 'Conversion missing, incomplete, outdated or explicitly requested.'
        $venv = Join-Path $root '.venv'
        $venvPython = Join-Path $venv 'Scripts\python.exe'
        if (-not (Test-Path -LiteralPath $venvPython -PathType Leaf)) {
            $python = Find-Python
            if (-not $python) { Install-Package 'Python.Python.3.12'; $python = Find-Python }
            if (-not $python) { throw 'Python 3.10+ was not found. Install Python 3.12 and rerun setup.' }
            & $python -m venv $venv
            if ($LASTEXITCODE -ne 0) { throw 'Could not create Python virtual environment.' }
        }
        & $venvPython -c 'import numpy, PIL, xxhash'
        if ($LASTEXITCODE -ne 0) {
            & $venvPython -m pip install numpy pillow xxhash
            if ($LASTEXITCODE -ne 0) { throw 'Python dependency installation failed.' }
        }
        if (-not (Get-Command ffmpeg.exe -ErrorAction SilentlyContinue)) {
            try { Install-Package 'Gyan.FFmpeg' } catch { Write-Warning 'FFmpeg unavailable; converter can use fallback formats for uncompressed source media.' }
        }
        $romFolder = $saveFolder
        Write-Host "Looking for your Tekken 3 PlayStation image in $romFolder"
        if (-not (Test-Path -LiteralPath $romFolder -PathType Container)) {
            New-Item -ItemType Directory -Path $romFolder -Force | Out-Null
            throw "Put your own Tekken 3 PlayStation image (.cue preferred, with its tracks) in $romFolder and run Setup.bat again."
        }
        & $venvPython (Join-Path $root 'tools\remake_import\convert.py') --auto-image-dir $romFolder
        if ($LASTEXITCODE -ne 0 -or -not (Test-ConvertedAssets $imported $assetVersion)) {
            throw 'Game data conversion failed or required core assets are missing. Check disc format and dependencies.'
        }
        $converted = $true
    }

    $godot = Ensure-Godot
    $inputs = Get-ImportInputs $project $godot
    $importKey = Join-Path $project '.godot\tekken_setup_import.key'
    $testKey = Join-Path $project '.godot\tekken_setup_smoke.key'
    $importPending = Join-Path $project '.godot\tekken_setup_import.inprogress'
    $didImport = $false
    if ($ForceImport -or $converted -or -not (Test-ImportCurrent $project $inputs)) {
        Write-Host 'Importing changed or missing assets and scripts in Godot...'
        New-Item -ItemType Directory -Path (Join-Path $project '.godot') -Force | Out-Null
        Write-SetupKey $importPending $inputs.Key
        foreach ($keyFile in @($importKey,$testKey)) {
            if (Test-Path -LiteralPath $keyFile) { Remove-Item -LiteralPath $keyFile -Force }
        }
        $result = Invoke-GodotSetup $godot $project 'import' '--editor --import'
        if ($result.ExitCode -ne 0 -or $result.ScriptFailure -or -not (Get-ImportCache $project)) {
            if ($result.ScriptFailure) {
                Show-NeatScriptChecks $godot $project
            }
            throw "Godot import failed or cache is incomplete (exit $($result.ExitCode)). See $($result.Log) and companion stdout/stderr logs. Converted ROM data has been retained."
        }
        $didImport = $true
        $inputs = Get-ImportInputs $project $godot
    } else {
        Write-Host 'Godot import cache is current; skipping editor import.'
    }
    Write-SetupKey $importKey $inputs.Key
    if ($didImport -and (Test-Path -LiteralPath $importPending)) { Remove-Item -LiteralPath $importPending -Force }

    $tested = $false
    if (-not $didImport -and (Test-Path -LiteralPath $testKey -PathType Leaf)) {
        $tested = ((Get-Content -LiteralPath $testKey -Raw).Trim() -eq $inputs.Key)
    }
    if (-not $tested) {
        Write-Host 'Running the NEAT engine smoke test for this project version...'
        $test = Invoke-GodotSetup $godot $project 'smoke' '--script res://tests/neat_smoke.gd'
        if ($test.ExitCode -ne 0 -or $test.ScriptFailure -or $test.Output -notmatch 'NEAT smoke checks passed') {
            if ($test.ScriptFailure) { Show-NeatScriptChecks $godot $project }
            throw "NEAT smoke test failed (exit $($test.ExitCode)); shortcuts were not updated. See $($test.Log) and companion stdout/stderr logs."
        }
        Write-Host 'Running the NEAT loot smoke test for this project version...'
        $lootTest = Invoke-GodotSetup $godot $project 'loot-smoke' '--script res://tests/neat_loot_smoke.gd'
        if ($lootTest.ExitCode -ne 0 -or $lootTest.ScriptFailure -or $lootTest.Output -notmatch 'NEAT loot smoke: 0 failures') {
            if ($lootTest.ScriptFailure) { Show-NeatScriptChecks $godot $project }
            throw "NEAT loot smoke test failed (exit $($lootTest.ExitCode)); shortcuts were not updated. See $($lootTest.Log) and companion stdout/stderr logs."
        }
        Write-SetupKey $testKey $inputs.Key
    } else {
        Write-Host 'NEAT smoke test already passed for these inputs; skipping.'
    }

    $desktop = [Environment]::GetFolderPath('DesktopDirectory')
    $shell = New-Object -ComObject WScript.Shell
    $hiddenLauncher = Join-Path $root 'tools\launch_hidden.vbs'
    $scriptHost = Join-Path $env:SystemRoot 'System32\wscript.exe'
    if (-not (Test-Path -LiteralPath $hiddenLauncher -PathType Leaf) -or -not (Test-Path -LiteralPath $scriptHost -PathType Leaf)) {
        throw 'Windowless launcher or Windows Script Host is missing.'
    }
    $launchArguments = '"' + $hiddenLauncher + '" -Godot "' + $godot + '" -Project "' + $project + '" -SaveFolder "' + $saveFolder + '"'
    $links = @(
        @{ Name = 'Tekken 3 NEAT Arcade Auto-Play'; Mode = ' -Graphical' },
        @{ Name = 'Tekken 3 NEAT Headless Auto-Play'; Mode = '' },
        @{ Name = 'Tekken 3 NEAT Competitive Training'; Mode = ' -Competitive' },
        @{ Name = 'Tekken 3 NEAT Stop Training'; Mode = ' -Stop' },
        @{ Name = 'Tekken 3 NEAT Checkpoint Recovery'; Mode = ' -Recovery' }
    )
    foreach ($link in $links) {
        $shortcut = $shell.CreateShortcut((Join-Path $desktop ($link.Name + '.lnk')))
        $shortcut.TargetPath = $scriptHost
        $shortcut.Arguments = $launchArguments + $link.Mode
        $shortcut.WindowStyle = 1
        $shortcut.WorkingDirectory = $project
        $shortcut.IconLocation = $godot + ',0'
        $shortcut.Save()
        $verified = $shell.CreateShortcut((Join-Path $desktop ($link.Name + '.lnk')))
        if ($verified.TargetPath -ine $scriptHost -or $verified.Arguments -ne ($launchArguments + $link.Mode)) {
            throw "Shortcut verification failed: $($link.Name). Setup can be safely retried."
        }
    }
    # Remove only old shortcuts created for this installation, not links belonging
    # to another copy of the project or unrelated desktop items.
    foreach ($oldName in @('Tekken 3 Remake','Tekken 3 NEAT','Tekken 3 NEAT Champion Challenge','Tekken 3 NEAT Training','Tekken 3 NEAT Headless Training','Tekken 3 NEAT Headless Parallel Training')) {
        $oldPath = Join-Path $desktop ($oldName + '.lnk')
        if (Test-Path -LiteralPath $oldPath -PathType Leaf) {
            $oldLink = $shell.CreateShortcut($oldPath)
            if ($oldLink.WorkingDirectory.TrimEnd([char[]]@([char]92,[char]47)) -eq $project.TrimEnd([char[]]@([char]92,[char]47))) {
                Remove-Item -LiteralPath $oldPath -Force
            }
        }
    }
    Remove-OldSetupLogs (Join-Path $root '.tools\setup-logs') '' 2 '' -CollapseChecks
    Write-Host 'Setup complete. Arcade, Headless, Competitive, Stop Training and Checkpoint Recovery shortcuts refreshed (no runtime terminal).'
    if (-not $NoLaunch) {
        Write-Host 'Starting autonomous NEAT Arcade with hidden supervisor...'
        Start-Process -FilePath $scriptHost -ArgumentList ($launchArguments + ' -Graphical') -WorkingDirectory $project
    }
    exit 0
} catch {
    Write-Host ("SETUP FAILED: " + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
