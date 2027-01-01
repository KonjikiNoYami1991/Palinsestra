<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📱 Gestire le playlist da telefono o computer

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/manage-from-another-device.md)

Scrivere indirizzi col telecomando è una pena. Con l'app per le **TV LG**, per **Android** (telefoni, tablet, TV) e
per **computer** puoi usare il browser di un altro dispositivo collegato alla **stessa rete di casa**. Non serve installare niente.

## Collegarsi

1. Su Palinsestra apri la gestione:
   - **TV LG**: in cima ai gruppi, **Gestisci**, poi **Gestisci dal telefono o dal computer**;
   - **Android e computer**: **Impostazioni › Altri dispositivi**, poi **Collega un dispositivo**.
2. Sul telefono o sul computer apri nel browser l'indirizzo mostrato, per esempio `http://192.168.1.50:8755`.
3. Scrivi il codice di sei cifre. **Serve solo la prima volta**: poi basta riaprire la pagina (mettila tra i preferiti).

✅ **Ha funzionato se** il telefono mostra la pagina con le playlist di quel dispositivo.

La pagina risponde solo mentre Palinsestra è aperta. Le modifiche si vedono subito, anche mentre guardi un canale.

## Dall'app, senza browser

Se sul computer o sul telefono hai Palinsestra, apri **TV e altri dispositivi…** (dal menù, o **Impostazioni › Altri
dispositivi**). L'app cerca da sola le TV e gli Android con Palinsestra aperto: scegline uno e scrivi il codice che mostra. Da lì
gestisci liste, gruppi e ordine come nella pagina, anche di più TV. Se il router cambia indirizzo alla TV, l'app la ritrova.

Non compare? Le TV con una versione precedente alla 0.4.0 non rispondono alla ricerca, e così quelle su un'altra rete. Puoi
anche scrivere l'indirizzo a mano. Su Mac, alla prima ricerca, consenti l'accesso alla rete locale.

### Tenere uguali le playlist

Sotto ogni dispositivo collegato c'è **Tieni uguali le playlist**. Accendilo e le playlist di qui e della TV si uniscono, senza
doppioni; poi ogni modifica a playlist, gruppi, ordine e numeri arriva dall'altra parte in pochi secondi, in tutt'e due i sensi.

- Funziona mentre l'app e la TV sono aperte. Se la TV è spenta, le modifiche arrivano alla prossima occasione.
- La stessa cosa cambiata da tutt'e due le parti? Vale quella fatta nell'app.
- Una playlist tolta non sparisce da sola dall'altra parte: l'app chiede **Togli anche lì**, **Rimettila** o **Lascia così**.
- Restano fuori i file, le playlist derivate, i server Palinsestra e i preferiti.

### Dal server, sempre acceso

Hai [Palinsestra Server](usare-server.md)? Associa lì i dispositivi: le modifiche arrivano anche a una TV che era spenta, senza
tenere aperta l'app. Vedi [Tenere uguali le TV](usare-server.md#-tenere-uguali-le-tv-e-gli-altri-dispositivi). Si possono usare
insieme app e server sullo stesso dispositivo.

## Che cosa si può fare

- **Aggiungere** una lista M3U o Xtream Codes. Se incolli un link Xtream (`…/get.php?username=…`) i campi si riempiono da
  soli. La lista viene controllata prima di salvarla, e la pagina ti dice quanti canali ha.
- **Scegliere che cosa entra**: appena aggiunta la lista spunti gruppi e singoli canali, poi **Importa**. Finché non lo fai, non entra
  nulla. La scelta si riapre quando vuoi con **Scegli che cosa importare**.
- **Modificare, spegnere, spostare, togliere** le liste. Spenta vuol dire che resta lì ma non si vede.
- **Scegliere i gruppi**: tocca una lista e usa gli interruttori. Con un listone fai prima così: **Nascondi tutti**, cerca
  «italia», **Mostra i trovati**.
- **Scegliere più voci insieme**: **Scegli più voci** mette una casella accanto a ogni lista o gruppo. Le liste si accendono, si
  spengono o si tolgono, i gruppi si mostrano o si nascondono. Sulla TV LG: **Scegli più playlist** e **Scegli più gruppi**.
