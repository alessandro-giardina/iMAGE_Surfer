---
type: decision
title: Identità dei file dalle primitive di sistema, misurata per classe di volume
description: ADR-011 emendato dal cancello n°2; identità su identificatore di file e identificatore di documento (documentId + fileId) qualificati dall'UUID del volume, con l'identificatore di documento assente su ExFAT e SMB, l'identificatore di file non dichiarato persistente su ExFAT, nessuna primitiva che regga lo spostamento su un altro volume e la matrice di FR-054 ripubblicata per classe
status: reviewed
decision_status: accepted
sources:
    - path: Spikes/02-fsevents-identity/RESULT.md
      role: verification
    - path: Spikes/02-fsevents-identity/measurements/fsprobe-20261201T105053Z-92443ce6.json
      role: verification
    - path: Spikes/02-fsevents-identity/Tests/ProbeKitTests/ResultTraceabilityTests.swift
      role: verification
    - path: Spikes/02-fsevents-identity/Sources/ProbeKit/IdentityTrials.swift
      role: implementation
    - path: Spikes/02-fsevents-identity/Sources/ProbeKit/IdentityCombination.swift
      role: implementation
    - path: Spikes/02-fsevents-identity/Sources/ProbeKit/MatrixRule.swift
      role: implementation
review:
    content_hash: sha256:1b8ca46ef4123e30e2ef5f6c4acd6df92398ca9ca8a2792d6c3701a9136442a2
    evidence_revision: 4a40a0704b3a7555dfe8327bf1145fa43b67fbfe
    evidence_hash: sha256:58e5cae5457bd4ae5edddaa788349233cccdd042a16bd7c8094190376c2c2ba9
    reviewed_at: "2026-12-03T08:06:25Z"
---
# Identità dei file dalle primitive di sistema, misurata per classe di volume

Questa pagina registra come iMAGE Surfer riconosce un file, e quindi a quale file appartengono i giudizi, come chiuso dal cancello tecnico n°2. La fonte di ogni conteggio, verdetto e livello è `Spikes/02-fsevents-identity/RESULT.md`, che li riconduce alla misura versionata `fsprobe-20261201T105053Z-92443ce6` (`testOnly: false`, `invalid: []`). Ogni esito vale per la configurazione dichiarata in § *Configurazione* di quel documento: MacBookPro18,3 con macOS 27.2.1 (build 26B131); una directory sul volume dati interno (`apfs-local`); le partizioni `SPIKE02APFS` (APFS) e `SPIKE02EXFA` (ExFAT) di una chiavetta USB fisica `DataTraveler 3.0` (`external-apfs`, `external-exfat`); Google Drive per desktop in streaming (`sync-gdrive`); una condivisione SMB `SMB_3.0.2` in loopback su 127.0.0.1 (`network-smb`). Le prove automatiche hanno 5 ripetizioni per cella, l'estrazione fisica senza espulsione 3.

<!-- archetipo:wiki section=context -->

## Contesto

Le forze che la decisione deve tenere insieme:

- **ADR-011 era provvisorio.** ADR-015 dichiara provvisori gli ADR-007, 009, 011, 012 e 013 fino all'esito scritto del cancello tecnico corrispondente. Per ADR-011 è il cancello n°2, eventi e identità su APFS locale, volume esterno, cartella sincronizzata e volume di rete. Il PRD la chiama «la domanda aperta più importante del documento», perché da essa dipende la matrice dei casi supportati.
- **La critica a `volume + inode`.** Il *Motivo* di ADR-011 scartava `volume + inode` come «formulazione artigianale al posto di primitive esistenti con proprietà note», e nominava al suo posto identificatore di risorsa, di documento e di volume più i bookmark, «nella combinazione stabilita dal cancello n°2». Nessuna misura diceva quale combinazione reggesse, né su quale classe di volume.
- **Una matrice al posto della promessa.** ADR-011 sostituisce la promessa «i giudizi sopravvivono agli spostamenti esterni» con una matrice esplicita di casi (FR-054), ciascuno supportato, best-effort o non supportato. La matrice è contenuto di prodotto visibile, quindi i suoi livelli devono essere misurati, non dichiarati.
- **Identità e validità sono distinte (FR-091).** L'identità decide a chi appartengono i giudizi; la validità, `mtime + size`, decide che cosa va ricalcolato, e la sua scadenza non tocca mai i giudizi. Questa decisione riguarda solo l'identità.
- **La scelta tocca il modello di dati persistente.** Le chiavi scelte sono quelle a cui il catalogo legherà i giudizi, e la politica attraversa catalogo, sidecar e operazioni su file.

