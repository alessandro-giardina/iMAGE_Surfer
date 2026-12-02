---
type: decision
title: Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato
description: ADR-013 emendato dal cancello n°3; giudizi in foto.jpg.xmp con lo scarto come xmp:Label = Reject indipendente dalle stelle e l'etichetta di terzi conservata nel sidecar stesso, controllo della versione per campi del giudizio e sostituzione per scambio (renamex_np con RENAME_SWAP), che contro uno scrittore non coordinato copre P1 al controllo, P2 alla sostituzione e P3 alla verifica, mentre P4 è rilevato solo all'accesso successivo
status: reviewed
decision_status: accepted
sources:
    - path: Spikes/03-xmp-roundtrip/RESULT.md
      role: verification
    - path: Spikes/03-xmp-roundtrip/measurements/xmp-roundtrip-20261202T091709Z-0fee7ad9.json
      role: verification
    - path: Spikes/03-xmp-roundtrip/Tests/XMPKitTests/ResultTraceabilityTests.swift
      role: verification
    - path: Spikes/03-xmp-roundtrip/Sources/XMPKit/WriteProtocol.swift
      role: implementation
    - path: Spikes/03-xmp-roundtrip/Sources/XMPKit/Judgment.swift
      role: implementation
    - path: Spikes/03-xmp-roundtrip/Sources/XMPKit/Adr013Rule.swift
      role: implementation
review:
    content_hash: sha256:0ffbe8a15a9c113c4c1a5c369310d35d637aef16402265b6cb584b2c8c805cc2
    evidence_revision: 703b2bb80d226a57fca4550a0921ec5a60a5af95
    evidence_hash: sha256:68292b57b0ea38f68c42d7276f204b346e7dc83addd9f8956d6795327e68a87c
    reviewed_at: "2026-12-02T20:03:54Z"
---
# Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato

Questa pagina registra come iMAGE Surfer scrive i giudizi dell'utente nel sidecar XMP accanto all'immagine, come chiuso dal cancello tecnico n°3. La fonte di ogni conteggio, esito e motivo è `Spikes/03-xmp-roundtrip/RESULT.md`, che li riconduce alla misura versionata `xmp-roundtrip-20261202T091709Z-0fee7ad9`. Ogni esito vale per la configurazione dichiarata in § *Configurazione* di quel documento: il disco interno APFS, lo stesso del repository, su MacBookPro18,3 con macOS 27.2.1 (build 26B131). Le prove di andata e ritorno hanno 5 ripetizioni, la prova dei campi sconosciuti 20 riscritture consecutive, e ciascuna delle 32 celle delle intrusioni 20 ripetizioni, in un'unica esecuzione di 55,2 s con 200 ms di grazia. Nessuno strumento fotografico reale è stato usato: l'altro processo è uno **scrittore simulato** generico, `xmpwriter`, che non imita alcuno strumento.

<!-- archetipo:wiki section=context -->

## Contesto

Le forze che la decisione deve tenere insieme:

- **ADR-013 era l'ultimo ADR provvisorio.** ADR-015 dichiarava provvisori gli ADR-007, 009, 011, 012 e 013 fino all'esito scritto del cancello tecnico corrispondente. Gli altri erano già chiusi dai cancelli n°1, n°2 e n°4; per ADR-013 il cancello è il n°3, il protocollo di scrittura del sidecar.
- **La revisione 1.4 del PRD ha deciso senza misurare.** Ha fissato il nome `foto.jpg.xmp` al posto di `foto.xmp` e lo scarto come `xmp:Label = Reject` al posto di `xmp:Rating = -1`, e ha stabilito che un'etichetta di terzi sostituita dallo scarto venga ripristinata quando lo scarto si toglie. Non ha detto **dove** si conservi quell'etichetta, né ha misurato se i livelli di protezione di ADR-013 rilevino davvero uno scrittore che ignora il coordinamento. La stessa revisione ha sostituito gli strumenti reali del cancello con uno scrittore simulato, coordinato e non coordinato.
- **Il coordinamento di sistema è cooperativo, non impositivo.** `NSFileCoordinator` vincola solo i processi che vi partecipano: uno strumento che lo ignora entra comunque nella finestra fra la lettura dell'app e la sua sostituzione del file. ADR-013 affidava quella finestra alla **verifica dopo la sostituzione**, e la domanda del cancello era se la verifica bastasse, e in quali punti.
- **La scelta tocca il modello di dati persistente e la semantica di fallimento.** Ciò che l'app scrive nei file dell'utente, il sidecar, è leggibile da altri strumenti e sopravvive alla disinstallazione; ciò che accade quando un altro processo scrive lo stesso file decide se un valore può andare perso senza che nessuno lo dica. FR-049 e NFR-A8 promettono che l'app «in nessun caso sovrascrive in silenzio».

