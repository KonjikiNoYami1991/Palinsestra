<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Distribuzione: negozi e download pubblico

Analisi del 28/12/2026. **Iscrizioni, pagamenti e invii li decide l'utente.** Oggi si installa dalla rete di casa
([guida](guide/installare-su-tv.md)).

## Negozi

| | Google Play | Amazon Appstore | LG Apps |
|---|---|---|---|
| Copre | telefoni, Android TV, Google TV | Fire TV con Fire OS | TV LG: l'unica via stabile |
| Costo | 25 $ | non indicato nelle pagine lette | [non indicato da LG](https://www.ottengine.com/blog/lg-seller-lounge-explained) |
| Tempi | prima [12 persone che provano per 14 giorni](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en) (account personali) | non dichiarati | non dichiarati; c'è chi consiglia di contare tre settimane |
| Chi si iscrive | persona o azienda, con identità verificata | account Amazon da sviluppatore | [persona o azienda](https://www.ottengine.com/blog/lg-seller-lounge-explained) |
| Che cosa vuole | prove, scheda, dichiarazioni sui dati | [documenti delle licenze di terzi](https://developer.amazon.com/docs/app-submission/understanding-submission.html), build a 64 bit | [ipk, immagini, percorso d'uso, lista di autocontrollo](https://webostv.developer.lge.com/distribute/app-approval-process); poi prove e controllo dei contenuti |

**Ostacoli per Palinsestra**
- **Lettore IPTV.** Nessuna delle pagine lette vieta un lettore senza canali, ma tutte lasciano al negozio l'ultima parola sui
  contenuti. Scheda e schermate solo con canali propri o liberi, niente liste incluse, una lista di prova legale per chi controlla.
- **GPL.** Con Google Play e Amazon c'è un precedente forte: VLC, che è GPL, è su
  [Amazon Appstore, anche per Vega OS](https://jbkempf.com/blog/2026/vlc-vegaos/). Il sorgente va reso disponibile a chi riceve l'app,
  e il repository è pubblico dal 29/12/2026: questo requisito c'è già. Per LG non ho trovato precedenti: vanno letti i termini del contratto, che si
  vedono dopo l'iscrizione. Non è un parere legale.
- **Installatore.** Google Play [non permette](https://support.google.com/googleplay/android-developer/answer/12085295?hl=en) di
  aggiornarsi da soli fuori dal negozio, né il permesso di installare pacchetti se non è lo scopo dell'app. «Installa su una TV»
  non usa quel permesso, ma nella versione per Play conviene toglierla.
- **Nome.** I negozi possono mostrare il nome di chi pubblica: da controllare prima di iscriversi, dato che quello vero non deve
  comparire.

**Consiglio:** prima le prove sui dispositivi veri, poi LG (è dove serve di più), Amazon e per ultima Google.

## Verifica degli sviluppatori Android
Da settembre 2026 Google chiede che le app siano registrate da uno sviluppatore verificato. Vale in Brasile, Indonesia, Singapore
e Thailandia, [nel resto del mondo dal 2027](https://developer.android.com/developer-verification/guides); per l'Italia non c'è
una data. [Chi installa con il debug è esentato](https://developer.android.com/developer-verification/guides/faq), quindi «Installa
su una TV» continuerà a funzionare. Il download con QR invece potrà chiedere la procedura per utenti esperti, con un giorno
d'attesa. Rimedi: account completo (25 $) o a distribuzione limitata (gratis, al massimo 50 dispositivi secondo le domande frequenti).

## Ora che il repository è pubblico
1. Pubblicare APK e ipk a un indirizzo fisso, con impronta sha256 e numero di versione in un file a parte.
2. `TvInstaller` li scarica da solo in `installers/`, al posto di **Scegli il file…**; la pagina `/installa` resta uguale.
3. L'app Android può avvisare di una versione nuova e aprirne il download: si installa a mano una volta sola.
4. Un indirizzo breve (o un codice di Downloader) che porta alla pagina, per chi non ha ancora Palinsestra da nessuna parte.
