---
type: code-map
title: Mappa del codice
description: Crosswalk fisico da domini a codice; tutto il codice del repository sta nei quattro banchi di verifica usa-e-getta dei cancelli n°1, n°2, n°3 e n°4, fuori da ogni dominio di prodotto, quindi la mappa dei domini è vuota
status: reviewed
sources:
    - path: Spikes/01-scale-memory
      role: implementation
    - path: Spikes/02-fsevents-identity
      role: implementation
    - path: Spikes/03-xmp-roundtrip
      role: implementation
    - path: Spikes/04-crash-recovery
      role: implementation
    - path: docs
      role: documentation-inventory
coverage:
    - kind: boundary
      path: Spikes
      status: excluded
      note: Banco di verifica usa-e-getta dei cancelli tecnici (oggi Spikes/01-scale-memory, cancello n°1, Spikes/02-fsevents-identity, cancello n°2, Spikes/03-xmp-roundtrip, cancello n°3, e Spikes/04-crash-recovery, cancello n°4), deliberatamente fuori dalla mappa dei domini di prodotto e da non riusare; la conoscenza durevole che ne deriva è in decisions/work-admission-budget, in decisions/file-identity-primitives, in decisions/volume-class-observation, in decisions/xmp-sidecar-write-protocol e in decisions/recoverable-file-batches.
review:
    content_hash: sha256:6bfe426221ae117062dec02c7f8faa6e70ee690ab839ef99fc06e3e5503cd96a
    evidence_revision: 703b2bb80d226a57fca4550a0921ec5a60a5af95
    evidence_hash: sha256:9784e217415b37f5e880986d895043bdc68df99145773d54540140a56dfe9e5f
    reviewed_at: "2026-12-02T19:53:35Z"
---
# Mappa del codice

<!-- archetipo:wiki section=domain-code -->

## Da dominio a codice

**La tabella è vuota perché esiste codice, ma non appartiene a nessun dominio di prodotto.** Il repository contiene la documentazione di prodotto (`docs/PRD.md`) e quattro pacchetti Swift di verifica, ciascuno legato al proprio cancello tecnico: `Spikes/01-scale-memory/`, il banco di misura del cancello n°1, `Spikes/02-fsevents-identity/`, il banco di misura delle primitive di identità e degli eventi del cancello n°2, `Spikes/03-xmp-roundtrip/`, il banco del protocollo di scrittura del sidecar XMP del cancello n°3, e `Spikes/04-crash-recovery/`, il banco di iniezione di arresti del cancello n°4. Ciascun pacchetto ha un manifest SwiftPM, sorgenti, eseguibili propri e una suite di test, ed è materiale di verifica, non codice di prodotto. Non esistono punti di ingresso dell'applicazione, contratti pubblici, schemi di persistenza, automazioni o infrastruttura.

| Dominio | UI | Punti di ingresso | Logica applicativa/dominio | Dati posseduti | Integrazioni | Test | Pagina Wiki |
|---|---|---|---|---|---|---|---|
| — nessun dominio mappato — | — | — | — | — | — | — | — |

La struttura di directory prevista dal PRD (target applicativo Xcode sopra pacchetti SPM locali: `Catalog`, `Metadata`, `Thumbnails`, `Duplicates`, `Quality`, `FileOps`, `IndexStore`, `DesignSystem`) è **intento di progettazione documentato** e continua a non esistere su disco. `Spikes/` non la anticipa: ciascun banco ha una struttura propria, una libreria (`BenchKit`, `ProbeKit`, `XMPKit` o `CrashKit`) più eseguibili, pensata per verificare un cancello e non per essere riusata. Attribuzione: [PRD di iMAGE Surfer](/references/prd.md).

<!-- archetipo:wiki section=shared -->

## Codice condiviso

Nessuno nel prodotto, che non ha ancora codice. Nessuno nemmeno fra i quattro banchi: ciascuno ha la propria libreria, `BenchKit` in `Spikes/01-scale-memory/`, `ProbeKit` in `Spikes/02-fsevents-identity/`, `XMPKit` in `Spikes/03-xmp-roundtrip/` e `CrashKit` in `Spikes/04-crash-recovery/`, e nessuno dipende dagli altri. Le poche parti riprese da un banco precedente sono copiate, non importate: il banco n°4 ha ripreso dal n°1 il blocco del manifest per i soli Command Line Tools e due funzioni di supporto dei test; il banco n°2 ha ripreso dal n°4 lo stesso blocco del manifest, l'impronta dell'host `HostFingerprint` e gli helper dei test che leggono `RESULT.md`; il banco n°3 ha ripreso dal n°2 il blocco del manifest, `HostFingerprint`, `ProcessRunner`, lo schema del manifest delle fixture e gli helper dei test che leggono `RESULT.md`.

