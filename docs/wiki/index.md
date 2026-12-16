# Project Wiki

## Architecture

* [Mappa dei contesti](architecture/context-map.md) - Confini logici di iMAGE Surfer; nessun contesto è evidenziato da codice di prodotto, le dodici aree previste dal PRD sono registrate come non risolte, ADR-009, ADR-007, ADR-011, ADR-012 e ADR-013 sono chiusi dai quattro cancelli di Tappa 0 e nessun ADR resta provvisorio. _State: evidence-changed._

## Decisions

* [Identità dei file dalle primitive di sistema, misurata per classe di volume](decisions/file-identity-primitives.md) - ADR-011 emendato dal cancello n°2; identità su identificatore di file e identificatore di documento (documentId + fileId) qualificati dall'UUID del volume, con l'identificatore di documento assente su ExFAT e SMB, l'identificatore di file non dichiarato persistente su ExFAT, nessuna primitiva che regga lo spostamento su un altro volume e la matrice di FR-054 ripubblicata per classe. _State: reviewed._
* [Lotti di operazioni su file recuperabili con esiti dichiarati](decisions/recoverable-file-batches.md) - ADR-007 emendato dal cancello n°4; lotti recuperabili e non atomici con sei esiti dichiarati, i cinque del PRD con «compensato» ridefinito più «interrotto prima di agire», ed errori classificati per ambito, con tre classi sistemiche che sospendono il lotto e cinque locali che fanno saltare il file. _State: reviewed._
* [Osservazione della cartella per classe di volume](decisions/volume-class-observation.md) - ADR-012 emendato dal cancello n°2; notifiche su APFS locale ed esterno APFS con supporto completo, notifiche su Google Drive, notifiche più riconciliazione periodica su SMB e aggiornamento manuale su ExFAT, con le ultime tre classi a supporto limitato, identificatore d'evento legato all'UUID del volume e a quello dell'archivio, e cronologia perduta che non si annuncia con alcun flag. _State: reviewed._
* [Ammissione del lavoro con stime calibrate e banda di ritenzione](decisions/work-admission-budget.md) - Code specializzate per tipo sotto budget comune, con stime al p95 per cella calibrate dal cancello n°1, riserva fissa per tipo di lavoro, limite per singolo elemento e banda di ritenzione 0,5/1,0 schermate. _State: reviewed._
* [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](decisions/xmp-sidecar-write-protocol.md) - ADR-013 emendato dal cancello n°3; giudizi in foto.jpg.xmp con lo scarto come xmp:Label = Reject indipendente dalle stelle e l'etichetta di terzi conservata nel sidecar stesso, controllo della versione per campi del giudizio e sostituzione per scambio (renamex_np con RENAME_SWAP), che contro uno scrittore non coordinato copre P1 al controllo, P2 alla sostituzione e P3 alla verifica, mentre P4 è rilevato solo all'accesso successivo. _State: reviewed._

## Engineering

* [Mappa del codice](engineering/code-map.md) - Crosswalk fisico da domini a codice; tutto il codice del repository sta nei quattro banchi di verifica usa-e-getta dei cancelli n°1, n°2, n°3 e n°4, fuori da ogni dominio di prodotto, quindi la mappa dei domini è vuota. _State: evidence-changed._

## Operations

* [Sviluppo e operatività](operations/development.md) - Build, test, esecuzione e distribuzione previsti per iMAGE Surfer; esistono solo le toolchain SwiftPM dei banchi dei cancelli tecnici sotto Spikes/, nessuna toolchain di prodotto né integrazione continua. _State: evidence-changed._

## Project

* [iMAGE Surfer](overview.md) - Applicazione macOS nativa per browsing, triage e riorganizzazione di immagini in cartelle; stato attuale del repository e ambito della mappa. _State: evidence-changed._

## References

* [PRD di iMAGE Surfer](references/prd.md) - Documento di requisiti di prodotto di iMAGE Surfer, dalla sessione di inception del 2026-08-24, dalle tre revisioni architetturali esterne, dalla revisione 1.4 sulle decisioni di ADR-013, dalle revisioni 1.5 e 1.6 che recepiscono gli esiti dei quattro cancelli tecnici e dalla revisione 1.7 sul binario universale (ADR-017); unica fonte dell'intento in assenza di codice di prodotto. _State: generated._
