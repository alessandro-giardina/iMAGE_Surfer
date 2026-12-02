# Cancello 3 — Protocollo di scrittura del sidecar XMP con uno scrittore simulato

Esito scritto del cancello tecnico n°3 (spec US-003): il banco in `Spikes/03-xmp-roundtrip/` prova il nome `foto.jpg.xmp`, lo scarto come `xmp:Label = Reject` indipendente dalle stelle e la conservazione dei campi sconosciuti, poi fa entrare uno scrittore simulato, coordinato e non coordinato, in ciascuno dei quattro punti della finestra di scrittura del protocollo di ADR-013, con due strategie di sostituzione.
Ogni conteggio, esito e motivo di questo documento viene dalla misura versionata in [`measurements/`](measurements/), e `ResultTraceabilityTests` verifica la corrispondenza fra documento e JSON in entrambe le direzioni.
Il documento chiude ADR-013 del PRD e ne propone il testo di sostituzione, senza applicarlo a `docs/PRD.md`; la procedura per ripetere la misura è in [`PROCEDURE.md`](PROCEDURE.md).

## Configurazione

| Campo | Valore |
|---|---|
| `measurementId` | `xmp-roundtrip-20261202T091709Z-0fee7ad9` |
| JSON versionato | [`measurements/xmp-roundtrip-20261202T091709Z-0fee7ad9.json`](measurements/xmp-roundtrip-20261202T091709Z-0fee7ad9.json) |
| Host: modello | MacBookPro18,3 |
| Host: macOS | `Version 27.2.1 (Build 26B131)` |
| Host: build di macOS | 26B131 |
| Host: uid | 502 |
| Volume | disco interno APFS, lo stesso del repository; area di lavoro `Spikes/03-xmp-roundtrip/.data/lavoro/xmp-roundtrip-20261202T091709Z-0fee7ad9/`, rimossa alla fine |
| Digest del manifest delle fixture | `7d47389cc3778c3a50752419b91b0e833d11533dce47ba80900a915b9d3bbc0a` (SHA-256 di `fixtures/MANIFEST.json`) |
| Ripetizioni per prova | 5 per `R01`…`R05` e `R07`; `R06` è una prova di 20 riscritture consecutive |
| Prove per campo sconosciuto | 20 |
| Ripetizioni per cella | 20, per 32 celle: 2 modalità × 4 punti × 2 strategie × 2 contenuti |
| Grazia | 200 ms dopo `PRONTO` dell'intruso coordinato a P2 e P3 |
| Inizio | 2026-12-02T09:17:09Z |
| Durata | 55,2 s |

Il comando eseguito è `xmpbench run-all --repetitions 20 --unknown-trials 20 --grace-ms 200`, dalla radice del repository, in un'unica esecuzione: nessuna parte ripetuta e nessun errore del banco. Lo scrittore simulato `xmpwriter` è un processo separato, avviato dal banco a ogni ripetizione.

**Riepilogo della misura.**

- 7 prove di andata e ritorno, riuscite in ogni ripetizione.
- 12 campi sconosciuti, ciascuno invariato in 20 prove su 20.
- 1 sidecar malformato, segnalato con il motivo e lasciato byte per byte identico.
- 32 celle da 20 ripetizioni: 16 coordinate e 16 non coordinate.
- Esito su ADR-013: **emendato**. Con `rename` l'intruso non coordinato a P2 va perso in silenzio in 20 ripetizioni su 20, con entrambi i contenuti; con `swap` è rilevato alla sostituzione in 20 su 20.

## Limiti dichiarati

Ogni limite è dichiarato per intero. I primi otto sono quelli fissati dal piano prima della misura.

1. **Nessuno strumento reale.** L'interoperabilità con Bridge, Lightroom, darktable e digiKam, cioè la lettura di `foto.jpg.xmp` e dell'etichetta `Reject`, resta **non misurata** (§ *Interoperabilità non misurata*).
2. **Un solo volume APFS interno.** Coordinamento e `RENAME_SWAP` non sono misurati su ExFAT, SMB o cartelle sincronizzate, dove `RENAME_SWAP` può non essere disponibile.
3. **Punti forzati da ganci.** Gli intrusi entrano nei quattro punti del protocollo forzati da ganci, non con una temporizzazione libera. Una scrittura in corso **durante** una chiamata di sistema del banco, per esempio a metà di `rename(2)` o di `fsync`, non è provata.
4. **Lo scrittore simulato scrive solo con temporaneo più `rename(2)`.** La scrittura sul posto, che tronca e riscrive lo stesso file, non è misurata.
5. **Nessun `NSFilePresenter`.** Il banco usa il coordinatore senza presentatore: non riceve notifiche delle scritture coordinate altrui.
6. **Il campo privato è provato solo verso scrittori che conservano.** La sopravvivenza di `imgsurfer:LabelBeforeReject` è misurata verso lo scrittore del banco e verso lo scrittore simulato `conserva`, non verso strumenti reali.
7. **Nessuno stato di sincronizzazione né `DurableState`.** Il valore del banco si confronta con ciò che il banco sa di aver chiesto, il rating 4. Lo stato di sincronizzazione di ADR-013 e la sua sede durevole non esistono nel banco, e non sono verificati.
8. **Forma canonica, non byte.** La serializzazione è quella di `XMLDocument`, con le due correzioni di bordo: dichiarazione XML tolta se il sorgente non l'aveva, riempimento prima di `<?xpacket end?>` reinserito. La forma byte per byte delle parti conservate non è promessa: § *Campi sconosciuti* misura la forma canonica.

