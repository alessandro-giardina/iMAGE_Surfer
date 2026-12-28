---
type: operations
title: Sviluppo e operatività
description: Build, test, esecuzione e distribuzione di iMAGE Surfer; esiste la toolchain di prodotto - progetto Xcode sopra sette pacchetti SPM, comando unico Scripts/build-and-test.sh, Scripts/lint.sh e CI su GitHub Actions con un job Intel a ogni push di codice e i tre job completi su richiesta, ogni settimana e sui tag - accanto alle toolchain SwiftPM dei banchi dei cancelli tecnici sotto Spikes/
status: generated
sources:
    - path: iMAGESurfer.xcodeproj
      role: implementation
    - path: Packages
      role: implementation
    - path: Scripts
      role: implementation
    - path: .github/workflows/ci.yml
      role: implementation
    - path: .github/workflows/full.yml
      role: implementation
    - path: .swiftlint.yml
      role: implementation
    - path: Tests/Fixtures
      role: verification
    - path: .swift-format
      role: implementation
    - path: Spikes/01-scale-memory
      role: implementation
    - path: Spikes/02-fsevents-identity
      role: implementation
    - path: Spikes/03-xmp-roundtrip
      role: implementation
    - path: Spikes/04-crash-recovery
      role: implementation
    - path: docs/PRD.md
      role: product-intent
---
# Sviluppo e operatività

<!-- archetipo:wiki section=state -->

## Stato attuale

Nel repository coesistono due toolchain distinte: quella del prodotto, descritta qui sotto e nella sezione sul build, e quella dei banchi dei cancelli.

**Esiste una toolchain per il materiale dei cancelli.** Il banco di misura del cancello n°1 è un pacchetto SwiftPM, `Spikes/01-scale-memory/`, senza dipendenze esterne. Ha un comando di build, un comando di test e un banco da eseguire:

```sh
swift build --package-path Spikes/01-scale-memory
swift test  --package-path Spikes/01-scale-memory
swift run   --package-path Spikes/01-scale-memory gen-dataset --profile full
swift run   --package-path Spikes/01-scale-memory bench <sottocomando> --profile full
```

I sottocomandi di `bench` sono `first-screen`, `selection-latency`, `retention-band`, `scroll-memory` e `item-cost`. La sequenza completa, con prerequisiti e tempi, è in `Spikes/01-scale-memory/PROCEDURE.md`. I comandi si lanciano dalla radice del repository. Un `swift build` senza `--package-path` fallisce, perché la radice non ha un manifest.

Il banco del cancello n°4 è un secondo pacchetto SwiftPM, `Spikes/04-crash-recovery/`, anch'esso senza dipendenze esterne e senza dipendenze da `Spikes/01-scale-memory`. Dalla radice del repository:

```sh
swift build --package-path Spikes/04-crash-recovery
swift test  --package-path Spikes/04-crash-recovery
Spikes/04-crash-recovery/.build/debug/crashbench setup
Spikes/04-crash-recovery/.build/debug/crashbench run-matrix --profile full
```