Il cancello n°3 ha registrato ADR-013 come **emendato**. La decisione descritta qui **sostituisce** la formulazione di ADR-013 nel PRD 1.4. Il testo di sostituzione, proposto in `RESULT.md` § *Esito su ADR-013*, sotto *Testo di sostituzione proposto*, è stato recepito integralmente in `docs/PRD.md` con la revisione 1.5, insieme ai requisiti che ne dipendono (FR-048, FR-049, FR-052, NFR-A8, NFR-I7, NFR-I9). Le differenze rispetto al PRD 1.4:

- la sostituzione del file avviene **per scambio** (`renamex_np` con `RENAME_SWAP`), non con `rename(2)`;
- il controllo della versione confronta i soli **campi del giudizio**, non l'intero file;
- l'etichetta di terzi si conserva **nel sidecar stesso**, in un campo privato dell'app;
- le scritture di un altro strumento successive a quella dell'app sono rilevate **all'accesso successivo**, e il contratto lo nomina invece di promettere che le rilevi la scrittura.

<!-- archetipo:wiki section=decision -->

## Decisione

### Nome del sidecar

Il sidecar di un'immagine è il **percorso completo dell'immagine più `.xmp`**, costruito per concatenazione: `foto.jpg` ha `foto.jpg.xmp`, `foto.heic` ha `foto.heic.xmp`. Il file immagine non viene mai aperto in scrittura per un giudizio.

- `R01-nome`, 5 ripetizioni su 5: il rating 3 su `foto.jpg` produce `foto.jpg.xmp`, nessun `foto.xmp`, e `foto.jpg` conserva lo SHA-256 del manifest.
- `R02-stessa-radice`, 5 su 5: `foto.jpg` e `foto.heic` nella stessa cartella hanno due sidecar distinti, con digest diversi, e la rilettura restituisce a ciascuna il proprio giudizio, 2 e 4.

### Scarto indipendente dalle stelle

Le stelle stanno in `xmp:Rating`, da 0 a 5; l'app non scrive mai `-1`. La marcatura «da scartare» sta in `xmp:Label` con il valore fisso `Reject`, confrontato **esattamente**: distingue maiuscole e minuscole e non toglie spazi. Marcare o togliere lo scarto non cambia mai il rating.

- `R03-scarto-indipendente`, 5 su 5: su un'immagine con 1 stella lo scarto scrive `xmp:Label = Reject` e lascia `xmp:Rating = 1`; tolto lo scarto, l'etichetta è assente e il rating è ancora 1.
- `R05-lettura-esterna`, 5 su 5: su sidecar non scritti dal banco, `Reject` come attributo e come elemento vale «da scartare»; `reject`, ` Reject` con uno spazio iniziale, `Rifiuta`, il valore vuoto e l'etichetta assente no.

### Etichetta di terzi conservata nel sidecar

`xmp:Label` contiene un solo valore. Marcare lo scarto su un sidecar che porta già un'etichetta di un altro strumento ne sposta il valore in un campo privato dell'app, `imgsurfer:LabelBeforeReject`, **nel sidecar stesso**; togliere lo scarto la ripristina e rimuove il campo privato. Le regole complete, in `Judgment.swift`:

