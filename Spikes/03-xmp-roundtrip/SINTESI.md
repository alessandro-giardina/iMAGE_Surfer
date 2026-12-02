# Cancello n°3 — Sintesi in linguaggio semplice

Questa è una sintesi divulgativa di [`RESULT.md`](RESULT.md), l'esito completo del cancello n°3, con tutte le misure. Qui le spiegazioni sono semplificate; i conteggi esatti, la loro origine e i limiti della misura sono nel documento originale, che resta il riferimento.

## La domanda

iMAGE Surfer scrive i giudizi dell'utente, le stelle e lo scarto, in un piccolo file accanto alla foto: per `foto.jpg` è `foto.jpg.xmp`, il **sidecar**. Altri programmi fotografici possono scrivere lo stesso file. macOS offre un meccanismo per mettersi d'accordo su chi scrive quando, ma è **cooperativo**: vincola solo i programmi che lo usano.

La decisione ADR-013 del PRD promette che l'app non perde mai in silenzio la scrittura di un altro programma, nemmeno di uno che ignora quel meccanismo, perché **dopo aver sostituito il file lo rilegge** e se ne accorgerebbe. Il cancello doveva dire se è vero, e in quali momenti della scrittura.

## Come è stata fatta la prova

Un piccolo programma di prova, da buttare dopo l'uso, fa la parte dell'app su copie di file di prova, mai sulle foto dell'utente. Un secondo programma, lo **scrittore simulato**, fa la parte dell'«altro programma»: generico, non imita nessuno strumento reale. Lavora in due modi, rispettando il meccanismo di sistema oppure ignorandolo, e interviene in quattro momenti della scrittura dell'app:

1. prima che l'app controlli la versione del file;
2. fra il controllo e la sostituzione;
3. fra la sostituzione e la rilettura di verifica;
4. dopo la verifica.

Ogni combinazione è stata ripetuta 20 volte, con due modi di sostituire il file: il **rename** classico, come lo descrive il PRD, e lo **scambio** (`swap`), che il disco dei Mac permette. Tutto in un minuto circa, il 2 dicembre 2026, sul disco interno di un MacBook Pro con macOS 27.2.1.

## L'esito: ADR-013 va corretto

**ADR-013 è emendato.** Il PRD non è stato modificato: il testo corretto è pronto in `RESULT.md`, § *Esito su ADR-013*.

I tre numeri decisivi:

- **Con il rename, momento 2: rilevata in 0 ripetizioni su 20, persa in silenzio in 20 su 20.** Se l'altro programma ignora il meccanismo di sistema e scrive fra il controllo e la sostituzione, la sua scrittura sparisce e nessuno se ne accorge. La rilettura di verifica non serve, perché rilegge ciò che l'app stessa ha appena scritto.
- **Con lo scambio, momento 2: rilevata in 20 ripetizioni su 20.** Lo scambio restituisce il file che c'era prima: se non è quello che l'app aveva controllato, qualcuno è entrato. La scrittura dell'altro programma resta intatta, e la versione precedente si recupera per intero.
- **Con un programma che rispetta il meccanismo e conserva ciò che trova: nessun valore perso e nessun conflitto, in 20 ripetizioni su 20, in ognuno degli 8 casi provati.** L'altro programma aspetta che l'app finisca, poi scrive sopra senza cancellare nulla.

Il resto regge con entrambi i modi di sostituire:

- il nome `foto.jpg.xmp` è giusto anche con `foto.heic` nella stessa cartella;
- lo scarto non tocca le stelle, e un'etichetta scritta da un altro programma torna com'era quando lo scarto si toglie, anche se l'app viene chiusa nel frattempo;
- i 12 campi sconosciuti all'app sopravvivono a 20 riscritture su 20;
- un sidecar rotto viene segnalato e lasciato intatto;
- nel momento 3 la rilettura di verifica funziona: 20 su 20.

## La regola che ne deriva

- **Sostituire per scambio, non con il rename.** È la correzione principale.
- **Controllare la versione solo sui campi del giudizio.** Se un altro programma ha aggiunto altro senza toccare stelle ed etichetta, l'app applica la propria modifica sopra la sua, senza disturbare l'utente con un conflitto.
- **Conservare l'etichetta sostituita dentro il sidecar**, in un campo dell'app, così sopravvive alla chiusura e al cambio di Mac.
- **Dire all'utente quando se ne accorge.** Ciò che un altro programma scrive *dopo* che l'app ha finito non si vede al momento: si scopre al controllo successivo, e va presentato così. La promessa resta «conflitto visibile e recuperabile», mai «atomico».

## Avvertenze

- **Nessuno strumento reale è stato usato.** Se Bridge, Lightroom, darktable e digiKam leggano `foto.jpg.xmp` e l'etichetta `Reject` non è misurato; gli strumenti che cercano `foto.xmp` possono non vedere i giudizi.
- **Solo il disco interno del Mac.** Lo scambio è stato misurato lì. Su chiavette, dischi di rete o cartelle sincronizzate può non esistere: lì la protezione nel momento 2 non è garantita, e va dichiarato.
- **Momenti forzati.** L'altro programma interviene in quattro punti precisi; una scrittura che capita a metà di un'operazione del sistema non è provata.
- **Due frasi del PRD vanno allineate**: § *Nuove Direzioni Scoperte* e NFR-I9 parlano ancora di prove con strumenti reali, che questo cancello non ha fatto.