La regola che sceglie la combinazione è stata fissata dal piano prima della misura: è l'insieme **minimo** di primitive che massimizza le celle prova × classe al livello `supportato`; a parità vince l'insieme con meno primitive, poi quello senza identificatore di documento, perché richiede `UF_TRACKED`, poi il primo in ordine lessicografico. **Il 2026-11-29, prima della misura reale, l'utente ha deciso un emendamento della regola:** l'identificatore di volume (`volumeUuid`) è escluso dalle candidate. Sopravvive per costruzione a ogni operazione nello stesso volume e non identifica alcun file: da solo fa risultare `supportato` una riga in cui nessuna identità del file è stata conservata, e in un'esecuzione locale di prova del banco la regola non emendata aveva scelto proprio `["volumeUuid"]`. Le candidate sono quindi le quattro primitive per file, `bookmark`, `documentId`, `fileId` e `resourceId`, cioè 15 sottoinsiemi non vuoti; l'identificatore di volume resta misurato come qualificatore. `RESULT.md` dichiara l'emendamento in § *Regole applicate, e un emendamento deciso prima della misura*, e nessuna regola di `MatrixRule` è stata cambiata dopo la misura.

Il cancello n°2 ha registrato ADR-011 come **emendato**. La decisione descritta qui **sostituisce** la formulazione di ADR-011 nel PRD (`docs/PRD.md`, riga 534). Il testo di sostituzione completo è in `RESULT.md` § *Esito su ADR-011*, sotto *Testo di sostituzione*, ed è stato recepito in `docs/PRD.md` con la revisione 1.6, insieme alla matrice di FR-054 per classe di volume e a NFR-I10. La decisione sul flag `UF_TRACKED` vi è registrata come assunto da validare nella Tappa 2.

<!-- archetipo:wiki section=decision -->

## Decisione

L'identità di un file si costruisce su due chiavi di risorsa che il sistema espone: l'**identificatore di file** (`fileIdentifierKey`, `fileId`) e l'**identificatore di documento** (`documentIdentifierKey`, `documentId`, che esiste solo sui file con il flag `UF_TRACKED`), qualificate dall'**identificatore di volume** (`volumeUUIDStringKey`). Un'associazione fra immagine e giudizio è recuperata per via diretta se il sidecar è accanto all'immagine, oppure se almeno una delle due chiavi coincide sullo stesso volume.

- **Combinazione adottata:** `documentId` + `fileId`, scelta da `IdentityCombination.best` con la regola emendata. Porta 48 delle 60 celle prova × classe a `supportato`, il massimo fra i 15 sottoinsiemi candidati. `documentId` + `resourceId` pareggia a 48 celle e perde lo spareggio lessicografico; la misura che le separa è lo smontaggio, sotto *Alternative valutate*.
- **L'identificatore di risorsa non è una chiave persistita**, perché cambia a ogni smontaggio e rimontaggio. **Il bookmark** resta la forma persistente per ritrovare un percorso, non per dire se il file è lo stesso.
- **La combinazione vale per classe di volume.** Su APFS (locale, esterno, cartella sincronizzata) valgono entrambe le chiavi. Su ExFAT e sul volume di rete l'identificatore di documento non è disponibile, e l'identità poggia sul solo identificatore di file. Su ExFAT il sistema non dichiara persistente l'identificatore di file (`volumeSupportsPersistentIDs = false`, mentre `fileIdentifierKey` coincide con `st_ino`): la sua sopravvivenza in queste prove non è un contratto. Sul volume di rete manca anche l'identificatore di volume.