Dentro ciascun banco la libreria è condivisa dai suoi eseguibili e dalla sua suite di test: `BenchKit` da `gen-dataset`, `bench` e `BenchKitTests`; `ProbeKit` da `fsbench` e `ProbeKitTests`; `XMPKit` da `xmpbench`, `xmpwriter` e `XMPKitTests`; `CrashKit` da `crashbench` e `CrashKitTests`. È materiale di verifica interno ai banchi e non va condiviso con il prodotto.

<!-- archetipo:wiki section=unmapped -->

## Codice non mappato

Tutto il codice del repository è fuori dalla mappa dei domini, per scelta. Sono quattro banchi di verifica, uno per cancello tecnico:

- `Spikes/01-scale-memory/` — banco di misura del cancello tecnico n°1. È un pacchetto SwiftPM senza dipendenze esterne. Ne fanno parte:
  - la libreria `BenchKit`: campionatore `phys_footprint`, statistica delle ripetizioni, impronta hardware, schema dei risultati e banchi;
  - l'eseguibile `gen-dataset`, che genera il dataset sintetico da 50.000 file;
  - l'eseguibile `bench`, con un sottocomando per misura;
  - la suite `BenchKitTests`, eseguita con Swift Testing.

  È **deliberatamente fuori dalla mappa dei domini** e usa-e-getta: code, cache di anteprime e banda di ritenzione vi esistono nella forma minima che serve a misurarle e non vanno riusate. Il codice è scartabile, la decisione che ha prodotto no. La conoscenza durevole che ne deriva è [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md).

- `Spikes/02-fsevents-identity/` — banco di misura delle primitive di identità dei file e degli eventi FSEvents del cancello tecnico n°2, su cinque classi di volume. È un pacchetto SwiftPM senza dipendenze esterne e senza dipendenze da `Spikes/01-scale-memory/` o da `Spikes/04-crash-recovery/`. Ne fanno parte:
  - la libreria `ProbeKit`: classi di volume e loro guardie, primitive di identità, registratore FSEvents, impronta dell'host, schema del JSON di misura e regole pure che derivano gli esiti;
  - l'eseguibile `fsbench`, con un sottocomando per azione;
  - la suite `ProbeKitTests`, eseguita con Swift Testing, che dipende anche da `fsbench` perché i test di integrazione eseguono il binario reale;
  - le fixture versionate in `fixtures/`, una coppia di immagine e sidecar con il manifest `MANIFEST.json`, e l'unica misura versionata in `measurements/`.

  I dati generati in `.data/` (configurazione locale dei volumi, radice locale, montaggio di rete) e le esecuzioni di scarto in `runs/` non sono versionati. È **deliberatamente fuori dalla mappa dei domini** e usa-e-getta: non anticipa la struttura dei pacchetti del prodotto e non va riusato. Le decisioni durevoli che ne derivano sono [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) e [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md).

- `Spikes/03-xmp-roundtrip/` — banco del protocollo di scrittura del sidecar XMP del cancello tecnico n°3, provato contro uno scrittore simulato coordinato e non coordinato. È un pacchetto SwiftPM senza dipendenze esterne e senza dipendenze da `Spikes/01-scale-memory/`, `Spikes/02-fsevents-identity/` o `Spikes/04-crash-recovery/`. Ne fanno parte:
  - la libreria `XMPKit`: pacchetto XMP analizzato con `XMLDocument`, lettura e modifica del giudizio, inventario dei campi sconosciuti, nome del sidecar `foto.jpg.xmp`, protocollo di scrittura con due strategie di sostituzione (`rename` e `swap`), prove di round-trip e di intrusione e regola pura che deriva l'esito su ADR-013;
  - l'eseguibile `xmpbench`, che fa la parte dell'app, con un sottocomando per azione;
  - l'eseguibile `xmpwriter`, lo scrittore simulato generico, in modalità coordinata o non coordinata, che non imita alcuno strumento reale;
  - la suite `XMPKitTests`, eseguita con Swift Testing, che dipende anche da `xmpbench` e da `xmpwriter` perché i test di integrazione eseguono i binari reali;
  - le fixture versionate in `fixtures/`, dieci file fra immagini e sidecar con il manifest `MANIFEST.json`, e l'unica misura versionata in `measurements/`.

  I dati generati in `.data/` e le esecuzioni di scarto in `runs/` non sono versionati. È **deliberatamente fuori dalla mappa dei domini** e usa-e-getta: non anticipa il pacchetto `Sidecar` del prodotto e non va riusato. La decisione durevole che ne deriva è [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md).

