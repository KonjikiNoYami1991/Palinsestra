# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
#
# Installs the ready-made package of the latest release on Windows 10/11, for your user only. Nothing
# is built: it downloads the file, checks its sha256 and puts the app where install\app.ps1 would.
# Run again, it updates. From PowerShell or the Command Prompt:
#
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1 | iex"
#
# To remove the app (playlists and settings stay):
#
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1))) -Uninstall"
#
# Only ASCII and no byte order mark: this file is read from the network by Windows PowerShell 5.1.
param([switch]$Uninstall, [string]$Lang)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # without it, downloads on PowerShell 5.1 are extremely slow
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$Repo = 'https://github.com/KonjikiNoYami1991/Palinsestra'
# Another address is only for the tests (.github/workflows/install.yml).
$Base = if ($env:PALINSESTRA_RELEASE_URL) { $env:PALINSESTRA_RELEASE_URL } else { "$Repo/releases/latest/download" }
$File = 'palinsestra-windows-x64.zip'
$Dest = Join-Path $env:LOCALAPPDATA 'Programs\Palinsestra'
$Exe = Join-Path $Dest 'palinsestra.exe'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Palinsestra.lnk'

$Wanted = if ($Lang) { $Lang } elseif ($env:PALINSESTRA_LANG) { $env:PALINSESTRA_LANG } else { (Get-UICulture).Name }
$Italian = $Wanted -match '^it\b'
function Select-Text($En, $It) { if ($Italian) { $It } else { $En } }
function Say($En, $It) { Write-Host "  $(Select-Text $En $It)" }
function Stop-Here($En, $It) { throw (Select-Text $En $It) }

$New = "$Dest.new"
$Old = "$Dest.old"
# One single move, tried for a few seconds: if a file is in use (Windows keeps them busy a little after closing) the
# folder stays whole. Deleting it instead would leave half of it, which no longer looks like the app.
function Move-App($From, $To) {
    for ($Try = 1; ; $Try++) {
        try { Move-Item $From $To; return } catch { if ($Try -ge 10) { throw } }
        Start-Sleep -Seconds 1
    }
}
# From the release, three times: a connection may drop.
function Save-File($Name, $To) {
    for ($Try = 1; ; $Try++) {
        try { Invoke-WebRequest -UseBasicParsing "$Base/$Name" -OutFile $To; return } catch { if ($Try -ge 3) { throw } }
        Start-Sleep -Seconds 2
    }
}