### Primitive per classe di volume

`k/n` dice in quante ripetizioni su `n` la primitiva sopravvive: `rin` è la rinomina nella stessa cartella (A1), `stesso` lo spostamento sullo stesso volume (A2), `tra` lo spostamento su un altro volume (A3), `smo` lo smontaggio e rimontaggio (A4), `estr` l'estrazione fisica senza espulsione (A5, solo esterni). `n/d` significa che la primitiva è nulla già prima dello scenario in ogni ripetizione; `n/a` che lo scenario non si può eseguire sulla classe. Per `sync-gdrive` lo «smontaggio» è l'analogo dichiarato, Google Drive per desktop chiuso e riaperto.

| Primitiva | APFS locale | Esterno APFS | Esterno ExFAT | Cartella sincronizzata | Volume di rete |
|---|---|---|---|---|---|
| identificatore di risorsa | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 0/5 · estr 0/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 0/5 · estr 0/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 0/5 |
| identificatore di file | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 |
| identificatore di documento | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | n/d in ogni scenario | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | n/d in ogni scenario |
| identificatore di volume | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | n/d in ogni scenario |
| bookmark persistente | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 0/5 · stesso 0/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 |

- **Nessuna primitiva sopravvive allo spostamento su un altro volume**: `tra` è 0/5 per ogni primitiva disponibile su ogni classe.
- **Identificatore di file e di documento** sopravvivono a rinomina, spostamento nello stesso volume, smontaggio ed estrazione su ogni classe in cui sono disponibili.
- **Non supportate** sono tre coppie primitiva × classe, senza alcuna sopravvivenza: l'identificatore di documento su `external-exfat` (23 ripetizioni su 23 `non-disponibile`) e su `network-smb` (20 su 20), l'identificatore di volume su `network-smb` (20 su 20). Nessuna primitiva non misurata le sostituisce.

### Matrice dei casi di FR-054 per classe

Il livello per classe è quello di `MatrixRule.level` con la combinazione adottata: **supportato** se in tutte e 5 le ripetizioni l'associazione si recupera per via diretta (sidecar accanto, oppure almeno una primitiva della combinazione che sopravvive; per la copia, inoltre, identificatori distinti dall'originale); **best-effort** se ci riesce in alcune; **non supportato** altrimenti. Una primitiva `non-disponibile` non conta mai come via diretta.

| Caso | Livello PRD | APFS locale | Esterno APFS | Esterno ExFAT | Cartella sincronizzata | Volume di rete | Esito |
|---|---|---|---|---|---|---|---|
| 1. Rinomina o spostamento eseguiti dall'app | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| 2. Rinomina nella cartella osservata, con sidecar presente accanto | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| 3. Immagine e sidecar spostati insieme in un'altra cartella poi aperta nell'app | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| 4. Salvataggio atomico dell'immagine da un'altra applicazione, sidecar intatto | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| 5. Copia dell'immagine con il suo sidecar | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| 6. Immagine spostata da sola, sidecar lasciato indietro | non supportato | supportato | supportato | supportato | supportato | supportato | spostata |
| 7. Immagine spostata su un altro volume senza sidecar | non supportato | non supportato | non supportato | non supportato | non supportato | non supportato | confermata |
| 8. Immagine con contenuto modificato e sidecar assente | non supportato | supportato | supportato | non supportato | supportato | non supportato | spostata |
| 9. Immagine ritrovata in una cartella già indicizzata, senza sidecar | recupero best-effort | supportato | supportato | supportato | supportato | supportato | spostata |
| 10. Sidecar orfano, immagine corrispondente non trovata | recupero best-effort, segnalato | non supportato | non supportato | non supportato | non supportato | non supportato | spostata |
| Contenuto modificato sul posto, sidecar assente (`M08a`) | non supportato | supportato | supportato | supportato | supportato | supportato | aggiunta |
| Contenuto modificato per sostituzione atomica, sidecar assente (`M08b`) | non supportato | supportato | supportato | non supportato | supportato | non supportato | aggiunta |

