<div align="center">

# 📺 Palinsestra

**La regista dei tuoi canali.**

Lettore IPTV multipiattaforma per playlist **legali**, con player integrato, guida EPG, editor di playlist e gestione dei loghi.

</div>

---

> ⚠️ **Stato:** progetto in fase iniziale (scaffolding). Niente di utilizzabile, per ora.

## ✨ Obiettivi

- 🎬 **Player integrato** basato su libmpv (HLS, DASH, MPEG-TS, decodifica hardware)
- 🗂️ **Playlist manager**: più sorgenti (URL o file), aggiornamento programmato, unione, preferiti
- 📅 **EPG XMLTV** in `.xml` e `.xml.gz`, con lettura in streaming e cache SQLite
- 🖼️ **Loghi**: `tvg-logo`, `<icon>` dell'EPG e cache locale, con placeholder generati
- ✏️ **Editor robusto**: round-trip senza perdite, parser tollerante e associazione EPG "fuzzy"
- 🧩 **Compatibilità WorldLiveTV / Kodi**: link `plugin://` risolti da un sidecar separato
- 💻 **Multi-OS**: Windows, macOS, Linux, Android / Android TV e iOS

## 🏗️ Struttura

| Percorso | Contenuto |
|---|---|
| `app/` | Applicazione Flutter (UI e player tramite media_kit/libmpv) |
| `packages/m3u_core/` | Parser/serializer M3U con round-trip senza perdite |
| `packages/epg_core/` | Lettura in streaming XMLTV (xml / xml.gz) e indicizzazione |
| `server/` | Server facoltativo per homelab: libreria condivisa, proxy, registrazioni 24/7, sincronizzazione |
| `sidecar/wltv_resolver/` | Servizio separato che risolve i link `plugin://` di WorldLiveTV |
| `assets/branding/` | Logo e risorse grafiche |
| `docs/` | Architettura e roadmap |

Dettagli in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) e [`docs/ROADMAP.md`](docs/ROADMAP.md).

## ⚖️ Uso legale

Palinsestra è **solo un lettore**: non include, non distribuisce e non promuove contenuti. Usalo esclusivamente con sorgenti che hai il diritto di guardare.

## 📄 Licenza

Copyright (C) 2026 Palinsestra contributors

Palinsestra è software libero: puoi ridistribuirlo e/o modificarlo secondo i termini della
**GNU General Public License** pubblicata dalla Free Software Foundation, versione 3 della
licenza o (a tua scelta) qualsiasi versione successiva (`GPL-3.0-or-later`).

Palinsestra è distribuito nella speranza che sia utile, ma **SENZA ALCUNA GARANZIA**.
Testo completo in [`LICENSE`](LICENSE).
