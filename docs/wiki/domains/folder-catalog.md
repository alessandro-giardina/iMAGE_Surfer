---
type: domain
title: Catalogo della cartella
description: Che cosa contiene la cartella aperta - immagini, file collegati e altri elementi - e come una cartella si apre, si sostituisce e si chiude; classificazione dal solo tipo di sistema, senza aprire alcun file
classification: candidate
status: generated
sources:
    - path: Packages/Catalog
      role: application-domain
    - path: Packages/Access
      role: integration
    - path: App
      role: ui
    - path: Tests/Fixtures/mixed-folder
      role: verification
---
# Catalogo della cartella

<!-- archetipo:wiki section=purpose -->

## Scopo

Il catalogo risponde a due domande: quale cartella è aperta, e quali dei suoi elementi sono immagini da giudicare. Tutto ciò che immagine non è resta fuori dalla griglia ma viene contato, così che l'utente sappia che cosa non sta vedendo.

È il primo dominio di iMAGE Surfer con comportamento di prodotto, introdotto da US-006. La classificazione è `candidate`: il vocabolario e le regole sono nel codice, ma il confine non è ancora dimostrato come contesto autonomo.

<!-- archetipo:wiki section=language -->

## Linguaggio

| Termine | Significato |
|---|---|
| **Cartella aperta** | l'unica cartella che la finestra mostra; il suo nome è il titolo della finestra |
| **Elemento** | un figlio diretto della cartella, file nascosti compresi (`FolderEntry`) |
| **Immagine** | un elemento che non è una directory e il cui tipo di sistema (`UTType`) è conforme a `public.image` (`FolderImage`) |
| **File collegato** | un file chiamato esattamente `<nome di un'immagine presente>.xmp`, per esempio `foto.jpg.xmp` accanto a `foto.jpg`; la convenzione viene dal [protocollo del sidecar](/decisions/xmp-sidecar-write-protocol.md) |
| **Altro elemento** | tutto il resto: `.xmp` orfani, `foto.xmp`, documenti, archivi, `.DS_Store`, sottocartelle, pacchetti, collegamenti simbolici |
| **Indicazione** | il testo sotto la griglia, per esempio «12 immagini · 3 file collegati · 5 altri elementi» (`FolderContents.summary`) |
| **Avviso** | il messaggio di un'apertura non riuscita (`FolderSession.Notice`) |

Il tipo viene dal sistema, che lo ricava dal nome. Ne segue un **limite dichiarato**: un `.jpg` che contiene testo è un'immagine, un `.dat` che contiene un JPEG è un altro elemento.

<!-- archetipo:wiki section=ownership -->

## Responsabilità

Il catalogo decide:

- la classe di ogni elemento e i due conteggi;
- l'ordine delle immagini, per nome come nel Finder (`localizedStandardCompare`);
- il testo dell'indicazione: le immagini compaiono sempre, le altre voci solo se presenti;
- quale cartella è aperta e quale avviso mostrare.

Lo stato vive in memoria in `FolderSession` e finisce con il processo. Il catalogo non possiede dati persistenti e non legge il contenuto dei sidecar: ne usa soltanto il nome.

Identità dei file, osservazione della cartella e ordinamenti scelti dall'utente sono **previsti dal PRD e non esistono**; vedi la [mappa dei contesti](/architecture/context-map.md).

<!-- archetipo:wiki section=contracts -->

## Contratti

- **`FolderReading`** (`Access`) — ciò che il catalogo chiede al filesystem: `isFolder(_:)` e `entries(of:)`. `FolderReader` è la sola realizzazione di prodotto; i test la sostituiscono con un lettore finto.
- **`FolderSession.open(_:)`** — l'unica porta d'ingresso. Riceve un elenco di URL e apre la prima cartella che vi trova. Dialogo ⌘O, trascinamento sulla finestra e icona nel Dock chiamano tutti questa funzione.
- **`FolderSession.close()`** e **`dismissNotice()`** — chiudono la cartella e l'avviso.
- **`FolderContents`** — il risultato in sola lettura che l'app mostra: `images`, `linkedCount`, `otherCount`, `summary`.

`isFolder(_:)` considera un pacchetto (`.app`, `.photoslibrary`) un file, come il Finder, e segue i collegamenti simbolici.

<!-- archetipo:wiki section=flows -->

## Flussi

