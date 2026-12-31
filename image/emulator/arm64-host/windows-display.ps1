# Shows the screen of an emulator that runs on another computer in a window on this one, and lets
# the keyboard and mouse control it. Use it for an emulator started with start-emulator.sh.
#
# Needs OpenSSH client (part of Windows 10), Android platform-tools (adb) and scrcpy. adb and scrcpy
# are looked up on the path unless their locations are given.
#
#   .\windows-display.ps1 -Target sdc1-01-02
#   .\windows-display.ps1 -Target user@host -Port 5582 -Adb C:\platform-tools\adb.exe -Scrcpy C:\scrcpy\scrcpy.exe
#
# The emulator listens on its own computer only. The script opens an encrypted SSH tunnel to its
# adb port, connects adb through the tunnel and shows the screen until the window is closed.
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [int]$Port = 5580,
    [string]$Adb = "adb",
    [string]$Scrcpy = "scrcpy",
    # Set to show the sound of the emulator as well (the default leaves it off).
    [switch]$WithAudio
)

$adbPort = $Port + 1
$serial = "127.0.0.1:$adbPort"

$tunnel = Start-Process ssh -PassThru -WindowStyle Hidden -ArgumentList @(
    "-N", "-o", "BatchMode=yes", "-o", "ExitOnForwardFailure=yes", "-o", "ServerAliveInterval=30",
    "-L", "$adbPort`:127.0.0.1`:$adbPort", $Target)
try {
    # The tunnel needs a moment before the local port accepts connections.
    $connected = $false
    foreach ($attempt in 1..10) {
        Start-Sleep -Seconds 1
        if ($tunnel.HasExited) { throw "The SSH tunnel to $Target could not be opened." }
        $output = & $Adb connect $serial
        if ("$output" -match "connected to") { $connected = $true; break }
    }
    if (-not $connected) { throw "adb could not reach the emulator on $Target through the tunnel." }

    # adb reports the device as offline for a moment after connecting.
    $ready = $false
    foreach ($attempt in 1..30) {
        Start-Sleep -Milliseconds 500
        $state = & $Adb -s $serial get-state
        if ("$state" -eq "device") { $ready = $true; break }
    }
    if (-not $ready) { throw "The emulator on $Target did not become ready for adb." }
    Write-Host "Connected to the emulator on $Target (console port $Port)."

    $options = @("-s", $serial, "--window-title", "Taku OS on $Target", "--stay-awake")
    if (-not $WithAudio) { $options += "--no-audio" }
    & $Scrcpy @options
    if ($LASTEXITCODE -ne 0) { throw "scrcpy ended with exit code $LASTEXITCODE." }
}
finally {
    & $Adb disconnect $serial | Out-Null
    if ($tunnel -and -not $tunnel.HasExited) { Stop-Process -Id $tunnel.Id -Confirm:$false }
}
