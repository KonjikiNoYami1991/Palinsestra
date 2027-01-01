<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Legal notes

*[Versione italiana più sotto](#italiano)*

## What Palinsestra does not provide

Palinsestra is a player, like a music program or a browser. It does not contain, sell, recommend or host channels, playlists,
TV guides, logos, subscriptions, VPNs or decryption keys. Users add their own sources, must be entitled to receive them, and are
responsible for what they watch, record or share.

- **Protection.** Protected channels only open with the system's official modules and the service's licence. No protection is
  removed and those channels cannot be recorded.
  HLS with plain AES-128, whose key is handed to any player along with the stream and without a licence, is not a DRM: it is
  watched and recorded like any other stream.
- **VPN.** Users import their own. The automatic search for channels unavailable from the current country is off by default: it is meant for
  people entitled to that channel from there too, for example with their own subscription while travelling.
- **Recordings.** Personal use only, where the law and the contract allow it.
- **WorldLiveTV.** An independent project: its component is downloaded from its authors, only if the user has those playlists.

## Trademarks

Kodi, WorldLiveTV, Xtream Codes, LG and webOS, Android, Fire TV, Windows, macOS, Widevine, PlayReady, OpenVPN, WireGuard and the names
of broadcasters and programmes belong to their respective owners. They are mentioned only to indicate compatibility or channels.
Palinsestra is not affiliated with, sponsored or endorsed by them, and does not use their logos.

Channel logos belong to their channels. None is included: for channels without one, the app looks up an address in the
[iptv-org database](https://github.com/iptv-org/database) (public domain) and the user's device loads the picture from there.

## Third-party data

The channel numbers in [`data/lcn/`](../data/lcn/README.md) are numbers and names taken from public sources that allow reuse:

- Italy: Ministero delle Imprese e del Made in Italy, [mimit.gov.it](https://www.mimit.gov.it/), CC BY 3.0 IT, adapted;
- France: Arcom, [arcom.fr](https://www.arcom.fr/), adapted;
- United States: Federal Communications Commission, [fcc.gov](https://www.fcc.gov/), public domain;
- Hong Kong: Office of the Communications Authority, through [data.gov.hk](https://data.gov.hk/), adapted.

The dates are in the single files. Those who publish the data have not endorsed Palinsestra.

## Third-party components

The licences are in the app, under "About", and in [`third_party/README.md`](../third_party/README.md). Libmpv and ANGLE are not in the
repository: the build downloads them from their authors' sites.

## Requesting a removal

If something in this repository is yours or uses your rights without permission,
[open a removal request](https://github.com/KonjikiNoYami1991/Palinsestra/issues/new?template=removal.yml). Name the file, the
right and what you ask for: if the request is well founded, the content is removed. Requests are **public**: do not include
personal data or confidential documents. [GitHub's official procedure](https://docs.github.com/en/site-policy/content-removal-policies/dmca-takedown-policy)
is also available.

For channels, playlists and streams, contact whoever publishes them: there are none here and we cannot switch them off.

These notes are informational and are not legal advice.

---

## Italiano

### Che cosa Palinsestra non fornisce

Palinsestra è un lettore, come un programma per la musica o un browser. Non contiene, non vende, non consiglia e non ospita
canali, playlist, guide TV, loghi, abbonamenti, VPN o chiavi di decifratura. Le sorgenti le aggiunge chi lo usa, che deve avere
il diritto di riceverle e risponde di ciò che guarda, registra o condivide.

- **Protezioni.** I canali protetti si aprono solo con i moduli ufficiali del sistema e la licenza del servizio. Nessuna
  protezione viene rimossa e quei canali non si registrano. L'HLS con AES-128 semplice, la cui chiave è consegnata a qualunque
  lettore insieme al flusso e senza licenza, non è un DRM: si guarda e si registra come ogni altro flusso.
- **VPN.** L'utente importa la propria. La ricerca automatica per i canali non disponibili dal Paese in cui ci si trova è spenta di
  partenza: è pensata per chi ha diritto a quel canale anche da lì, per esempio con il proprio abbonamento in viaggio.
- **Registrazioni.** Solo per uso personale, dove la legge e il contratto lo permettono.
- **WorldLiveTV.** Progetto indipendente: il suo componente si scarica dai suoi autori, solo se l'utente usa quelle playlist.

### Marchi

Kodi, WorldLiveTV, Xtream Codes, LG e webOS, Android, Fire TV, Windows, macOS, Widevine, PlayReady, OpenVPN, WireGuard e i nomi
di emittenti e programmi appartengono ai rispettivi titolari. Sono citati solo per indicare compatibilità o canali.
Palinsestra non è affiliata, sponsorizzata o approvata da loro, e non ne usa i loghi.

### Dati di altri

I numeri dei canali in [`data/lcn/`](../data/lcn/README.md) sono numeri e nomi presi da fonti pubbliche che ne permettono il riuso:

- Italia: Ministero delle Imprese e del Made in Italy, [mimit.gov.it](https://www.mimit.gov.it/), CC BY 3.0 IT, rielaborati;
- Francia: Arcom, [arcom.fr](https://www.arcom.fr/), rielaborati;
- Stati Uniti: Federal Communications Commission, [fcc.gov](https://www.fcc.gov/), pubblico dominio;
- Hong Kong: Office of the Communications Authority, tramite [data.gov.hk](https://data.gov.hk/), rielaborati.

Le date sono nei singoli file. Chi pubblica i dati non ha approvato Palinsestra.

### Componenti di altri

Le licenze sono nell'app, in «Informazioni», e in [`third_party/README.md`](../third_party/README.md). Libmpv e ANGLE non sono nel
repository: la compilazione le scarica dai siti dei loro autori.

### Chiedere una rimozione

Se qualcosa in questo repository è tuo o usa un tuo diritto senza permesso,
[apri una richiesta di rimozione](https://github.com/KonjikiNoYami1991/Palinsestra/issues/new?template=removal.yml). Indica il
file, il diritto e che cosa chiedi: se la richiesta è fondata il contenuto si toglie. La richiesta è **pubblica**: non scriverci
dati personali o documenti riservati. In alternativa c'è la
[procedura ufficiale di GitHub](https://docs.github.com/en/site-policy/content-removal-policies/dmca-takedown-policy).

Per canali, playlist e flussi rivolgiti a chi li pubblica: qui non ce ne sono e non possiamo spegnerli.

Queste note sono informative e non sono consulenza legale.
