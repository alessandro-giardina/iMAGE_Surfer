---
type: code-map
title: Mappa del codice
description: Crosswalk fisico da domini a codice; un target applicativo sottile sotto App e sette pacchetti di prodotto scheletro sotto Packages, con il solo marcatore del modulo e senza logica di dominio, accanto ai quattro banchi di verifica usa-e-getta dei cancelli n°1, n°2, n°3 e n°4, fuori da ogni dominio di prodotto
status: reviewed
sources:
    - path: App
      role: implementation
    - path: Packages
      role: implementation
    - path: iMAGESurfer.xcodeproj
      role: implementation
    - path: Scripts
      role: implementation
    - path: .github/workflows/ci.yml
      role: implementation
    - path: .github/workflows/full.yml
      role: implementation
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
      path: App
      status: mapped
      pages:
        - engineering/code-map
      note: Target applicativo sottile, solo ciclo di vita e finestra (App/iMAGESurferApp.swift, App/RootView.swift).
    - kind: boundary
      path: Packages
      status: partial
      note: Sette pacchetti scheletro (Catalog, Metadata, Thumbnails, Work, Access, DerivedCache, DesignSystem) con il solo marcatore del modulo e un test; la pagina di dominio nasce con la prima spec che vi aggiunge comportamento. DesignSystem contiene il primo componente condiviso EmptyStateView.
    - kind: boundary
      path: Scripts
      status: mapped
      pages:
        - engineering/code-map
        - operations/development
      note: Automazione di sviluppo, non codice di prodotto - il comando unico di build e test (build-and-test.sh) e il lint (lint.sh), richiamati anche dalla CI.
    - kind: boundary
      path: Spikes
      status: excluded
      note: Banco di verifica usa-e-getta dei cancelli tecnici (oggi Spikes/01-scale-memory, cancello n°1, Spikes/02-fsevents-identity, cancello n°2, Spikes/03-xmp-roundtrip, cancello n°3, e Spikes/04-crash-recovery, cancello n°4), deliberatamente fuori dalla mappa dei domini di prodotto e da non riusare; la conoscenza durevole che ne deriva è in decisions/work-admission-budget, in decisions/file-identity-primitives, in decisions/volume-class-observation, in decisions/xmp-sidecar-write-protocol e in decisions/recoverable-file-batches.
review:
    content_hash: sha256:44876b414fa9a3e5c1d42fc9b1026a25d585d1bfdda726b5ebab53af01c96eb9
    evidence_revision: 63a22d9632cd2b2c5940a569cc96561c2df5a5c2
    evidence_hash: sha256:93a559e4eb388373ac2d89ec4e79aeea91aecb5bd6c6c5fcc3f42137f0c96f1e
    reviewed_at: "2026-12-20T11:06:26Z"
---
# Mappa del codice

<!-- archetipo:wiki section=domain-code -->

## Da dominio a codice

**Esiste lo scheletro del prodotto, ma nessun dominio ha ancora comportamento.** Dalla spec US-005 il repository contiene un target applicativo Xcode sottile (`iMAGESurfer.xcodeproj`, sorgenti sotto `App/`) sopra sette pacchetti SPM locali sotto `Packages/`. Ogni pacchetto ha un manifest proprio, un solo sorgente con il marcatore del modulo (`public enum <Nome>Module`) e una suite Swift Testing che ne prova il collegamento; nessun pacchetto contiene logica di dominio, dati posseduti o integrazioni, e nessuno dipende da un altro. I nomi dei pacchetti sono quelli dei contesti previsti dal PRD, ma **nessun contesto è delimitato dal codice**: vedi [Mappa dei contesti](/architecture/context-map.md).