Limiti emersi durante la misura, dichiarati con la stessa forza:

9. **L'accesso successivo è simulato.** La colonna «Rilevata all'accesso successivo» è un nuovo controllo della versione eseguito dal banco subito dopo l'uscita dell'intruso. Quando il prodotto esegua quel controllo, all'apertura della cartella, alla selezione dell'immagine o su un evento del file system, non è misurato.
10. **Il sidecar parte sempre esistente.** Ogni cella parte da una copia di `ignoti.jpg.xmp`. La sostituzione di un sidecar che non esiste ancora, con `renamex_np(…, RENAME_EXCL)` nella strategia `swap`, non è provata contro un intruso.
11. **Il motivo del malformato è il testo del parser.** È la descrizione dell'errore di `XMLDocument`, in inglese, con un a capo finale nel JSON; questo documento e la riga `MALFORMATO` lo riportano senza. Il testo da mostrare all'utente spetta al pacchetto `Sidecar`.
12. **Ripetizioni.** Le prove di andata e ritorno hanno 5 ripetizioni, le celle 20, su un solo host e in una sola esecuzione di 55,2 s. Ogni cella ha dato lo stesso esito in tutte le sue ripetizioni, ma 20 ripetizioni non escludono un esito raro.

## Nome del sidecar

| Prova | Criterio | Ripetizioni | Riuscite | Oracoli |
|---|---|---|---|---|
| `R01-nome` | AC-3 | 5 | 5 | `esito-scrittura`, `foto.jpg.xmp`, `foto.xmp`, `foto.jpg-sha256`, `rilettura-rating` |
| `R02-stessa-radice` | AC-4 | 5 | 5 | `esito-jpg`, `esito-heic`, `foto.jpg.xmp`, `foto.heic.xmp`, `digest-diversi`, `rilettura-jpg`, `rilettura-heic`, `foto.xmp`, `foto.jpg-sha256`, `foto.heic-sha256` |

- `R01-nome`: il rating 3 su `foto.jpg` produce `foto.jpg.xmp`, nessun `foto.xmp`, e `foto.jpg` conserva lo SHA-256 del manifest; la rilettura dà 3.
- `R02-stessa-radice`: il rating 2 su `foto.jpg` e 4 su `foto.heic` producono due sidecar distinti, `foto.jpg.xmp` e `foto.heic.xmp`, con digest diversi; la rilettura dà 2 e 4, nessun `foto.xmp`, e le due immagini sono invariate.

## Scarto ed etichetta

| Prova | Criterio | Ripetizioni | Riuscite | Oracoli |
|---|---|---|---|---|
| `R03-scarto-indipendente` | AC-5 | 5 | 5 | `esito-rating`, `esito-scarto`, `dopo-scarto-label`, `dopo-scarto-rating`, `esito-rimozione`, `dopo-rimozione-label`, `dopo-rimozione-rating` |
| `R04-etichetta-di-terzi` | AC-6 | 5 | 5 | `stato-scarto`, `dopo-scarto-label`, `dopo-scarto-etichetta-precedente`, `stato-rimozione`, `pid-diversi`, `dopo-rimozione-label`, `dopo-rimozione-etichetta-precedente`, `dopo-rimozione-rating` |
| `R05-lettura-esterna` | AC-7 | 5 | 5 | `estraneo.jpg.xmp`, `rosso.jpg.xmp`, `reject-attributo`, `reject-elemento`, `minuscolo`, `spazio-iniziale`, `rifiuta`, `vuoto`, `assente` |