- **Cambiare l'ordine** di liste, gruppi e canali: trascina **⠿**, oppure toccalo per *In cima*, *Su*, *Giù*, *In fondo*. Hai
  sbagliato? **Annulla**.
- **Usare una VPN**: con il pulsante **VPN** aggiungi il file `.ovpn` o `.conf` del tuo servizio, poi scegli che cosa ci passa: una
  lista intera (**Passa da**), oppure un gruppo o un canale (tocca **⠿**). Vedi [VPN](usare-app.md#️-vpn).
- **Dare un numero a un canale, o nasconderlo**: apri il gruppo, tocca **⠿** e **Numero…**, o usa l'interruttore.
- **Altre impostazioni** di ogni lista: ogni quanto si aggiorna, se mostrare da soli i gruppi nuovi, la guida TV, lo User-Agent,
  utente e password, e le [regole](playlist.md) che nascondono, rinominano o spostano da sole.
- **Accendere il risparmio dati** della TV o del telefono, in fondo alla pagina con tutte le liste, per le linee lente o a consumo. Sulla
  pagina del server non c'è: lì lo sceglie ogni TV.
- **Controllo parentale** della TV LG: PIN, gruppi e canali bloccati ([come funziona](tv-lg.md#-controllo-parentale-sulla-tv)). Se è acceso,
  per cambiare qualcosa serve il PIN.
- **Tornare a com'era**: **Cronologia**, dentro una lista, mostra ogni modifica con data e dispositivo. Guardi che cosa è
  cambiato, dai un nome alle versioni importanti e ripristini. **Cronologia dell'ordine** è nella pagina con tutte le liste.
  Sull'app e sul server contiene anche l'ordine di gruppi e canali; sulla TV LG quello sta nella cronologia di ogni lista.

Le scelte restano anche quando la lista si aggiorna. La lista originale non viene mai toccata.

## Numeri della TV (LCN)

In ogni lista, **Ordine e numeri dei canali** mette i canali come sul televisore: Rai 1 sull'1, Canale 5 sul 5. La scelta è
uguale dappertutto (computer, telefono, Android TV, TV LG, pagina web, server), in due passi: prima il **Paese**, poi
**Nazionale** oppure una **regione**. La regione aggiunge i suoi canali a quelli nazionali.

| Paese | Nazionale | Regioni | Fonte |
|---|---|---|---|
| Italia | sì | 19 aree, con le emittenti locali | elenchi del ministero (MIMIT), nazionali e regionali |
| Francia | sì, con le emittenti locali della metropoli | 11 territori d'oltremare, ognuno con la sua numerazione | Arcom |
| Hong Kong | sì | non esistono | OFCA, dati aperti |
| Stati Uniti | non esiste | 54 stati e territori: i canali virtuali delle stazioni, coi loro nominativi (WABC-TV). Per stato e non per città: i dati pubblici dicono il comune della licenza, non la zona servita | FCC, dati pubblici |

Dove le regioni non esistono, l'app lo dice invece di mostrare una scelta vuota. Lo stesso per i paesi cercati e senza una
numerazione da usare, ognuno col suo motivo:

- **non esiste, o il gestore pubblica i canali senza numeri**: Svizzera (digitale terrestre spento nel 2019), Grecia,
  Polonia, Romania, Lettonia, Sudafrica; Spagna e Germania (nessun elenco trovato);
- **numeri diversi da città a città, senza un elenco ufficiale unico**: Canada, Brasile, Giappone;
- **esiste ma l'elenco ufficiale non si è trovato o non si riesce a leggere**: Portogallo, Finlandia, Russia, Ucraina,
  Repubblica Ceca, Messico, Argentina, Malesia;
- **esiste, ma chi lo pubblica non permette di ripubblicarlo senza consenso**: Regno Unito, Irlanda, Australia, Nuova
  Zelanda, Ungheria; per Austria e Svezia non è scritto se si può. Qui puoi dare tu i numeri ai canali.

Gli altri paesi non sono ancora stati cercati.

Alcune regioni italiane sono unite come negli elenchi del ministero (per esempio Puglia e Basilicata). In più aree lo stesso
numero cambia da una provincia all'altra: in quel caso i canali con lo stesso numero stanno vicini.

### «Tutti»: una playlist intera in ordine di numero

Ogni playlist ha in cima ai suoi gruppi la voce **Tutti**: i suoi canali in un elenco solo, dall'1 in su, come sul televisore.

- **Un canale c'è una volta sola**, anche se la playlist lo mette in più gruppi: le versioni (SD, HD, riserva) stanno sotto.
- **I canali senza numero sono in fondo**, nell'ordine della playlist. I gruppi e i canali nascosti restano nascosti.
- **Non hai scelto il Paese?** Valgono i numeri scritti nella playlist e quelli dati da te; se non ce ne sono, resta l'ordine
  della playlist. Un avviso ti ricorda dove scegliere Paese e regione.

| Dove | Con più playlist | Con una sola |
|---|---|---|
| Computer, telefono, Android TV | **Tutti**, sotto il nome di ogni playlist | **Tutti i canali** |
| TV LG, anche col server | **Tutti · nome della playlist**, sotto «Tutti i canali» | **Tutti i canali** |

Un gruppo della playlist che si chiama già «Tutti» resta com'è, tra gli altri gruppi: nell'app la voce nuova si riconosce
dall'icona con l'elenco numerato. Per l'elenco com'è scritto nella playlist, sul computer e sul telefono premi il suo nome.

### Canali senza numero LCN

Non tutti i canali hanno un numero: alcuni trasmettono solo sul web o sul satellite, altri hanno nella playlist un nome che
non si riconosce. Non spariscono e non prendono il numero di un canale dal nome simile: restano **in fondo**, dopo quelli
numerati, con l'etichetta **Senza numero LCN**. Così «Sportitalia Plus» non finisce sul 60 di Sportitalia, e il «Boing»
spagnolo non prende il 40 di quello italiano. Se un canale ha un numero ma non è stato riconosciuto, aprilo e scegli
**Numero…**: il numero scelto a mano vince sempre.

Fonti, date e condizioni d'uso: [`data/lcn/`](../../data/lcn/README.md).

## 📋 Che cosa c'è su ogni dispositivo

Senza telefono né computer si fa tutto dal posto in cui guardi la TV:

- **TV LG**: **Gestisci**, in cima ai gruppi;
- **Android TV e Fire TV**: **Gestisci**, in cima ai gruppi (o dal menù rapido);
- **smartphone, tablet e computer**: **Gestore playlist › Numeri LCN, canali e impostazioni**, in fondo all'elenco (sul computer
  anche dal menù **File**)

| Impostazione di una playlist | Computer | Smartphone | Android TV | TV LG | Pagina nel browser |
|---|---|---|---|---|---|
| Aggiungere M3U e Xtream Codes | ✅ | ✅ | ✅ | ✅ | ✅ |
| Nome, accesa o spenta, posto, togliere | ✅ | ✅ | ✅ | ✅ | ✅ |
| Link, utente, password | ✅ | ✅ | ✅ | ✅ | ✅ |
| Aggiungere un file | ✅ | ✅ | ✅ ¹ | ❌ ² | ❌ ² |
| Scegliere gruppi e canali prima di importare | ✅ | ✅ | ✅ | ✅ | ✅ |
| Numeri LCN per Paese e regione | ✅ | ✅ | ✅ | ✅ | ✅ |
| Numero scelto da te per un canale | ✅ | ✅ | ✅ | ✅ | ✅ |
| Mostrare, nascondere e ordinare i gruppi | ✅ | ✅ | ✅ | ✅ | ✅ |
| Nascondere e ordinare i singoli canali | ✅ | ✅ | ✅ | ✅ | ✅ |
| Regole automatiche | ✅ | ✅ | ✅ | ✅ | ✅ |
| Mostrare da soli i gruppi nuovi | ✅ | ✅ | ✅ | ✅ | ✅ |
| Guida TV: aggiungerla e toglierla | ✅ | ✅ | ✅ | ✅ ³ | ✅ |
| Ogni quanto si aggiorna, e subito | ✅ | ✅ | ✅ | ✅ | ✅ |
| Intervallo adattivo | ✅ | ✅ | ✅ | ❌ ⁴ | ✅ ⁴ |
| User-Agent | ✅ | ✅ | ✅ | ✅ | ✅ |
| VPN per playlist, gruppo o canale | ✅ | ✅ ⁵ | ✅ | ✅ | ✅ |
| Cronologia e ripristino | ✅ | ✅ | ✅ | ✅ | ✅ |
| [Esportare su file](playlist.md#esportare) | ✅ | ✅ | ✅ ⁸ | ❌ ⁸ | ✅ |
| Accendere la sincronia | ✅ | ✅ | ✅ | ❌ ⁶ | ❌ ⁶ |
| Playlist derivate, confronto, pulizia dei doppioni, editor | ✅ | ✅ | ✅ ¹ | ❌ ⁷ | ❌ ⁷ |

1. Da **Gestisci › File, guide e altre opzioni delle playlist**. Sono finestre pensate per dito e mouse: col telecomando sono
   più scomode, e su certe TV il sistema non ha nulla con cui scegliere un file.
2. LG [non lascia leggere le chiavette alle app](https://forum.webostv.developer.lge.com/t/service-to-see-usb-storage/2820), e la
   pagina accetta solo indirizzi: metti il file su un indirizzo web.
3. Sulla TV LG la guida che aggiungi vale per quella lista, al posto delle sue. Nell'app le guide valgono per tutte le playlist.
4. Sulla TV LG non serve: rilegge le liste a ogni avvio. La pagina lo mostra quando gestisce l'app.
5. Su iPhone e iPad la VPN non c'è.
6. La sincronia la guida l'app o il server: si accende da lì, per ogni dispositivo.
7. Sono strumenti per preparare le liste: li ha l'app, e l'amministrazione del server ha i doppioni e le playlist derivate
   ([come](usare-server.md)). I doppioni la TV LG li unisce già da sola.
8. Le app per le TV LG non possono scrivere file, e molte TV Android non hanno con che cosa scegliere dove salvare: apri la
   pagina da un telefono o da un computer, e il file si scarica lì.

**Proxy** e tempo massimo di attesa non sono di una playlist ma di tutta l'app (**Impostazioni**); sulla TV LG non ci sono, si usa
la VPN. Numero massimo di collegamenti e icona di una playlist non esistono da nessuna parte. Se la TV usa **Palinsestra Server**,
le playlist si gestiscono sulla pagina del server.

Non viaggiano con la sincronia, quindi restano su ogni dispositivo: intervallo, User-Agent, regole, numeri scelti da te e
singoli canali nascosti.

## Sicurezza

- Risponde solo a dispositivi della rete di casa, e solo con il codice. Dopo cinque errori il codice non vale più.
- Password e indirizzi completi salvati **non si possono rileggere** dalla pagina, solo sostituire. Li riceve solo
  un'app Palinsestra collegata col codice, perché le servono per tenere uguali le playlist.
- File, chiavi e password delle VPN si possono solo aggiungere, mai rileggere, e non entrano nella sincronia delle playlist.
- Il collegamento **non è cifrato**: usalo in una rete di cui ti fidi, non in quella di un albergo.
- Per togliere l'accesso a tutti: **Scollega tutti**, sulla TV o nelle Impostazioni. Dal telefono: **Scollega questo dispositivo**.

## Se qualcosa non va

- **La pagina non si apre.** Palinsestra è aperta? Telefono e TV sono sulla stessa rete (non quella «ospiti»)? L'indirizzo può
  cambiare se il router ne dà uno nuovo: lo trovi nella stessa schermata del codice.
- **«Palinsestra non risponde».** La pagina riprova da sola: se la TV era spenta, aspetta che l'app sia di nuovo aperta.
- **Un canale non prende il numero.** Il nome nella lista è troppo diverso: spostalo a mano.
