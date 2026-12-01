# Project Wiki

## Architecture

* [Mappa dei contesti](architecture/context-map.md) - Confini logici di iMAGE Surfer; nessun contesto è evidenziato da codice di prodotto, le dodici aree previste dal PRD sono registrate come non risolte, ADR-009, ADR-007, ADR-011 e ADR-012 sono chiusi dai cancelli n°1, n°4 e n°2 e resta provvisorio il solo ADR-013. _State: generated._

## Decisions

* [Identità dei file dalle primitive di sistema, misurata per classe di volume](decisions/file-identity-primitives.md) - ADR-011 emendato dal cancello n°2; identità su identificatore di file e identificatore di documento (documentId + fileId) qualificati dall'UUID del volume, con l'identificatore di documento assente su ExFAT e SMB, l'identificatore di file non dichiarato persistente su ExFAT, nessuna primitiva che regga lo spostamento su un altro volume e la matrice di FR-054 ripubblicata per classe. _State: generated._
* [Lotti di operazioni su file recuperabili con esiti dichiarati](decisions/recoverable-file-batches.md) - ADR-007 emendato dal cancello n°4; lotti recuperabili e non atomici con sei esiti dichiarati, i cinque del PRD con «compensato» ridefinito più «interrotto prima di agire», ed errori classificati per ambito, con tre classi sistemiche che sospendono il lotto e cinque locali che fanno saltare il file. _State: evidence-changed._
* [Osservazione della cartella per classe di volume](decisions/volume-class-observation.md) - ADR-012 emendato dal cancello n°2; notifiche su APFS locale ed esterno APFS con supporto completo, notifiche su Google Drive, notifiche più riconciliazione periodica su SMB e aggiornamento manuale su ExFAT, con le ultime tre classi a supporto limitato, identificatore d'evento legato all'UUID del volume e a quello dell'archivio, e cronologia perduta che non si annuncia con alcun flag. _State: generated._
* [Ammissione del lavoro con stime calibrate e banda di ritenzione](decisions/work-admission-budget.md) - Code specializzate per tipo sotto budget comune, con stime al p95 per cella calibrate dal cancello n°1, riserva fissa per tipo di lavoro, limite per singolo elemento e banda di ritenzione 0,5/1,0 schermate. _State: reviewed._

## Engineering

* [Mappa del codice](engineering/code-map.md) - Crosswalk fisico da domini a codice; tutto il codice del repository sta nei tre banchi di verifica usa-e-getta dei cancelli n°1, n°2 e n°4, fuori da ogni dominio di prodotto, quindi la mappa dei domini è vuota. _State: generated._

## Operations

* [Sviluppo e operatività](operations/development.md) - Build, test, esecuzione e distribuzione previsti per iMAGE Surfer; esistono solo le toolchain SwiftPM dei banchi dei cancelli tecnici sotto Spikes/, nessuna toolchain di prodotto né integrazione continua. _State: generated._

## Project

* [iMAGE Surfer](overview.md) - Applicazione macOS nativa per browsing, triage e riorganizzazione di immagini in cartelle; stato attuale del repository e ambito della mappa. _State: generated._

## References

* [PRD di iMAGE Surfer](references/prd.md) - Documento di requisiti di prodotto di iMAGE Surfer, dalla sessione di inception del 2026-08-24 e dalle tre revisioni architetturali esterne; unica fonte dell'intento in assenza di codice. _State: generated._