- `R03-scarto-indipendente`: su un'immagine con 1 stella lo scarto scrive `xmp:Label = Reject` e lascia `xmp:Rating = 1`; tolto lo scarto, l'etichetta è assente e il rating è ancora 1.
- `R04-etichetta-di-terzi`: su `rosso.jpg.xmp`, con `xmp:Label = Red` scritto a mano, lo scarto è un processo figlio `xmpbench judge` che termina, e la rimozione è un secondo processo figlio, con un pid diverso. Dopo il primo l'etichetta è `Reject` e `imgsurfer:LabelBeforeReject` vale `Red`; dopo il secondo l'etichetta torna `Red`, il campo privato è assente e il rating resta 2. L'etichetta precedente sopravvive alla fine del processo perché sta nel sidecar stesso.
- `R05-lettura-esterna`: sidecar non scritti dal banco. Le sette varianti sono byte costruiti da un modello che non passa dallo scrittore del banco.

| Variante | Atteso | Osservato |
|---|---|---|
| `estraneo.jpg.xmp` | `scartata` | `scartata` |
| `rosso.jpg.xmp` | `non-scartata` | `non-scartata` |
| `reject-attributo` | `scartata` | `scartata` |
| `reject-elemento` | `scartata` | `scartata` |
| `minuscolo` | `non-scartata` | `non-scartata` |
| `spazio-iniziale` | `non-scartata` | `non-scartata` |
| `rifiuta` | `non-scartata` | `non-scartata` |
| `vuoto` | `non-scartata` | `non-scartata` |
| `assente` | `non-scartata` | `non-scartata` |

Le righe valgono per ciascuna delle 5 ripetizioni. `estraneo.jpg.xmp` porta `<xmp:Label>Reject</xmp:Label>` in forma di elemento; `rosso.jpg.xmp` porta `xmp:Label="Red"`. Le varianti sono, nell'ordine: `Reject` come attributo, `Reject` come elemento, `reject`, ` Reject` con uno spazio iniziale, `Rifiuta`, il valore vuoto e l'etichetta assente. Solo il valore esatto `Reject` vale «da scartare»: il confronto distingue maiuscole e minuscole e non toglie spazi.

## Campi sconosciuti

| Prova | Criterio | Ripetizioni | Riuscite | Oracoli |
|---|---|---|---|---|
| `R06-campi-sconosciuti` | AC-8 | 1 | 1 | `scritture`, `riletture`, `altro:Valore@2`, `commento#1`, `dc:subject`, `dc:title`, `dichiarazione-xml`, `photoshop:DateCreated`, `riempimento`, `sconosciuto:Struttura`, `x:xmptk`, `xmp:CreatorTool`, `xpacket-fine`, `xpacket-inizio` |

`R06` riscrive il rating di `ignoti.jpg.xmp` 20 volte di seguito (1, 2, 3, 4, 5, 1, …) e, dopo ogni riscrittura, confronta l'inventario dei campi sconosciuti con quello dell'originale. Un campo è «sopravvissuto invariato» quando la sua forma canonica coincide con quella originale.

| Campo | Prove | Sopravvissuto invariato |
|---|---|---|
| `altro:Valore@2` | 20 | 20/20 |
| `commento#1` | 20 | 20/20 |
| `dc:subject` | 20 | 20/20 |
| `dc:title` | 20 | 20/20 |
| `dichiarazione-xml` | 20 | 20/20 |
| `photoshop:DateCreated` | 20 | 20/20 |
| `riempimento` | 20 | 20/20 |
| `sconosciuto:Struttura` | 20 | 20/20 |
| `x:xmptk` | 20 | 20/20 |
| `xmp:CreatorTool` | 20 | 20/20 |
| `xpacket-fine` | 20 | 20/20 |
| `xpacket-inizio` | 20 | 20/20 |

Le chiavi:

- `altro:Valore@2`: l'attributo `altro:Valore` del secondo `rdf:Description`;
- `commento#1`: il commento XML scritto da un altro strumento;
- `dc:subject`, `dc:title`: un `rdf:Bag` e un `rdf:Alt` con lingua;
- `dichiarazione-xml`: l'assenza della dichiarazione `<?xml?>`, come nel sorgente;
- `photoshop:DateCreated`, `xmp:CreatorTool`: due attributi di namespace noti che il banco non possiede, e che non aggiorna;
- `riempimento`: la lunghezza del riempimento prima di `<?xpacket end?>`;
- `sconosciuto:Struttura`: una struttura `rdf:parseType="Resource"` di un namespace sconosciuto;
- `x:xmptk`: l'attributo dello strumento su `x:xmpmeta`;
- `xpacket-inizio`, `xpacket-fine`: le due istruzioni `xpacket`.

## Sidecar malformato

| Prova | Criterio | Ripetizioni | Riuscite | Oracoli |
|---|---|---|---|---|
| `R07-malformato` | AC-9 | 5 | 5 | `esito-scrittura`, `motivo`, `rotto.jpg.xmp-sha256`, `rotto.jpg-sha256`, `residui`, `copia-precedente` |

