<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📺 Palinsestra su una TV LG (webOS)

[← Tutte le guide](README.md)

La TV fa da schermo: canali, guida e collegamenti li gestisce il [server](installare-server.md), che deve essere **acceso
e nella stessa rete**. Pensata per webOS 22 e successivi.

> [!WARNING]
> Prima versione: provata in un browser con canali finti, **mai ancora su una TV vera**.

## 1. Prova subito, senza installare nulla

1. Sul computer controlla che la pagina del server si apra, per esempio `http://192.168.1.10:8750`.
2. Sulla TV apri il **browser web** e vai a `http://192.168.1.10:8750/tv` (col tuo indirizzo).
3. La TV mostra un codice di sei cifre. Nella pagina del server, in **Collega una TV**, scrivilo e premi **Collega la TV**.
   In *Chi la usa* puoi scegliere un utente: la TV vedrà solo i suoi gruppi.

Se i canali si vedono, si vedranno anche nell'app. Nel browser alcuni tasti del telecomando possono non funzionare.

## 2. Installa l'app

LG permette di installare app proprie con la **modalità sviluppatore**, gratuita.

**Sulla TV**
1. Crea un account su [webostv.developer.lge.com](https://webostv.developer.lge.com/).
2. Dal negozio della TV installa **Developer Mode**, aprila ed entra con quell'account.
3. Attiva **Dev Mode Status**: la TV si riavvia. Riapri l'app e attiva **Key Server**. Annota l'indirizzo IP e la
   *passphrase* di sei caratteri.

**Sul computer** (serve [Node.js](https://nodejs.org/)), nella cartella di Palinsestra:
```sh
npm install -g @webos-tools/cli
ares-setup-device                          # "add": nome tv, IP della TV, porta 9922, utente prisoner
ares-novacom --device tv --getkey          # chiede la passphrase
ares-package tv/webos                      # crea org.palinsestra.tv_0.1.0_all.ipk
ares-install --device tv org.palinsestra.tv_0.1.0_all.ipk
ares-launch --device tv org.palinsestra.tv
```
Al primo avvio l'app chiede l'indirizzo del server (basta `192.168.1.10`), poi il codice come sopra. Per cambiare
indirizzo premi **OK** mentre si collega.

> [!IMPORTANT]
> La modalità sviluppatore **scade dopo 1000 ore** (circa 41 giorni) e la TV toglie l'app. Ogni tanto apri **Developer
> Mode** e premi **EXTEND**: riparte da capo. Va fatto prima della scadenza.

Gli aggiornamenti arrivano da soli col server: l'app non va reinstallata.

## 🎮 Telecomando

| Tasto | Mentre guardi | Nell'elenco |
|---|---|---|
| ↑ ↓ | canale dopo / prima | scorre |
| CH+ CH− (se la TV li passa) | canale dopo / prima | pagina su / giù |
| numeri | vai al canale | vai al canale |
| OK | apre l'elenco | guarda |
| ← | apre l'elenco (nei film: 30 secondi indietro) | gruppi |
| → | che cosa c'è in onda (nei film: 30 secondi avanti) | canali |
| Indietro | ferma e torna all'elenco | torna al video, oppure esce |

**CH+ e CH−**: LG [dichiara](https://forum.webostv.developer.lge.com/t/cannot-press-channel-up-down-to-trigger-an-event/18008)
che la TV non li passa alle app. Palinsestra li ascolta comunque, ma conta sulle frecce. Funzionano anche il puntatore e
la rotella del telecomando.

I numeri sono quelli della playlist (`tvg-chno`) o, se non ne ha nessuno, la posizione nell'elenco. Quelli scelti a mano
nell'app sul computer non arrivano alla TV.

## Che cosa non si vede

- Canali protetti da DRM, `udp`, `rtp` e `rtsp`: non passano dal server, quindi non compaiono.
- Film e serie Xtream Codes, registrazioni, preferiti, replay: non ancora.
- Un canale resta nero o muto? La TV non conosce quel formato (per esempio l'audio DTS). Il server non ricodifica.
