# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
<#
.SYNOPSIS
Compila e installa l'app Palinsestra su Windows 10/11, solo per il tuo utente.

.DESCRIPTION
Fa tutto da solo, senza chiedere conferme: dice che cosa manca, lo installa (accettando le licenze
di quei programmi) e prosegue. Restano solo le richieste di permesso di Windows.
Guida passo per passo, anche senza script: docs\guide\installare-app.md

Dalla cartella del repository:
  powershell -ExecutionPolicy Bypass -File install\app.ps1

.PARAMETER Aggiorna
Scarica la versione nuova di Palinsestra e la installa.
.PARAMETER Prova
Mostra che cosa farebbe, senza fare nulla.
.PARAMETER Si
Con -Disinstalla, toglie l'app senza chiedere conferma. Altrove non serve.
.PARAMETER Disinstalla
Toglie l'app. Playlist e preferenze restano.
#>
[CmdletBinding()]
param([switch]$Prova, [switch]$Si, [switch]$Disinstalla, [switch]$Aggiorna)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # senza, su PowerShell 5.1 i download sono lentissimi

$FlutterVersion = '3.50.4'
$FlutterHash = 'e0a7cffff696d6ecb906d4d67b1366a2b35889927f833c47aa994266693bece2'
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

# Installa un programma con winget. Il codice d'uscita non dice molto (3010 =
# "da riavviare"): chi chiama controlla il risultato.
function Install-Package($Id, [string[]]$Extra = @()) {
    if (-not $Prova -and -not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Stop-Here "winget non c'è: segui la guida (docs\guide\installare-app.md) per installare a mano $Id."
    }
    $All = @('install', '-e', '--id', $Id, '--accept-package-agreements', '--accept-source-agreements') + $Extra
    Invoke-Step "winget $($All -join ' ')" { & winget @All | Out-Host }
    # Il PATH di questo terminale non si aggiorna da solo.
    if (-not $Prova) {
        $env:Path = @($env:Path, [Environment]::GetEnvironmentVariable('Path', 'Machine'),
            [Environment]::GetEnvironmentVariable('Path', 'User')) -join ';'
    }
}
# Esegue un programma come amministratore: Windows chiede il permesso.
# Torna il codice d'uscita; $null se il permesso è negato.
function Invoke-Elevated($File, [string]$Arguments) {
    Write-Host "  > (amministratore) $File $Arguments"
    if ($Prova) { return 0 }
    try {
        $Process = Start-Process -FilePath $File -ArgumentList $Arguments -Verb RunAs -Wait -PassThru -WorkingDirectory $env:SystemRoot
        return [int]$Process.ExitCode
    }
    catch { return $null }
}
# Serve anche a Flutter, non solo per aggiornare.
function Install-Git {
    if (Get-Command git -ErrorAction SilentlyContinue) { Write-Host '  OK Git'; return }
    Write-Host '  Manca Git. Lo installo con winget: Windows ti chiederà il permesso.'
    Install-Package 'Git.Git'
    if (-not $Prova -and -not (Get-Command git -ErrorAction SilentlyContinue)) {
        Stop-Here 'Git non risulta installato: qui sopra c''è il motivo. Se dice che è andato bene, riapri il terminale e rilancia.'
    }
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
    # L'unica conferma di tutto lo script: qui si cancella.
    if (-not ($Si -or $Prova) -and (Read-Host 'Procedo? [s/N]') -notmatch '^(s|si|sì|y|yes)$') {
        Write-Host 'Non ho cambiato nulla.'; exit 0
    }
    foreach ($Path in $Dest, $Shortcut, $Tools) {
        if (Test-Path $Path) { Invoke-Step "Rimuovo $Path" { Remove-Item -Recurse -Force $Path } }
    }
    Say "Fatto. Playlist, preferiti e impostazioni sono rimasti in $Data"
    exit 0
}

if (-not (Test-Path (Join-Path $Root 'app\pubspec.yaml'))) {
    Stop-Here 'Lo script va lanciato dalla copia completa del repository.'
}

