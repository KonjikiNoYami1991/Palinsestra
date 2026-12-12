# Analisi di altri player (solo ispirazione)

Bozza basata su fonti pubbliche (store, release notes, recensioni), **non** su prove dirette.
Le voci "non confermato" vanno verificate. Regola: da qui si prendono **idee**, mai codice, grafica,
nomi o layout (vedi `TODO.md` › Ispirazione).

## TiviMate (Android TV, proprietario, freemium)
- Sorgenti: M3U, Xtream Codes, Stalker Portal; più playlist gestite insieme.
- Guida EPG a griglia veloce, aggiornamento programmato della guida; interfaccia pensata per grandi schermi.
- Preferiti, ricerca, catch-up (se il provider lo supporta), parental control.
- Premium: registrazione (anche programmata), multiview (n. di schermi: fonti discordanti), backup/ripristino,
  auto frame rate, gestione gruppi (rinomina, riordina, nascondi).
- Su telefono l'esperienza è secondaria (layout verticale, non la guida TV).
- **Da imparare:** griglia EPG rapida, zapping, gestione gruppi. **Da evitare:** funzioni chiave a pagamento,
  esperienza mobile trascurata.

## Televizo (Android / Android TV, proprietario, freemium)
- Sorgenti: M3U e Xtream; più playlist e più EPG con **priorità** configurabile.
- Catch-up/archivio con badge sul canale e accesso dalla guida (pressione lunga).
- Editor di playlist (blocco di canali o gruppi, parental control; a pagamento secondo alcune fonti).
- Tracce audio e sottotitoli, PiP e riproduzione in background su telefono, timer di spegnimento,
  numero canale su TV, password all'avvio.
- Registrazione: **non presente** secondo forum e recensioni; EPG non assegnabile al singolo canale.
- Recensioni: molto stabile, interfaccia funzionale ma poco curata.
- **Da imparare:** stabilità, priorità EPG, badge catch-up. **Da evitare:** estetica trascurata, niente
  registrazione, nessun abbinamento EPG manuale.

## Hypnotix (Linux, Linux Mint, GPL-3, gratuito)
- Sorgenti: URL M3U, API Xtream, file M3U locali; provider predefinito Free-TV (solo contenuti legali).
- Live TV, film e serie; player basato su libmpv (opzioni mpv configurabili).
- Preferiti con la stella, uniti tra provider diversi; canali personalizzati da qualsiasi URL (Mint 21.3).
- Scorciatoie da tastiera (dialogo con Ctrl+K, F/F11 schermo intero: da guide non ufficiali).
- EPG e ricerca: **non confermati** da fonti ufficiali. Niente registrazione.
- Su Wayland servono accorgimenti (forzare X11). Recensioni miste sulla compatibilità con alcune liste.
- **Da imparare:** semplicità, preferiti tra provider, canali da URL singolo. **Da evitare:** EPG
  e funzioni avanzate limitate, problemi con Wayland.

## Dove Palinsestra vuole distinguersi
- Editor lossless e "furbo" con abbinamento EPG manuale e fuzzy (mancano o sono limitati negli altri).
- Albero canali senza doppioni + failover sicuro tra varianti dello stesso canale.
- Ordine della playlist sempre rispettato.
- Registrazione multi-canale gratuita, nomi file da EPG validi per Windows.
- Esperienza curata **su ogni dispositivo**: TV, desktop (mouse/trackpad/telecomando PC) e mobile (gesti).
- Compatibilità WorldLiveTV (`plugin://`).

## Fonti
- TiviMate: https://play.google.com/store/apps/details?id=ar.tvplayer.tv · https://pillowiptv.com/tivimate-review-setup-guide/
- Televizo: https://play.google.com/store/apps/details?id=com.ottplay.ottplay · https://xdaforums.com/t/app-5-0-televizo-iptv-player.3956790/page-37 · https://televizo-iptv-player.fileplanet.com/apk · https://playlistm3u.com/iptv-apps/televizo-review/
- Hypnotix: https://github.com/linuxmint/hypnotix · https://www.linuxmint.com/rel_virginia_whatsnew.php · https://community.linuxmint.com/software/view/hypnotix · https://www.geeksmint.com/hypnotix-iptv-streaming-app-for-linux/