- **Righe 1–5 confermate.** Il sidecar è accanto all'immagine in 5 su 5 su ogni classe, e nella copia gli identificatori sono distinti dall'originale in 5 su 5. Su ExFAT e SMB la riga 4 poggia sul solo sidecar: l'identificatore di file è perso in M04a e M04b (0/5).
- **Riga 6 spostata a `supportato`.** Il sidecar resta indietro (accanto 0/5), ma l'identificatore di file sopravvive allo spostamento in 5 su 5 su ogni classe; il sidecar lasciato indietro diventa il caso della riga 10. Su ExFAT la riga poggia sull'identificatore di file non dichiarato persistente.
- **Riga 7 confermata.** Ogni primitiva è persa in 5 su 5 su ogni classe.
- **Riga 8 spostata, e due righe aggiunte.** La modifica sul posto (M08a) conserva l'identificatore di file in 5 su 5 ovunque. La sostituzione atomica (M08b) lo perde in 5 su 5 ovunque; regge l'identificatore di documento, 5 su 5, su APFS locale, esterno APFS e Drive, mentre su ExFAT e SMB non è disponibile. La riga separa APFS da ExFAT e da SMB.
- **Riga 9 spostata a `supportato`.** Lo spostamento fra due cartelle indicizzate dello stesso volume conserva l'identificatore di file in 5 su 5 su ogni classe.
- **Riga 10 `non supportato` per via diretta.** Il recupero per contenuto di FR-055, che non dipende da queste primitive e che il cancello non misura, resta il livello del PRD, «recupero best-effort, segnalato», quando la via diretta non regge.

Nessuna prova ha dato `best-effort` per via diretta: i tre livelli bastano, e le 12 celle non `supportato` sono M07 e M10 su ogni classe e M08b su ExFAT e SMB.

### Il costo di `UF_TRACKED` rispetto a FR-047

L'identificatore di documento esiste solo dopo `chflags(UF_TRACKED)` sul file, e la combinazione adottata lo comprende. È una **scrittura di metadati sul file dell'utente**: non apre l'immagine in scrittura e non ne tocca il contenuto, ma cambia `st_flags` e il `ctime`. FR-047 vieta di aprire in scrittura il file immagine per registrare un giudizio; se impostare il flag sia ammesso è una decisione di prodotto che il cancello **non prende**. Senza il flag l'identificatore di documento non esiste, e la sostituzione atomica di un'altra applicazione (M08b) non è riconoscibile su nessuna classe. Su ExFAT e SMB il flag non si imposta (`UF_TRACKED=no` in 5 su 5 per classe). La misura non osserva se Google Drive sincronizzi il flag.

<!-- archetipo:wiki section=alternatives -->

## Alternative valutate

Le alternative sono quelle fissate dal piano prima della misura; la misura dice che cosa le sostiene o le scarta.