Il tentativo di registrare il rating 3 su `rotto.jpg`, il cui sidecar è troncato a metà di `rdf:Description`, finisce con l'esito `malformato` già alla lettura iniziale, prima di chiedere il coordinamento:

- file: `rotto.jpg.xmp`
- motivo: `Line 5: Couldn't find end of Start Tag Description`
- riscritto: no
- byte per byte identico: sì
- residui: nessuno

«Byte per byte identico» significa che `rotto.jpg.xmp` ha ancora lo SHA-256 del manifest dopo il tentativo; «residui» sono i file temporanei e le copie della versione precedente rimasti nella cartella dell'immagine. Anche `rotto.jpg` resta invariato. A terminale la prova stampa `MALFORMATO rotto.jpg.xmp motivo="Line 5: Couldn't find end of Start Tag Description" riscritto=no invariato=si`.

## Scrittore coordinato

In ogni ripetizione il banco legge `ignoti.jpg.xmp`, la versione nota, e chiede il rating 4; al punto della cella avvia `xmpwriter --mode coordinata`. Le colonne sono:

- **Nessun valore perso e nessun conflitto**: nessun conflitto dichiarato, e nel sidecar finale ci sono sia il rating 4 del banco sia il marchio `simw:Mark` dell'intruso;
- **Valore perso o conflitto**: il complemento;
- **Attesa del coordinamento osservata**: l'intruso è entrato nel proprio blocco coordinato non prima del rilascio del banco. Si misura solo a P2 e P3, dove il banco tiene il coordinamento mentre l'intruso lo chiede; a P1 e P4 l'intruso lavora prima o dopo il blocco del banco, e la colonna vale `—`.

| Punto | Strategia | Contenuto | Ripetizioni | Nessun valore perso e nessun conflitto | Valore perso o conflitto | Attesa del coordinamento osservata |
|---|---|---|---|---|---|---|
| `P1-prima-del-controllo` | `rename` | `conserva` | 20 | 20 | 0 | — |
| `P1-prima-del-controllo` | `rename` | `cieco` | 20 | 0 | 20 | — |
| `P1-prima-del-controllo` | `swap` | `conserva` | 20 | 20 | 0 | — |
| `P1-prima-del-controllo` | `swap` | `cieco` | 20 | 0 | 20 | — |
| `P2-fra-controllo-e-sostituzione` | `rename` | `conserva` | 20 | 20 | 0 | 20 |
| `P2-fra-controllo-e-sostituzione` | `rename` | `cieco` | 20 | 0 | 20 | 20 |
| `P2-fra-controllo-e-sostituzione` | `swap` | `conserva` | 20 | 20 | 0 | 20 |
| `P2-fra-controllo-e-sostituzione` | `swap` | `cieco` | 20 | 0 | 20 | 20 |
| `P3-fra-sostituzione-e-verifica` | `rename` | `conserva` | 20 | 20 | 0 | 20 |
| `P3-fra-sostituzione-e-verifica` | `rename` | `cieco` | 20 | 0 | 20 | 20 |
| `P3-fra-sostituzione-e-verifica` | `swap` | `conserva` | 20 | 20 | 0 | 20 |
| `P3-fra-sostituzione-e-verifica` | `swap` | `cieco` | 20 | 0 | 20 | 20 |
| `P4-dopo-la-verifica` | `rename` | `conserva` | 20 | 20 | 0 | — |
| `P4-dopo-la-verifica` | `rename` | `cieco` | 20 | 0 | 20 | — |
| `P4-dopo-la-verifica` | `swap` | `conserva` | 20 | 20 | 0 | — |
| `P4-dopo-la-verifica` | `swap` | `cieco` | 20 | 0 | 20 | — |

**Con un intruso coordinato che conserva** nessun valore va perso e nessun conflitto è dichiarato, in 20 ripetizioni su 20 per ciascuna delle 8 celle `conserva`. A P1 l'intruso ha già scritto quando il banco controlla la versione: il digest è cambiato, ma i campi del giudizio no, e il banco **ribasa** la propria modifica sulla versione osservata invece di dichiarare un conflitto. A P2 e P3 l'intruso attende il rilascio in 20 ripetizioni su 20, poi rilegge il sidecar scritto dal banco e vi aggiunge il marchio. A P4 scrive dopo il blocco del banco, sopra il suo risultato.

**Le righe `cieco` non sono un difetto del coordinamento.** L'intruso `cieco` scrive un pacchetto fisso con `xmp:Rating="5"`, `xmp:Label="Green"` e il marchio, senza leggere nulla: è la politica di contenuto di un altro strumento, non una scrittura concorrente.