| Dominio | UI | Punti di ingresso | Logica applicativa/dominio | Dati posseduti | Integrazioni | Test | Pagina Wiki |
|---|---|---|---|---|---|---|---|
| Applicazione (target `iMAGESurfer`) | `App/RootView.swift`: finestra con lo stato vuoto «Nessuna cartella aperta» | `App/iMAGESurferApp.swift` (`@main`, `WindowGroup("iMAGE Surfer")`) | — | — | i sette pacchetti, come prodotti locali | nessuno (XCUITest rinviato) | — |
| Catalogo cartella | — | — | `Packages/Catalog/Sources/Catalog`, solo il marcatore | — | — | `Packages/Catalog/Tests/CatalogTests` | — |
| Metadati | — | — | `Packages/Metadata/Sources/Metadata`, solo il marcatore | — | — | `Packages/Metadata/Tests/MetadataTests` | — |
| Anteprime | — | — | `Packages/Thumbnails/Sources/Thumbnails`, solo il marcatore | — | — | `Packages/Thumbnails/Tests/ThumbnailsTests` | — |
| Ammissione del lavoro | — | — | `Packages/Work/Sources/Work`, solo il marcatore | — | — | `Packages/Work/Tests/WorkTests` | — |
| Accesso al filesystem | — | — | `Packages/Access/Sources/Access`, solo il marcatore | — | — | `Packages/Access/Tests/AccessTests` | — |
| Cache derivata | — | — | `Packages/DerivedCache/Sources/DerivedCache`, solo il marcatore | — | — | `Packages/DerivedCache/Tests/DerivedCacheTests` | — |
| Interfaccia (componenti condivisi) | `Packages/DesignSystem/Sources/DesignSystem/EmptyStateView.swift` | — | `Packages/DesignSystem/Sources/DesignSystem`, marcatore ed `EmptyStateView` | — | — | `Packages/DesignSystem/Tests/DesignSystemTests` | — |

L'elenco dei pacchetti del PRD (§ *Project Structure*) comprende anche `Sidecar`, `Duplicates`, `Quality`, `FileOps` e `DurableState`: **non esistono ancora** e nascono con la prima spec che li usa. Ogni pacchetto si aggiunge come directory sotto `Packages/` con un proprio `Package.swift`; il comando di build e test lo scopre da sé (vedi [Sviluppo e operatività](/operations/development.md)). `Spikes/` non anticipa la struttura del prodotto: ciascun banco ha una struttura propria, una libreria (`BenchKit`, `ProbeKit`, `XMPKit` o `CrashKit`) più eseguibili, pensata per verificare un cancello e non per essere riusata. Attribuzione: [PRD di iMAGE Surfer](/references/prd.md).

<!-- archetipo:wiki section=shared -->

## Codice condiviso

Nel prodotto, un solo componente: `EmptyStateView` di `DesignSystem` (`Packages/DesignSystem/Sources/DesignSystem/EmptyStateView.swift`), lo stato vuoto con titolo e simbolo, usato da `App/RootView.swift`. Il target applicativo dipende dai pacchetti e mai il contrario; nessun pacchetto dipende da un altro. Nessun codice condiviso fra il prodotto e i banchi. Nessuno nemmeno fra i quattro banchi: ciascuno ha la propria libreria, `BenchKit` in `Spikes/01-scale-memory/`, `ProbeKit` in `Spikes/02-fsevents-identity/`, `XMPKit` in `Spikes/03-xmp-roundtrip/` e `CrashKit` in `Spikes/04-crash-recovery/`, e nessuno dipende dagli altri. Le poche parti riprese da un banco precedente sono copiate, non importate: il banco n°4 ha ripreso dal n°1 il blocco del manifest per i soli Command Line Tools e due funzioni di supporto dei test; il banco n°2 ha ripreso dal n°4 lo stesso blocco del manifest, l'impronta dell'host `HostFingerprint` e gli helper dei test che leggono `RESULT.md`; il banco n°3 ha ripreso dal n°2 il blocco del manifest, `HostFingerprint`, `ProcessRunner`, lo schema del manifest delle fixture e gli helper dei test che leggono `RESULT.md`.