- Si usa il binario `crashbench` e non `swift run`, che riformula lo stato di uscita: l'arresto deve restare visibile come stato 137 (`SIGKILL`). Il binario risolve fixture, dati ed esecuzioni dalla posizione dei propri sorgenti, quindi funziona anche dalla radice; i percorsi relativi della procedura presuppongono invece `Spikes/04-crash-recovery/`.
- `swift test` monta più volumi di prova in parallelo, e va lanciato con un timeout di almeno 600 s.
- La sequenza completa, con prerequisiti e tempi, è in `Spikes/04-crash-recovery/PROCEDURE.md`: dimostrazione manuale di un punto (arresto, stato, recupero, perturbazione e decisione dell'utente), matrice completa in un solo comando o in parti unite da `crashbench combine-matrix`, e chiusura con `crashbench teardown`.
- **Prerequisito:** un'immagine disco APFS creata con `diskutil image`, incluso nel sistema, senza `sudo` e senza `hdiutil`, che su macOS 27.2 è deprecato. `crashbench setup` crea l'immagine se manca (`.data/work.asif`, formato ASIF, 64 MB, volume `CrashBench`) e la monta con `--nobrowse` sotto `.data/mnt`; `crashbench teardown` la espelle.
- Il Cestino usato è quello del volume di lavoro, `.data/mnt/.Trashes/<uid>`, non quello dell'utente, che il banco non tocca mai.

Il banco del cancello n°2 è un terzo pacchetto SwiftPM, `Spikes/02-fsevents-identity/`, senza dipendenze esterne e senza dipendenze dagli altri due banchi: le parti riprese sono copiate, non importate. Si costruisce con la toolchain Swift 6 dei Command Line Tools, senza Xcode. Dalla radice del repository:

```sh
swift build --package-path Spikes/02-fsevents-identity
swift test  --package-path Spikes/02-fsevents-identity
B=Spikes/02-fsevents-identity/.build/debug/fsbench
$B check-volumes
$B run-all
$B combine Spikes/02-fsevents-identity/runs/*.json
```

- Si usa il binario `fsbench` attraverso la variabile `B`, come fa la procedura, e tutto si lancia nella **stessa finestra di terminale**:
  - le prove manuali stampano righe `AZIONE` e attendono che l'operatore agisca;
  - `B` e la password di SMB valgono solo nella finestra in cui sono state definite.
- La sequenza completa è in `Spikes/02-fsevents-identity/PROCEDURE.md`:
  1. `configure` per ogni classe di volume;
  2. `check-volumes`, che deve stampare una riga `VOLUME … guardia=ok` per ognuna delle cinque classi;
  3. le prove automatiche con `run-all`;
  4. le prove manuali `remote-change`, `unplug-cycle` ed `erase-history`, quest'ultima per ultima perché cancella la partizione;
  5. l'unione dei parziali con `combine`;
  6. la chiusura con `teardown --all`.
- `swift test` dura circa 2–3 minuti e monta immagini disco di prova sotto `.data/tests/`, che espelle da sé. Va lanciato con un timeout di almeno 600 s.
- **Durata della misura completa**, da `RESULT.md` § *Configurazione*, sottosezione *Esecuzione*:
  - le prove automatiche di quattro classi sono durate circa 26 minuti;
  - quelle di Google Drive, rieseguite dopo una correzione dello strumento, circa 14 minuti;
  - le prove manuali circa 16 minuti.

  `PROCEDURE.md` stima per `run-all` da una a due ore, dominate dagli smontaggi e dai rimontaggi.
- **Prerequisiti operativi**, predisposti una volta seguendo `PROCEDURE.md`:
  - **un disco USB fisico dedicato e cancellabile**, da almeno 1 GB. L'operatore lo partiziona in `SPIKE02APFS` (APFS) e `SPIKE02EXFA` (ExFAT), e la partizione cancella il disco per intero. Il nome ExFAT è troncato perché macOS limita a 11 caratteri il nome di un volume ExFAT. La guardia accetta i due volumi solo se il disco fisico è esterno e non è un'immagine disco;
  - **Condivisione file di macOS con SMB**, montata in loopback da `127.0.0.1`. Il montaggio si autentica con la password dell'account, che si esporta nella shell come `SPIKE02_SMB_PASSWORD` con `read -rs`: mai sulla riga di comando né in un file. La chiusura disattiva di nuovo la condivisione;
  - **Google Drive per desktop** con un account personale e *Il mio Drive* in modalità streaming. Il percorso della cartella contiene l'account, e sta solo nella configurazione locale non versionata;
  - **i permessi di macOS per l'app da cui si lancia il banco**, Terminale o VS Code: *File e cartelle* per i file di Google Drive e per i *Volumi di rete*, e *Automazione* per controllare Google Drive, che il banco chiude e riapre da sé. Se una richiesta è stata negata, macOS non la ripropone e serve l'Accesso completo al disco per quell'app.

Il banco del cancello n°3 è un quarto pacchetto SwiftPM, `Spikes/03-xmp-roundtrip/`, senza dipendenze esterne e senza dipendenze dagli altri tre banchi: le parti riprese sono copiate, non importate. Contiene due eseguibili: `xmpbench`, il banco, che fa la parte dell'app, e `xmpwriter`, lo **scrittore simulato** che il banco avvia come processo separato. Dalla radice del repository:

```sh
swift build --package-path Spikes/03-xmp-roundtrip
swift test  --package-path Spikes/03-xmp-roundtrip
Spikes/03-xmp-roundtrip/.build/debug/xmpbench verify-fixtures
Spikes/03-xmp-roundtrip/.build/debug/xmpbench interference --mode non-coordinata --repetitions 3
Spikes/03-xmp-roundtrip/.build/debug/xmpbench run-all --repetitions 20
```

- I binari risolvono fixture, dati ed esecuzioni dalla posizione dei propri sorgenti. Il banco trova `xmpwriter` accanto a sé, e `XMPWRITER_PATH` lo sostituisce. `PROCEDURE.md` abbrevia il percorso di `xmpbench` con la variabile `B`, da ridefinire in ogni nuova finestra di terminale.
- `swift test` ricostruisce anche `xmpbench` e `xmpwriter`, perché i test di integrazione li eseguono, e dura circa 20 s. Le sue esecuzioni usano directory temporanee sotto `.data/tests/`, mai `runs/` né `measurements/`.
- `verify-fixtures` esce con 1, nominando il file, se una fixture diverge da `fixtures/MANIFEST.json` o se c'è un file non elencato. Ogni esecuzione di misura lo ripete da sé.
- La sequenza completa è in `Spikes/03-xmp-roundtrip/PROCEDURE.md`:
  1. build, test e verifica delle fixture;
  2. la dimostrazione manuale: prove di andata e ritorno con `roundtrip`, poi lo scrittore simulato coordinato e non coordinato con `interference`;
  3. la misura completa con `run-all`, e la copia **a mano** del JSON da `runs/` a `measurements/`;
  4. la chiusura.
- **Prerequisiti:**
  - il repository su un **disco interno APFS**: il banco lavora sotto `Spikes/03-xmp-roundtrip/.data/`, sullo stesso volume, e la strategia `swap` usa `renamex_np(…, RENAME_SWAP)`, che APFS offre;
  - **nessun `sudo`**, nessun volume esterno, nessuna rete, nessun permesso di sistema da concedere;
  - nessuno strumento reale: Bridge, Lightroom, darktable e digiKam non si installano e non si aprono.
- **Durata della misura completa**, da `RESULT.md` § *Configurazione*: 55,2 s, in un'unica esecuzione di `xmpbench run-all --repetitions 20 --unknown-trials 20 --grace-ms 200`, che esplicita i valori predefiniti del comando sopra. `PROCEDURE.md` stima circa un minuto.

**Esiste la toolchain del prodotto, con la prima funzione costruita sopra.** Dalla spec US-005 il repository contiene:

- il progetto `iMAGESurfer.xcodeproj`, scritto a mano, con il target applicativo sottile sotto `App/` e lo schema condiviso `iMAGESurfer`;
- sette pacchetti SPM locali sotto `Packages/`, ciascuno con una suite Swift Testing;
- il comando unico di build e test `Scripts/build-and-test.sh` e il lint `Scripts/lint.sh`;
- le pipeline `.github/workflows/ci.yml`, a ogni push di codice, e `.github/workflows/full.yml`, la pipeline completa, che coprono **solo** lint, build dei pacchetti, test, build dell'app e build universale.

L'app apre una cartella e ne mostra le immagini in una griglia, senza anteprime: [Catalogo della cartella](/domains/folder-catalog.md). Il resto della pipeline del PRD (test di interfaccia, lunga durata, iniezione di arresti, corpus malformato, firma e `.dmg`) e tutto ciò che segue sul prodotto oltre a questa funzione restano **prescritti dal PRD**, da verificare quando esisteranno: [PRD di iMAGE Surfer](/references/prd.md).

**Precedenza dichiarata dal PRD.** La costruzione completa è subordinata a quattro **cancelli tecnici** (Tappa 0), che vivranno sotto `Spikes/` insieme al proprio dataset, alla procedura di generazione e all'esito scritto:

| # | Cancello | ADR che può invalidare |
|---|---|---|
| 1 | Prestazioni e memoria su 50.000 file, su dataset e hardware dichiarati — **concluso**: esito in `Spikes/01-scale-memory/RESULT.md`, ADR-009 **emendato** con valori misurati, NFR-P1 confermato, NFR-P9 e NFR-P10 emendati | ADR-009, e con esso NFR-P1, P9, P10 |
| 2 | Eventi e identità su APFS, volume esterno, cartella sincronizzata, volume di rete — con mandato di concludere quali classi richiedono un meccanismo diverso, fino al supporto dichiarato come limitato — **concluso**: esito in `Spikes/02-fsevents-identity/RESULT.md`, ADR-011 e ADR-012 **emendati**. L'identità poggia su identificatore di file e identificatore di documento, qualificati dall'UUID del volume. Il meccanismo di aggiornamento è stabilito per classe di volume; volume esterno ExFAT, cartella sincronizzata (Google Drive) e volume di rete (SMB) sono a **supporto limitato**, e nessuna classe è risultata non supportata. Decisioni: [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) e [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md) | ADR-011, ADR-012 |
| 3 | Protocollo di scrittura XMP con uno **scrittore simulato**, coordinato e non coordinato, senza strumenti reali (revisione 1.4 del PRD) — **concluso**: esito in `Spikes/03-xmp-roundtrip/RESULT.md`, ADR-013 **emendato**. Contro uno scrittore non coordinato, con la sostituzione per scambio (`renamex_np` con `RENAME_SWAP`) il protocollo rileva l'intruso a P1 al controllo della versione, a P2 alla sostituzione e a P3 alla verifica, in 20 ripetizioni su 20; a P4, dopo la verifica, lo rileva solo l'accesso successivo. Con `rename(2)`, come lo scriveva ADR-013, l'intruso a P2 va perso in silenzio in 20 ripetizioni su 20. Interoperabilità con Bridge, Lightroom, darktable e digiKam non misurata. Decisione: [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md) | ADR-013 |
| 4 | Iniezione di arresti in ogni punto di un lotto, per stabilire quale dei **cinque esiti** si raggiunge e quali punti finiscono legittimamente in "bloccato in attesa dell'utente" — **concluso**: esito in `Spikes/04-crash-recovery/RESULT.md`, ADR-007 **emendato** con sei esiti invece di cinque, «interrotto prima di agire» aggiunto e «compensato» ridefinito; finiscono in "bloccato" solo gli errori sistemici incontrati da un passo. Decisione: [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md) | ADR-007 |

Ogni cancello ha mandato esplicito di poter concludere che **qualcosa non è supportabile**: è un esito legittimo e non un fallimento. Con la revisione 1.3 il PRD dichiara chiuse le revisioni dell'architettura sulla carta — le domande rimaste si chiudono misurando.

Il materiale del cancello 1 non è versionabile (50.000 file): il repository ne versiona la procedura di generazione, non i dati.

Del cancello 2 sono versionate:

- la procedura di configurazione dei volumi, `Spikes/02-fsevents-identity/PROCEDURE.md`;
- le fixture minime in `Spikes/02-fsevents-identity/fixtures/`, con il manifest che ne fissa SHA-256 e dimensione;
- l'unica misura citata da `RESULT.md`, in `Spikes/02-fsevents-identity/measurements/`.

Non è mai versionato il contenuto dei volumi di prova: disco USB, cartella di Google Drive, condivisione SMB. Non sono versionati nemmeno `.data/`, che contiene la configurazione locale con il percorso di Drive, la radice locale e il montaggio SMB, e `runs/`.

Il materiale del cancello 4 è invece versionato: le fixture del lotto in `Spikes/04-crash-recovery/fixtures/` e la misura citata da `RESULT.md` in `Spikes/04-crash-recovery/measurements/`. Non sono versionati l'immagine disco e lo stato del banco (`.data/`) né le esecuzioni di scarto (`runs/`).

Anche il materiale del cancello 3 è versionato: le fixture in `Spikes/03-xmp-roundtrip/fixtures/`, con `MANIFEST.json` che ne fissa SHA-256 e dimensione, e la misura citata da `RESULT.md` in `Spikes/03-xmp-roundtrip/measurements/`. Non sono versionati `.data/`, con le copie di lavoro, le copie delle versioni precedenti e gli intrusi conservati, e `runs/`, con i JSON parziali e i log.

<!-- archetipo:wiki section=build -->

## Build

**Prerequisiti.** macOS 15 o successivo, **Xcode 16 o successivo selezionato** con `xcode-select` (non bastano i Command Line Tools: `xcodebuild` e Swift Testing senza `unsafeFlags` richiedono Xcode), SwiftLint installato con `brew install swiftlint`. `swift-format` è quello della toolchain di Xcode (`swift format`). Nessuna variabile d'ambiente, nessun servizio da avviare.

Dalla radice del repository:

```sh
Scripts/build-and-test.sh                 # comando unico: tutte le fasi, nell'ordine
Scripts/build-and-test.sh packages-build  # guardia delle dipendenze, poi build di ogni pacchetto
Scripts/build-and-test.sh packages-test   # test Swift Testing di ogni pacchetto
Scripts/build-and-test.sh app-build       # build Debug dell'app, architettura attiva
Scripts/build-and-test.sh app-universal   # build Release universale arm64 + x86_64, verificata con lipo
Scripts/lint.sh                           # swift-format in modalità lint e SwiftLint
```

- **Comando unico.** `Scripts/build-and-test.sh` senza argomenti (fase `all`) esegue `packages-build`, `packages-test`, `app-build` e `app-universal` in quest'ordine, ed esce con 0 solo se tutte riescono. Funziona da qualsiasi directory e scopre i pacchetti da `Packages/*/Package.swift`, quindi un pacchetto nuovo non richiede di modificarlo. Un argomento sconosciuto stampa l'uso ed esce con 2.
- **App prodotta.** Debug in `build/DerivedData/Build/Products/Debug/iMAGE Surfer.app`; Release universale in `build/DerivedData/Build/Products/Release/iMAGE Surfer.app`. `build/` non è versionata.
- **Diagnostiche come errori.** I pacchetti si compilano con `-Xswiftc -warnings-as-errors` nella fase `packages-build`; il target applicativo dichiara `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` nelle proprie impostazioni: qualsiasi diagnostica, di concorrenza o no, rompe la build. L'impostazione **non** si passa a `xcodebuild` da riga di comando: Xcode 16 la applicherebbe anche ai target dei pacchetti, che compila con `-suppress-warnings`, e fallirebbe con «Conflicting options '-warnings-as-errors' and '-suppress-warnings'». Il progetto dichiara `SWIFT_VERSION = 6.0` e `SWIFT_STRICT_CONCURRENCY = complete`, ogni manifest `swiftLanguageMode(.v6)` su target e test.
- **Guardia delle dipendenze (NFR-S8).** La fase `packages-build` comincia leggendo il manifest valutato di ogni pacchetto (`swift package dump-package`), non il suo testo, e rifiuta con uscita 1, nominando pacchetto e dipendenza: ogni dipendenza remota diversa da `https://github.com/groue/GRDB.swift`, ogni dipendenza da registro e ogni dipendenza locale che non sia un pacchetto fratello sotto `Packages/`. Nel progetto Xcode rifiuta ogni riferimento remoto diverso da GRDB.swift e ogni riferimento locale fuori da `Packages/`. Un manifest che non compila fa fallire la guardia. Nessun pacchetto dipende dal target applicativo.
- **Errori di `xcodebuild` in CI.** Quando una build dell'app fallisce in GitHub Actions, lo script ripete le righe `error:` come annotazioni `::error::`, visibili nella pagina dell'esecuzione e leggibili dall'API pubblica senza aprire il log.
- **Architetture.** Il prodotto è un **binario universale** con macOS 15 come sistema minimo: il progetto dichiara `ARCHS = $(ARCHS_STANDARD)` e `MACOSX_DEPLOYMENT_TARGET = 15.0`, con `ONLY_ACTIVE_ARCH = YES` solo in Debug. La fase `app-universal` esce con 1 se `lipo -archs` sull'eseguibile Release non riporta sia `arm64` sia `x86_64`. Apple Silicon è la piattaforma di riferimento; le API successive a macOS 15 si usano solo dietro `if #available` con un'alternativa funzionante, e `#if arch` solo dove il motivo è l'architettura. Dettaglio e motivazioni in [Binario universale, Apple Silicon come piattaforma di riferimento](/decisions/universal-binary-platform.md).
- **Controllo preliminare in `x86_64` sotto Rosetta.** Dalla directory di un pacchetto:

  ```sh
  cd Packages/<Nome> && xcodebuild test -scheme <Nome> -destination 'platform=macOS,arch=x86_64'
  ```

  Con Xcode 27.3 `swift test --arch x86_64` compila ma non esegue i test, perché l'eseguibile di supporto di Swift Testing è solo `arm64`; `xcodebuild` con la destinazione `x86_64` li esegue sotto Rosetta. È un controllo rapido degli errori di compilazione e di esecuzione in `x86_64`, **non** la prova su hardware Intel, che spetta al job a ogni push della CI, su `macos-15-intel` e alla revisione sul Mac Intel del progetto.
- **Mac Intel del progetto.** Serve per la revisione su hardware Intel (macOS 15 o successivo): si copia l'app Release universale e la si avvia. L'app è firmata ad hoc (`CODE_SIGN_IDENTITY = "-"`): se arriva con l'attributo di quarantena, per esempio via AirDrop, Gatekeeper la blocca, e lo si toglie con `xattr -dr com.apple.quarantine "iMAGE Surfer.app"`.
- **Lint.** `Scripts/lint.sh` esegue `swift format lint --strict --configuration .swift-format` su ogni `*.swift` di `App/` e `Packages/` e poi `swiftlint lint --strict --config .swiftlint.yml`; li esegue entrambi anche se il primo fallisce, esce con 1 se almeno uno segnala una violazione (stampando `percorso:riga:colonna`) e con 2 se SwiftLint manca. Configurazione: rientro di 2 spazi e righe entro 100 colonne; la regola `trailing_comma` di SwiftLint è disattivata perché in conflitto con `swift-format`. `Spikes/` resta fuori dal lint.
- **Confine del filesystem.** La regola SwiftLint `filesystem_only_in_access`, in `.swiftlint.yml`, respinge le API che leggono o scrivono file (`FileManager`, `FileHandle`, `Data(contentsOf:)`, `resourceValues(` e le altre elencate nella regola) in `App/` e `Packages/`. Non si applica a `Packages/Access`, il livello unico di accesso, né alle directory `Tests/` dei pacchetti. Se una spec deve leggere file altrove, la lettura va aggiunta ad `Access`; in alternativa la spec motiva una modifica della regola, senza disattivarla riga per riga.
- **Progetto scritto a mano.** `iMAGESurfer.xcodeproj` usa il formato di Xcode 16 (`objectVersion = 77`) con `App/` come cartella sincronizzata: un file nuovo sotto `App/` non richiede modifiche al progetto. I pacchetti sono collegati come riferimenti locali.
- **Firma.** Firma ad hoc, senza team, senza hardened runtime e senza sandbox (`App/iMAGESurfer.entitlements` è vuoto): firma, notarizzazione e `.dmg` sono fuori dalla Tappa 1.
- **Banchi dei cancelli.** Si costruiscono ancora con i soli Command Line Tools, come descritto nella sezione sullo stato: il loro manifest aggiunge da sé il percorso del plugin delle macro di Swift Testing, e il linker stampa avvisi `search path ... not found` innocui. I pacchetti di prodotto non copiano quel blocco.
- **Previsto dal PRD, non ancora presente.** GRDB.swift, l'unica dipendenza esterna ammessa a tempo di esecuzione, entrerà con il primo archivio SQLite; `coremltools` (Python) servirà **solo** per convertire il modello estetico, mai a tempo di esecuzione.

<!-- archetipo:wiki section=test -->

## Test previsti

**Stato reale.** Le suite del prodotto sono sette, una per pacchetto: `CatalogTests`, `MetadataTests`, `ThumbnailsTests`, `WorkTests`, `AccessTests`, `DerivedCacheTests` e `DesignSystemTests`. Sono suite Swift Testing e si eseguono con `Scripts/build-and-test.sh packages-test`, in locale e in CI. Tre provano comportamento:

- `AccessTests`: elenco e tipo degli elementi di una cartella, senza aprire né modificare alcun file;
- `CatalogTests`: classificazione, conteggi, indicazione e cartella aperta;
- `DesignSystemTests`: le celle della griglia reale, ospitata in una finestra fuori schermo, e le proprietà di `EmptyStateView`.

Le altre quattro provano il solo collegamento del modulo.

**Fixture.** `Tests/Fixtures/mixed-folder/` è una cartella mista versionata, usata da `AccessTests` e `CatalogTests` e dalla dimostrazione di US-006; la composizione è in `Tests/Fixtures/README.md`. Contiene di proposito un `.DS_Store`, ammesso da un'eccezione in `.gitignore`. Il Finder può riscriverlo quando si apre la cartella: `git checkout -- Tests/Fixtures/mixed-folder/.DS_Store` lo ripristina.

**Controllo manuale dell'app.** Il target applicativo non ha test automatici. Dopo `Scripts/build-and-test.sh app-build`, questo comando consegna una cartella all'app come fa il Dock:

```sh
open -a "$PWD/build/DerivedData/Build/Products/Debug/iMAGE Surfer.app" "$PWD/Tests/Fixtures/mixed-folder"
```

Con un file al posto della cartella deve comparire «Trascina una cartella, non un file». XCUITest non è ancora introdotto: entra con la prima spec di navigazione da tastiera, e sul Mac di sviluppo chiede l'autenticazione dell'utente per attivare l'automazione.

Le suite dei banchi sono quattro, una per banco, e tutte si eseguono a mano.

`BenchKitTests`, sotto `Spikes/01-scale-memory`, si esegue con `swift test --package-path Spikes/01-scale-memory`. Copre tre ambiti:

- la statistica delle ripetizioni, il campionatore di memoria e il generatore del dataset;
- l'integrazione del banco su un profilo ridotto;
- la tracciabilità di ogni cifra di `RESULT.md` verso i JSON versionati.

`CrashKitTests`, sotto `Spikes/04-crash-recovery`, si esegue con `swift test --package-path Spikes/04-crash-recovery`. Copre fra l'altro:

- l'idempotenza dei passi: `execute` e `compensate` ripetuti agiscono una volta sola, per ogni tipo di operazione;
- la classificazione degli errori per ambito su errori reali del volume di lavoro, prodotti dalle otto perturbazioni;
- la raggiungibilità dei cinque esiti, asserita sull'istantanea del disco e non sulla riga `ESITO` stampata dal recupero;
- l'arresto per `SIGKILL` sul binario reale `crashbench`, osservato dal processo padre, con il recupero in un nuovo processo;
- la tracciabilità di `RESULT.md` verso la misura versionata in `measurements/`, in entrambe le direzioni.

`ProbeKitTests`, sotto `Spikes/02-fsevents-identity`, si esegue con `swift test --package-path Spikes/02-fsevents-identity` e un timeout di almeno 600 s. Copre fra l'altro:

- le regole pure da cui `RESULT.md` trae le conclusioni: livello di una prova della matrice, combinazione di primitive adottata, meccanismo di aggiornamento per classe;
- lo strumento sul volume interno e su immagini disco di prova APFS ed ExFAT, montate al posto del disco USB. Valgono come classi esterne solo con un'autorizzazione esplicita dei test, `FSBENCH_TEST_ALLOW_VIRTUAL=1`;
- il binario reale `fsbench`, eseguito come processo figlio, con controlli negativi che dimostrano che le guardie possono rifiutare;
- l'assenza dell'account di Google Drive dalla misura versionata;
- la tracciabilità di `RESULT.md` verso la misura versionata in `measurements/`, in entrambe le direzioni.

`XMPKitTests`, sotto `Spikes/03-xmp-roundtrip`, si esegue con `swift test --package-path Spikes/03-xmp-roundtrip`. Copre:

- il pacchetto XMP e il giudizio: nome del sidecar, rating, scarto come `xmp:Label = Reject` con l'etichetta precedente, campi sconosciuti conservati, sidecar malformato mai riscritto;
- il protocollo di scrittura, con i controlli negativi: con `rename(2)` uno scrittore non coordinato a P2 è una perdita silenziosa, con `swap` è rilevato alla sostituzione;
- l'integrazione sui due binari reali, `xmpbench` e `xmpwriter`, eseguiti come processi figli;
- la tracciabilità di `RESULT.md` verso la misura versionata in `measurements/`, in entrambe le direzioni, con l'esito su ADR-013 ricalcolato.

La pipeline di CI esiste ma copre solo lint, build, test dei pacchetti e build dell'app (vedi la sezione sulla distribuzione). XCUITest, **test di lunga durata**, iniezione di arresti e corpus malformato **non sono stati introdotti**: la sessione di lunga durata del cancello (`bench scroll-memory --long-session 60`) si esegue a mano. Ciò che segue è la strategia prescritta per il prodotto.

- Swift Testing per unità e integrazione, con ogni pacchetto SPM testabile senza avviare l'interfaccia.
- XCUITest sui percorsi critici di navigazione da tastiera, che il PRD identifica come contratto d'uso primario e quindi come superficie da coprire con test di interfaccia.
- Fixture versionate nel repository come difesa sui casi limite: raffiche reali, duplicati byte-identici, immagini senza EXIF, HEIC, orientamenti EXIF non standard, sidecar XMP prodotti da strumenti di terze parti.
- **Test di lunga durata** su cartella generata di grandi dimensioni, eseguiti in CI su ramo principale e prima di ogni rilascio, con soglie di fallimento dichiarate su: occupazione di memoria di picco, crescita dell'occupazione nel tempo, e numero di riconciliazioni prodotte da una raffica sintetica di eventi del filesystem. Il PRD li tratta come parte del contratto architetturale (ADR-009, ADR-012) e non come test facoltativi. Il cancello n°2 non ha provato raffiche: `Spikes/02-fsevents-identity/RESULT.md` indica questo test come la prima occasione per misurare le perdite di eventi sotto carico (`UserDropped`, `KernelDropped`).
- **Test di iniezione di arresti** sui lotti di operazioni su file, eseguiti a ogni push: interrompono il lotto in ogni punto e verificano quale degli esiti dichiarati viene raggiunto, cinque nel PRD e sei dopo l'emendamento di ADR-007. Sono la verifica del contratto di ADR-007, che promette **recuperabilità e non atomicità**, e nemmeno la conclusione garantita: la proprietà da testare è che l'app riconosca sempre lo stato raggiunto e sappia nominare ciò che richiede intervento umano.
  - **Stato reale:** il meccanismo esiste come banco del cancello n°4 (`Spikes/04-crash-recovery/`, `crashbench run-matrix`), eseguito a mano e non in integrazione continua.
  - La sua esecuzione a ogni push resta una prescrizione del PRD per la Tappa 3, fuori dall'ambito del cancello.
  - `RESULT.md` (§ *Conseguenze per la costruzione*) chiede di correggere prima il riempimento del volume della perturbazione `G-space-exhausted`, che non è affidabile.
- **Corpus di file malformati** (troncati, corrotti, con intestazioni incoerenti) nei test a ogni push: verifica che nessun file non fidato interrompa il caricamento della cartella. È una delle condizioni a cui ADR-016 subordina l'accettazione del rischio di decodifica in un processo non isolato.

<!-- archetipo:wiki section=runtime -->

## Esecuzione e vincoli operativi

- Applicazione monoprocesso, interamente locale: nessun server, nessun database esterno, nessuna variabile d'ambiente obbligatoria, nessun account.
- **Nessuna rete a tempo di esecuzione.** L'unica connessione ammessa dal PRD è l'eventuale download iniziale del modello estetico, se non incluso nel bundle; la scelta tra bundle e download è un punto aperto dichiarato nel PRD.
- L'app è prevista **senza App Sandbox** ma **senza richiedere l'Accesso completo al disco**: il PRD si affida al consenso contestuale che macOS chiede per le categorie protette e all'accesso concesso aprendo o trascinando una cartella; il FDA resta un'opzione per chi lavora su percorsi insoliti. In sviluppo, compilazioni successive possono invalidare il consenso già concesso — fastidio noto della fase di sviluppo, non dell'app distribuita.
- **Correzione registrata nella 1.3:** le versioni precedenti affermavano che l'assenza di sandbox mettesse "la distribuzione a terzi fuori portata". È falso, ed era un errore propagato per tre versioni. Un `.dmg` notarizzato **è** distribuzione a terzi; la sandbox è il presupposto del **Mac App Store** e dell'isolamento del filesystem. La conseguenza operativa è opposta a quella scritta finora: il canale di distribuzione diretta è utilizzabile dall'MVP e la sua esperienza di installazione va curata.
- **Perimetro di sicurezza.** Il processo è unico, non in sandbox, e interpreta immagini non fidate. ADR-016 accetta e dichiara il rischio per l'MVP a condizioni precise (nessun percorso esegue contenuto, errori di decodifica contenuti al singolo file, corpus di file malformati in CI, hardened runtime e validazione delle librerie) e registra l'isolamento XPC di decodifica e analisi come evoluzione.
- Vincoli di prestazione trattati dal PRD come vincoli e non come obiettivi: prima schermata di anteprime entro 1 secondo su 3.000 immagini, risposta alla navigazione entro 100 ms, nessuna scansione bloccante all'apertura di una cartella, uso di CPU indistinguibile da zero a cartella ferma, un tetto dichiarato all'occupazione di memoria di picco, e una latenza massima dell'aggiornamento della vista anche sotto raffica continua di eventi. Il lavoro non più visibile viene liberato solo **oltre una banda di ritenzione con isteresi**: la cancellazione immediata prescritta dalla revisione precedente è stata rimossa perché su uno scorrimento reale butta via il lavoro appena svolto.
- **Vincoli ora misurati** dal cancello n°1. I valori sono in `Spikes/01-scale-memory/RESULT.md` e valgono per l'hardware lì dichiarato: Apple M1 Pro, 32 GB, non il Mac con meno memoria in target.

  | Vincolo | Valore misurato |
  |---|---|
  | Prima schermata su 3.000 immagini | p95 441,8 ms con la decodifica ridimensionata ImageIO; Quick Look p95 1771,9 ms non regge la soglia di 1 secondo |
  | Spostamento della selezione sotto carico | p95 1,55 ms, nessuno spostamento oltre 100 ms su 200 |
  | Tetto di memoria su 50.000 file | Picco massimo 372,8 MB, tetto dichiarato 560 MB |
  | Sessione di lunga durata | Crescita di 6,75 MB/h (IC95 da 3,19 a 10,32 MB/h). L'assenza di crescita è risultata **non supportabile** ed è sostituita da una pendenza massima di 16 MB/h |
  | Parallelismo e stime per elemento | Stime al p95 per tipo di lavoro, formato e classe, con margine 1,5, riserva fissa per la visione, limite per elemento e banda di ritenzione 0,5/1,0 schermate |

  Il dettaglio della politica è in [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md).
- **Il meccanismo di aggiornamento per classe di volume è misurato** dal cancello n°2, e vale per le cinque realizzazioni di `Spikes/02-fsevents-identity/RESULT.md` § *Configurazione*:
  - notifiche su APFS locale, esterno APFS e Google Drive;
  - notifiche e riconciliazione periodica a 30 s su SMB;
  - aggiornamento manuale su ExFAT.

  Il dettaglio è in [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md).
- **Il protocollo di scrittura del sidecar è misurato** dal cancello n°3, contro uno scrittore simulato e per un volume APFS interno, il solo di `Spikes/03-xmp-roundtrip/RESULT.md` § *Configurazione*:
  - la strategia che regge è la **sostituzione per scambio** (`renamex_np` con `RENAME_SWAP`), con il controllo della versione per campi del giudizio;
  - contro uno scrittore non coordinato copre tre punti della finestra di scrittura: P1 al controllo della versione, P2 alla sostituzione, P3 alla verifica dopo la sostituzione;
  - P4, dopo la verifica, resta fuori dalla scrittura e lo rileva solo l'accesso successivo;
  - ExFAT, SMB e cartelle sincronizzate non sono misurati, e lì `RENAME_SWAP` può non essere disponibile.

  Il dettaglio è in [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md).
- **Vincoli ancora dichiarati, non misurati:**
  - **quiete a riposo**: resta subordinata alla costruzione;
  - **latenza della riconciliazione sotto raffica di eventi**: resta non misurata **anche dopo il cancello n°2**, che non ha provato raffiche né perdite di eventi sotto carico (`RESULT.md` § *Limiti dichiarati*, punto 5). Dipende dalla costruzione e dal test di lunga durata;
  - **aggiornamento del pannello metadati**: resta subordinato alla costruzione. Nessun cancello lo misura: il cancello n°3 riguarda la scrittura del sidecar, non la vista dei metadati.

<!-- archetipo:wiki section=deployment -->

## Distribuzione e integrazione continua

**Pipeline esistente.** Due workflow GitHub Actions richiamano gli stessi script usati in locale.

| Workflow | Quando gira | Job | Passi |
|---|---|---|---|
| `CI` (`.github/workflows/ci.yml`) | a ogni push su un ramo che modifica almeno un file fuori da `docs/`, da `.archetipo/` e dai file `.md` | `intel`, su `macos-15-intel`, Xcode 16, `x86_64` nativo, `timeout-minutes: 15` | `Toolchain`, `Installa SwiftLint`, `Lint`, `Build dei pacchetti`, `Test`, `Build dell'app`, `Build universale` |
| `CI completa` (`.github/workflows/full.yml`) | avvio manuale dalla scheda Actions, ogni lunedì alle 04:00 UTC sull'ultimo commit di `main`, push di un tag `v*` | `latest` su `xcode-27`, Apple Silicon, Xcode più recente; `minimum` su `macos-15`, Xcode 16, la versione minima dichiarata; `intel` su `macos-15-intel` | `latest`: `Toolchain`, `Installa SwiftLint`, `Lint`, `Build dei pacchetti`, `Test`, `Build dell'app`, `Build universale`; `minimum`: `Toolchain`, `Build dei pacchetti`, `Test`, `Build dell'app`; `intel`: gli stessi passi del job a ogni push |

- Un push di sola documentazione non avvia `CI`, e un nuovo push sullo stesso ramo annulla l'esecuzione di `CI` ancora in corso (concorrenza `ci-${{ github.ref }}` con `cancel-in-progress: true`); `CI completa` non si annulla da sola (`cancel-in-progress: false`). Evidenza, US-029: l'esecuzione [50331112363](https://github.com/alessandro-giardina/iMAGE_Surfer/actions/runs/50331112363) del commit `4ae265a` è `cancelled` per il push del commit `83a9078`, e quella di `83a9078`, [50331168816](https://github.com/alessandro-giardina/iMAGE_Surfer/actions/runs/50331168816), è verde con un solo job in 6 min 20 s dalla creazione (job avviato 12 s dopo la creazione dell'esecuzione).
- Motivo: nelle quattro esecuzioni di US-005 con tre job a ogni push, i runner Apple Silicon `xcode-27` e `macos-15` sono rimasti in coda fino all'annullamento in tre esecuzioni su quattro, mentre `macos-15-intel` è sempre partito entro pochi secondi.
- Nessun job seleziona una versione esatta di Xcode: ciascuno usa l'Xcode predefinito dell'immagine. Il passo `Toolchain` stampa versione di Xcode, di Swift e architettura, e **fallisce** se la versione principale di Xcode (27 in `latest`, 16 in `minimum` e in entrambi gli `intel`) o l'architettura (`arm64` in `latest` e `minimum`, `x86_64` negli `intel`) non è quella attesa, così un cambio dell'immagine non lascia verde un job che non prova più ciò che dichiara. Il passo `Installa SwiftLint` stampa la versione installata, che non è fissata.
- Il lint gira a ogni push con lo `swift-format` di Xcode 16 sul runner Intel, e con quello dell'Xcode più recente in locale e nel job `latest` della pipeline completa; con US-029 i due formattatori danno lo stesso verdetto sul codice attuale. L'unica azione esterna è `actions/checkout@v4`; nessuna cache.
- L'esecuzione settimanale e quella sui tag di `CI completa` sono **configurate e non ancora osservate**. GitHub sospende le pianificazioni di un repository pubblico dopo 60 giorni senza attività.
- `macos-15-intel` è l'**ultimo runner Intel** di GitHub, con un ritiro annunciato per il 2027. Il piano di continuità del PRD (ADR-017) è un runner ospitato sul Mac Intel del progetto, **non ancora configurato**.

**Verifica locale prima del push.** Sul Mac Apple Silicon con l'Xcode più recente, dalla radice del repository:

```sh
Scripts/lint.sh
Scripts/build-and-test.sh
```

È l'unica verifica dell'Xcode più recente a ogni cambiamento, perché il job a ogni push usa Xcode 16.

**Gate di chiusura di una spec.** Una spec si chiude con la verifica locale verde, più il job `CI` verde sul commit di chiusura quando quel commit tocca il codice. Un commit di sola documentazione (solo `docs/`, `.archetipo/` o file `.md`) non avvia la pipeline e chiude senza. Un esito di `CI completa` non è richiesto per chiudere, e un suo job annullato per mancanza di runner non blocca.

**Prescritto dal PRD, non ancora presente.** Test di interfaccia sui percorsi a tastiera; su ramo principale e prima di ogni rilascio i test di lunga durata; a ogni push di codice iniezione di arresti e corpus malformato; su tag di versione build Release con hardened runtime, firma, notarizzazione e pubblicazione del `.dmg` (`Scripts/build-dmg.sh`).

- Distribuzione **manuale** come `.dmg` notarizzato, un solo binario universale. Nessun canale di aggiornamento automatico previsto nella prima versione.
- Infrastruttura di destinazione: il Mac dell'utente. Nessuna infrastruttura server, nessun servizio remoto, nessuna telemetria.

## Concetti collegati

- [Panoramica](/overview.md)
- [Mappa del codice](/engineering/code-map.md)
- [Binario universale, Apple Silicon come piattaforma di riferimento](/decisions/universal-binary-platform.md) — ADR-017, la decisione sulle architetture
- [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md) — la decisione chiusa dal cancello n°1
- [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) e [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md) — le decisioni chiuse dal cancello n°2
- [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md) — la decisione chiusa dal cancello n°3