- `Spikes/04-crash-recovery/` — banco di iniezione di arresti del cancello tecnico n°4. È un pacchetto SwiftPM senza dipendenze esterne e senza dipendenze da `Spikes/01-scale-memory/`. Ne fanno parte:
  - la libreria `CrashKit`: volume di lavoro APFS su immagine disco, istantanea del disco, log di intenti, passi idempotenti con la loro compensazione, classificatori degli errori e degli esiti, riconoscimento e recupero in un nuovo processo, matrice degli arresti;
  - l'eseguibile `crashbench`, con un sottocomando per azione;
  - la suite `CrashKitTests`, eseguita con Swift Testing, che dipende anche da `crashbench` perché i test di integrazione eseguono il binario reale;
  - le fixture versionate in `fixtures/`: il lotto di prova `batch.json`, cinque coppie di immagine e sidecar e il manifest `MANIFEST.json`, con SHA-256 e dimensione di ogni file.

  È **deliberatamente fuori dalla mappa dei domini** e usa-e-getta: non anticipa la struttura dei pacchetti del prodotto e non va riusato. In particolare il suo log di intenti è un file JSONL e non prova il contratto di durabilità di `DurableState`. La decisione durevole che ne deriva è [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md).

Il resto del repository è documentazione di prodotto e configurazione di processo:

- `docs/PRD.md` — documento di prodotto, rappresentato come concetto di riferimento [PRD di iMAGE Surfer](/references/prd.md);
- `docs/wiki/` — radice della Wiki, esclusa dall'ispezione per contratto;
- `.archetipo/` e `.claude/` — configurazione di processo e definizioni delle capacità di lavoro, non codice di prodotto.

<!-- archetipo:wiki section=coverage -->

## Copertura

Esistono file sorgente, ma **nessun confine di capacità di prodotto**. `archetipo wiki inspect` restituisce un solo confine, `Spikes`, di tipo `source` con 153 file Swift, e nessun candidato di capacità. Il confine è rappresentato nella voce `coverage` del frontmatter con stato **`excluded`**: contiene i banchi di verifica usa-e-getta dei cancelli tecnici, oggi `Spikes/01-scale-memory/` (cancello n°1), `Spikes/02-fsevents-identity/` (cancello n°2), `Spikes/03-xmp-roundtrip/` (cancello n°3) e `Spikes/04-crash-recovery/` (cancello n°4), deliberatamente fuori dalla mappa dei domini. La conoscenza durevole che ne deriva è in cinque pagine di decisione: [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md), [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md), [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md), [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md) e [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md). Non è registrata nessuna voce di capacità, perché non ce n'è alcuna da rappresentare.

Aree dichiarate come non ispezionate dallo strumento: `Spikes`, di cui viene letto solo un campione rappresentativo dei file. Oggi il campione conta 8 file, tutti della suite `BenchKitTests` di `Spikes/01-scale-memory/`. L'inventario dei test elenca invece le suite di tutti e quattro i banchi, `BenchKitTests`, `ProbeKitTests`, `XMPKitTests` e `CrashKitTests`. Esclusioni riportate: metadati del repository, directory di dipendenze e build, radice della Wiki configurata.

La pagina era ancorata alla radice del progetto perché la sua affermazione centrale era l'assenza di codice. Comparsa la prima directory sorgente reale, l'ancoraggio è stato ristretto a `Spikes/01-scale-memory`; con i banchi successivi si aggiungono `Spikes/04-crash-recovery`, `Spikes/02-fsevents-identity` e `Spikes/03-xmp-roundtrip`, più `docs` per la documentazione. Le directory del codice di prodotto si aggiungeranno quando esisteranno.

## Concetti collegati

- [Panoramica](/overview.md)
- [Mappa dei contesti](/architecture/context-map.md)
- [Sviluppo e operatività](/operations/development.md)
- [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md) — la decisione derivata dal banco del cancello n°1
- [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) — una delle due decisioni derivate dal banco del cancello n°2
- [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md) — l'altra decisione derivata dal banco del cancello n°2
- [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md) — la decisione derivata dal banco del cancello n°3
- [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md) — la decisione derivata dal banco del cancello n°4