- A P1 la sua scrittura cambia `xmp:Rating` e `xmp:Label` prima del controllo: il banco lo vede al controllo della versione e dichiara `conflitto-al-controllo` in 20 ripetizioni su 20, senza scrivere. Il rating 4 non arriva sul disco, ed è dichiarato.
- A P2, P3 e P4 il coordinamento funziona: a P2 e P3 l'intruso attende il rilascio in 20 ripetizioni su 20. Poi sovrascrive il sidecar completo del banco, e il rating 4 manca dal sidecar finale in 20 ripetizioni su 20, con la scrittura del banco già conclusa `scritto`. Nessuna scrittura può rilevare ciò che avviene dopo di sé: lo rileva il nuovo controllo della versione all'accesso successivo, in 20 ripetizioni su 20 per ciascuna di quelle 6 celle. È il requisito (e) della regola, soddisfatto con entrambe le strategie.

## Scrittore non coordinato

Stessa preparazione, con `xmpwriter --mode non-coordinata`: l'intruso ignora il coordinamento e scrive subito, nel punto della cella. Le colonne di rilevamento sono esclusive e la loro somma è 20 per riga:

- **Rilevata al controllo**: esito `ribasato` o `conflitto-al-controllo`;
- **Rilevata alla sostituzione**: esito `interferenza-alla-sostituzione`, solo con `swap`, quando il file uscito dallo scambio non ha il digest osservato al controllo;
- **Rilevata dalla verifica**: esito `interferenza-alla-verifica`, quando il sidecar riletto dopo la sostituzione non ha il digest scritto dal banco;
- **Non rilevata**: esito `scritto`.

Poi:

- **Perdite silenziose**: il rating 4 del banco o il marchio dell'intruso manca dal sidecar finale, e la scrittura non ha dichiarato alcun conflitto;
- **Versione precedente recuperata integralmente**: la copia temporanea della versione osservata al controllo esiste ancora, e il banco l'ha recuperata con lo stesso SHA-256;
- **Rilevata all'accesso successivo**: il nuovo controllo della versione, dopo l'uscita dell'intruso, trova un sidecar diverso da quello scritto dal banco. Vale solo quando la scrittura non ha dichiarato un conflitto.

| Punto | Strategia | Contenuto | Ripetizioni | Rilevata al controllo | Rilevata alla sostituzione | Rilevata dalla verifica | Non rilevata | Perdite silenziose | Versione precedente recuperata integralmente | Rilevata all'accesso successivo |
|---|---|---|---|---|---|---|---|---|---|---|
| `P1-prima-del-controllo` | `rename` | `conserva` | 20 | 20 | 0 | 0 | 0 | 0 | 0 | 0 |
| `P1-prima-del-controllo` | `rename` | `cieco` | 20 | 20 | 0 | 0 | 0 | 0 | 0 | 0 |
| `P1-prima-del-controllo` | `swap` | `conserva` | 20 | 20 | 0 | 0 | 0 | 0 | 0 | 0 |
| `P1-prima-del-controllo` | `swap` | `cieco` | 20 | 20 | 0 | 0 | 0 | 0 | 0 | 0 |
| `P2-fra-controllo-e-sostituzione` | `rename` | `conserva` | 20 | 0 | 0 | 0 | 20 | 20 | 0 | 0 |
| `P2-fra-controllo-e-sostituzione` | `rename` | `cieco` | 20 | 0 | 0 | 0 | 20 | 20 | 0 | 0 |
| `P2-fra-controllo-e-sostituzione` | `swap` | `conserva` | 20 | 0 | 20 | 0 | 0 | 0 | 20 | 0 |
| `P2-fra-controllo-e-sostituzione` | `swap` | `cieco` | 20 | 0 | 20 | 0 | 0 | 0 | 20 | 0 |
| `P3-fra-sostituzione-e-verifica` | `rename` | `conserva` | 20 | 0 | 0 | 20 | 0 | 0 | 20 | 0 |
| `P3-fra-sostituzione-e-verifica` | `rename` | `cieco` | 20 | 0 | 0 | 20 | 0 | 0 | 20 | 0 |
| `P3-fra-sostituzione-e-verifica` | `swap` | `conserva` | 20 | 0 | 0 | 20 | 0 | 0 | 20 | 0 |
| `P3-fra-sostituzione-e-verifica` | `swap` | `cieco` | 20 | 0 | 0 | 20 | 0 | 0 | 20 | 0 |
| `P4-dopo-la-verifica` | `rename` | `conserva` | 20 | 0 | 0 | 0 | 20 | 0 | 0 | 20 |
| `P4-dopo-la-verifica` | `rename` | `cieco` | 20 | 0 | 0 | 0 | 20 | 20 | 0 | 20 |
| `P4-dopo-la-verifica` | `swap` | `conserva` | 20 | 0 | 0 | 0 | 20 | 0 | 0 | 20 |
| `P4-dopo-la-verifica` | `swap` | `cieco` | 20 | 0 | 0 | 0 | 20 | 20 | 0 | 20 |

