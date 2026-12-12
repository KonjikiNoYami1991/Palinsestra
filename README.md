<div align="center">

# 📺 Palinsestra

**La regista dei tuoi canali.**

Lettore IPTV multipiattaforma per playlist **legali**: player completo, guida EPG, editor intelligente,
registrazioni e un server facoltativo per l'homelab.

🇮🇹 Italiano · [🇬🇧 English](README.en.md)

</div>

---

> ⚠️ **Stato:** progetto in fase iniziale. È pronto il primo pacchetto (`m3u_core`, il parser delle playlist);
> l'app non è ancora utilizzabile. Avanzamento in [`TODO.md`](TODO.md).

## ✨ Cosa farà

**🎬 Player robusto e completo** (libmpv)
- HLS, DASH, MPEG-TS; accelerazione hardware automatica con ripiego sul software
- Pausa e riavvolgimento del live, catch-up, tracce audio, sottotitoli, teletext
- Preferenze per i flussi multiqualità (automatica, massima, fissa, limiti per rete Wi-Fi/mobile)
- Riconnessione automatica e **failover sicuro**: passa solo a un'altra variante **dello stesso canale**, mai a un canale diverso
- Multiview, picture-in-picture, finestre staccabili su più schermi con controlli e zapping propri
- Barra info semitrasparente al cambio canale e guida con il video in un riquadro

**🗂️ Playlist e canali**
- Sorgenti **file e/o link**, mescolabili, con credenziali custodite nel portachiavi del sistema
- Lista ad **albero intelligente**: niente doppioni, le varianti dello stesso canale in un unico nodo, gruppi annidati
- **Ordine della playlist sempre rispettato**; altri ordinamenti solo se li scegli tu
- Preferiti, ricerca istantanea tollerante ai refusi, controllo parentale con PIN e profili

**✏️ Editor intelligente e robusto**
- Riscrive le playlist **senza perdere un byte** e tocca solo ciò che modifichi
- Tollera file malformati e attributi sconosciuti (resistente alle novità dei provider)
- Abbinamento EPG automatico e manuale, validatore, undo/redo, export per Kodi

**📅 Guida EPG**
- XMLTV `.xml` e `.xml.gz` letti in streaming, anche file enormi; più sorgenti con priorità
- Loghi da playlist, guida o repository, con cache
- Promemoria dei programmi e timer di spegnimento "a fine programma"

**⏺️ Registrazioni**
- Più canali insieme, senza disturbare la visione; programmazione dalla guida
- Nomi dei file presi dall'EPG e sempre validi anche su Windows
- Pannello dettagliato con la **salute del flusso registrato** e i tasti ▶ ⏸ ⏹

**🖥️ Palinsestra Server (facoltativo)**
- Per Proxmox (LXC/VM) o NAS con Docker: libreria condivisa, proxy degli stream, registrazioni 24/7
- Sincronizzazione di preferiti, ordini e impostazioni tra tutti i dispositivi
- Playlist e guida "pulite" utilizzabili anche da altri player

**🧩 Compatibilità WorldLiveTV / Kodi**: link `plugin://` risolti da un componente separato.

## 💻 Piattaforme

| Piattaforma | Stato |
|---|---|
| Windows · macOS · Linux | Prima versione prevista (mouse, trackpad, tastiera e telecomandi PC) |
| Android · Android TV · Google TV | Previsto (gesti su mobile, telecomando su TV, 50/60 Hz automatico) |
| Fire TV Stick (Fire OS) | Previsto (stessa app Android) |
| Fire TV con Vega OS | Da valutare (non esegue app Android) |
| iOS | Previsto, distribuzione da valutare |
| Apple TV | Rimandata |

## 🏗️ Struttura

| Percorso | Contenuto |
|---|---|
| `app/` | Applicazione Flutter (interfaccia e player tramite media_kit/libmpv) |
| `packages/m3u_core/` | Parser/serializer M3U senza perdite ✅ |
| `packages/epg_core/` | Lettura in streaming XMLTV (xml / xml.gz) e indicizzazione |
| `server/` | Server facoltativo per homelab |
| `sidecar/wltv_resolver/` | Risolutore dei link `plugin://` di WorldLiveTV |
| `tools/` | `bootstrap.sh` (installa Dart) e `check.sh` (formato, analisi e test) |
| `docs/` | [Architettura](docs/ARCHITECTURE.md), [roadmap](docs/ROADMAP.md), [analisi di altri player](docs/ANALISI_PLAYER.md), [master per nuove sessioni](docs/MASTER.md) |

## 🛠️ Sviluppo

```bash
tools/bootstrap.sh   # installa il Dart SDK se manca e scarica le dipendenze
tools/check.sh       # formato + analisi + test di tutti i pacchetti
```

## ⚖️ Uso legale

Palinsestra è **solo un lettore**: non include, non distribuisce e non promuove contenuti.
Usalo esclusivamente con sorgenti che hai il diritto di guardare. Non aggira protezioni DRM.

## 📄 Licenza

Copyright (C) 2026 Palinsestra contributors

Palinsestra è software libero: puoi ridistribuirlo e/o modificarlo secondo i termini della
**GNU General Public License** pubblicata dalla Free Software Foundation, versione 3 della
licenza o (a tua scelta) qualsiasi versione successiva (`GPL-3.0-or-later`).

Palinsestra è distribuito nella speranza che sia utile, ma **SENZA ALCUNA GARANZIA**.
Testo completo in [`LICENSE`](LICENSE).
