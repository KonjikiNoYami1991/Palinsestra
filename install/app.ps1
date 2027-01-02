# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
<#
.SYNOPSIS
Compila e installa l'app Palinsestra su Windows 10/11, solo per il tuo utente.
Builds and installs the Palinsestra app on Windows 10/11, for your user only.

.DESCRIPTION
Fa tutto da solo, senza chiedere conferme: dice che cosa manca, lo installa (accettando le licenze
di quei programmi) e prosegue. Restano solo le richieste di permesso di Windows.
Guida passo per passo, anche senza script: docs\guide\installare-app.md

Does everything by itself, without asking for confirmation: it says what is missing, installs it
(accepting the licences of those programs) and goes on. Only Windows' own permission prompts remain.
Step-by-step guide, also without the script: docs\guide\en\install-app.md

Dalla cartella del repository / From the repository folder:
  powershell -ExecutionPolicy Bypass -File install\app.ps1

.PARAMETER Update
Scarica la versione nuova di Palinsestra e la installa.
Downloads the new version of Palinsestra and installs it.
.PARAMETER DryRun
Mostra che cosa farebbe, senza fare nulla.
Shows what it would do, without doing anything.
.PARAMETER Uninstall
Toglie l'app. Playlist e preferenze restano.
Removes the app. Playlists and settings stay.
.PARAMETER Yes
Con -Uninstall, toglie l'app senza chiedere conferma. Altrove non serve.
With -Uninstall, removes the app without asking for confirmation. Not needed elsewhere.
.PARAMETER Lang
Lingua dei messaggi, it o en. Senza, segue quella di Windows.
Language of the messages, it or en. By default it follows Windows.
#>
# The Italian names are the earlier ones: they still work, for commands already saved.
[CmdletBinding()]
param(
    [Alias('Prova')][switch]$DryRun,
    [Alias('Si')][switch]$Yes,
    [Alias('Disinstalla')][switch]$Uninstall,
    [Alias('Aggiorna')][switch]$Update,
    [Alias('Lingua')][ValidateSet('it', 'en')][string]$Lang
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # without it, downloads on PowerShell 5.1 are extremely slow

$FlutterVersion = '3.50.4'
$FlutterHash = 'e0a7cffff696d6ecb906d4d67b1366a2b35889927f833c47aa994266693bece2'
# Go compiles the VPN component. Official archive: it is the one Go itself downloads to update, and
# its sha256 is verified against sum.golang.org.
$GoVersion = '1.27.5'
$GoHash = '3c723b5608c6d2b010c6630aa84da3471880731447dc122892e004897e0f01f6'
$Root = Split-Path -Parent $PSScriptRoot
$Tools = Join-Path $env:LOCALAPPDATA 'palinsestra-build'
$Dest = Join-Path $env:LOCALAPPDATA 'Programs\Palinsestra'
$Exe = Join-Path $Dest 'palinsestra.exe'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Palinsestra.lnk'
$Data = Join-Path $env:APPDATA 'Palinsestra'

# -Lang wins, then PALINSESTRA_LANG, then the Windows language; if it is not Italian, English is
# used.
if ($Lang) { $env:PALINSESTRA_LANG = $Lang } # also applies to the script that restarts after an update
$Wanted = if ($env:PALINSESTRA_LANG) { $env:PALINSESTRA_LANG } else { (Get-UICulture).Name }
$Italian = $Wanted -match '^it\b'
# Every message is written in both languages, first Italian and then English.
function Select-Text($It, $En) { if ($Italian) { $It } else { $En } }
function Say($It, $En) { Write-Host "`n$(Select-Text $It $En)" -ForegroundColor Cyan }
function Stop-Here($It, $En) { Write-Host "`nX $(Select-Text $It $En)" -ForegroundColor Red; exit 1 }
function Write-Info($It, $En) { Write-Host "  $(Select-Text $It $En)" }
function Write-Problem($It, $En) { Write-Host "  ! $(Select-Text $It $En)" -ForegroundColor Yellow }
# Says what it does, then does it (with -DryRun it stops at the first part).
function Invoke-Step($Text, [scriptblock]$Action) {
    Write-Host "  > $Text"
    if (-not $DryRun) { & $Action }
}

# Install log: only the steps stay on screen, in plain words; the commands and everything they say
# (warnings included) end up there. The script that restarts after an update continues the same
# file.
$Log = if ($env:PALINSESTRA_LOG) { $env:PALINSESTRA_LOG } else { Join-Path $Tools 'install.log' }
$Utf8 = New-Object Text.UTF8Encoding $false
function Start-Log {
    if ($DryRun -or $env:PALINSESTRA_LOG) { return }
    New-Item -ItemType Directory -Force $Tools | Out-Null
    [IO.File]::WriteAllText($Log, "Palinsestra - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - $([Environment]::OSVersion.VersionString)`r`n", $Utf8)
    $env:PALINSESTRA_LOG = $Log
}
# Runs a long or chatty program: on screen the sentence and the time passing, the rest in the log.
# Returns the exit code.
function Invoke-Quiet($It, $En, $File, [string[]]$Arguments) {
    $Text = Select-Text $It $En
    $Line = (@($File) + $Arguments | ForEach-Object { if ($_ -match '[^\w.:\\/=@{}-]') { "`"$_`"" } else { $_ } }) -join ' '
    if ($DryRun) { Write-Host "  > $Text`n    $Line"; return 0 }
    [IO.File]::AppendAllText($Log, "`r`n### $(Get-Date -Format 'HH:mm:ss') - $Text`r`n> $Line`r`n", $Utf8)
    $script:LogFrom = (Get-Item $Log).Length
    # From cmd: it gathers into a single file the program's two outputs, which PowerShell 5.1 would treat as
    # errors.
    $Process = Start-Process -FilePath $env:ComSpec -ArgumentList "/d /s /c `"$Line >> `"$Log`" 2>&1`"" `
        -WorkingDirectory (Get-Location).ProviderPath -NoNewWindow -PassThru
    [void]$Process.Handle # without it, on PowerShell 5.1 the exit code stays empty
    $Live = -not [Console]::IsOutputRedirected
    if (-not $Live) { Write-Host "  > $Text" }
    $Clock = [Diagnostics.Stopwatch]::StartNew()
    $Minutes = 0
    while (-not $Process.WaitForExit(1000)) {
        if ($Live) { Write-Host -NoNewline ("`r  > $Text ({0}:{1:00})" -f [int][Math]::Floor($Clock.Elapsed.TotalMinutes), $Clock.Elapsed.Seconds) }
        elseif ([Math]::Floor($Clock.Elapsed.TotalMinutes) -gt $Minutes) {
            $Minutes++
            Write-Info "  ancora al lavoro: $Minutes min" "  still working: $Minutes min"
        }
    }
    $Code = $Process.ExitCode
    if ($Live) { Write-Host -NoNewline "`r$(' ' * ($Text.Length + 14))`r" }
    if ($Code -eq 0) { if ($Live) { Write-Host "  OK $Text" } }
    else {
        Write-Problem "${It}: non riuscito (codice $Code)" "${En}: failed (code $Code)"
        [IO.File]::AppendAllText($Log, "($Code)`r`n", $Utf8)
    }
    return $Code
}
# Stops everything after a failed program: the useful lines on screen, the rest in the log.
function Stop-Failed($It, $En) {
    $Lines = @()
    if (Test-Path $Log) {
        $Stream = [IO.File]::Open($Log, 'Open', 'Read', 'ReadWrite')
        try {
            [void]$Stream.Seek([Math]::Min([long]$script:LogFrom, $Stream.Length), 'Begin')
            $Lines = @((New-Object IO.StreamReader $Stream, $Utf8).ReadToEnd() -split '[\r\n]+' | Where-Object { $_.Trim() })
        }
        finally { $Stream.Dispose() }
    }
    $Useful = @($Lines | Where-Object {
            $_ -match 'error|errore|fatal|failed|denied|cannot|could not|unable|not found|no space' -and $_ -notmatch 'warning|deprecat' })
    if (-not $Useful) { $Useful = $Lines }
    Write-Host "`n  $(Select-Text 'Che cosa è successo:' 'What happened:')"
    $Useful | Select-Object -Last 12 | ForEach-Object { Write-Host "    $($_.Substring(0, [Math]::Min(300, $_.Length)))" }
    Stop-Here "$It Tutti i dettagli sono in $Log" "$En All the details are in $Log"
}
function Invoke-Tool($It, $En, $File, [string[]]$Arguments) {
    if ((Invoke-Quiet $It $En $File $Arguments) -ne 0) { Stop-Failed "$It`: non riuscito." "$En`: failed." }
}

# Installs a program with winget. The exit code does not say much (3010 = "restart needed"): the
# caller checks the result.
function Install-Package($Id, [string[]]$Extra = @()) {
    if (-not $DryRun -and -not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Stop-Here "winget non c'è: segui la guida (docs\guide\installare-app.md) per installare a mano $Id." `
            "winget is missing: follow the guide (docs\guide\en\install-app.md) to install $Id by hand."
    }
    $All = @('install', '-e', '--id', $Id, '--accept-package-agreements', '--accept-source-agreements') + $Extra
    [void](Invoke-Quiet "Installo $Id" "Installing $Id" 'winget' $All)
    # This terminal's PATH does not update by itself.
    if (-not $DryRun) {
        $env:Path = @($env:Path, [Environment]::GetEnvironmentVariable('Path', 'Machine'),
            [Environment]::GetEnvironmentVariable('Path', 'User')) -join ';'
    }
}
# Runs a program as administrator: Windows asks for permission. Returns the exit code; $null if
# permission is denied.
function Invoke-Elevated($File, [string]$Arguments) {
    Write-Host "  > ($(Select-Text 'amministratore' 'administrator')) $File $Arguments"
    if ($DryRun) { return 0 }
    try {
        $Process = Start-Process -FilePath $File -ArgumentList $Arguments -Verb RunAs -Wait -PassThru -WorkingDirectory $env:SystemRoot
        return [int]$Process.ExitCode
    }
    catch { return $null }
}
# Flutter needs it too, not only updates.
function Install-Git {
    if (Get-Command git -ErrorAction SilentlyContinue) { Write-Host '  OK Git'; return }
    Write-Info 'Manca Git. Lo installo con winget: Windows ti chiederà il permesso.' `
        'Git is missing. Installing it with winget: Windows will ask for permission.'
    Install-Package 'Git.Git'
    if (-not $DryRun -and -not (Get-Command git -ErrorAction SilentlyContinue)) {
        Stop-Failed 'Git non risulta installato. Se qui sopra dice che è andato bene, riapri il terminale e rilancia.' `
            'Git does not appear to be installed. If it says above that it went well, reopen the terminal and run this again.'
    }
}

# When it is the app updating itself (app/lib/src/updater.dart) there are PALINSESTRA_UPDATE_DIR,
# where progress is written, and PALINSESTRA_UPDATE_PID: it compiles while the app is open and
# replaces it when it closes. If the folder has the file "restart", it is then reopened.
$State = $env:PALINSESTRA_UPDATE_DIR
# The app reads the messages from a file: in UTF-8, not in the console's encoding.
if ($State) { try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { Write-Verbose "$_" } }
function Set-State($Name) {
    if ($State) { [IO.File]::WriteAllText((Join-Path $State 'state'), $Name) }
}
function Restart-App($Name) {
    Set-State $Name
    $Flag = Join-Path $State 'restart'
    if (-not (Test-Path $Flag)) { return }
    Remove-Item -Force $Flag
    Remove-Item Env:PALINSESTRA_UPDATE_DIR, Env:PALINSESTRA_UPDATE_PID, Env:PALINSESTRA_LOG -ErrorAction SilentlyContinue
    (Get-Process -Id $PID).PriorityClass = 'Normal' # whatever starts from here inherits it
    Start-Process -FilePath $Exe -WorkingDirectory $Dest
}
# An error after the app closed only concerns the finishing touches: it is reopened anyway.
trap {
    if ($script:Swapped) { Restart-App 'done' }
    break
}

$New = "$Dest.new"
# Interrupted right between the two versions (a power cut): the previous one goes back to its place.
if (-not $DryRun -and -not (Test-Path $Dest) -and (Test-Path (Join-Path "$Dest.old" 'palinsestra.exe'))) { Move-Item "$Dest.old" $Dest }
# A folder is replaced or removed only if it really contains the app.
if ((Test-Path $Dest) -and -not (Test-Path $Exe)) {
    Stop-Here "$Dest esiste ma non sembra Palinsestra: non la tocco." `
        "$Dest exists but does not look like Palinsestra: leaving it alone."
}
if (-not $DryRun -and -not $State -and (Get-Process -Name palinsestra -ErrorAction SilentlyContinue)) {
    Stop-Here 'Palinsestra è aperta: chiudila e rilancia lo script.' `
        'Palinsestra is open: close it and run this script again.'
}

# ---------------------------------------------------------------- uninstall
if ($Uninstall) {
    Say "Tolgo l'app" "Removing the app"
    Write-Info "$Dest`n  $Shortcut`n  $Tools (gli strumenti per compilare)" "$Dest`n  $Shortcut`n  $Tools (the build tools)"
    # The only confirmation in the whole script: things are deleted here.
    if (-not ($Yes -or $DryRun) -and (Read-Host (Select-Text 'Procedo? [s/N]' 'Continue? [y/N]')) -notmatch '^(s|si|sì|y|yes)$') {
        Write-Info 'Non ho cambiato nulla.' 'Nothing was changed.'
        exit 0
    }
    # The app goes away with one single move, tried for a few seconds: if a file is in use its folder stays whole.
    # Deleting it instead would leave half of it, which no longer looks like the app.
    if (-not $DryRun -and (Test-Path $Dest)) {
        if (Test-Path "$Dest.old") { Remove-Item -Recurse -Force "$Dest.old" }
        for ($Try = 1; Test-Path $Dest; $Try++) {
            try { Move-Item $Dest "$Dest.old" }
            catch {
                if ($Try -ge 10) {
                    Stop-Here "Alcuni file di Palinsestra sono in uso: riavvia Windows e rilancia. Non ho cambiato nulla. ($($_.Exception.Message))" `
                        "Some files of Palinsestra are in use: restart Windows and run this again. Nothing was changed. ($($_.Exception.Message))"
                }
                Start-Sleep -Seconds 1
            }
        }
    }
    # .nuova and .vecchia are the names used until 2/1/2027 and 30/12/2026.
    foreach ($Path in $Dest, "$Dest.old", $New, "$Dest.nuova", "$Dest.vecchia", $Shortcut, $Tools) {
        if (Test-Path $Path) { Invoke-Step (Select-Text "Rimuovo $Path" "Removing $Path") { Remove-Item -Recurse -Force $Path } }
    }
    Say "Fatto. Playlist, preferiti e impostazioni sono rimasti in $Data" `
        "Done. Playlists, favourites and settings are still in $Data"
    exit 0
}

if (-not (Test-Path (Join-Path $Root 'app\pubspec.yaml'))) {
    Stop-Here 'Lo script va lanciato dalla copia completa del repository.' `
        'Run this script from a full copy of the repository.'
}
Start-Log

# ------------------------------------------------------------------ update
if ($Update) {
    Say 'Scarico la versione nuova' 'Downloading the new version'
    Install-Git
    $Source = $Root
    if (-not (Test-Path (Join-Path $Root '.git'))) {
        # Copy downloaded as a ZIP: move once and for all to a copy that updates itself.
        $Source = if ($env:PALINSESTRA_SOURCE_DIR) { $env:PALINSESTRA_SOURCE_DIR } else { Join-Path $env:USERPROFILE 'Palinsestra' }
        if ((Test-Path $Source) -and
            -not ((Test-Path (Join-Path $Source '.git')) -and (Test-Path (Join-Path $Source 'install\app.ps1')))) {
            Stop-Here ("$Source esiste già e non è una copia aggiornabile di Palinsestra: non la tocco. " +
                'Spostala, o scegli un''altra cartella con PALINSESTRA_SOURCE_DIR.') `
            ("$Source already exists and is not an updatable copy of Palinsestra: leaving it alone. " +
                'Move it, or choose another folder with PALINSESTRA_SOURCE_DIR.')
        }
    }
    # Git tells what it is doing on stderr: those are not errors for the script.
    $ErrorActionPreference = 'Continue'
    if (Test-Path (Join-Path $Source '.git')) {
        if (-not $DryRun) {
            Invoke-Tool 'Cerco le novità' 'Looking for news' 'git' @('-C', $Source, 'fetch', '--quiet')
            # Building the app rewrites some project files. When the new version changes them too git would stop: they go
            # to the stash, where they can still be found. Any other modified file is left alone.
            $Incoming = @(& git -C $Source diff --name-only HEAD '@{upstream}')
            $Built = @(& git -C $Source diff --name-only HEAD '--' app/macos app/ios app/linux app/windows app/android app/pubspec.lock |
                Where-Object { $Incoming -contains $_ })
            if ($Built.Count -gt 0) {
                Write-Info 'Metto da parte i file cambiati dalla compilazione (si ritrovano con: git stash list)' `
                    'Setting aside the files changed by the build (find them with: git stash list)'
                Invoke-Tool 'Li metto da parte' 'Setting them aside' 'git' (@('-C', $Source, 'stash', 'push', '--quiet', '-m', 'palinsestra-update', '--') + $Built)
            }
            & git -C $Source merge-base --is-ancestor HEAD '@{upstream}'
            $behind = $LASTEXITCODE
            & git -C $Source merge-base --is-ancestor '@{upstream}' HEAD
            if ($behind -eq 1 -and $LASTEXITCODE -eq 1) {
                # The published history was rewritten: realign to it, setting the previous point aside.
                # `--keep` stops if there are conflicting modified files.
                Write-Info 'La cronologia del progetto è cambiata: mi riallineo (il punto di prima resta nel ramo before-*)' `
                    'The project history has changed: realigning (the previous point stays in the before-* branch)'
                Invoke-Tool 'Segno il punto di prima' 'Marking the previous point' 'git' @('-C', $Source, 'branch', "before-$(Get-Date -Format 'yyyyMMdd-HHmmss')")
                # Without this, identical files with a changed date look modified and `--keep` stops.
                & git -C $Source update-index -q --refresh | Out-Null
                Invoke-Tool 'Mi riallineo' 'Realigning' 'git' @('-C', $Source, 'reset', '--quiet', '--keep', '@{upstream}')
            }
        }
        Invoke-Tool 'Scarico le modifiche' 'Downloading the changes' 'git' @('-C', $Source, 'pull', '--quiet', '--ff-only')
    }
    else {
        Write-Info "Questa cartella viene da uno ZIP, che non si può aggiornare. Metto una copia aggiornabile in:`n    $Source" `
            "This folder comes from a ZIP, which cannot be updated. Putting an updatable copy in:`n    $Source"
        Invoke-Tool 'Scarico Palinsestra' 'Downloading Palinsestra' 'git' @('clone', '--quiet', 'https://github.com/KonjikiNoYami1991/Palinsestra.git', $Source)
        Write-Info "La cartella dello ZIP resta dov'è. D'ora in poi usa $Source" `
            "The ZIP folder stays where it is. From now on use $Source"
    }
    if ($DryRun) { Say 'Era solo una prova: non ho cambiato nulla.' 'This was only a dry run: nothing was changed.'; exit 0 }
    # The script just downloaded starts over.
    $Again = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Source 'install\app.ps1'))
    & (Get-Process -Id $PID).Path @Again
    exit $LASTEXITCODE
}

# -------------------------------------------------------- required programs
Say '1/4 - Programmi necessari' '1/4 - Required programs'
Set-State 'tools'
Install-Git

# The same requirements Flutter checks (visual_studio.dart): the C++ workload, not just the single
# components, and the Windows SDK. Plus ATL, which the app's keychain needs.
$VsDir = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer'
$VsWhere = Join-Path $VsDir 'vswhere.exe'
$Needed = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
'Microsoft.VisualStudio.Component.VC.CMake.Project',
'Microsoft.VisualStudio.Component.VC.ATL'
# In Visual Studio the workload has one name, in the Build Tools alone another.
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
if ($VsPath -and (Test-WindowsSdk)) { Write-Info "OK Strumenti C++: $VsPath" "OK C++ tools: $VsPath" }
else {
    Write-Info 'Mancano gli strumenti C++ di Microsoft (compilatore, CMake, ATL e Windows SDK).' `
        'Microsoft''s C++ tools are missing (compiler, CMake, ATL and Windows SDK).'
    Write-Info 'Li installo: sono diversi GB e Windows ti chiederà il permesso. Può volerci parecchio.' `
        'Installing them: they are several GB and Windows will ask for permission. This can take a while.'
    $Existing = if ($VsPath) { $VsPath } else { Find-Vs 'installationPath' }
    $Code = 0
    if ($Existing) {
        # Visual Studio is there but incomplete: winget does not add components, its own installer does.
        $Product = if ($VsPath) { Find-VsReady 'productId' } else { Find-Vs 'productId' }
        $Workload = if ($Product -eq 'Microsoft.VisualStudio.Product.BuildTools') { $Workloads[1] } else { $Workloads[0] }
        # The Windows SDK comes with the workload's recommended components.
        $Parts = "--add $Workload --includeRecommended --add " + ($Needed -join ' --add ')
        $Code = Invoke-Elevated (Join-Path $VsDir 'setup.exe') "modify --installPath `"$Existing`" $Parts --passive --norestart"
        if ($null -eq $Code) { Stop-Here 'Serve il permesso di amministratore per aggiungere i componenti. Rilancia e rispondi Sì a Windows.' `
            'Administrator permission is needed to add the components. Run this again and answer Yes to Windows.' }
    }
    else {
        $Parts = "--add $($Workloads[1]) --includeRecommended --add " + ($Needed -join ' --add ')
        Install-Package 'Microsoft.VisualStudio.BuildTools' @('--override', "--passive --wait --norestart $Parts")
    }
    if (-not $DryRun) {
        $VsPath = Find-VsReady 'installationPath'
        if ($Code -in 1641, 3010) { Stop-Here 'Componenti installati, ma Windows va riavviato. Riavvia il PC e rilancia lo stesso comando.' `
            'Components installed, but Windows needs a restart. Restart the PC and run the same command again.' }
        if (-not $VsPath -or -not (Test-WindowsSdk)) {
            if ($Code -in 1001, 1003, 1618, 8006) {
                Stop-Here "Visual Studio, o un'altra installazione, è in uso (codice $Code). Chiudi tutto e rilancia lo stesso comando." `
                    "Visual Studio, or another installation, is in use (code $Code). Close everything and run the same command again."
            }
            Stop-Here ("Gli strumenti C++ non risultano completi (codice $Code). Apri ""Visual Studio Installer"", scegli Modifica, " +
                'spunta "Sviluppo di applicazioni desktop con C++" e, a destra, "C++ ATL" e "Windows SDK"; poi rilancia lo script.') `
            ("The C++ tools do not appear to be complete (code $Code). Open ""Visual Studio Installer"", choose Modify, " +
                'tick "Desktop development with C++" and, on the right, "C++ ATL" and "Windows SDK"; then run this script again.')
        }
        Write-Info "OK Strumenti C++: $VsPath" "OK C++ tools: $VsPath"
    }
}
# With a pending restart Flutter rejects Visual Studio, only saying that it cannot find it.
if (-not $DryRun -and (Find-VsReady 'isRebootRequired') -in '1', 'true') {
    Stop-Here 'Visual Studio aspetta un riavvio di Windows. Riavvia il PC e rilancia lo stesso comando.' `
        'Visual Studio is waiting for a Windows restart. Restart the PC and run the same command again.'
}

# Flutter links its components with symbolic links: Windows only allows them this way.
$DevKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
function Test-DevMode {
    (Get-ItemProperty $DevKey -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense -eq 1
}
if (Test-DevMode) { Write-Info 'OK Modalità sviluppatore attiva' 'OK Developer Mode is on' }
else {
    Write-Info 'Serve la "Modalità sviluppatore" di Windows, che permette i collegamenti usati da Flutter.' `
        'Windows "Developer Mode" is needed: it allows the links Flutter uses.'
    Write-Info 'La attivo io (Windows ti chiederà il permesso); dopo l''installazione puoi spegnerla.' `
        'Turning it on (Windows will ask for permission); you can turn it off after the installation.'
    [void](Invoke-Elevated (Join-Path $env:SystemRoot 'System32\reg.exe') ('add "' + $DevKey.Replace('HKLM:', 'HKLM') +
            '" /t REG_DWORD /f /v AllowDevelopmentWithoutDevLicense /d 1'))
    if (-not $DryRun -and -not (Test-DevMode)) {
        Write-Info 'Non è attiva. Apro la pagina delle Impostazioni: attivala lì, io aspetto (5 minuti al massimo).' `
            'It is not on. Opening the Settings page: turn it on there, this script waits (5 minutes at most).'
        Start-Process 'ms-settings:developers'
        for ($Try = 0; $Try -lt 150 -and -not (Test-DevMode); $Try++) { Start-Sleep -Seconds 2 }
        if (-not (Test-DevMode)) { Stop-Here 'La Modalità sviluppatore non risulta attiva.' `
            'Developer Mode does not appear to be on.' }
    }
}

# ----------------------------------------------------------------- Flutter
Say "2/4 - Flutter $FlutterVersion e Go $GoVersion" "2/4 - Flutter $FlutterVersion and Go $GoVersion"
$FlutterDir = Join-Path $Tools "flutter-$FlutterVersion"
$Flutter = Join-Path $FlutterDir 'bin\flutter.bat'
$Installed = Get-Command flutter -ErrorAction SilentlyContinue
if ($Installed -and ((& $Installed.Source --version 2>$null) -match "^Flutter $([regex]::Escape($FlutterVersion)) ")) {
    $Flutter = $Installed.Source
    Write-Info "OK Uso quello già installato: $Flutter" "OK Using the one already installed: $Flutter"
}
elseif (Test-Path $Flutter) { Write-Info "OK Già scaricato in $Tools" "OK Already downloaded in $Tools" }
else {
    Write-Info "Lo scarico in ${Tools}: più di 1 GB, usato solo per compilare." `
        "Downloading it to ${Tools}: more than 1 GB, only used for building."
    # In a temporary folder: an interrupted download does not leave half a Flutter.
    $Temp = Join-Path $Tools 'tmp'
    $Zip = Join-Path $Temp 'flutter.zip'
    $Url = "https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_$FlutterVersion-stable.zip"
    Invoke-Step (Select-Text 'Scarico Flutter (più di 1 GB: ci vuole un po'')' 'Downloading Flutter (more than 1 GB: it takes a while)') {
        if (Test-Path $Temp) { Remove-Item -Recurse -Force $Temp }
        New-Item -ItemType Directory -Force $Temp | Out-Null
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        for ($Try = 1; ; $Try++) {
            try { Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Zip; break }
            catch {
                if ($Try -ge 3) {
                    Stop-Here "Flutter non si è scaricato: controlla la connessione, e che in $Tools ci siano 3 GB liberi. Poi rilancia. ($($_.Exception.Message))" `
                        "Flutter could not be downloaded: check the connection, and that there are 3 GB free in $Tools. Then run this again. ($($_.Exception.Message))"
                }
                Start-Sleep -Seconds 3
            }
        }
        if ((Get-FileHash $Zip -Algorithm SHA256).Hash -ne $FlutterHash) {
            Remove-Item -Recurse -Force $Temp
            Stop-Here "Il file scaricato non è quello atteso (sha256 diverso): l'ho buttato. Riprova." `
                "The downloaded file is not the expected one (different sha256): it was discarded. Try again."
        }
    }
    Invoke-Step (Select-Text 'Preparo Flutter' 'Preparing Flutter') {
        # Windows' tar is much faster than Expand-Archive.
        & (Join-Path $env:SystemRoot 'System32\tar.exe') -xf $Zip -C $Temp
        if ($LASTEXITCODE -ne 0) { Stop-Here 'Estrazione non riuscita.' 'Extraction failed.' }
        Move-Item (Join-Path $Temp 'flutter') $FlutterDir
        Remove-Item -Recurse -Force $Temp
    }
}
$Dart = Join-Path (Split-Path -Parent $Flutter) 'dart.bat'

# Without Go only the VPN is missing: a problem here does not stop the install.
$GoDir = Join-Path $Tools "go-$GoVersion"
$Go = Join-Path $GoDir 'bin\go.exe'
if (Test-Path $Go) { Write-Info "OK Go già scaricato in $Tools" "OK Go already downloaded in $Tools" }
else {
    Write-Info 'Per la VPN integrata serve Go (circa 80 MB, usato solo per compilare).' `
        'The built-in VPN needs Go (about 80 MB, only used for building).'
    $Temp = Join-Path $Tools 'tmp'
    $Zip = Join-Path $Temp 'go.zip'
    $Name = "v0.0.1-go$GoVersion.windows-amd64"
    $Url = "https://proxy.golang.org/golang.org/toolchain/@v/$Name.zip"
    try {
        Invoke-Step (Select-Text 'Scarico Go' 'Downloading Go') {
            if (Test-Path $Temp) { Remove-Item -Recurse -Force $Temp }
            New-Item -ItemType Directory -Force $Temp | Out-Null
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Zip
            if ((Get-FileHash $Zip -Algorithm SHA256).Hash -ne $GoHash) { throw (Select-Text 'sha256 diverso da quello atteso' 'unexpected sha256') }
        }
        Invoke-Step (Select-Text 'Preparo Go' 'Preparing Go') {
            & (Join-Path $env:SystemRoot 'System32\tar.exe') -xf $Zip -C $Temp
            if ($LASTEXITCODE -ne 0) { throw (Select-Text 'estrazione non riuscita' 'extraction failed') }
            Move-Item (Join-Path $Temp "golang.org\toolchain@$Name") $GoDir
        }
    }
    catch { Write-Problem "Go non scaricato ($($_.Exception.Message)): la VPN integrata non ci sarà, tutto il resto sì." `
        "Go not downloaded ($($_.Exception.Message)): the built-in VPN will be missing, everything else will work." }
    finally { if (-not $DryRun -and (Test-Path $Temp)) { Remove-Item -Recurse -Force $Temp } }
}

# -------------------------------------------------------------- compilation
Say "3/4 - Compilo l'app (la prima volta possono volerci diversi minuti)" `
    "3/4 - Building the app (the first time this can take several minutes)"
Set-State 'build'
# With the app open, compiling gives way to whoever is watching or recording.
if ($State) { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' }
$Built = Join-Path $Root 'app\build\windows\x64\runner\Release'
Push-Location (Join-Path $Root 'app')
try {
    Invoke-Tool 'Scarico i componenti dell''app' 'Downloading the app''s components' $Flutter @('pub', 'get', '--enforce-lockfile')
    Invoke-Tool 'Compilo Palinsestra' 'Building Palinsestra' $Flutter @('build', 'windows', '--release')
    Invoke-Tool 'Aggiungo le licenze' 'Adding the licences' $Dart @('tool/notices.dart', 'windows', $Built)
}
finally { Pop-Location }

# ------------------------------------------------------------- installation
Say "4/4 - Installo in $Dest" "4/4 - Installing to $Dest"
Invoke-Step (Select-Text "Copio l'app e il componente WorldLiveTV" "Copying the app and the WorldLiveTV component") {
    foreach ($Path in $New, "$Dest.nuova") { if (Test-Path $Path) { Remove-Item -Recurse -Force $Path } }
    try {
        New-Item -ItemType Directory -Force (Split-Path -Parent $Dest) | Out-Null
        Copy-Item -Recurse $Built $New
        $Sidecar = Join-Path $New 'sidecar\wltv_resolver'
        New-Item -ItemType Directory -Force $Sidecar | Out-Null
        Copy-Item -Recurse (Join-Path $Root 'sidecar\wltv_resolver\wltv_resolver') $Sidecar
    }
    catch {
        Remove-Item -Recurse -Force $New -ErrorAction SilentlyContinue
        Stop-Here "Non riesco a copiare l'app: la versione installata, se c'era, è rimasta com'era. Il motivo: $($_.Exception.Message)" `
            "The app cannot be copied: the installed version, if any, is untouched. The reason: $($_.Exception.Message)"
    }
}
if ($DryRun -or (Test-Path $Go)) {
    $VpnExe = Join-Path $New 'palinsestra-vpn.exe'
    Invoke-Step (Select-Text 'Preparo la VPN integrata' 'Preparing the built-in VPN') {
        $GoEnv = @{
            GOROOT = $GoDir; GOTOOLCHAIN = 'local'; GOWORK = 'off'; CGO_ENABLED = '0'; GOOS = 'windows'; GOARCH = 'amd64'
            GOFLAGS = '-mod=readonly -modcacherw'; GOMODCACHE = (Join-Path $Tools 'go-modules'); GOCACHE = (Join-Path $Tools 'go-cache')
        }
        $Before = @{}
        foreach ($Name in $GoEnv.Keys) {
            $Before[$Name] = [Environment]::GetEnvironmentVariable($Name)
            [Environment]::SetEnvironmentVariable($Name, $GoEnv[$Name])
        }
        Push-Location (Join-Path $Root 'vpn')
        try { $Code = Invoke-Quiet 'Compilo il componente della VPN' 'Building the VPN component' $Go @('build', '-trimpath', '-ldflags', '-s -w -H=windowsgui', '-o', $VpnExe, '.') }
        finally {
            Pop-Location
            foreach ($Name in $Before.Keys) { [Environment]::SetEnvironmentVariable($Name, $Before[$Name]) }
        }
        if ($Code -ne 0) {
            Write-Problem "La VPN integrata non ci sarà, tutto il resto sì. Dettagli: $Log" `
                "The built-in VPN will be missing, everything else will work. Details: $Log"
        }
    }
}
else { Write-Problem 'Senza Go niente VPN integrata; tutto il resto sì.' `
    'No built-in VPN without Go; everything else will work.' }
Invoke-Step (Select-Text "Metto tutto in $Dest" "Moving everything to $Dest") {
    # Where this copy comes from, to notice new versions.
    if (Test-Path (Join-Path $Root '.git')) {
        $Origin = @{
            source = $Root
            commit = "$(& git -C $Root rev-parse HEAD)"
            date   = "$(& git -C $Root log -1 --format=%cI)"
        }
        [IO.File]::WriteAllText((Join-Path $New 'install.json'), ($Origin | ConvertTo-Json))
    }
    if ($State) {
        Set-State 'ready'
        Write-Info 'Pronta: la sostituisco quando chiudi Palinsestra.' 'Ready: it is swapped in when you close Palinsestra.'
        Wait-Process -Id $env:PALINSESTRA_UPDATE_PID -ErrorAction SilentlyContinue
        # Also for a copy opened again meanwhile (another user's does not count).
        $Session = (Get-Process -Id $PID).SessionId
        while (Get-Process -Name palinsestra -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $Session }) { Start-Sleep -Seconds 1 }
    }
    # The previous version is thrown away only when the new one is in place. Windows may keep the
    # files busy for a few more seconds after closing.
    $OldApp = "$Dest.old"
    if (Test-Path $OldApp) { Remove-Item -Recurse -Force $OldApp }
    for ($Try = 1; ; $Try++) {
        try {
            if (Test-Path $Dest) { Move-Item $Dest $OldApp }
            Move-Item $New $Dest
            break
        }
        catch {
            if ((Test-Path $OldApp) -and -not (Test-Path $Dest)) { Move-Item $OldApp $Dest }
            if ($Try -lt 30) { Start-Sleep -Seconds 1; continue }
            if ($State) { Restart-App 'failed' }
            Stop-Here "Non riesco a mettere al suo posto la versione nuova: resta quella di prima. $($_.Exception.Message)" `
                "Could not put the new version in place: the previous one stays. $($_.Exception.Message)"
        }
    }
    if ($State) { $script:Swapped = $true }
    # .vecchia and go-moduli are the names used until 30/12/2026.
    Remove-Item -Recurse -Force $OldApp, "$Dest.vecchia", (Join-Path $Tools 'go-moduli') -ErrorAction SilentlyContinue
}
# The WorldLiveTV addon wants Python with the requests module: in a separate environment, inside the
# app's folder. If it is missing, everything else works.
function Find-Python {
    foreach ($Try in @('py', '-3'), @('python'), @('python3')) {
        if (-not (Get-Command $Try[0] -ErrorAction SilentlyContinue)) { continue }
        $Extra = @($Try | Select-Object -Skip 1)
        # The Microsoft Store's fake "python" prints nothing.
        $Found = try { & $Try[0] @Extra -c 'import sys; print(sys.executable if sys.version_info >= (3, 10) else str())' 2>$null } catch { $null }
        if ($Found -and (Test-Path $Found)) { return $Found }
    }
}
$Python = Find-Python
if (-not $Python -and (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Info 'Per i canali WorldLiveTV serve Python 3: lo installo con winget, solo per il tuo utente.' `
        'WorldLiveTV channels need Python 3: installing it with winget, for your user only.'
    Install-Package 'Python.Python.3.14' @('--scope', 'user')
    $Fresh = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python314\python.exe'
    $Python = if (Test-Path $Fresh) { $Fresh } else { Find-Python }
}
if ($Python -or $DryRun) {
    $Venv = Join-Path $Dest 'sidecar\python'
    Invoke-Step (Select-Text 'Preparo Python per WorldLiveTV' 'Preparing Python for WorldLiveTV') {
        $Code = Invoke-Quiet 'Creo l''ambiente' 'Creating the environment' $Python @('-m', 'venv', $Venv)
        if ($Code -eq 0) {
            $Code = Invoke-Quiet 'Scarico il modulo requests' 'Downloading the requests module' (Join-Path $Venv 'Scripts\python.exe') `
                @('-m', 'pip', 'install', '-q', '--disable-pip-version-check', 'requests')
        }
        if ($Code -ne 0) {
            if (Test-Path $Venv) { Remove-Item -Recurse -Force $Venv }
            Write-Problem "I canali WorldLiveTV non funzioneranno, tutto il resto sì. Dettagli: $Log" `
                "WorldLiveTV channels will not work, everything else will. Details: $Log"
        }
    }
}
else { Write-Problem 'Senza Python i canali WorldLiveTV non funzionano; tutto il resto sì.' `
    'WorldLiveTV channels do not work without Python; everything else does.' }
Invoke-Step (Select-Text "Creo la voce nel menu Start: $Shortcut" "Creating the Start menu entry: $Shortcut") {
    $Link = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
    $Link.TargetPath = $Exe
    $Link.WorkingDirectory = $Dest
    $Link.Description = Select-Text 'Lettore IPTV per le tue playlist legali' 'IPTV player for your legal playlists'
    $Link.Save()
}
# The earlier versions of the tools downloaded by this script are no longer needed.
Get-ChildItem $Tools -Directory -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^(flutter|go)-\d' -and $_.FullName -notin $FlutterDir, $GoDir } |
    ForEach-Object {
        $Old = $_.FullName
        Invoke-Step (Select-Text "Rimuovo $Old" "Removing $Old") { Remove-Item -Recurse -Force $Old -ErrorAction SilentlyContinue }
    }
if ($DryRun) { Say 'Era solo una prova: non ho cambiato nulla.' 'This was only a dry run: nothing was changed.'; exit 0 }

if ($State) { Restart-App 'done' }
Say 'Palinsestra è installata: la trovi nel menu Start.' `
    'Palinsestra is installed: you will find it in the Start menu.'
Write-Info 'Per aggiornarla: powershell -ExecutionPolicy Bypass -File install\app.ps1 -Update' `
    'To update it: powershell -ExecutionPolicy Bypass -File install\app.ps1 -Update'
Write-Info 'Primi passi: docs\guide\primi-passi.md' 'Getting started: docs\guide\en\first-steps.md'
