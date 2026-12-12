# Analisi di altri player (solo ispirazione)

Basata su fonti pubbliche (siti ufficiali, changelog, guide e recensioni), **non** su prove dirette.
Aggiornata il 12/12/2026.
Le voci "non confermato" vanno verificate. Regola: da qui si prendono **idee**, mai codice, grafica,
nomi o layout (vedi `TODO.md` › Ispirazione).

## TiviMate (Android TV, proprietario, freemium)
- Sorgenti: M3U, Xtream Codes, Stalker Portal; più playlist gestite insieme.
- Guida EPG a griglia veloce, aggiornamento programmato; interfaccia pensata per grandi schermi.
- Preferiti, ricerca, catch-up (dipende dal provider: Premium non lo aggiunge), parental control.
- Timer di spegnimento nel menù del player (icona cronometro, da 15 a 240 minuti).
- Premium (circa 9,99 $/anno o 33,99 $ a vita, fino a 5 dispositivi):
  - registrazione su memoria interna, USB o cartella di rete, anche programmata;
  - multiview (4 o 9 canali secondo le fonti: **non confermato**);
  - auto frame rate (cambio frequenza/risoluzione con ritardo configurabile);
  - backup/ripristino; gestione gruppi (rinomina, riordina, nascondi).
- Promemoria: **non confermati**. Su telefono l'esperienza è secondaria (layout verticale).
- Le pagine ufficiali (sito e Play Store) non sono leggibili senza JavaScript: i dettagli vengono da guide di terzi.
- **Da imparare:** griglia EPG rapida, zapping, auto frame rate, registrazione su rete.
  **Da evitare:** funzioni chiave a pagamento, esperienza mobile trascurata.

## Televizo (Android: telefono, tablet, TV; proprietario, freemium)
- Solo player, nessun contenuto incluso (sito ufficiale). Su TV si installa tramite Downloader o APK diretto.
- Sorgenti: M3U e Xtream; più playlist e più EPG con **priorità** configurabile.
- Catch-up/archivio con badge arancione sul canale e accesso dalla guida (pressione lunga).
- Tracce audio e sottotitoli, PiP e riproduzione in background su telefono, timer di spegnimento,
  numero canale su TV, password all'avvio.
- Premium: acquisto **una tantum** (tramite l'app "Televizo Companion"), toglie la pubblicità, valido su 5 dispositivi;
  include schermo intero automatico, backup/ripristino, **controllo parentale** e altro. Prova gratuita di 1 ora.
- Registrazione: **assente** secondo forum e recensioni; EPG non assegnabile al singolo canale.
- Recensioni: molto stabile, interfaccia funzionale ma poco curata.
- **Da imparare:** stabilità, priorità EPG, badge catch-up, licenza una tantum.
  **Da evitare:** estetica trascurata, niente registrazione, nessun abbinamento EPG manuale, pubblicità.

## Hypnotix (Linux, Linux Mint, GPL-3, gratuito; ultima versione 5.12, dicembre 2026)
- Sorgenti: URL M3U, API Xtream, file M3U locali; provider predefinito Free-TV (solo contenuti legali). Sezione VoD.
- Player libmpv (tasti inoltrati a mpv); pausa del live con cache limitata (si torna indietro di qualche minuto).
- Preferiti con la stella (anche per Xtream), uniti tra provider; **canali personalizzati** da nome, URL e logo.
- Ricerca globale (dalla 2.1), con messaggio se non trova nulla.
- Tastiera: scorciatoie per lo zapping, frecce su/giù per cambiare canale, F/F11 schermo intero,
  scorciatoie disattivate mentre si scrive; risolti i problemi su Wayland (5.8).
- Modalità "teatro" e senza bordi; cursore nascosto a schermo intero; niente salvaschermo durante la visione;
  volume mantenuto al cambio canale.
- **Assenti dal changelog:** guida EPG, registrazione, multiview, catch-up, promemoria, timer, controllo
  parentale, gesti, auto frame rate.
- **Da imparare:** semplicità, ricerca globale, preferiti tra provider, canali da URL singolo, attenzione
  ai dettagli desktop (cursore, salvaschermo, volume).
  **Da evitare:** niente guida EPG né registrazioni, solo Linux.

## Dove Palinsestra vuole distinguersi
- Editor lossless e "furbo" con abbinamento EPG manuale e fuzzy (mancano o sono limitati negli altri).
- Albero canali senza doppioni + failover sicuro tra varianti dello stesso canale.
- Ordine della playlist sempre rispettato.
- Registrazione multi-canale gratuita, nomi file da EPG validi per Windows.
- Esperienza curata **su ogni dispositivo**: TV, desktop (mouse/trackpad/telecomando PC) e mobile (gesti).
- Compatibilità WorldLiveTV (`plugin://`).

## Fonti
- TiviMate: https://play.google.com/store/apps/details?id=ar.tvplayer.tv · https://pillowiptv.com/tivimate-review-setup-guide/ · https://jamisonjohnson.me/blog/other/reviews/tivimate-review/ · https://www.iptvtips.com/tivimate-guide · https://www.firesticktricks.com/tivimate-iptv-player.html
- Televizo: https://televizo.net/ · https://televizo.net/premium-version.html · https://play.google.com/store/apps/details?id=com.ottplay.ottplay · https://xdaforums.com/t/app-5-0-televizo-iptv-player.3956790/page-37 · https://televizo-iptv-player.fileplanet.com/apk · https://playlistm3u.com/iptv-apps/televizo-review/
- Hypnotix: https://github.com/linuxmint/hypnotix · https://raw.githubusercontent.com/linuxmint/hypnotix/master/debian/changelog · https://itsfoss.com/hypnotix-iptv-app/ · https://www.linuxmint.com/rel_virginia_whatsnew.php · https://community.linuxmint.com/software/view/hypnotix · https://www.geeksmint.com/hypnotix-iptv-streaming-app-for-linux/