# ----------------------------------------------------------- aggiornamento
if ($Aggiorna) {
    Say 'Scarico la versione nuova'
    Install-Git
    $Source = $Root
    if (-not (Test-Path (Join-Path $Root '.git'))) {
        # Copia scaricata come ZIP: si passa una volta per tutte a una copia che si aggiorna da sola.
        $Source = if ($env:PALINSESTRA_SOURCE_DIR) { $env:PALINSESTRA_SOURCE_DIR } else { Join-Path $env:USERPROFILE 'Palinsestra' }
        if ((Test-Path $Source) -and
            -not ((Test-Path (Join-Path $Source '.git')) -and (Test-Path (Join-Path $Source 'install\app.ps1')))) {
            Stop-Here ("$Source esiste già e non è una copia aggiornabile di Palinsestra: non la tocco. " +
                'Spostala, o scegli un''altra cartella con PALINSESTRA_SOURCE_DIR.')
        }
    }
    # Git racconta su stderr che cosa fa: non sono errori per lo script.
    $ErrorActionPreference = 'Continue'
    if (Test-Path (Join-Path $Source '.git')) { Invoke-Tool 'git' @('-C', $Source, 'pull', '--ff-only') }
    else {
        Write-Host "  Questa cartella viene da uno ZIP, che non si può aggiornare. Metto una copia aggiornabile in:`n    $Source"
        Write-Host '  Il repository è privato: la prima volta si apre il browser per entrare in GitHub.'
        Invoke-Tool 'git' @('clone', 'https://github.com/KonjikiNoYami1991/Palinsestra.git', $Source)
        Write-Host "  La cartella dello ZIP resta dov'è. D'ora in poi usa $Source"
    }
    if ($Prova) { Say 'Era solo una prova: non ho cambiato nulla.'; exit 0 }
    # Riparte lo script appena scaricato.
    $Again = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Source 'install\app.ps1'))
    & (Get-Process -Id $PID).Path @Again
    exit $LASTEXITCODE
}

# ------------------------------------------------------ programmi necessari
Say '1/4 - Programmi necessari'
Install-Git