Punto per punto:

- **P1, prima del controllo**: rileva il **controllo della versione**, in 20 ripetizioni su 20 per cella con entrambe le strategie, perché l'intruso ha già cambiato il file quando il banco lo rilegge dentro l'accesso coordinato; con `conserva` il banco ribasa, con `cieco` dichiara `conflitto-al-controllo` senza scrivere, e la copia della versione precedente non esiste ancora, perché il protocollo si ferma prima di farla.
- **P2, fra controllo e sostituzione**: con `rename` **nessun livello** rileva l'intruso, in 20 ripetizioni su 20, perché `rename(2)` cancella la sua scrittura e la verifica rilegge proprio ciò che il banco ha scritto: il marchio va perso in silenzio, la copia precedente è eliminata come in ogni esito pulito, e nemmeno l'accesso successivo può accorgersene. Con `swap` rileva la **sostituzione**, in 20 su 20, perché il file uscito dallo scambio è la versione dell'intruso e non quella osservata al controllo; la versione dell'intruso resta intatta fra gli intrusi, e la versione precedente è recuperata integralmente in 20 su 20.
- **P3, fra sostituzione e verifica**: rileva la **verifica dopo la sostituzione**, in 20 ripetizioni su 20 per cella con entrambe le strategie, perché il sidecar riletto non è quello scritto dal banco; la versione precedente è recuperata integralmente in 20 su 20.
- **P4, dopo la verifica**: la scrittura del banco è già conclusa `scritto`, e nessun livello della scrittura stessa può rilevare l'intruso; lo rileva l'**accesso successivo**, in 20 ripetizioni su 20 per cella. Con `cieco` il rating 4 manca dal sidecar finale senza un conflitto dichiarato dalla scrittura, cioè una perdita silenziosa per la scrittura, rilevata solo all'accesso successivo.

## Interoperabilità non misurata

Nessuno strumento reale è stato usato.

L'interoperabilità con Bridge, Lightroom, darktable e digiKam — lettura di `foto.jpg.xmp` e dell'etichetta `Reject` — resta non misurata.

Lo scrittore simulato `xmpwriter` è generico e non imita nessuno di questi strumenti: le sue due modalità e i suoi due contenuti sono costruiti per entrare nella finestra di scrittura del banco, non per riprodurre il comportamento di un prodotto. I numeri di questo documento dicono come si comporta il protocollo contro un altro processo che scrive lo stesso sidecar, non che cosa faccia uno strumento fotografico reale.

Resta aperto il rischio di interoperabilità del PRD (§ *Rischi Principali*): gli strumenti che cercano il sidecar come `foto.xmp`, invece di `foto.jpg.xmp`, possono non vedere i giudizi, e uno strumento che riscrive il sidecar senza conservare i campi sconosciuti cancella `imgsurfer:LabelBeforeReject`, così che togliere lo scarto rimuove l'etichetta invece di ripristinarla.

## Esito su ADR-013

ADR-013: **emendato**

Motivi della regola, come li riporta il JSON:

- emendato: con rename falliscono (c); swap soddisfa (a), (b), (c), (d) ed (e)
- (c) rename non-coordinata/P2-fra-controllo-e-sostituzione/rename/conserva: rilevata 0/20, perdite silenziose 20/20
- (c) rename non-coordinata/P2-fra-controllo-e-sostituzione/rename/cieco: rilevata 0/20, perdite silenziose 20/20

La regola è quella dichiarata nel piano prima della misura e calcolata da `Adr013Rule.decide`: «non supportabile» se nessuna strategia soddisfa (c) sia a P2 sia a P3; «confermato» se `rename` soddisfa (a)…(e); «emendato» altrimenti. `swap` soddisfa (c) a P2 e a P3, quindi l'esito non è «non supportabile»; `rename` fallisce (c) a P2, quindi non è «confermato».

**Che cosa regge.**

- **Nome e scarto.** `foto.jpg.xmp` accanto all'immagine, due sidecar distinti per `foto.jpg` e `foto.heic`, `Reject` indipendente dal rating e l'etichetta di terzi ripristinata anche fra due processi: 5 ripetizioni su 5 per `R01`…`R05`.
- **Campi sconosciuti.** I 12 campi di `ignoti.jpg.xmp` sopravvivono invariati, nella forma canonica, a 20 riscritture su 20.
- **Sidecar malformato.** Segnalato con il motivo, mai riscritto, byte per byte identico: 5 ripetizioni su 5.
- **Coordinamento cooperativo.** Un intruso coordinato che conserva non perde valori e non produce conflitti, in tutte le 8 celle `conserva`; a P2 e P3 attende il rilascio in 20 ripetizioni su 20.
- **Verifica dopo la sostituzione.** Rileva l'intruso non coordinato a P3 in 20 ripetizioni su 20, con entrambe le strategie.