$Temp = Join-Path ([IO.Path]::GetTempPath()) "palinsestra-$([Guid]::NewGuid().ToString('N'))"
try {
    # Interrupted right between the two versions (a power cut): the previous one goes back to its place.
    if (-not (Test-Path $Dest) -and (Test-Path (Join-Path $Old 'palinsestra.exe'))) { Move-Item $Old $Dest }
    # A folder is replaced or removed only if it really contains the app.
    if ((Test-Path $Dest) -and -not (Test-Path $Exe)) {
        Stop-Here "$Dest exists but does not look like Palinsestra: leaving it alone." "$Dest esiste ma non sembra Palinsestra: non la tocco."
    }
    if (Get-Process -Name palinsestra -ErrorAction SilentlyContinue) {
        Stop-Here 'Palinsestra is open: close it and run the command again.' 'Palinsestra risulta aperta: chiudila e rilancia il comando.'
    }
    if ($Uninstall) {
        if (-not (Test-Path $Dest)) { Stop-Here "Palinsestra is not installed in $Dest." "Palinsestra non risulta installata in $Dest." }
        if (Test-Path $Old) { Remove-Item -Recurse -Force $Old }
        try { Move-App $Dest $Old }
        catch {
            Stop-Here "Some files of Palinsestra are in use: restart Windows and run the command again. Nothing was changed. ($($_.Exception.Message))" `
                "Alcuni file di Palinsestra sono in uso: riavvia Windows e rilancia il comando. Non ho cambiato nulla. ($($_.Exception.Message))"
        }
        Remove-Item -Recurse -Force $Old
        Remove-Item -Force $Shortcut -ErrorAction SilentlyContinue
        Say "OK, removed. Playlists and settings are still in: $(Join-Path $env:APPDATA 'Palinsestra')" `
            "OK, tolta. Playlist e impostazioni sono rimaste in: $(Join-Path $env:APPDATA 'Palinsestra')"
        return
    }
    if (-not [Environment]::Is64BitOperatingSystem) { Stop-Here '64-bit Windows is needed.' 'Serve Windows a 64 bit.' }
    # Built here with install\app.ps1: it is usually newer than the package and updates itself.
    if (Test-Path (Join-Path $Dest 'install.json')) {
        Stop-Here 'Palinsestra is already installed with the command that builds it: it updates from its own Updates button. Nothing was changed.' `
            'Palinsestra risulta installata col comando che la compila: si aggiorna dal suo pulsante Aggiornamenti. Non ho cambiato nulla.'
    }

    New-Item -ItemType Directory -Force $Temp | Out-Null
    $Zip = Join-Path $Temp $File
    Say 'Downloading Palinsestra (about 75 MB)...' 'Scarico Palinsestra (circa 75 MB)...'
    try {
        Save-File 'SHA256SUMS.txt' (Join-Path $Temp 'sums')
        Save-File $File $Zip
    }
    catch {
        Stop-Here "The download did not succeed: check the connection and try again. The files are here: $Repo/releases/latest ($($_.Exception.Message))" `
            "Lo scaricamento non riesce: controlla la connessione e riprova. I file sono qui: $Repo/releases/latest ($($_.Exception.Message))"
    }
    $Expected = Get-Content (Join-Path $Temp 'sums') | ForEach-Object { $Hash, $Name = $_ -split '\s+\*?', 2; if ($Name -eq $File) { $Hash } }
    if (-not $Expected -or (Get-FileHash $Zip -Algorithm SHA256).Hash -ne $Expected) {
        Stop-Here 'The downloaded file is not the expected one (different sha256): thrown away. Nothing was changed.' `
            'Il file scaricato non corrisponde (sha256 diverso): buttato. Non ho cambiato nulla.'
    }
    Say 'OK, downloaded and verified' 'OK, scaricato e verificato'

    # Microsoft's C++ components: almost every computer has them already.
    $System = Join-Path $env:windir 'System32'
    if (@('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') | Where-Object { -not (Test-Path (Join-Path $System $_)) }) {
        Say "Installing Microsoft's Visual C++ components (Windows may ask for permission)..." `
            'Installo i componenti Visual C++ di Microsoft (Windows potrebbe chiedere il permesso)...'
        if (Get-Command winget -ErrorAction SilentlyContinue) {
            winget install -e --id Microsoft.VCRedist.2015+.x64 --accept-package-agreements --accept-source-agreements | Out-Null
        }
        if (-not (Test-Path (Join-Path $System 'vcruntime140_1.dll'))) {
            Say 'They are still missing: if the app does not open, install them from https://aka.ms/vs/17/release/vc_redist.x64.exe' `
                'Mancano ancora: se l''app non si apre, installali da https://aka.ms/vs/17/release/vc_redist.x64.exe'
        }
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
        [IO.Compression.ZipFile]::ExtractToDirectory($Zip, (Join-Path $Temp 'app'))
        foreach ($Path in $New, $Old) { if (Test-Path $Path) { Remove-Item -Recurse -Force $Path } }
        New-Item -ItemType Directory -Force (Split-Path $Dest) | Out-Null
        # Copied, not moved: the temporary folder may be on another disk.
        Copy-Item -Recurse (Join-Path $Temp 'app\Palinsestra') $New
    }
    catch {
        Stop-Here "The new version could not be copied. Nothing was changed. The reason: $($_.Exception.Message)" `
            "Non riesco a copiare la versione nuova. Non ho cambiato nulla. Il motivo: $($_.Exception.Message)"
    }
    # The previous version is thrown away only when the new one is in place.
    try {
        if (Test-Path $Dest) { Move-App $Dest $Old }
        Move-App $New $Dest
    }
    catch {
        if ((Test-Path $Old) -and -not (Test-Path $Dest)) { Move-Item $Old $Dest }
        Stop-Here "Could not put the new version in place: the previous one stays. $($_.Exception.Message)" `
            "Non riesco a mettere al suo posto la versione nuova: resta quella di prima. $($_.Exception.Message)"
    }
    Remove-Item -Recurse -Force $Old -ErrorAction SilentlyContinue

    $Link = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
    $Link.TargetPath = $Exe
    $Link.WorkingDirectory = $Dest
    $Link.Description = Select-Text 'IPTV player for your legal playlists' 'Lettore IPTV per le tue playlist legali'
    $Link.Save()
    Say 'OK, Palinsestra is installed: you will find it in the Start menu.' 'OK, Palinsestra installata: la trovi nel menu Start.'
    Say 'To update it, run the same command again.' 'Per aggiornarla, rilancia lo stesso comando.'
}
catch {
    Write-Host "`nX $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
finally {
    foreach ($Path in $Temp, $New) { if (Test-Path $Path) { Remove-Item -Recurse -Force $Path -ErrorAction SilentlyContinue } }
}