- se `xmp:Label` è già `Reject`, marcare lo scarto non cambia nulla;
- se `xmp:Label` è assente, marcare lo scarto rimuove un `LabelBeforeReject` residuo, perché prima dello scarto non c'era alcuna etichetta da ripristinare. È una scelta dell'implementazione del banco, non scritta nel piano, che impedisce di ripristinare in seguito un valore estraneo a quello scarto;
- se, al momento di togliere lo scarto, `xmp:Label` non è più `Reject` perché un altro strumento l'ha cambiata, l'etichetta resta com'è e si rimuove solo il campo privato residuo.

`R04-etichetta-di-terzi`, 5 su 5, con due processi figli distinti: su `rosso.jpg.xmp`, con `xmp:Label = Red`, il primo processo marca lo scarto e termina, lasciando `Reject` e `LabelBeforeReject = Red`; il secondo, con un pid diverso, toglie lo scarto e lascia `Red`, il campo privato assente e il rating 2. L'etichetta sopravvive alla fine del processo perché sta nel sidecar.

### Scrittura conservativa

L'app tocca **solo** `xmp:Rating`, `xmp:Label` e il proprio campo privato, ciascuno nella forma in cui lo trova, attributo o elemento. Non aggiorna `xmp:MetadataDate`, `xmp:CreatorTool` né altri campi.

- `R06-campi-sconosciuti`: i 12 campi sconosciuti di `ignoti.jpg.xmp` sopravvivono invariati, nella forma canonica, in 20 riscritture su 20 ciascuno, comprese le strutture, i commenti, le istruzioni `xpacket`, il riempimento e l'assenza della dichiarazione XML.
- `R07-malformato`, 5 su 5: un sidecar malformato non viene mai riscritto. La scrittura si ferma alla lettura iniziale, prima del coordinamento, con l'esito `malformato` e il motivo del parser; il file resta byte per byte identico e nella cartella non resta alcun residuo.

### Protocollo di scrittura

Dentro un solo accesso coordinato (`NSFileCoordinator`, `.forReplacing`) la scrittura esegue, nell'ordine:

1. **controllo della versione osservata, per campi del giudizio.** Se il sidecar è cambiato rispetto alla versione letta quando l'utente ha deciso il giudizio, si confrontano solo `xmp:Rating`, `xmp:Label` e `imgsurfer:LabelBeforeReject`. Se sono uguali, la modifica si **ribasa** sulla versione osservata, senza conflitto; se differiscono, l'esito è `conflitto-al-controllo` e non si scrive nulla;
2. **conservazione temporanea della versione precedente**, con `fsync`, fuori dalla cartella delle immagini;
3. **sostituzione per scambio**: il temporaneo e il sidecar si scambiano con `renamex_np(…, RENAME_SWAP)`, e il file uscito dallo scambio si confronta con la versione osservata al controllo. Se differisce, qualcuno ha scritto fra il controllo e la sostituzione: l'esito è `interferenza-alla-sostituzione` e la versione dell'intruso si conserva intatta;
4. **verifica dopo la sostituzione**: il sidecar riletto deve avere il digest scritto, altrimenti l'esito è `interferenza-alla-verifica`.

Fuori dalla scrittura resta un quinto livello, il **controllo della versione all'accesso successivo**, che rileva ciò che un altro strumento scrive dopo che la scrittura dell'app si è conclusa. La copia della versione precedente si elimina solo dopo un esito pulito, `scritto` o `ribasato`; con ogni altro esito resta, e il conflitto è sempre dichiarato, mai risolto in silenzio.

### Scrittore non coordinato, punto per punto

La tabella riassume § *Scrittore non coordinato* di `RESULT.md`. I valori sono per cella di 20 ripetizioni e valgono per entrambi i contenuti dell'intruso, `conserva` e `cieco`, salvo dove indicato. La strategia adottata è `swap`; `rename` è il protocollo come lo scriveva ADR-013.

