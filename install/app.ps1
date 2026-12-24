# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
<#
.SYNOPSIS
Compila e installa l'app Palinsestra su Windows 10/11, solo per il tuo utente.

.DESCRIPTION
Guida passo per passo, anche senza script: docs\guide\installare-app.md

Dalla cartella del repository:
  powershell -ExecutionPolicy Bypass -File install\app.ps1

.PARAMETER Prova
Mostra che cosa farebbe, senza fare nulla.
.PARAMETER Si
Non chiede conferme (tranne quella di Windows per Visual Studio).
.PARAMETER Disinstalla
Toglie l'app. Playlist e preferenze restano.
#>
[CmdletBinding()]
param([switch]$Prova, [switch]$Si, [switch]$Disinstalla)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # senza, su PowerShell 5.1 i download sono lentissimi

$FlutterVersion = '3.50.3'
$FlutterHash = '83e0f5179acbef95a2f01db609753820296834fb7b4e15907a425726fb9963b3'
# Go serve a compilare il componente della VPN. Archivio ufficiale: è quello che
# Go stesso scarica per aggiornarsi, e lo sha256 è verificato con sum.golang.org.
$GoVersion = '1.27.5'
$GoHash = '3c723b5608c6d2b010c6630aa84da3471880731447dc122892e004897e0f01f6'
$Root = Split-Path -Parent $PSScriptRoot
$Tools = Join-Path $env:LOCALAPPDATA 'palinsestra-build'
$Dest = Join-Path $env:LOCALAPPDATA 'Programs\Palinsestra'
$Exe = Join-Path $Dest 'palinsestra.exe'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Palinsestra.lnk'
$Data = Join-Path $env:APPDATA 'Palinsestra'

function Say($Text) { Write-Host "`n$Text" -ForegroundColor Cyan }
function Stop-Here($Text) { Write-Host "`nX $Text" -ForegroundColor Red; exit 1 }
function Confirm-Step($Question) {
    if ($Si -or $Prova) { return $true }
    return (Read-Host "$Question [s/N]") -match '^(s|si|sì|y|yes)$'
}
# Mostra il comando, poi lo esegue (con -Prova si ferma alla prima parte).
function Invoke-Step($Text, [scriptblock]$Action) {
    Write-Host "  > $Text"
    if (-not $Prova) { & $Action }
}
function Invoke-Tool($File, [string[]]$Arguments) {
    Write-Host "  > $File $($Arguments -join ' ')"
    if ($Prova) { return }
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) { Stop-Here "Il comando qui sopra non è riuscito (codice $LASTEXITCODE)." }
}

# Si sostituisce o si toglie solo una cartella che contiene davvero l'app.
if ((Test-Path $Dest) -and -not (Test-Path $Exe)) {
    Stop-Here "$Dest esiste ma non sembra Palinsestra: non la tocco."
}
if (-not $Prova -and (Get-Process -Name palinsestra -ErrorAction SilentlyContinue)) {
    Stop-Here 'Palinsestra è aperta: chiudila e rilancia lo script.'
}

# --------------------------------------------------------- disinstallazione
if ($Disinstalla) {
    Say "Tolgo l'app"
    Write-Host "  $Dest`n  $Shortcut`n  $Tools (gli strumenti per compilare)"
    if (-not (Confirm-Step 'Procedo?')) { Write-Host 'Non ho cambiato nulla.'; exit 0 }
    foreach ($Path in $Dest, $Shortcut, $Tools) {
        if (Test-Path $Path) { Invoke-Step "Rimuovo $Path" { Remove-Item -Recurse -Force $Path } }
    }
    Say "Fatto. Playlist, preferiti e impostazioni sono rimasti in $Data"
    exit 0
}

if (-not (Test-Path (Join-Path $Root 'app\pubspec.yaml'))) {
    Stop-Here 'Lo script va lanciato dalla copia completa del repository.'
}

# ------------------------------------------------------ programmi necessari
Say '1/4 - Programmi necessari'
if (Get-Command git -ErrorAction SilentlyContinue) { Write-Host '  OK Git' }
else { Stop-Here 'Serve Git (anche a Flutter). Installalo con: winget install -e --id Git.Git   poi riapri il terminale.' }

$VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$Needed = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
'Microsoft.VisualStudio.Component.VC.CMake.Project',
'Microsoft.VisualStudio.Component.VC.ATL'
$VsPath = if (Test-Path $VsWhere) { & $VsWhere -latest -products * -requires $Needed -property installationPath }
if ($VsPath) { Write-Host "  OK Strumenti C++: $VsPath" }
else {
    Write-Host '  Mancano gli strumenti C++ di Microsoft (compilatore, CMake e componente ATL).'
    Write-Host '  Li installo con winget: sono diversi GB e Windows ti chiederà il permesso.'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue) -and -not $Prova) {
        Stop-Here 'winget non c''è. Segui la guida (docs\guide\installare-app.md) per installarli a mano.'
    }
    if (-not (Confirm-Step 'Procedo?')) { Stop-Here "Senza questi strumenti l'app non si compila." }
    $Setup = '--passive --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --add ' +
    ($Needed -join ' --add ')
    # Il codice d'uscita non dice molto (3010 = "da riavviare"): si controlla il risultato.
    Invoke-Step "winget install -e --id Microsoft.VisualStudio.BuildTools --override `"$Setup`"" {
        & winget install -e --id Microsoft.VisualStudio.BuildTools --override $Setup
    }
    if (-not $Prova) {
        $VsPath = if (Test-Path $VsWhere) { & $VsWhere -latest -products * -requires $Needed -property installationPath }
        if (-not $VsPath) {
            Stop-Here ('Gli strumenti C++ non risultano completi. Apri "Visual Studio Installer", scegli Modifica, ' +
                'spunta "Sviluppo di applicazioni desktop con C++" e, a destra, "C++ ATL"; poi rilancia lo script.')
        }
    }
}

# Flutter collega i suoi componenti con link simbolici: Windows li permette solo così.
$DevKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
$DevMode = (Get-ItemProperty $DevKey -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
if ($DevMode -eq 1) { Write-Host '  OK Modalità sviluppatore attiva' }
elseif ($Prova) { Write-Host '  Manca la Modalità sviluppatore: ti chiederei di attivarla.' }
else {
    Write-Host '  Serve la "Modalità sviluppatore" di Windows. Apro la pagina delle Impostazioni: attivala e torna qui.'
    Start-Process 'ms-settings:developers'
    Read-Host '  Premi Invio quando è attiva' | Out-Null
    if ((Get-ItemProperty $DevKey -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense -ne 1) {
        Stop-Here 'La Modalità sviluppatore non risulta attiva.'
    }
}

# ----------------------------------------------------------------- Flutter
Say "2/4 - Flutter $FlutterVersion e Go $GoVersion"
$FlutterDir = Join-Path $Tools "flutter-$FlutterVersion"
$Flutter = Join-Path $FlutterDir 'bin\flutter.bat'
$Installed = Get-Command flutter -ErrorAction SilentlyContinue
if ($Installed -and ((& $Installed.Source --version 2>$null) -match "^Flutter $([regex]::Escape($FlutterVersion)) ")) {
    $Flutter = $Installed.Source
    Write-Host "  OK Uso quello già installato: $Flutter"
}
elseif (Test-Path $Flutter) { Write-Host "  OK Già scaricato in $Tools" }
else {
    Write-Host "  Lo scarico in ${Tools}: più di 1 GB, usato solo per compilare."
    if (-not (Confirm-Step 'Procedo?')) { Stop-Here "Senza Flutter l'app non si compila." }
    # In una cartella provvisoria: un download interrotto non lascia un Flutter a metà.
    $Temp = Join-Path $Tools 'tmp'
    $Zip = Join-Path $Temp 'flutter.zip'
    $Url = "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_$FlutterVersion-stable.zip"
    Invoke-Step "Scarico $Url" {
        if (Test-Path $Temp) { Remove-Item -Recurse -Force $Temp }
        New-Item -ItemType Directory -Force $Temp | Out-Null
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Zip
        if ((Get-FileHash $Zip -Algorithm SHA256).Hash -ne $FlutterHash) {
            Remove-Item -Recurse -Force $Temp
            Stop-Here "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Riprova."
        }
    }
    Invoke-Step "Estraggo in $FlutterDir" {
        # tar di Windows è molto più veloce di Expand-Archive.
        & (Join-Path $env:SystemRoot 'System32\tar.exe') -xf $Zip -C $Temp
        if ($LASTEXITCODE -ne 0) { Stop-Here 'Estrazione non riuscita.' }
        Move-Item (Join-Path $Temp 'flutter') $FlutterDir
        Remove-Item -Recurse -Force $Temp
    }
}
$Dart = Join-Path (Split-Path -Parent $Flutter) 'dart.bat'

# Senza Go manca solo la VPN: un problema qui non ferma l'installazione.
$GoDir = Join-Path $Tools "go-$GoVersion"
$Go = Join-Path $GoDir 'bin\go.exe'
if (Test-Path $Go) { Write-Host "  OK Go già scaricato in $Tools" }
elseif (Confirm-Step '  Per la VPN integrata serve Go (circa 80 MB, usato solo per compilare). Lo scarico?') {
    $Temp = Join-Path $Tools 'tmp'
    $Zip = Join-Path $Temp 'go.zip'
    $Name = "v0.0.1-go$GoVersion.windows-amd64"
    $Url = "https://proxy.golang.org/golang.org/toolchain/@v/$Name.zip"
    try {
        Invoke-Step "Scarico $Url" {
            if (Test-Path $Temp) { Remove-Item -Recurse -Force $Temp }
            New-Item -ItemType Directory -Force $Temp | Out-Null
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Zip
            if ((Get-FileHash $Zip -Algorithm SHA256).Hash -ne $GoHash) { throw 'sha256 diverso da quello atteso' }
        }
        Invoke-Step "Estraggo in $GoDir" {
            & (Join-Path $env:SystemRoot 'System32\tar.exe') -xf $Zip -C $Temp
            if ($LASTEXITCODE -ne 0) { throw 'estrazione non riuscita' }
            Move-Item (Join-Path $Temp "golang.org\toolchain@$Name") $GoDir
        }
    }
    catch { Write-Host "  ! Go non scaricato ($($_.Exception.Message)): la VPN integrata non ci sarà, tutto il resto sì." -ForegroundColor Yellow }
    finally { if (-not $Prova -and (Test-Path $Temp)) { Remove-Item -Recurse -Force $Temp } }
}

# ------------------------------------------------------------- compilazione
Say "3/4 - Compilo l'app (la prima volta possono volerci diversi minuti)"
$Built = Join-Path $Root 'app\build\windows\x64\runner\Release'
Push-Location (Join-Path $Root 'app')
try {
    Invoke-Tool $Flutter @('pub', 'get', '--enforce-lockfile')
    Invoke-Tool $Flutter @('build', 'windows', '--release')
    Invoke-Tool $Dart @('tool/notices.dart', 'windows', $Built)
}
finally { Pop-Location }

# ------------------------------------------------------------ installazione
Say "4/4 - Installo in $Dest"
$New = "$Dest.nuova"
Invoke-Step "Copio l'app e il componente WorldLiveTV" {
    if (Test-Path $New) { Remove-Item -Recurse -Force $New }
    New-Item -ItemType Directory -Force (Split-Path -Parent $Dest) | Out-Null
    Copy-Item -Recurse $Built $New
    $Sidecar = Join-Path $New 'sidecar\wltv_resolver'
    New-Item -ItemType Directory -Force $Sidecar | Out-Null
    Copy-Item -Recurse (Join-Path $Root 'sidecar\wltv_resolver\wltv_resolver') $Sidecar
}
if ($Prova -or (Test-Path $Go)) {
    $VpnExe = Join-Path $New 'palinsestra-vpn.exe'
    Invoke-Step "Compilo il componente della VPN: $VpnExe" {
        # Go racconta su stderr che cosa scarica: non sono errori per lo script.
        $ErrorActionPreference = 'Continue'
        $GoEnv = @{
            GOROOT = $GoDir; GOTOOLCHAIN = 'local'; GOWORK = 'off'; CGO_ENABLED = '0'; GOOS = 'windows'; GOARCH = 'amd64'
            GOFLAGS = '-mod=readonly -modcacherw'; GOMODCACHE = (Join-Path $Tools 'go-moduli'); GOCACHE = (Join-Path $Tools 'go-cache')
        }
        $Before = @{}
        foreach ($Name in $GoEnv.Keys) {
            $Before[$Name] = [Environment]::GetEnvironmentVariable($Name)
            [Environment]::SetEnvironmentVariable($Name, $GoEnv[$Name])
        }
        Push-Location (Join-Path $Root 'vpn')
        try { & $Go build -trimpath -ldflags '-s -w -H=windowsgui' -o $VpnExe . }
        finally {
            Pop-Location
            foreach ($Name in $Before.Keys) { [Environment]::SetEnvironmentVariable($Name, $Before[$Name]) }
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Host '  ! Non riuscito: la VPN integrata non ci sarà, tutto il resto sì.' -ForegroundColor Yellow
        }
    }
}
else { Write-Host '  ! Senza Go niente VPN integrata; tutto il resto sì.' -ForegroundColor Yellow }
Invoke-Step "Metto tutto in $Dest" {
    if (Test-Path $Dest) { Remove-Item -Recurse -Force $Dest }
    Move-Item $New $Dest
}
# L'addon WorldLiveTV vuole Python con il modulo requests: in un ambiente a
# parte, dentro la cartella dell'app. Se manca, tutto il resto funziona.
function Find-Python {
    foreach ($Try in @('py', '-3'), @('python'), @('python3')) {
        if (-not (Get-Command $Try[0] -ErrorAction SilentlyContinue)) { continue }
        $Extra = @($Try | Select-Object -Skip 1)
        # Il finto "python" del Microsoft Store non stampa nulla.
        $Found = try { & $Try[0] @Extra -c 'import sys; print(sys.executable if sys.version_info >= (3, 10) else str())' 2>$null } catch { $null }
        if ($Found -and (Test-Path $Found)) { return $Found }
    }
}
$Python = Find-Python
if (-not $Python -and (Get-Command winget -ErrorAction SilentlyContinue) -and
    (Confirm-Step '  Per i canali WorldLiveTV serve Python 3 (facoltativo). Lo installo con winget?')) {
    Invoke-Step 'winget install -e --id Python.Python.3.13 --scope user' {
        & winget install -e --id Python.Python.3.13 --scope user --accept-package-agreements --accept-source-agreements
    }
    # Il PATH di questo terminale non si aggiorna da solo.
    $Fresh = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\python.exe'
    $Python = if (Test-Path $Fresh) { $Fresh } else { Find-Python }
}
if ($Python -or $Prova) {
    $Venv = Join-Path $Dest 'sidecar\python'
    Invoke-Step "Preparo Python per WorldLiveTV in $Venv" {
        # I messaggi di pip su stderr non sono errori per lo script.
        $ErrorActionPreference = 'Continue'
        & $Python -m venv $Venv
        if ($LASTEXITCODE -eq 0) { & (Join-Path $Venv 'Scripts\python.exe') -m pip install -q --disable-pip-version-check requests }
        if ($LASTEXITCODE -ne 0) {
            if (Test-Path $Venv) { Remove-Item -Recurse -Force $Venv }
            Write-Host '  ! Non riuscito: i canali WorldLiveTV non funzioneranno, tutto il resto sì.' -ForegroundColor Yellow
        }
    }
}
else { Write-Host '  ! Senza Python i canali WorldLiveTV non funzionano; tutto il resto sì.' -ForegroundColor Yellow }
Invoke-Step "Creo la voce nel menu Start: $Shortcut" {
    $Link = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
    $Link.TargetPath = $Exe
    $Link.WorkingDirectory = $Dest
    $Link.Description = 'Lettore IPTV per le tue playlist legali'
    $Link.Save()
}
if ($Prova) { Say 'Era solo una prova: non ho cambiato nulla.'; exit 0 }

Say 'Palinsestra è installata: la trovi nel menu Start.'
Write-Host '  Per aggiornarla: git pull, poi di nuovo questo script.'
Write-Host '  Primi passi: docs\guide\primi-passi.md'