Dentro ciascun banco la libreria è condivisa dai suoi eseguibili e dalla sua suite di test: `BenchKit` da `gen-dataset`, `bench` e `BenchKitTests`; `ProbeKit` da `fsbench` e `ProbeKitTests`; `XMPKit` da `xmpbench`, `xmpwriter` e `XMPKitTests`; `CrashKit` da `crashbench` e `CrashKitTests`. È materiale di verifica interno ai banchi e non va condiviso con il prodotto.

<!-- archetipo:wiki section=unmapped -->

## Codice non mappato

Fuori dalla mappa dei domini, per scelta, stanno l'automazione di sviluppo e i quattro banchi di verifica.

Automazione e configurazione di sviluppo, introdotte con US-005, che non sono codice di prodotto:

- `Scripts/build-and-test.sh` — il comando unico di build e test, con la guardia delle dipendenze;
- `Scripts/lint.sh`, con le configurazioni `.swift-format` e `.swiftlint.yml`;
- `.github/workflows/ci.yml` — il job a ogni push di codice, su runner Intel, che richiama gli stessi script;
- `.github/workflows/full.yml` — la pipeline completa a tre job, su avvio manuale, ogni settimana e sui tag di versione (US-029);
- `iMAGESurfer.xcodeproj` — il progetto scritto a mano, con lo schema condiviso `iMAGESurfer`.

Il loro uso è descritto in [Sviluppo e operatività](/operations/development.md).

I quattro banchi di verifica, uno per cancello tecnico:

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

`archetipo wiki inspect` restituisce quattro confini, tutti di tipo `source`, e **nessun candidato di capacità**. Ciascuno è rappresentato nella voce `coverage` del frontmatter:

- `App` — **`mapped`** su questa pagina: il target applicativo sottile, con il solo ciclo di vita e la finestra;
- `Packages` — **`partial`**: i sette pacchetti scheletro sono mappati fisicamente nella tabella qui sopra, ma non hanno comportamento né pagina di dominio, che nascerà con la prima spec che vi aggiunge logica;
- `Scripts` — **`mapped`** su questa pagina e su [Sviluppo e operatività](/operations/development.md): automazione di sviluppo, non codice di prodotto;
- `Spikes` — **`excluded`**: i banchi di verifica usa-e-getta dei cancelli tecnici, `Spikes/01-scale-memory/` (cancello n°1), `Spikes/02-fsevents-identity/` (cancello n°2), `Spikes/03-xmp-roundtrip/` (cancello n°3) e `Spikes/04-crash-recovery/` (cancello n°4), deliberatamente fuori dalla mappa dei domini. La conoscenza durevole che ne deriva è in cinque pagine di decisione: [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md), [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md), [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md), [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md) e [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md).

Aree dichiarate come non ispezionate dallo strumento: `Packages` e `Spikes`, di cui viene letto solo un campione rappresentativo dei file. Esclusioni riportate: metadati del repository, directory di dipendenze e build, radice della Wiki configurata.

La pagina era ancorata alla radice del progetto perché la sua affermazione centrale era l'assenza di codice; comparsi i banchi, l'ancoraggio è passato alle loro directory, più `docs` per la documentazione. Con US-005 si aggiungono le directory del codice di prodotto, `App` e `Packages`, e quelle dell'automazione, `Scripts` e `.github/workflows/ci.yml`, insieme a `iMAGESurfer.xcodeproj`: un pacchetto nuovo sotto `Packages/` rende la pagina interessata senza modificare le fonti. Con US-029 si aggiunge `.github/workflows/full.yml`.

## Concetti collegati

- [Panoramica](/overview.md)
- [Mappa dei contesti](/architecture/context-map.md)
- [Sviluppo e operatività](/operations/development.md)
- [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md) — la decisione derivata dal banco del cancello n°1
- [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) — una delle due decisioni derivate dal banco del cancello n°2
- [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md) — l'altra decisione derivata dal banco del cancello n°2
- [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md) — la decisione derivata dal banco del cancello n°3
- [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md) — la decisione derivata dal banco del cancello n°4
