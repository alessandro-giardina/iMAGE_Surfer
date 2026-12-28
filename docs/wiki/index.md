# Project Wiki

## Architecture

* [Mappa dei contesti](architecture/context-map.md) - Confini logici di iMAGE Surfer; il catalogo della cartella è il primo candidato con comportamento di prodotto, nessun contesto delimitato è dimostrato, le altre aree previste dal PRD sono registrate come non risolte, ADR-009, ADR-007, ADR-011, ADR-012 e ADR-013 sono chiusi dai quattro cancelli di Tappa 0 e nessun ADR resta provvisorio. _State: generated._

## Decisions

* [Identità dei file dalle primitive di sistema, misurata per classe di volume](decisions/file-identity-primitives.md) - ADR-011 emendato dal cancello n°2; identità su identificatore di file e identificatore di documento (documentId + fileId) qualificati dall'UUID del volume, con l'identificatore di documento assente su ExFAT e SMB, l'identificatore di file non dichiarato persistente su ExFAT, nessuna primitiva che regga lo spostamento su un altro volume e la matrice di FR-054 ripubblicata per classe. _State: reviewed._
* [Lotti di operazioni su file recuperabili con esiti dichiarati](decisions/recoverable-file-batches.md) - ADR-007 emendato dal cancello n°4; lotti recuperabili e non atomici con sei esiti dichiarati, i cinque del PRD con «compensato» ridefinito più «interrotto prima di agire», ed errori classificati per ambito, con tre classi sistemiche che sospendono il lotto e cinque locali che fanno saltare il file. _State: reviewed._
* [Binario universale, Apple Silicon come piattaforma di riferimento](decisions/universal-binary-platform.md) - ADR-017 dal PRD 1.7; un solo binario arm64 e x86_64 con macOS 15 come minimo, API successive solo dietro un controllo di disponibilità con alternativa, prestazioni su Intel non misurate e verifica su hardware Intel con un job a ogni push di codice, più i tre job completi su richiesta, ogni settimana e sui tag. _State: evidence-changed._
* [Osservazione della cartella per classe di volume](decisions/volume-class-observation.md) - ADR-012 emendato dal cancello n°2; notifiche su APFS locale ed esterno APFS con supporto completo, notifiche su Google Drive, notifiche più riconciliazione periodica su SMB e aggiornamento manuale su ExFAT, con le ultime tre classi a supporto limitato, identificatore d'evento legato all'UUID del volume e a quello dell'archivio, e cronologia perduta che non si annuncia con alcun flag. _State: reviewed._
* [Ammissione del lavoro con stime calibrate e banda di ritenzione](decisions/work-admission-budget.md) - Code specializzate per tipo sotto budget comune, con stime al p95 per cella calibrate dal cancello n°1, riserva fissa per tipo di lavoro, limite per singolo elemento e banda di ritenzione 0,5/1,0 schermate. _State: reviewed._
* [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](decisions/xmp-sidecar-write-protocol.md) - ADR-013 emendato dal cancello n°3; giudizi in foto.jpg.xmp con lo scarto come xmp:Label = Reject indipendente dalle stelle e l'etichetta di terzi conservata nel sidecar stesso, controllo della versione per campi del giudizio e sostituzione per scambio (renamex_np con RENAME_SWAP), che contro uno scrittore non coordinato copre P1 al controllo, P2 alla sostituzione e P3 alla verifica, mentre P4 è rilevato solo all'accesso successivo. _State: reviewed._

## Domains

* [Catalogo della cartella](domains/folder-catalog.md) - Che cosa contiene la cartella aperta - immagini, file collegati e altri elementi - e come una cartella si apre, si sostituisce e si chiude; classificazione dal solo tipo di sistema, senza aprire alcun file. _State: generated._

## Engineering

* [Mappa del codice](engineering/code-map.md) - Crosswalk fisico da domini a codice; un target applicativo sottile sotto App e sette pacchetti di prodotto sotto Packages, di cui Catalog e Access con il primo comportamento, DesignSystem con i componenti condivisi e quattro con il solo marcatore del modulo, accanto ai quattro banchi di verifica usa-e-getta dei cancelli n°1, n°2, n°3 e n°4, fuori da ogni dominio di prodotto. _State: generated._

## Operations

* [Sviluppo e operatività](operations/development.md) - Build, test, esecuzione e distribuzione di iMAGE Surfer; esiste la toolchain di prodotto - progetto Xcode sopra sette pacchetti SPM, comando unico Scripts/build-and-test.sh, Scripts/lint.sh e CI su GitHub Actions con un job Intel a ogni push di codice e i tre job completi su richiesta, ogni settimana e sui tag - accanto alle toolchain SwiftPM dei banchi dei cancelli tecnici sotto Spikes/. _State: generated._

## Project

* [iMAGE Surfer](overview.md) - Applicazione macOS nativa per browsing, triage e riorganizzazione di immagini in cartelle; stato attuale del repository, con la prima funzione di prodotto - aprire una cartella ed elencarne le immagini - accanto ai banchi dei cancelli, e ambito della mappa. _State: generated._

## References

* [PRD di iMAGE Surfer](references/prd.md) - Documento di requisiti di prodotto di iMAGE Surfer, dalla sessione di inception del 2026-08-24, dalle tre revisioni architetturali esterne, dalla revisione 1.4 sulle decisioni di ADR-013, dalle revisioni 1.5 e 1.6 che recepiscono gli esiti dei quattro cancelli tecnici, dalla revisione 1.7 sul binario universale (ADR-017) e dalla revisione 1.8 sui trigger della pipeline; unica fonte dell'intento in assenza di codice di prodotto. _State: reviewed._