- **Apertura.** `open` cerca la prima cartella fra gli URL, toglie l'eventuale avviso precedente, ne legge gli elementi, costruisce `FolderContents` e sostituisce la cartella aperta.
- **Ultima richiesta che vince.** Ogni richiesta riceve un numero d'ordine. Una lettura lenta che finisce dopo una richiesta più recente viene scartata.
- **File rifiutato.** Se fra gli URL non c'è una cartella, quella aperta resta com'è e l'avviso è «Trascina una cartella, non un file». Un'apertura già in corso prosegue, e l'avviso resta finché l'utente non lo chiude o non apre un'altra cartella.
- **Cartella illeggibile.** Resta aperta la precedente e l'avviso è «Impossibile leggere la cartella «nome»».
- **Chiusura.** `close` svuota lo stato e scarta un'eventuale apertura in corso.

L'elenco è una fotografia del momento dell'apertura: se la cartella cambia, la griglia non si aggiorna finché non la si riapre.

<!-- archetipo:wiki section=code -->

## Codice

| Ruolo | Dove |
|---|---|
| Interfaccia | `App/RootView.swift` (griglia, indicazione, stati vuoti, trascinamento, avviso); `ImageGridView` in `Packages/DesignSystem` |
| Punti di ingresso | `App/Commands/FolderCommands.swift` (⌘O e ⇧⌘W); `AppDelegate` in `App/iMAGESurferApp.swift` (Dock e `open -a`); `App/Info.plist` (tipi accettati) |
| Regole di dominio | `Packages/Catalog/Sources/Catalog/FolderContents.swift` |
| Stato | `Packages/Catalog/Sources/Catalog/FolderSession.swift` |
| Integrazione | `Packages/Access/Sources/Access/FolderReader.swift` |
| Dati persistenti | nessuno |
| Configurazione | regola `filesystem_only_in_access` in `.swiftlint.yml` |
| Test | `Packages/Catalog/Tests/CatalogTests`, `Packages/Access/Tests/AccessTests`, `Tests/Fixtures/mixed-folder` |

<!-- archetipo:wiki section=invariants -->

## Invarianti

**Imposti da test o lint:**

- nessun file della cartella viene modificato dalla lettura: contenuto, data di modifica e permessi restano identici (`readingLeavesEveryFileUntouched`);
- la classificazione non dipende dal contenuto: un file con permessi `000` conserva il suo tipo (`typesAFileItCannotOpen`);
- le sottocartelle non sono discese e non diventano mai immagini, nemmeno con un nome come `album.jpg`;
- le API del filesystem elencate nella regola `filesystem_only_in_access` non si usano fuori da `Packages/Access`, test esclusi.

**Solo intento:**

- la regola di lint riconosce un elenco di nomi, non ogni possibile accesso al filesystem: un'API che non vi compare passerebbe;
- che i tre gesti diano lo stesso risultato segue dalla funzione comune, ma nessun test automatico prova i gesti;
- la lettura non ha scadenza né annullamento: su un volume che non risponde l'apertura resta in attesa.

<!-- archetipo:wiki section=verification -->

## Verifica

- **Sulla fixture, con il lettore reale:** `mixedFolderFixtureShowsTwelveImagesAndTheCounts` prova titolo, i 12 nomi in ordine e l'indicazione.
- **Regole:** `onlyASidecarNamedAfterAPresentImageIsLinked`, `subfoldersAreOtherItemsEvenWithAnImageName`, `namesFollowTheFinderOrder`, `summaryOmitsEmptyPartsAndUsesTheSingular`.
- **Stato, con un lettore finto:** `aFileLeavesTheOpenFolderAndWarns`, `theLastRequestedFolderWins`, `aFileDroppedDuringAnOpenDoesNotCancelIt`, `anUnreadableFolderKeepsThePreviousOne`.
- **Lettura:** `listsOnlyDirectChildrenIncludingHiddenFiles`, `typesAFileItCannotOpen`, `tellsFoldersFromFilesPackagesAndMissingItems`, `readingLeavesEveryFileUntouched`.

**Limite:** non esiste un test d'interfaccia automatico. Dialogo, trascinamenti, titolo della finestra e avviso si osservano a mano; come eseguire suite e controllo manuale è in [Sviluppo e operatività](/operations/development.md).

## Concetti collegati

- [Mappa dei contesti](/architecture/context-map.md)
- [Mappa del codice](/engineering/code-map.md)
- [Protocollo di scrittura del sidecar XMP, misurato con uno scrittore simulato](/decisions/xmp-sidecar-write-protocol.md)
- [PRD di iMAGE Surfer](/references/prd.md) — FR-001, FR-002, FR-003, FR-018, NFR-S5