# Gli stessi requisiti che controlla Flutter (visual_studio.dart): il carico di lavoro C++, non solo
# i singoli componenti, e il Windows SDK. In più ATL, che serve al portachiavi dell'app.
$VsDir = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer'
$VsWhere = Join-Path $VsDir 'vswhere.exe'
$Needed = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
'Microsoft.VisualStudio.Component.VC.CMake.Project',
'Microsoft.VisualStudio.Component.VC.ATL'
# In Visual Studio il carico si chiama in un modo, nei soli Build Tools in un altro.
$Workloads = 'Microsoft.VisualStudio.Workload.NativeDesktop', 'Microsoft.VisualStudio.Workload.VCTools'
function Find-Vs($Property, [string[]]$Filter = @()) {
    if (Test-Path $VsWhere) { & $VsWhere -latest -products * -version 16 @Filter -property $Property }
}
function Find-VsReady($Property) {
    foreach ($Workload in $Workloads) {
        $Found = Find-Vs $Property (@('-requires', $Workload) + $Needed)
        if ($Found) { return $Found }
    }
}
function Test-WindowsSdk {
    $Key = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Microsoft SDKs\Windows\v10.0'
    $Folder = (Get-ItemProperty $Key -ErrorAction SilentlyContinue).InstallationFolder
    return [bool]($Folder -and (Test-Path (Join-Path $Folder 'Include\10.*')))
}
$VsPath = Find-VsReady 'installationPath'
if ($VsPath -and (Test-WindowsSdk)) { Write-Host "  OK Strumenti C++: $VsPath" }
else {
    Write-Host '  Mancano gli strumenti C++ di Microsoft (compilatore, CMake, ATL e Windows SDK).'
    Write-Host '  Li installo: sono diversi GB e Windows ti chiederà il permesso. Può volerci parecchio.'
    $Existing = if ($VsPath) { $VsPath } else { Find-Vs 'installationPath' }
    $Code = 0
    if ($Existing) {
        # Visual Studio c'è ma incompleto: winget non aggiunge componenti, il suo programma d'installazione sì.
        $Product = if ($VsPath) { Find-VsReady 'productId' } else { Find-Vs 'productId' }
        $Workload = if ($Product -eq 'Microsoft.VisualStudio.Product.BuildTools') { $Workloads[1] } else { $Workloads[0] }
        # Il Windows SDK arriva con i componenti consigliati del carico di lavoro.
        $Parts = "--add $Workload --includeRecommended --add " + ($Needed -join ' --add ')
        $Code = Invoke-Elevated (Join-Path $VsDir 'setup.exe') "modify --installPath `"$Existing`" $Parts --passive --norestart"
        if ($null -eq $Code) { Stop-Here 'Serve il permesso di amministratore per aggiungere i componenti. Rilancia e rispondi Sì a Windows.' }
    }
    else {
        $Parts = "--add $($Workloads[1]) --includeRecommended --add " + ($Needed -join ' --add ')
        Install-Package 'Microsoft.VisualStudio.BuildTools' @('--override', "--passive --wait --norestart $Parts")
    }
    if (-not $Prova) {
        $VsPath = Find-VsReady 'installationPath'
        if ($Code -in 1641, 3010) { Stop-Here 'Componenti installati, ma Windows va riavviato. Riavvia il PC e rilancia lo stesso comando.' }
        if (-not $VsPath -or -not (Test-WindowsSdk)) {
            if ($Code -in 1001, 1003, 1618, 8006) {
                Stop-Here "Visual Studio, o un'altra installazione, è in uso (codice $Code). Chiudi tutto e rilancia lo stesso comando."
            }
            Stop-Here ("Gli strumenti C++ non risultano completi (codice $Code). Apri ""Visual Studio Installer"", scegli Modifica, " +
                'spunta "Sviluppo di applicazioni desktop con C++" e, a destra, "C++ ATL" e "Windows SDK"; poi rilancia lo script.')
        }
        Write-Host "  OK Strumenti C++: $VsPath"
    }
}
# Con un riavvio in sospeso Flutter scarta Visual Studio, dicendo solo che non lo trova.
if (-not $Prova -and (Find-VsReady 'isRebootRequired') -in '1', 'true') {
    Stop-Here 'Visual Studio aspetta un riavvio di Windows. Riavvia il PC e rilancia lo stesso comando.'
}

# Flutter collega i suoi componenti con link simbolici: Windows li permette solo così.
$DevKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
function Test-DevMode {
    (Get-ItemProperty $DevKey -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense -eq 1
}
if (Test-DevMode) { Write-Host '  OK Modalità sviluppatore attiva' }
else {
    Write-Host '  Serve la "Modalità sviluppatore" di Windows, che permette i collegamenti usati da Flutter.'
    Write-Host '  La attivo io (Windows ti chiederà il permesso); dopo l''installazione puoi spegnerla.'
    [void](Invoke-Elevated (Join-Path $env:SystemRoot 'System32\reg.exe') ('add "' + $DevKey.Replace('HKLM:', 'HKLM') +
            '" /t REG_DWORD /f /v AllowDevelopmentWithoutDevLicense /d 1'))
    if (-not $Prova -and -not (Test-DevMode)) {
        Write-Host '  Non è attiva. Apro la pagina delle Impostazioni: attivala lì, io aspetto (5 minuti al massimo).'
        Start-Process 'ms-settings:developers'
        for ($Try = 0; $Try -lt 150 -and -not (Test-DevMode); $Try++) { Start-Sleep -Seconds 2 }
        if (-not (Test-DevMode)) { Stop-Here 'La Modalità sviluppatore non risulta attiva.' }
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
else {
    Write-Host '  Per la VPN integrata serve Go (circa 80 MB, usato solo per compilare).'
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
if (-not $Python -and (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host '  Per i canali WorldLiveTV serve Python 3: lo installo con winget, solo per il tuo utente.'
    Install-Package 'Python.Python.3.14' @('--scope', 'user')
    $Fresh = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python314\python.exe'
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
# Le versioni precedenti degli strumenti, scaricate da questo script, non servono più.
Get-ChildItem $Tools -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^(flutter|go)-\d' -and $_.FullName -notin $FlutterDir, $GoDir } |
    ForEach-Object {
        $Old = $_.FullName
        Invoke-Step "Rimuovo $Old" { Remove-Item -Recurse -Force $Old -ErrorAction SilentlyContinue }
    }
if ($Prova) { Say 'Era solo una prova: non ho cambiato nulla.'; exit 0 }

Say 'Palinsestra è installata: la trovi nel menu Start.'
Write-Host '  Per aggiornarla: powershell -ExecutionPolicy Bypass -File install\app.ps1 -Aggiorna'
Write-Host '  Primi passi: docs\guide\primi-passi.md'
