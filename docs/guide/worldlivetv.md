<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
[← Tutte le guide](README.md)

# 🧩 Canali WorldLiveTV

> [!NOTE]
> WorldLiveTV è un progetto **indipendente**: Palinsestra non ne fa parte e non include né le sue liste né il suo componente,
> che si scarica dai suoi autori solo se usi queste playlist. Quali canali puoi guardare dipende dalle emittenti: rispetta le
> loro condizioni, anche sul Paese da cui guardi.

Le playlist [WorldLiveTV](https://worldlivetv.github.io/) sono nate per Kodi. Molti canali non hanno un vero indirizzo, ma
un collegamento come questo:

```text
plugin://plugin.video.wltvhelper/?play/rai/Rai 1
```

I normali lettori non sanno che farsene. Palinsestra sì, con un piccolo aiutante chiamato **resolver**, che chiede al
componente ufficiale di WorldLiveTV l'indirizzo del momento.

```mermaid
sequenceDiagram
    participant Tu
    participant P as Palinsestra
    participant R as Resolver
    participant S as Sito del canale
    Tu->>P: scelgo un canale
    P->>R: dov'è adesso?
    R->>S: chiede l'indirizzo
    S-->>R: eccolo
    R-->>P: indirizzo del momento
    P-->>Tu: ▶️ si guarda
```

> [!NOTE]
> Questa parte è stata provata con canali finti: i **canali WorldLiveTV veri** non ancora.
> Se le tue playlist non hanno collegamenti `plugin://`, questa pagina non ti serve.

## Con la sola app

Il resolver parte da solo al primo canale che ne ha bisogno. Serve **Python 3.10 o successivo**, con il modulo `requests`.

| Sistema | Che cosa fare |
|---|---|
| **Linux**, con lo script | niente: è già tutto installato |
| **Linux**, a mano | `sudo apt install python3 python3-requests` |
| **Windows**, con lo script | rispondi sì quando propone Python: pensa lui a `requests` |
| **Windows**, a mano | installa [Python](https://www.python.org/downloads/), poi in un terminale nuovo: `py -3 -m pip install requests` |
| **macOS** | con [Homebrew](https://brew.sh/it/): `brew install python`, poi `python3 -m pip install --break-system-packages requests` |
| **Android e iPhone** | usa il server, qui sotto |

Se hai compilato l'app a mano e poi l'hai spostata, copia accanto al programma anche la cartella `sidecar/wltv_resolver`
di Palinsestra, mantenendo gli stessi nomi (`sidecar`, e dentro `wltv_resolver`).

Per sapere se è tutto a posto: **Impostazioni › Backup e controlli › Controlla se funzionano**. Ti dice anche che cosa
manca.

Poi aggiungi la playlist come tutte le altre. Il primo canale può metterci un po': il resolver sta scaricando il componente
ufficiale. In seguito si aggiorna da solo.

## Con il server

I canali funzionano su **tutti** i dispositivi, anche dove Kodi e Python non ci sono.

**Con Docker**, anche se il server è già installato:

```sh
install/server-docker.sh --worldlivetv
```

<details>
<summary><b>A mano, senza script</b></summary>

1. Genera un token a caso: `openssl rand -hex 32`
2. In `server/.env` togli il `#` davanti alle ultime due righe e completa la seconda:

   ```ini
   PALINSESTRA_WLTV_URL=http://wltv:8765
   PALINSESTRA_WLTV_TOKEN=il-token-appena-generato
   ```

3. Dalla cartella `server`:

   ```sh
   mkdir -p data-wltv
   docker compose --profile wltv up -d --build
   ```

</details>

**Senza Docker** il resolver va avviato a parte e indicato al server con `PALINSESTRA_WLTV_URL` e
`PALINSESTRA_WLTV_TOKEN`. Non c'è ancora uno script: i dettagli sono nel
[riferimento del resolver](../../sidecar/wltv_resolver/README.md). Se parti da zero, Docker è molto più semplice.

## Che cosa non può fare

- **I canali protetti da DRM** si aprono con il modulo ufficiale del sistema, se il sito dà la licenza
  ([come funziona](usare-app.md#-canali-protetti-drm)). Palinsestra non aggira nessuna protezione.
- Alcuni canali si vedono solo dal loro Paese.
- Se un sito cambia, il canale può fermarsi finché WorldLiveTV non aggiorna il suo componente. L'aggiornamento arriva da
  solo.

## Se un canale non parte

| Messaggio | Che cosa fare |
|---|---|
| Al resolver WorldLiveTV manca il modulo Python "requests" | installalo con il comando della tabella qui sopra |
| Python 3 non trovato | installa Python, poi riapri l'app |
| Sidecar WorldLiveTV non trovato o incompleto | manca la cartella `sidecar`: vedi [Con la sola app](#con-la-sola-app) |
| Il resolver WorldLiveTV sta ancora scaricando l'addon | aspetta un minuto e riprova |
| Il sito del canale non ha risposto in tempo | riprova più tardi |
| Il canale WorldLiveTV non è disponibile in questo momento | prova un'altra variante, o più tardi |
| Il resolver WorldLiveTV non è riuscito ad aprire il canale | il sito è forse cambiato: riprova tra qualche giorno |
| Link WorldLiveTV non riconosciuto | aggiorna la playlist |

---

**Avanti:** [Problemi e soluzioni →](problemi.md)
