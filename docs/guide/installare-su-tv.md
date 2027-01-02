<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📲 Installare su TV e telefoni, senza chiavette

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/install-on-tv.md)

Palinsestra si mette da sola sulla TV passando dalla rete di casa: tu accendi una voce sulla TV, lei cerca la TV, copia il
file, installa e apre l'app. Niente chiavette e niente comandi da scrivere.

> [!WARNING]
> Novità di fine dicembre 2026: provata a fondo con TV simulate e con il programma ufficiale di Google per Android, ma
> **non ancora con una TV vera**.

Questa pagina è il **riassunto**. I passi tasto per tasto, con quello che compare sullo schermo, sono nelle guide di ogni
TV: [TV LG](tv-lg.md) · [Android TV e Google TV](android-tv.md) · [Fire TV](fire-tv.md).

## 🧭 Quale strada fa per me?

| Dispositivo | Strada | Computer | Quanto dura |
|---|---|---|---|
| Android TV, Google TV, box | **Installa su una TV**, con un codice di sei cifre | no: basta un telefono Android con Palinsestra, o il server | per sempre |
| Fire TV con Fire OS (Android) | **Installa su una TV** e un «Consenti» sulla TV, oppure l'app *Downloader* | no, come sopra | per sempre |
| Fire TV con Vega OS (le nuove chiavette) | nessuna: le app Android lì non vanno | – | – |
| Telefono o tablet Android | codice QR | no | per sempre |
| TV LG | **Installa su una TV**, con un account LG gratuito | no, come sopra | **1000 ore** (circa 41 giorni), poi va rinnovata |
| iPhone e iPad | solo da un Mac con Xcode ([come](installare-app.md#-android-android-tv-e-iphone-sperimentale)) | sì | pochi giorni con l'account gratuito |

## 📦 Prima: il file

Scarica i file sull'aiutante, cioè il computer o il telefono che li manderà alla TV:

| File | Per |
|---|---|
| [`palinsestra-standard.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk) | Android 10 e successivi: telefoni, tablet, Android TV, Google TV, Fire TV con Fire OS 8 e 14 |
| [`palinsestra-legacy.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-legacy.apk) | Android 8 e 9, Fire TV con Fire OS 7 |
| [`palinsestra-tv-lg.ipk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk) | TV LG con webOS 22 e successivi |

✅ **Ha funzionato se** trovi il file nella cartella Download. Il browser può dire che questo tipo di file può essere dannoso: lo dice
di ogni app che non viene da un negozio. Scaricalo solo dagli indirizzi di questa pagina. Chi vuole controllare che il file sia
arrivato intero trova le impronte in [`SHA256SUMS.txt`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/SHA256SUMS.txt).

Li scegli una volta sola e Palinsestra li conserva. Dalli tutti: quello giusto lo sceglie lei. **Dal telefono Android** non
serve nemmeno questo: passa alla TV la copia che ha già (se la TV ha Android 10 o più recente).

<details>
<summary><b>Preferisci creare tu i file</b></summary>

Serve solo per provare codice più nuovo della release: i file si creano su un computer.

| File | Come si crea | Che cosa serve sul computer |
|---|---|---|
| i due `.apk` (circa 64 MB l'uno) | `tools/android.sh`, dalla cartella di Palinsestra: [i passi](installare-app.md#-android-android-tv-e-iphone-sperimentale) | Flutter, Android Studio e Python 3.11 |
| l'`.ipk` | `node tv/webos/build.js`: [i passi](tv-lg.md#1-installa-lapp), alla voce *A mano* | Node.js |

Android accetta sopra un'app solo file firmati con la stessa chiave. Quindi chi crea i file deve creare **sullo stesso computer** anche
gli aggiornamenti, e per passare da un file creato da te a uno scaricato (o al contrario) l'app va prima disinstallata.

</details>

## ⌨️ Dal terminale di un computer

Solo per chi preferisce i comandi: l'app fa lo stesso da sola.

**TV LG**, da un computer con [Node.js](https://nodejs.org/), dopo aver acceso la modalità sviluppatore e Key Server ([guida](tv-lg.md)):

```sh
npm install -g @webos-tools/cli
curl -fLO https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk
ares-setup-device --add tv --info "{'host':'192.168.1.50','port':'9922','username':'prisoner'}"   # IP della TV
ares-novacom --device tv --getkey   # chiede la passphrase
ares-install --device tv palinsestra-tv-lg.ipk
```

**Android TV, Fire TV, telefoni** *(sperimentale)*, da un computer con [adb](https://developer.android.com/tools/adb), dopo aver acceso il debug ([guida](android-tv.md)). Per Android 8 e 9 e Fire OS 7 il file è `palinsestra-legacy.apk`. Con «Debug wireless» prima lancia `adb pair` con l'indirizzo e il codice che mostra la TV, poi `adb connect` con l'altro indirizzo che mostra:

```sh
curl -fLO https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk
adb connect 192.168.1.50:5555   # IP della TV, poi Consenti sul suo schermo
adb install -r palinsestra-standard.apk
```

In PowerShell su Windows scrivi `curl.exe` al posto di `curl`. Per iPhone e iPad non c'è un comando.

## 📺 Android TV, Google TV e Fire TV

1. Nell'app: **TV e altri dispositivi… → Installa su una TV o un telefono…**, poi il tipo di TV. Oppure apri la pagina del
   [server](usare-server.md), sezione **Amministrazione › Installa su TV e telefoni**.
2. Segui i passi scritti lì. In breve: nelle informazioni della TV premi **OK sette volte** sul numero di build (su Fire TV
   sulla prima voce), poi in **Opzioni sviluppatore** accendi **Debug wireless** (**Debug ADB** su Fire TV).
3. La TV compare da sola. Con il debug wireless scrivi il codice di sei cifre; altrimenti sulla TV scegli **Consenti**.
4. Premi **Installa Palinsestra**. Alla fine si apre sulla TV. TV sbagliata, o non risponde? Nell'app premi **Annulla**: il debug
   allora resta com'è, spegnilo sulla TV.

**Il debug si spegne da solo** a installazione finita, e Palinsestra controlla che la porta sia chiusa davvero. Se non ci
riesce te lo dice: allora spegnilo tu, in **Opzioni sviluppatore**. Lasciarlo acceso permette a chi è nella tua rete di
provare a entrare nella TV.

Per **aggiornare** rifai la stessa cosa col file nuovo: liste e preferenze restano.

### Fire TV e box: senza accendere il debug

1. Sulla TV installa **Downloader** dal suo negozio e permettile di installare app sconosciute.
2. In Palinsestra scegli **Telefono o tablet Android**: compare un indirizzo, per esempio `http://192.168.1.20:8756`. Con il
   server è `http://indirizzo-del-server:8750/installa`.
3. Scrivilo in Downloader e premi **Scarica Palinsestra**. Alla fine togli il permesso a Downloader.

## 📱 Telefoni e tablet Android

Scegli **Telefono o tablet Android** e inquadra il codice QR, restando nella stessa rete. Android chiede una volta di
permettere l'installazione dal browser: permettila, installa e poi toglila. Puoi anche aprire
[la pagina dei download](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest) direttamente dal telefono.

## 📺 TV LG

1. Crea un account gratuito su [webostv.developer.lge.com](https://webostv.developer.lge.com/).
2. Dal negozio della TV installa **Developer Mode**, entra con l'account e accendi **Dev Mode Status**: la TV si riavvia.
3. Riapri **Developer Mode**, accendi **Key Server** e lascia l'app aperta.
4. In Palinsestra scegli **TV LG**, scrivi la **Passphrase** (sei caratteri, maiuscole comprese) e premi **Installa**.
5. Alla fine spegni **Key Server**, ma **lascia acceso Dev Mode Status**: se lo spegni, la TV toglie Palinsestra.

> [!IMPORTANT]
> Su LG **non è una soluzione definitiva**. La modalità sviluppatore dura 1000 ore: prima che scada premi **EXTEND** in
> **Developer Mode**. Se scade, al riavvio [la TV toglie l'app](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app);
> lo fa anche dopo dieci riavvii senza rete, o
> [se usi lo stesso account su un'altra TV](https://forum.webostv.developer.lge.com/t/developer-mode-keeps-login-me-out-before-999h-run-out/6428).
> L'unica strada stabile è il negozio di LG.

## 🩹 Se qualcosa non va

| Che cosa vedi | Che cosa fare |
|---|---|
| La TV non compare | stessa rete per tutti e due (non la rete ospiti); poi **Non la trova? Scrivi l'indirizzo** |
| Il codice non va | cambia ogni volta che riapri il riquadro: usa quello che vedi adesso |
| Chiede la porta | è il numero dopo i due punti, accanto al codice sulla TV |
| «Firmato con un'altra chiave» | c'è già una Palinsestra creata altrove: va disinstallata, e lì si perdono liste e preferenze |
| Fire TV senza **Opzioni sviluppatore** o senza **Debug ADB** | è probabilmente una chiavetta con Vega OS |
| Manca **Installa su una TV** | l'app è stata compilata senza Go: aggiornala con lo [script](installare-app.md) |
