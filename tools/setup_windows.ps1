# Run from Setup.bat on Windows 10/11. No game data is downloaded.
param([switch]$SelfTest)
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
    foreach ($command in (@((Get-GodotConsole $Path), $Path) | Select-Object -Unique)) {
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
    Write-Host 'Godot installer regression checks passed.'
    exit 0
}

try {
    Write-Host '=== Tekken 3 NEAT setup ==='
    if (-not (Test-Path -LiteralPath (Join-Path $project 'project.godot'))) {
        throw 'Extract or clone the complete master branch before running Setup.bat.'
    }
    $python = Find-Python
    if (-not $python) { Install-Package 'Python.Python.3.12'; $python = Find-Python }
    if (-not $python) { throw 'Python 3.10+ was not found. Install Python 3.12 and rerun setup.' }
    $venv = Join-Path $root '.venv'
    $venvPython = Join-Path $venv 'Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $venvPython)) {
        & $python -m venv $venv
        if ($LASTEXITCODE -ne 0) { throw 'Could not create Python virtual environment.' }
    }
    & $venvPython -m pip install numpy pillow xxhash
    if ($LASTEXITCODE -ne 0) { throw 'Python dependency installation failed.' }

    $godot = Ensure-Godot

    if (-not (Get-Command ffmpeg.exe -ErrorAction SilentlyContinue)) {
        try { Install-Package 'Gyan.FFmpeg' } catch { Write-Warning 'FFmpeg unavailable; converter can use fallback formats for uncompressed source media.' }
    }

    # Use the Windows known-folder API, including redirected/OneDrive Documents.
    $documents = [Environment]::GetFolderPath('MyDocuments')
    $romFolder = Join-Path $documents 'Tekken3'
    Write-Host "Looking for your Tekken 3 PlayStation image in $romFolder"
    if (-not (Test-Path -LiteralPath $romFolder -PathType Container)) {
        New-Item -ItemType Directory -Path $romFolder -Force | Out-Null
        throw "Put your own Tekken 3 PlayStation image (.cue preferred, with its tracks) in $romFolder and run Setup.bat again."
    }
    $images = @(Get-ChildItem -LiteralPath $romFolder -Recurse -File |
        Where-Object { $_.Extension -in @('.cue','.iso','.bin','.ecm','.chd') })
    # A cue sheet represents a whole disc, unlike the individual .bin audio/data tracks.
    $cues = @($images | Where-Object { $_.Extension -eq '.cue' })
    $standalone = @($images | Where-Object { $_.Extension -in @('.chd','.iso') })
    if ($cues.Count -gt 0) { $images = $cues }
    elseif ($standalone.Count -gt 0) { $images = $standalone }
    if ($images.Count -eq 0) {
        throw "No supported PlayStation disc found in $romFolder. Extract ZIP/7z archives first. MAME arcade-only ROM sets cannot be used by the PlayStation NEAT Arcade mode."
    }
    # Prefer filenames identifying Tekken 3, then the supported Japan Rev.1 / USA releases.
    # The converter validates the real disc contents; filenames alone are not validation.
    $named = @($images | Where-Object { $_.BaseName -match '(?i)tekken[ _.-]*3|SLPS[ _.-]*(91202|01300)|SLUS[ _.-]*00402' })
    if ($named.Count -gt 0) { $images = $named }
    $images = @($images | Sort-Object @{Expression={
        if ($_.BaseName -match '(?i)rev[ ._-]*1|91202') { 0 }
        elseif ($_.BaseName -match '(?i)usa|00402') { 1 }
        else { 2 }
    }}, FullName)
    $image = $images[0].FullName
    if ($images.Count -gt 1) {
        Write-Host "Found $($images.Count) candidate images; using $image"
    } else {
        Write-Host "Detected: $image"
    }
    if ([IO.Path]::GetExtension($image) -eq '.chd' -and -not (Get-Command chdman.exe -ErrorAction SilentlyContinue)) {
        throw 'CHD conversion requires chdman from MAME on PATH. Install it or use a CUE/BIN image.'
    }
    & $venvPython (Join-Path $root 'tools\remake_import\convert.py') --image $image
    if ($LASTEXITCODE -ne 0) { throw 'Game data conversion failed. Check disc format and dependencies.' }

    $godotConsole = Get-GodotConsole $godot
    Write-Host 'Importing assets and scripts in Godot...'
    $process = Start-Process -FilePath $godotConsole -ArgumentList @('--headless','--path',('"' + $project + '"'),'--editor','--import') -WorkingDirectory $root -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Godot import failed ($($process.ExitCode))." }

    Write-Host 'Running the NEAT engine smoke test...'
    $test = Start-Process -FilePath $godotConsole -ArgumentList @('--headless','--path',('"' + $project + '"'),'--script','res://tests/neat_smoke.gd') -WorkingDirectory $root -Wait -PassThru
    if ($test.ExitCode -ne 0) { throw "NEAT smoke test failed ($($test.ExitCode)); shortcuts were not updated." }

    $desktop = [Environment]::GetFolderPath('DesktopDirectory')
    $shell = New-Object -ComObject WScript.Shell
    $links = @(
        @{ Name = 'Tekken 3 Remake'; Args = '' },
        @{ Name = 'Tekken 3 NEAT'; Args = '-- --neat-arcade' },
        @{ Name = 'Tekken 3 NEAT Champion Challenge'; Args = '-- --fight --neat' },
        @{ Name = 'Tekken 3 NEAT Training'; Args = '-- --fight --neat-train' }
    )
    foreach ($link in $links) {
        $shortcut = $shell.CreateShortcut((Join-Path $desktop ($link.Name + '.lnk')))
        $shortcut.TargetPath = $godot
        $shortcut.Arguments = ('--path "' + $project + '" ' + $link.Args).Trim()
        $shortcut.WorkingDirectory = $project
        $shortcut.IconLocation = $godot + ',0'
        $shortcut.Save()
    }
    Write-Host 'Setup complete. Starting autonomous NEAT Arcade...'
    Start-Process -FilePath $godot -ArgumentList @('--path', ('"' + $project + '"'), '--', '--neat-arcade') -WorkingDirectory $project
    exit 0
} catch {
    Write-Host ("SETUP FAILED: " + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