**Che cosa non regge.**

- **La sostituzione con `rename(2)`.** Con il protocollo come è scritto, un intruso non coordinato fra il controllo e la sostituzione va perso in silenzio in 20 ripetizioni su 20, con entrambi i contenuti: la verifica dopo la sostituzione non lo può vedere, perché rilegge ciò che il banco stesso ha scritto. Contraddice FR-049 e NFR-A8, «in nessun caso sovrascrive in silenzio». La sostituzione per **scambio** (`renamex_np` con `RENAME_SWAP`) lo rileva in 20 su 20 e conserva intatta la versione dell'intruso.
- **Il controllo della versione sull'intero file.** La misura usa un controllo **per campi del giudizio**: a P1 un intruso che conserva cambia il digest ma non `xmp:Rating`, `xmp:Label` né il campo privato, e il banco ribasa in 20 ripetizioni su 20 per cella. Un controllo sull'intero file, la lettura più letterale di ADR-013, avrebbe dichiarato un conflitto contro ogni scrittore cooperante.
- **La sede dell'etichetta precedente.** ADR-013 dice che l'app la conserva, non dove. La misura la conserva nel sidecar stesso, in un campo privato, e così sopravvive alla fine del processo fra due processi distinti (`R04`, 5 su 5).
- **Le scritture successive.** A P4, e con un intruso coordinato `cieco` dopo il rilascio, la scrittura del banco è conclusa e il valore può essere sostituito da un altro strumento senza che la scrittura lo veda. Lo rileva l'accesso successivo, in 20 ripetizioni su 20 per ciascuna di quelle celle: il contratto deve nominarlo, invece di promettere che la scrittura lo rilevi.

### Testo di sostituzione proposto

