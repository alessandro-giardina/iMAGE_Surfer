# Cancello n°2 — Sintesi in linguaggio semplice

Questa è una sintesi divulgativa di tre documenti tecnici:

- [`RESULT.md`](RESULT.md), l'esito completo del cancello n°2, con tutte le misure;
- [Identità dei file dalle primitive di sistema, per classe di volume](../../docs/wiki/decisions/file-identity-primitives.md), la pagina Wiki con la regola su come l'app riconosce un file;
- [Osservazione della cartella per classe di volume](../../docs/wiki/decisions/volume-class-observation.md), la pagina Wiki con la regola su come l'app si accorge dei cambiamenti.

Qui le spiegazioni sono semplificate e molti dettagli sono omessi. I conteggi esatti, la loro origine e i limiti della misura sono nei documenti originali, che restano il riferimento.

## A cosa serviva il test

iMAGE Surfer mostra le foto di una cartella e ricorda i giudizi dell'utente: stelle, marcature, scarti. Per farlo deve rispondere a due domande.

**1. «È ancora la stessa foto?»** Se l'utente rinomina una foto o la sposta, l'app deve riconoscerla e non perdere il giudizio. macOS offre diversi «numeri di riconoscimento» per i file, e ciascuno si comporta in modo diverso:

- l'**identificatore di risorsa**;
- l'**identificatore di file**, il numero con cui il disco conosce il file;
- l'**identificatore di documento**, che esiste solo se l'app mette prima un piccolo contrassegno sul file;
- l'**identificatore di volume**, che dice su quale disco sta il file;
- il **bookmark**, un segnalibro che ritrova il percorso del file.

**2. «È cambiato qualcosa nella cartella?»** Quando un'altra app modifica, aggiunge o toglie una foto, la vista deve aggiornarsi. macOS può avvisare l'app con delle **notifiche**. Se le notifiche non bastano, l'app può ricontrollare la cartella a intervalli regolari, oppure lasciare che sia l'utente a chiedere l'aggiornamento.

Il PRD, nelle decisioni di progetto ADR-011 e ADR-012, faceva delle ipotesi su entrambe le domande, ma diceva chiaramente che andavano verificate. Soprattutto, non sapeva se le risposte fossero le stesse su ogni tipo di disco.

La promessa poteva avere uno di due esiti:

- **confermata**: regge così com'è scritta;
- **emendata**: va riscritta con delle correzioni.

**Entrambe sono risultate emendate.** Il PRD non è stato modificato. I testi corretti da sostituire sono pronti in `RESULT.md`, nelle sezioni *Esito su ADR-011* ed *Esito su ADR-012*, sotto *Testo di sostituzione*.

## Come è stata fatta la prova

È stato costruito un piccolo programma di prova, da buttare dopo l'uso, e lo si è fatto lavorare su **cinque tipi di disco veri**, mai sulle foto dell'utente:

- una cartella sul **disco interno** del Mac;
- una **chiavetta USB** divisa in due parti: una con il formato dei Mac (APFS) e una con il formato più diffuso su schede e dischi portatili (ExFAT);
- una cartella di **Google Drive**, dove le foto possono stare nel cloud senza essere scaricate sul Mac;
- una **cartella di rete** (SMB), simulata sullo stesso Mac.

Su ciascuno il programma ha ripetuto 5 volte le prove automatiche. Sono state ripetute 3 volte le prove fatte a mano (la chiavetta estratta senza espellerla, la rinomina dal sito di Google Drive), le richieste della cronologia più vecchia o assente e le prove sulle foto non scaricate, salvo la variante con il download disattivato, fatta una volta; la cancellazione di una parte della chiavetta è stata fatta una volta sola. Il programma ha:

- rinominato e spostato file, poi controllato quali numeri di riconoscimento restavano uguali;
- scollegato e ricollegato il disco: con il comando di sistema, ed estraendo a mano la chiavetta senza espellerla;
- riprodotto i dieci casi della «matrice dei casi» del PRD, cioè le situazioni in cui un giudizio deve sopravvivere oppure no: una foto rinominata da un'altra app, spostata senza il suo sidecar, salvata di nuovo da un editor, e così via;
- modificato file dall'app stessa, da un'altra app e da «un altro computer», e controllato se arrivava la notifica;
- provato a farsi raccontare dal sistema le modifiche avvenute mentre l'app era chiusa, anche dopo aver cancellato la parte di chiavetta;
- misurato se guardare una foto di Google Drive o della rete la scarica senza che l'utente lo chieda.