- **(a) Solo bookmark.** È la forma persistente, ma la risoluzione dipende dal volume montato e non dice se dopo una sostituzione atomica il file è ancora lo stesso. La misura lo conferma: il bookmark è perso nella sostituzione atomica (M04a, M04b, M08b) su ogni classe, e su ExFAT non regge nemmeno rinomina e spostamento nello stesso volume (A1 e A2 0/5, «The file doesn't exist»). Non entra nella combinazione adottata; da solo, con la stessa regola applicata alla misura versionata, porterebbe 38 celle `supportato` su 60 invece di 48.
- **(b) Solo identificatore di risorsa.** Per contratto non è persistente fra riavvii, e la sonda della baseline mostrava che la sostituzione atomica lo cambia. La misura conferma entrambe le debolezze: è perso a ogni smontaggio e rimontaggio (A4 0/5 su `external-apfs`, `external-exfat` e `network-smb`; A5 0/3), e nella sostituzione atomica su APFS locale, esterno APFS, Drive e SMB. In coppia con l'identificatore di documento pareggia la combinazione adottata (48 celle), ma è proprio lo smontaggio a separarle: l'identificatore di file sopravvive (A4 5/5, A5 3/3), quello di risorsa no, quindi non può essere la chiave persistita.
- **(c) `volume + inode` artigianale.** Il piano lo teneva come candidato da misurare, non come ipotesi scartata a priori, perché equivale a identificatore di file più UUID del volume. La misura smentisce il *Motivo* di ADR-011: non è un'alternativa artigianale ma la coppia `volumeUUIDStringKey` + `fileIdentifierKey`, esposta dal sistema e misurata come le altre primitive. L'identificatore di file è la metà più robusta della combinazione adottata, e l'UUID del volume resta il suo qualificatore. Come **combinazione** non è adottato: con la regola non emendata `fileId` + `volumeUuid` avrebbe vinto con 49 celle, ma la cella in più è `M08b-ext-modify-atomic` su ExFAT, in cui identificatore di file e di documento sono persi o non disponibili in 5 su 5 e sopravvive soltanto l'UUID del volume, cioè il caso che l'emendamento del 2026-11-29 esclude. Il solo identificatore di file arriva a 45 celle: senza l'identificatore di documento la sostituzione atomica non è riconoscibile su APFS.
- **(d) Hash come identità.** Già escluso dal PRD: due duplicati esatti lo condividono, e calcolarlo costa. Il cancello non lo misura come primitiva; nei casi misurati la via diretta regge o cade per primitive e sidecar, e l'hash resta recupero best-effort su materiale già indicizzato (FR-055).

<!-- archetipo:wiki section=consequences -->

## Conseguenze

**Vantaggi.**

- Il catalogo della Tappa 1 eredita chiavi misurate per classe invece di un'ipotesi: identificatore di file, identificatore di documento quando esiste, identificatore di volume. L'identificatore di risorsa serve solo dentro una sessione di montaggio, il bookmark a ritrovare un percorso.
- La matrice di FR-054 per classe, con le due righe aggiunte, è il contenuto misurato della matrice in interfaccia della Tappa 2. Tre casi che il PRD dava non supportati o best-effort (righe 6, 8 sul posto, 9) reggono per via diretta nello stesso volume.
- Tutte le righe che il PRD dà `supportato` restano tali su ogni classe: nessuna classe è limitata per un arretramento della matrice.

**Svantaggi.**

- La combinazione dipende dalla classe: su ExFAT e SMB l'identità poggia sul solo identificatore di file, e dopo un salvataggio atomico l'associazione regge solo per il sidecar accanto all'immagine.
- Su ExFAT l'identificatore di file non è dichiarato persistente dal sistema: il catalogo deve prevedere che cambi, e i livelli `supportato` di ExFAT che poggiano su di esso non sono un contratto.
- Nessuna primitiva conserva l'identità attraverso uno spostamento su un altro volume: le righe 7 e 10 restano `non supportato` per via diretta.
- `UF_TRACKED` è una scrittura di metadati sul file dell'utente. Senza di essa la sostituzione atomica non è riconoscibile; con essa va dichiarata accanto a FR-047.

**Implicazioni operative.**

- **Tappa 1, catalogo.** Persiste identificatore di file, identificatore di documento e identificatore di volume, legati ai giudizi; come il prodotto riconosca la classe di volume di una cartella resta da decidere, ed è l'area prevista *Catalogo cartella* della [Mappa dei contesti](/architecture/context-map.md).
- **Tappa 2, giudizio e sidecar.** La matrice in interfaccia pubblica i livelli per classe di questa pagina. La riga 10 resta affidata al recupero per contenuto di FR-055. La decisione su `UF_TRACKED` va presa prima di costruire il catalogo.

**Limiti di attribuzione.**

- **Un solo Mac.** Nessuna modifica di un volume da un altro computer, e nessuna rete reale: SMB passa dal loopback `127.0.0.1`.
- **Un solo servizio di sincronizzazione e un solo protocollo di rete**: Google Drive per desktop e SMB. iCloud Drive, Dropbox, OneDrive, NFS, AFP e WebDAV non sono misurati, e nessun esito di questa pagina vale per loro.
- **Drive non si smonta.** Il suo «smontaggio» è l'analogo dichiarato «servizio chiuso e riaperto», e l'identificatore di risorsa che vi sopravvive (5/5) non dice nulla di uno smontaggio reale.
- **L'esito vale per l'hardware e la versione di macOS dichiarati**, e per un unico supporto esterno, una chiavetta USB.

<!-- archetipo:wiki section=verification -->

## Verifica

- `Spikes/02-fsevents-identity/RESULT.md` contiene la configurazione, i limiti dichiarati, l'emendamento della regola deciso prima della misura, la tabella delle primitive per classe, la matrice di FR-054 per classe, le primitive e classi non supportate, l'esito su ADR-011 con il testo di sostituzione e le conseguenze per la costruzione.
- `Spikes/02-fsevents-identity/measurements/fsprobe-20261201T105053Z-92443ce6.json` è la misura versionata, unita da `fsbench combine`: registra ogni ripetizione, `matrixLevels` e `adoptedCombination` (`["documentId","fileId"]`), con impronta dell'host e digest del manifest delle fixture.
- I sottocomandi che producono l'evidenza si eseguono secondo `Spikes/02-fsevents-identity/PROCEDURE.md`: `fsbench identity` esegue gli scenari A1–A4 per classe, `fsbench matrix` le prove M01–M10, `fsbench unplug-cycle` l'estrazione A5, e `fsbench combine` applica le funzioni pure ai parziali. Ogni prova stampa una riga `PROVA <classe> <prova> #<n> …` con il verdetto di ogni primitiva.
- `Sources/ProbeKit/IdentityTrials.swift` esegue gli scenari e legge le primitive dopo `removeAllCachedResourceValues()`; `Sources/ProbeKit/MatrixRule.swift` è il livello di una prova, funzione pura; `Sources/ProbeKit/IdentityCombination.swift` è la regola della combinazione, con le candidate senza `volumeUuid`.
- La suite `IdentityTrialsTests` esegue gli scenari e le prove della matrice sul volume interno e su un'immagine APFS di prova, con gli oracoli della baseline: la rinomina conserva gli identificatori, `replaceItemAt` con `UF_TRACKED` conserva l'identificatore di documento e cambia l'inode, la copia ha identificatori distinti. `MatrixRuleTests` e `IdentityCombinationTests` fissano le regole pure, compresa l'esclusione di `volumeUuid` dalle candidate. Le suite si eseguono con `swift test --package-path Spikes/02-fsevents-identity`.
- La suite `ResultTraceabilityTests` verifica che ogni cella e ogni livello di `RESULT.md` trovino la propria ripetizione nel JSON versionato, e viceversa, e che i documenti pubblicati non contengano un indirizzo e-mail.

Il codice di prodotto che adotterà questa identità, il catalogo della Tappa 1, non esiste ancora. Quando esisterà, la verifica di adozione passerà dai suoi test sulle stesse classi di volume.

## Concetti collegati

- [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md) — il meccanismo di aggiornamento per classe, le classi a supporto limitato e l'effetto di `UF_TRACKED` sugli eventi
- [Mappa dei contesti](/architecture/context-map.md) — le aree previste *Catalogo cartella* e *Sidecar*
- [PRD di iMAGE Surfer](/references/prd.md) — ADR-011, ADR-015, FR-047, FR-054, FR-055, FR-091