| Punto | Strategia | Rilevate | Non rilevate | Perdite silenziose | Versione precedente recuperata integralmente | Rilevate all'accesso successivo |
|---|---|---|---|---|---|---|
| `P1-prima-del-controllo` | `swap` | 20, al controllo | 0 | 0 | 0, la copia non esiste ancora | 0 |
| `P1-prima-del-controllo` | `rename` | 20, al controllo | 0 | 0 | 0, la copia non esiste ancora | 0 |
| `P2-fra-controllo-e-sostituzione` | `swap` | 20, alla sostituzione | 0 | 0 | 20 | 0 |
| `P2-fra-controllo-e-sostituzione` | `rename` | **0** | **20** | **20** | 0 | 0 |
| `P3-fra-sostituzione-e-verifica` | `swap` | 20, alla verifica | 0 | 0 | 20 | 0 |
| `P3-fra-sostituzione-e-verifica` | `rename` | 20, alla verifica | 0 | 0 | 20 | 0 |
| `P4-dopo-la-verifica` | `swap` | 0 | 20 | 0 con `conserva`, 20 con `cieco` | 0 | 20 |
| `P4-dopo-la-verifica` | `rename` | 0 | 20 | 0 con `conserva`, 20 con `cieco` | 0 | 20 |

Con `swap`, quindi, la scrittura stessa rileva l'intruso non coordinato a P1, P2 e P3 in 20 ripetizioni su 20, senza perdite silenziose. A P4 la scrittura è già conclusa `scritto`, e nessun suo livello può vedere ciò che avviene dopo: lo rileva l'accesso successivo, in 20 ripetizioni su 20 per cella. Con `cieco` il rating dell'app manca dal sidecar finale senza un conflitto dichiarato dalla scrittura, ed è l'accesso successivo a dichiararlo.

### Scrittore coordinato

Da § *Scrittore coordinato* di `RESULT.md`:

- **con un intruso coordinato che conserva** nessun valore va perso e nessun conflitto è dichiarato, in 20 ripetizioni su 20 per ciascuna delle 8 celle `conserva`. A P1 il banco ribasa la propria modifica sulla versione dell'intruso; a P2 e P3 l'intruso attende il rilascio del coordinamento in 20 ripetizioni su 20, poi rilegge il sidecar del banco e vi aggiunge il proprio marchio; a P4 scrive dopo il blocco del banco, sopra il suo risultato;
- **con un intruso coordinato `cieco`**, che scrive un pacchetto fisso senza leggere, a P1 il banco dichiara `conflitto-al-controllo` in 20 ripetizioni su 20, senza scrivere. A P2, P3 e P4 il coordinamento funziona, ma l'intruso sovrascrive poi il sidecar completo dell'app: il rating dell'app manca dal sidecar finale in 20 ripetizioni su 20, ed è rilevato all'accesso successivo in 20 su 20 per ciascuna di quelle 6 celle. Non è un difetto di concorrenza, ma la politica di contenuto dell'altro strumento.

### Contratto verso l'utente

Il contratto è **conflitto visibile e recuperabilità, mai atomicità**:

- una scrittura non coordinata che entra nella finestra di scrittura dell'app è rilevata e dichiarata **dalla scrittura stessa**, su un volume che offre lo scambio, con la versione precedente recuperabile;
- una scrittura di un altro strumento successiva a quella dell'app è rilevata e dichiarata **all'accesso successivo**, non al momento in cui avviene;
- su un volume che non offre `RENAME_SWAP` la sostituzione ricade su `rename(2)`, e la finestra fra controllo e sostituzione resta **scoperta** contro gli scrittori non coordinati: l'app lo dichiara per quel volume invece di promettere la stessa protezione. È il contratto ridotto per quei volumi, finché una misura non dica altro.

<!-- archetipo:wiki section=alternatives -->

## Alternative valutate