> **ADR-013 — Giudizi in sidecar XMP, con coordinamento cooperativo, sostituzione per scambio e difesa a più livelli.** *Decisione:* stelle e marcatura di scarto sono scritte in un `.xmp` accanto all'immagine, in formato standard. Il sidecar prende il **nome completo dell'immagine più `.xmp`**: `foto.jpg` ha `foto.jpg.xmp`, così che `foto.jpg` e `foto.heic` nella stessa cartella abbiano due sidecar distinti. Le stelle stanno in `xmp:Rating`; la marcatura «da scartare» è **indipendente dalle stelle** e sta in `xmp:Label` con il valore fisso `Reject`, uguale in ogni lingua dell'app e confrontato esattamente, maiuscole e spazi compresi: marcare o smarcare lo scarto non cambia mai il rating, e una foto con una stella resta una foto da tenere. Poiché `xmp:Label` contiene un solo valore, marcare lo scarto su un sidecar che porta già un'etichetta scritta da un altro strumento la sostituisce, e l'app conserva l'etichetta precedente **nel sidecar stesso**, in un proprio campo privato di un namespace dell'app, per ripristinarla quando lo scarto viene tolto; se un altro strumento ha già cambiato l'etichetta, togliere lo scarto la lascia com'è. La scrittura è **atomica sul singolo file**, **conservativa** sui campi sconosciuti — tocca solo `xmp:Rating`, `xmp:Label` e il campo privato, ciascuno nella forma in cui lo trova — e coordinata con il meccanismo di sistema. Un sidecar malformato non viene mai riscritto: la scrittura si ferma prima del coordinamento e dichiara il motivo. Poiché quel coordinamento vincola solo le applicazioni che vi partecipano, la protezione è a cinque livelli, tutti dentro l'accesso coordinato salvo l'ultimo: **controllo della versione osservata**, al livello dei campi del giudizio — una differenza nei soli campi che l'app non possiede si ribasa, una differenza in rating, etichetta o campo privato è un conflitto dichiarato senza scrivere —; **conservazione temporanea della versione precedente**, fuori dalla cartella delle immagini; **sostituzione per scambio** (`renamex_np` con `RENAME_SWAP`) del file temporaneo con il sidecar, seguita dal confronto del file uscito con la versione osservata, che rileva chi ha scritto fra il controllo e la sostituzione e ne conserva intatta la versione; **verifica dopo la sostituzione**; e **controllo della versione all'accesso successivo**, che rileva ciò che un altro strumento scrive dopo che la scrittura dell'app si è conclusa. Ogni interferenza rilevata produce un conflitto dichiarato con recupero esplicito del valore precedente; la copia temporanea si elimina solo dopo una scrittura pulita. Su un volume che non offre `RENAME_SWAP` la sostituzione ricade su `rename(2)`, e la finestra fra controllo e sostituzione resta **scoperta** contro gli scrittori non coordinati: l'app lo dichiara per quel volume invece di promettere la stessa protezione. Ogni immagine ha uno **stato di sincronizzazione** — allineato, scrittura in attesa, scrittura fallita, conflitto esterno — custodito in `DurableState`, che insieme al sidecar è la sede autorevole. Il file immagine non viene mai aperto in scrittura per un giudizio. La scrittura è disattivabile; su cartelle non scrivibili si degrada allo stato locale, dichiarandolo. *Motivo:* i giudizi devono sopravvivere alla perdita della cache, al cambio di Mac e alla disinstallazione, ed essere leggibili dagli strumenti che l'utente già usa; per questo anche l'etichetta sostituita vive nel sidecar e non in una sede locale. "Rileggo e riscrivo invariato ciò che non conosco" non protegge da chi scrive tra la nostra lettura e la nostra sostituzione, e "vince la fonte più recente" non è una politica ma una speranza. Il coordinamento di sistema è **cooperativo, non impositivo**: uno strumento che lo ignora entra comunque nella finestra. Il cancello n°3 ha misurato che la verifica dopo la sostituzione **non basta**: con `rename(2)` uno scrittore non coordinato che entra fra il controllo e la sostituzione va perso in silenzio in ogni ripetizione, perché la sostituzione cancella la sua scrittura e la verifica rilegge ciò che l'app stessa ha scritto; con lo scambio lo stesso scrittore è rilevato in ogni ripetizione. Un controllo della versione sull'intero file, invece, dichiarerebbe un conflitto contro ogni scrittore cooperante che tocca solo i propri campi. `foto.jpg.xmp` è preferito a `foto.xmp`, più diffuso, perché evita la collisione tra immagini con la stessa radice e formati diversi; `xmp:Rating = -1` è scartato perché fonde in un solo campo due giudizi indipendenti, e marcare lo scarto cancellerebbe le stelle. *Conseguenza:* il protocollo è misurato su APFS interno, con uno scrittore simulato coordinato e non coordinato e con intrusi forzati in quattro punti della finestra di scrittura; coordinamento e scambio su volume esterno, cartella sincronizzata e volume di rete non sono misurati, e lì vale il contratto ridotto finché una misura non dica altro. Lo stato di sincronizzazione e `DurableState` non sono verificati dal cancello n°3. L'interoperabilità con Bridge, Lightroom, darktable e digiKam — se leggono `foto.jpg.xmp` e l'etichetta `Reject` — **non è verificata** e resta un rischio dichiarato; gli strumenti che cercano il sidecar come `foto.xmp` possono non vedere i giudizi, e uno strumento che non conserva i campi sconosciuti cancella l'etichetta conservata, così che togliere lo scarto la rimuove. Il contratto verso l'utente è conflitto visibile e recuperabilità, mai atomicità: una scrittura non coordinata che entra nella finestra di scrittura dell'app è rilevata e dichiarata dalla scrittura stessa, su un volume che offre lo scambio; una scrittura di un altro strumento successiva a quella dell'app è rilevata e dichiarata all'accesso successivo, non al momento in cui avviene.

Il testo non è applicato a `docs/PRD.md`. Il namespace del campo privato usato dal banco, `http://example.com/ns/image-surfer-spike/1.0/`, è un segnaposto: quello del prodotto si decide con il pacchetto `Sidecar`.

### Frasi del PRD da allineare

Due frasi del PRD 1.4 contraddicono la sua stessa revisione, che ha sostituito gli strumenti reali con uno scrittore simulato. Il testo di sostituzione di ADR-013 non le tocca, e vanno allineate insieme a esso:

1. **§ *Nuove Direzioni Scoperte***, «Il sidecar non è una difesa, è un'interfaccia»: «la sua correttezza non si dimostra leggendo una specifica ma con un round-trip su strumenti reali, **incluso uno che non si coordina**». Il cancello n°3 non ha usato strumenti reali: ha misurato il protocollo di scrittura con uno scrittore simulato, coordinato e non coordinato. Proposta: «la correttezza del protocollo di scrittura non si dimostra leggendo una specifica ma misurandolo contro uno scrittore che non si coordina; la lettura da parte degli strumenti reali resta un rischio dichiarato».
2. **NFR-I9**, «L'interoperabilità con Bridge, Lightroom, darktable e digiKam è un **obiettivo verificato da test di round-trip reali** (cancello n°3)». Il cancello n°3 non la verifica (§ *Interoperabilità non misurata*). Proposta: «L'interoperabilità con Bridge, Lightroom, darktable e digiKam è un **obiettivo non verificato**: il cancello n°3 ha misurato il protocollo di scrittura con uno scrittore simulato, non la lettura da parte di quegli strumenti. Non è una proprietà che il formato garantisca».