Tutte le misure sono state fatte su un MacBook Pro M1 Pro con macOS 27.2.1, il 1° dicembre 2026.

## I risultati

### 1. Riconoscere una foto: servono due numeri, non uno (da correggere)

- **Rinomina e spostamento nella stessa cartella o nello stesso disco:** quasi tutti i numeri reggono, in 5 prove su 5.
- **Scollegare e ricollegare il disco:** l'identificatore di risorsa cambia ogni volta. Va bene solo finché il disco resta collegato, e non può essere il numero che l'app ricorda.
- **Spostare la foto su un altro disco:** nessun numero sopravvive, mai. È il limite che il PRD già prevedeva.
- **Una foto salvata di nuovo da un editor** (un'altra app che la riscrive al suo posto): l'identificatore di file cambia, quello di documento resta.

La scelta migliore, calcolata con una regola fissata prima di misurare, è usare **insieme l'identificatore di file e quello di documento**, con l'identificatore di volume per sapere su quale disco stanno.

Prima della misura vera si è corretta la regola su un punto, e lo si dichiara: l'identificatore di volume da solo non può contare come «la stessa foto», perché è uguale per tutti i file dello stesso disco.

**Il costo.** L'identificatore di documento esiste solo se l'app mette un contrassegno sul file. Non tocca il contenuto della foto, ma è comunque una piccola scrittura sul file dell'utente. Se sia accettabile lo deciderà il prodotto, accanto alla regola per cui l'app non apre mai la foto in scrittura.

**Il formato conta.** Sulla parte ExFAT della chiavetta e sulla cartella di rete l'identificatore di documento non esiste. Lì resta solo l'identificatore di file, e su ExFAT macOS stesso non promette che resti uguale nel tempo. Sempre su ExFAT, il segnalibro non ritrova più la foto dopo una semplice rinomina.

### 2. La matrice dei casi cambia (da correggere)

Il PRD pubblica una tabella di dieci casi, ciascuno «supportato», «best-effort» o «non supportato».

- **Sei casi su dieci si confermano**: i cinque supportati, e la foto spostata su un altro disco, che resta non supportata.
- **Due casi migliorano.** Una foto spostata da sola, lasciando indietro il sidecar, e una foto ritrovata in un'altra cartella già vista: l'identificatore di file la riconosce, quindi diventano «supportato» su tutti e cinque i dischi. Il sidecar lasciato indietro però resta lì, da solo.
- **Un caso si divide.** Una foto modificata, senza sidecar, diventa «supportato» sui dischi APFS e su Google Drive, ma resta «non supportato» su ExFAT e sulla rete se la modifica è stata salvata riscrivendo il file. Per questo si aggiungono due righe nuove, una per ciascun modo di salvare.
- **Il sidecar orfano** non si recupera con i numeri di riconoscimento, perché la foto è finita su un altro disco. Resta affidato al riconoscimento della foto dal suo contenuto, che questo cancello non misura.

### 3. Accorgersi dei cambiamenti: ogni tipo di disco ha bisogno del suo metodo (da correggere)

- **Disco interno e chiavetta APFS:** le notifiche funzionano sempre, e l'app può riprendere da dove era rimasta dopo essere stata chiusa. **Supporto completo.**
- **Google Drive:** le notifiche funzionano, anche quando una foto viene rinominata dal sito web di Drive, ma guardare i dettagli di una foto non ancora scaricata la scarica. **Supporto limitato**, finché l'app non legge quei dettagli in un modo che impedisca il download. La misura mostra che quel modo esiste.
- **Cartella di rete:** le modifiche fatte «da un altro computer» non producono nessuna notifica, in 5 prove su 5, e il sistema non conserva la storia delle modifiche. Servono notifiche **più un controllo periodico** della cartella, ogni 30 secondi. **Supporto limitato.**
- **Chiavetta ExFAT:** il registro delle modifiche di macOS ricomincia da capo ogni volta che la chiavetta viene ricollegata, e la prima lettura di una cartella di 1.000 foto ha richiesto quasi 8 secondi. Per la regola fissata prima della misura servirebbe l'**aggiornamento manuale**. **Supporto limitato.**

### 4. Quando la storia delle modifiche si perde, nessuno avvisa (da correggere)

Il PRD voleva che l'app, se la storia delle modifiche non è più affidabile, ricontrollasse tutta la cartella. La prova mostra che il sistema **non lo segnala**: anche dopo aver cancellato una parte della chiavetta, la risposta sembra normale.

L'unico indizio affidabile è un numero di serie del registro delle modifiche. Se l'app lo ricorda e lo confronta, si accorge che il registro è cambiato o che non esiste.

Anche il «disco scollegato» si vede in modi diversi:

- per la chiavetta lo si vede guardando la cartella che la contiene;
- per la rete arriva un avviso che chiede di ricontrollare tutto;
- per Google Drive non arriva niente: bisogna chiedere al servizio se è attivo.

## Che cosa cambia

Le pagine Wiki trasformano le misure in regole per l'app.

**Una foto si riconosce da due numeri.** L'identificatore di file e quello di documento, con il disco su cui stanno. Il segnalibro serve a ritrovare il percorso, non a dire se la foto è la stessa.

**La matrice dei casi dipende dal disco.** L'app la mostrerà all'utente con le differenze fra un disco e l'altro.

**Ogni tipo di disco ha il suo modo di restare aggiornato.** Notifiche dove reggono, controllo periodico sulla rete, aggiornamento manuale su ExFAT. Dove il supporto è limitato, l'app lo dice sulla cartella aperta invece di fingere che tutto funzioni.

**Il registro delle modifiche si riconosce dal suo numero di serie.** Se il numero è cambiato o manca, l'app ricontrolla la cartella intera.

**Guardare non deve scaricare.** Su Google Drive i dettagli di una foto non scaricata si leggono in modo che il sistema non la scarichi, e la foto si mostra come «non scaricata».

## Avvertenze

- **Un solo Mac, un solo servizio, un solo protocollo.** La rete è simulata sullo stesso Mac, il servizio di sincronizzazione è solo Google Drive e il protocollo di rete è solo SMB. iCloud, Dropbox, OneDrive o un vero server di rete potrebbero comportarsi diversamente.
- **Nessuna raffica di modifiche.** Non è stato provato che cosa succede quando migliaia di file cambiano insieme.
- **Google Drive non si «scollega».** Al suo posto si è chiuso e riaperto il programma di Google Drive, e ogni volta è servito chiuderlo a forza.
- **La lentezza di ExFAT poggia su una sola lettura.** I quasi 8 secondi sono la prima delle cinque letture, fatta subito dopo aver creato i 1.000 file; le altre quattro sono state sotto il mezzo secondo. La regola non è stata cambiata dopo la misura: va rifatta la misura, con una lettura di riscaldamento, prima di decidere se ExFAT possa passare al controllo periodico.
- **Su ExFAT l'identificatore di file non è promesso dal sistema.** È rimasto uguale in queste prove, ma macOS non dichiara che lo farà sempre.
- **Due difetti del programma di prova, corretti.** La prima prova di Google Drive si è bloccata su una finestra di conferma, ed è stata rifatta. Una cartella creata subito prima di estrarre la chiavetta è andata persa una volta, perché non ancora scritta: lo si è visto una sola volta, non è una misura, e da allora il programma forza la scrittura prima di chiedere l'estrazione.
- **La chiavetta conta.** La velocità di lettura dipende anche dal supporto usato, qui una chiavetta USB, che con un disco esterno potrebbe cambiare.

## In sintesi

Le due promesse del PRD reggono nell'impianto, ma vanno riscritte.

- **Riconoscere una foto:** si usano l'identificatore di file e quello di documento. Spostare una foto su un altro disco resta un caso non supportato. Su ExFAT e sulla rete il riconoscimento è più debole.
- **Restare aggiornati:** le notifiche bastano sul disco interno e sulla chiavetta APFS. Google Drive, la rete e la chiavetta ExFAT hanno un supporto limitato, ciascuno per un motivo misurato, e l'app lo dirà all'utente.
- **La storia delle modifiche** si controlla con il numero di serie del registro, perché il sistema non avvisa quando si perde.