- **(a) Etichetta precedente in `DurableState`.** Reggerebbe la fine del processo, ma non la disinstallazione né il cambio di Mac, e il banco avrebbe dovuto simulare un archivio che non prova. È scartata: la conservazione nel sidecar stesso regge fra due processi distinti, `R04` in 5 ripetizioni su 5, e mantiene la cartella autosufficiente, che è il differenziatore del PRD.
- **(b) Nessuna conservazione: togliere lo scarto rimuove l'etichetta.** Contraddice ADR-013, che promette il ripristino, e il criterio del cancello sull'etichetta di terzi. È scartata. Resta tuttavia il comportamento effettivo quando un altro strumento riscrive il sidecar senza conservare i campi sconosciuti (vedi *Conseguenze*).
- **(c) Controllo della versione sull'intero file**, con un conflitto a ogni differenza. È la lettura più letterale di ADR-013, ma dichiara conflitti verso scrittori cooperanti che hanno toccato solo i propri campi. È scartata come regola: a P1 un intruso che conserva cambia il digest ma non i campi del giudizio, e il banco ribasa in 20 ripetizioni su 20 per cella, sia con l'intruso coordinato sia con quello non coordinato. Con il controllo sull'intero file ognuna di quelle ripetizioni sarebbe stata un conflitto, e un intruso coordinato che conserva non avrebbe potuto concludere senza conflitti.
- **(d) Solo `rename`.** È il protocollo come lo scriveva ADR-013, e il cancello lo ha misurato così com'è. È scartata dalla misura: a P2 un intruso non coordinato è rilevato in 0 ripetizioni su 20 e va perso in silenzio in 20 su 20, con entrambi i contenuti, perché `rename(2)` cancella la sua scrittura e la verifica rilegge ciò che l'app stessa ha scritto. Nemmeno l'accesso successivo può accorgersene. Misurata accanto, la sostituzione per scambio rileva lo stesso intruso alla sostituzione in 20 ripetizioni su 20 e ne conserva intatta la versione.

Le alternative di nome e di rappresentazione dello scarto, `foto.xmp` e `xmp:Rating = -1`, erano già scartate dalla revisione 1.4 e il cancello non le riapre: `foto.xmp` fa collidere immagini con la stessa radice e formati diversi, `-1` fonde due giudizi indipendenti in un solo campo e marcare lo scarto cancellerebbe le stelle.

<!-- archetipo:wiki section=consequences -->

## Conseguenze

**Vantaggi.**

- Il pacchetto `Sidecar` della Tappa 2 eredita un protocollo misurato invece di un'ipotesi: i cinque livelli di protezione, l'elenco dei punti della finestra coperti dalla scrittura e da ciascun livello, e il contratto verso l'utente.
- Contro uno scrittore non coordinato, con `swap` nessuna scrittura nella finestra va persa in silenzio: P1, P2 e P3 sono rilevati in 20 ripetizioni su 20, e a P2 e P3 la versione precedente è recuperata integralmente in 20 su 20.
- Uno scrittore coordinato che conserva i campi altrui convive con l'app senza conflitti e senza perdite, in tutte le 8 celle `conserva`, grazie al controllo per campi del giudizio.
- La cartella resta autosufficiente: nome, scarto ed etichetta precedente stanno tutti nel sidecar.

**Svantaggi.**

- **La protezione completa dipende da APFS.** `RENAME_SWAP` è stato misurato solo sul disco interno APFS. Su ExFAT, SMB o cartelle sincronizzate può non essere disponibile; lì vale il contratto ridotto, con la finestra P2 scoperta, e la classe del volume deve dirlo all'utente.
- **Il campo privato è esposto agli strumenti che non conservano i campi sconosciuti.** Uno strumento che riscrive il sidecar senza conservarli cancella `imgsurfer:LabelBeforeReject`, e togliere lo scarto rimuove allora l'etichetta invece di ripristinarla. Il banco ha misurato la sopravvivenza del campo solo verso il proprio scrittore e verso lo scrittore simulato `conserva`.
- **P4 è rilevato solo all'accesso successivo.** Ciò che un altro strumento scrive dopo la scrittura dell'app, a P4 o da coordinato `cieco` dopo il rilascio, non è visibile al momento: il rating dell'app può mancare dal sidecar finché un nuovo controllo della versione non lo dichiara.
- **Gli strumenti che cercano il sidecar come `foto.xmp`** possono non vedere i giudizi: il rischio di interoperabilità del PRD resta aperto.

