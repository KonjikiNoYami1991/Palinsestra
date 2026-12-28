<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📱 Gestire le playlist da telefono o computer

[← Tutte le guide](README.md)

Scrivere indirizzi col telecomando è una pena. Con l'app per le **TV LG** e con quella per **Android** (telefoni, tablet, TV)
puoi usare il browser di un altro dispositivo collegato alla **stessa rete di casa**. Non serve installare niente.

## Collegarsi

1. Su Palinsestra apri la gestione:
   - **TV LG**: ultimo gruppo dell'elenco, **Liste e impostazioni**, poi **Gestisci dal telefono o dal computer**;
   - **Android**: **Impostazioni › Altri dispositivi**, poi **Collega un dispositivo**.
2. Sul telefono o sul computer apri nel browser l'indirizzo mostrato, per esempio `http://192.168.1.50:8755`.
3. Scrivi il codice di sei cifre. **Serve solo la prima volta**: poi basta riaprire la pagina (mettila tra i preferiti).

La pagina risponde solo mentre Palinsestra è aperta. Le modifiche si vedono subito, anche mentre guardi un canale.

## Dall'app, senza browser

Se sul computer o sul telefono hai Palinsestra, apri **TV e altri dispositivi…** (dal menù, o **Impostazioni › Altri
dispositivi**). L'app cerca da sola le TV e gli Android con Palinsestra aperto: scegline uno e scrivi il codice che mostra. Da lì
gestisci liste, gruppi e ordine come nella pagina, anche di più TV. Se il router cambia indirizzo alla TV, l'app la ritrova.

Non compare? Le TV con una versione precedente alla 0.4.0 non rispondono alla ricerca, e così quelle su un'altra rete. Puoi
anche scrivere l'indirizzo a mano. Su Mac, alla prima ricerca, consenti l'accesso alla rete locale.

## Che cosa si può fare

- **Aggiungere** una lista M3U o Xtream Codes. Se incolli un link Xtream (`…/get.php?username=…`) i campi si riempiono da
  soli. La lista viene controllata prima di salvarla, e la pagina ti dice quanti canali ha.
- **Modificare, spegnere, spostare, togliere** le liste. Spenta vuol dire che resta lì ma non si vede.
- **Scegliere i gruppi**: tocca una lista e usa gli interruttori. Con un listone fai prima così: **Nascondi tutti**, cerca
  «italia», **Mostra i trovati**.
- **Cambiare l'ordine** di liste, gruppi e canali: trascina **⠿**, oppure toccalo per *In cima*, *Su*, *Giù*, *In fondo*. Hai
  sbagliato? **Annulla**.

Le scelte restano anche quando la lista si aggiorna. La lista originale non viene mai toccata.

## Numeri della TV (LCN)

In ogni lista, **Ordine e numeri dei canali** mette i canali come sul televisore: Rai 1 sull'1, Canale 5 sul 5. Chi non ha un
numero va in fondo, nell'ordine della lista. Puoi spostarli anche dopo.

| Paese | Scelte |
|---|---|
| Italia | nazionale, oppure 19 aree: con la regione arrivano anche le emittenti locali |
| Regno Unito | Freeview, con le differenze di Scozia, Galles e Irlanda del Nord |
| Francia | TNT, canali nazionali |
| Irlanda | Saorview |

Alcune regioni italiane sono unite come negli elenchi del ministero (per esempio Puglia e Basilicata). In più aree lo stesso
numero cambia da una provincia all'altra: in quel caso i canali con lo stesso numero stanno vicini.

Gli altri paesi non ci sono ancora: si aggiungono solo con numeri verificabili. In Spagna, per esempio, non risulta una
numerazione nazionale ufficiale. Fonti e date: [`data/lcn/`](../../data/lcn/README.md).

## Sicurezza

- Risponde solo a dispositivi della rete di casa, e solo con il codice. Dopo cinque errori il codice non vale più.
- Password e indirizzi completi salvati **non si possono rileggere** dalla pagina, solo sostituire.
- Il collegamento **non è cifrato**: usalo in una rete di cui ti fidi, non in quella di un albergo.
- Per togliere l'accesso a tutti: **Scollega tutti**, sulla TV o nelle Impostazioni. Dal telefono: **Scollega questo dispositivo**.

## Se qualcosa non va

- **La pagina non si apre.** Palinsestra è aperta? Telefono e TV sono sulla stessa rete (non quella «ospiti»)? L'indirizzo può
  cambiare se il router ne dà uno nuovo: lo trovi nella stessa schermata del codice.
- **«Palinsestra non risponde».** La pagina riprova da sola: se la TV era spenta, aspetta che l'app sia di nuovo aperta.
- **Un canale non prende il numero.** Il nome nella lista è troppo diverso: spostalo a mano.
