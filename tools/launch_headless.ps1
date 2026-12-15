# Use the real engine directly, never the optional console wrapper.
param(
    [Parameter(Mandatory=$true)][string]$Godot,
    [Parameter(Mandatory=$true)][string]$Project,
    [Parameter(Mandatory=$true)][string]$SaveFolder
)
$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath $Project
$logFolder = Join-Path $SaveFolder 'neat_logs'
New-Item -ItemType Directory -Path $logFolder -Force | Out-Null
$log = Join-Path $logFolder ('headless-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
Write-Host 'Tekken 3 NEAT Headless Auto-Play | Normal speed (60 Hz)'
Write-Host "Log: $log"
Write-Host 'Press Ctrl+C to stop; completed matches are saved automatically.'
# Piping native output causes Windows PowerShell to wait even for a GUI exe.
& $Godot --headless --path . --rendering-method gl_compatibility --log-file $log --script res://app/neat_arcade_headless.gd -- "--neat-save-dir=$SaveFolder" 2>&1 | ForEach-Object { Write-Host $_ }
$code = $LASTEXITCODE
if ($code -ne 0) {
    Write-Host "Headless exited with code $code. See $log."
    Read-Host 'Press Enter to close'
}
exit $code