**Implicazioni operative per il pacchetto `Sidecar`.**

- **Il controllo all'accesso successivo è parte del protocollo**, non un'aggiunta: va eseguito a ogni accesso che legge il giudizio. Quando eseguirlo, all'apertura della cartella, alla selezione dell'immagine o su un evento del file system, non è misurato.
- **La strategia di sostituzione va scelta per classe di volume**, con `rename(2)` come ricaduta dichiarata dove `RENAME_SWAP` manca.
- **Lo stato di sincronizzazione e `DurableState`** di ADR-013 non esistono nel banco: il pacchetto deve collegare gli esiti del protocollo, ribasato, conflitto al controllo, interferenza alla sostituzione o alla verifica, rilevato all'accesso successivo, agli stati allineato, scrittura in attesa, scrittura fallita e conflitto esterno.
- **Il namespace del campo privato** usato dal banco, `http://example.com/ns/image-surfer-spike/1.0/`, è un segnaposto: quello del prodotto si decide con il pacchetto.
- **Il motivo di un sidecar malformato** è il testo del parser di `XMLDocument`, in inglese; il testo da mostrare all'utente spetta al pacchetto.
- **Le due frasi del PRD 1.4 che attribuivano al cancello n°3 un round-trip con strumenti reali** — § *Nuove Direzioni Scoperte* e NFR-I9 — sono allineate dalla revisione 1.5 secondo le proposte di `RESULT.md` § *Frasi del PRD da allineare*: l'interoperabilità con Bridge, Lightroom, darktable e digiKam vi è dichiarata **obiettivo non verificato**.

**Limiti di attribuzione.**

- **Forma canonica, non byte.** «Sopravvissuto invariato» confronta la forma canonica di `XMLDocument`, non i byte. L'inventario dei campi sconosciuti toglie dalla forma canonica le sole dichiarazioni dei namespace posseduti dal banco e dallo scrittore simulato: quando uno dei due aggiunge il proprio campo, la sua dichiarazione entra in vista di ogni elemento fratello senza che l'elemento sia cambiato. Una dichiarazione di namespace aggiunta dall'app non conta quindi come modifica di un campo altrui.
- **Punti forzati da ganci.** Gli intrusi entrano nei quattro punti forzati del protocollo, non con una temporizzazione libera; una scrittura in corso durante una chiamata di sistema, a metà di `rename(2)` o di `fsync`, non è provata. Lo scrittore simulato scrive solo con temporaneo più `rename(2)`: la scrittura sul posto non è misurata.
- **Il sidecar parte sempre esistente.** La sostituzione di un sidecar che non esiste ancora, con `RENAME_EXCL`, non è provata contro un intruso.
- **Nessun `NSFilePresenter`.** Il banco usa il coordinatore senza presentatore e non riceve notifiche delle scritture coordinate altrui.
- **Ripetizioni.** Ogni cella ha dato lo stesso esito in tutte le sue 20 ripetizioni, su un solo host e in una sola esecuzione: 20 ripetizioni non escludono un esito raro.

<!-- archetipo:wiki section=verification -->

## Verifica

- `Spikes/03-xmp-roundtrip/RESULT.md` contiene § *Configurazione*, § *Limiti dichiarati*, § *Nome del sidecar* (`R01`, `R02`), § *Scarto ed etichetta* (`R03`…`R05`), § *Campi sconosciuti* (`R06`), § *Sidecar malformato* (`R07`), § *Scrittore coordinato* e § *Scrittore non coordinato* con le 16 righe ciascuna, § *Interoperabilità non misurata* ed § *Esito su ADR-013*, con i motivi della regola, il testo di sostituzione e le frasi del PRD da allineare.
- `Spikes/03-xmp-roundtrip/measurements/xmp-roundtrip-20261202T091709Z-0fee7ad9.json` è la misura versionata: 7 prove, 12 campi sconosciuti, 32 celle da 20 ripetizioni, impronta dell'host e digest del manifest delle fixture. È prodotta da `xmpbench run-all --repetitions 20 --unknown-trials 20 --grace-ms 200`, secondo `Spikes/03-xmp-roundtrip/PROCEDURE.md`.
- `Spikes/03-xmp-roundtrip/Sources/XMPKit/WriteProtocol.swift` è il protocollo di scrittura con le due strategie e i quattro ganci; `Judgment.swift` sono le regole di lettura e modifica del giudizio; `Adr013Rule.swift` è la regola dell'esito, una funzione pura sulla misura, dichiarata nel piano prima della misura.
- **La regola dell'esito, come è letta.** «Non supportabile» se **nessuna singola strategia** soddisfa il requisito (c), cioè rilevamento in 20 su 20 senza perdite silenziose contro lo scrittore non coordinato, **sia a P2 sia a P3**; «confermato» se `rename` soddisfa (a)…(e); «emendato» altrimenti. Su questa misura la lettura non cambia l'esito, perché `swap` soddisfa (c) a entrambi i punti. I motivi riportati dal JSON: con `rename` fallisce (c) nelle due celle non coordinate a P2, rilevata 0/20 e perdite silenziose 20/20; `swap` soddisfa (a), (b), (c), (d) ed (e).
- La suite `ResultTraceabilityTests` (`swift test --package-path Spikes/03-xmp-roundtrip`) verifica che ogni riga di `RESULT.md` trovi la propria cella o prova nel JSON versionato, e viceversa, e che la riga `ADR-013: **emendato**` coincida con `Adr013Rule.decide` ricalcolato sul JSON. Casi di controllo alterano il documento o il JSON in memoria e pretendono che il confronto lo rilevi.
- La suite `Adr013RuleTests` raggiunge i tre esiti su misure sintetiche, compreso il caso in cui `rename` è scoperto a P2 e `swap` a P3, che dà «non supportabile» perché nessun protocollo copre la finestra.
- La suite `WriteProtocolTests` contiene il controllo negativo con il gancio in processo: con `rename` un intruso a P2 è perso in silenzio, con `swap` è rilevato alla sostituzione e conservato.
- **Gli 8 limiti dichiarati dal piano prima della misura**, riportati in `RESULT.md` § *Limiti dichiarati*, punti 1…8: nessuno strumento reale, con l'**interoperabilità con Bridge, Lightroom, darktable e digiKam non misurata**; un solo volume APFS interno; punti forzati da ganci; scrittore simulato solo con temporaneo più `rename(2)`; nessun `NSFilePresenter`; campo privato provato solo verso scrittori che conservano; nessuno stato di sincronizzazione né `DurableState`; forma canonica e non byte. Il documento aggiunge i limiti 9…12, emersi durante la misura: accesso successivo simulato, sidecar sempre esistente, motivo del malformato in testo del parser, numero di ripetizioni.

Il codice di prodotto che adotterà questo protocollo, il pacchetto `Sidecar`, non esiste ancora. Quando esisterà, la verifica di adozione passerà dai suoi test, che dovranno ripetere almeno il controllo negativo a P2.

## Concetti collegati

- [Mappa dei contesti](/architecture/context-map.md) — l'area *Sidecar*
- [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md) — il sidecar che viaggia con l'immagine nei lotti
- [PRD di iMAGE Surfer](/references/prd.md) — ADR-013, ADR-015, FR-049, NFR-A8, NFR-I9
