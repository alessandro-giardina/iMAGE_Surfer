---
type: decision
title: Osservazione della cartella per classe di volume
description: ADR-012 emendato dal cancello n°2; notifiche su APFS locale ed esterno APFS con supporto completo, notifiche su Google Drive, notifiche più riconciliazione periodica su SMB e aggiornamento manuale su ExFAT, con le ultime tre classi a supporto limitato, identificatore d'evento legato all'UUID del volume e a quello dell'archivio, e cronologia perduta che non si annuncia con alcun flag
status: reviewed
decision_status: accepted
sources:
    - path: Spikes/02-fsevents-identity/RESULT.md
      role: verification
    - path: Spikes/02-fsevents-identity/measurements/fsprobe-20261201T105053Z-92443ce6.json
      role: verification
    - path: Spikes/02-fsevents-identity/Tests/ProbeKitTests/ResultTraceabilityTests.swift
      role: verification
    - path: Spikes/02-fsevents-identity/Sources/ProbeKit/EventTrials.swift
      role: implementation
    - path: Spikes/02-fsevents-identity/Sources/ProbeKit/MechanismRule.swift
      role: implementation
    - path: Spikes/02-fsevents-identity/Sources/ProbeKit/DatalessTrials.swift
      role: implementation
review:
    content_hash: sha256:afdb881bba9408b2f919a9dc96f27efc204095564f663334d59c3a533a2d2e3a
    evidence_revision: 4a40a0704b3a7555dfe8327bf1145fa43b67fbfe
    evidence_hash: sha256:a98cb1eae30cdeedf654fc87a3894a0c431b4efba8e5b826f7cd446c5c732a95
    reviewed_at: "2026-12-03T08:06:25Z"
---
# Osservazione della cartella per classe di volume

Questa pagina registra come iMAGE Surfer si accorge dei cambiamenti nella cartella aperta, classe di volume per classe di volume, come chiuso dal cancello tecnico n°2. La fonte di ogni conteggio, flag e meccanismo è `Spikes/02-fsevents-identity/RESULT.md`, che li riconduce alla misura versionata `fsprobe-20261201T105053Z-92443ce6` (`testOnly: false`, `invalid: []`). Ogni esito vale per la configurazione dichiarata in § *Configurazione* di quel documento: MacBookPro18,3 con macOS 27.2.1 (build 26B131); una directory sul volume dati interno (`apfs-local`); le partizioni `SPIKE02APFS` (APFS) e `SPIKE02EXFA` (ExFAT) di una chiavetta USB fisica `DataTraveler 3.0` (`external-apfs`, `external-exfat`); Google Drive per desktop in streaming (`sync-gdrive`); una condivisione SMB `SMB_3.0.2` in loopback su 127.0.0.1 (`network-smb`). Le prove automatiche hanno 5 ripetizioni per cella; l'estrazione fisica senza espulsione, la rinomina dal sito web di Drive, le provocazioni H1 e H3 e i file non materializzati ne hanno 3; la cancellazione della partizione (H2) una per classe esterna.

<!-- archetipo:wiki section=context -->

## Contesto

Le forze che la decisione deve tenere insieme:

- **Eventi come suggerimento, riconciliazione come verità (ADR-012).** L'osservatore non aggiorna mai il catalogo dal contenuto di un evento: raccoglie, smorza in una finestra di quiete, coalesce per ambito e attiva un riconciliatore che rienumera e calcola la differenza. La correttezza della vista non deve dipendere dalla completezza degli eventi.
- **Si promette l'avvio, non il completamento.** Oltre al debounce esiste un tempo massimo entro il quale la riconciliazione viene avviata; su un volume di rete bloccato o un servizio di sincronizzazione non disponibile nessun limite può assicurare che termini. L'interfaccia espone quindi lo stato di freschezza della vista (FR-011): aggiornata, aggiornamento in corso, potenzialmente obsoleta, volume non disponibile.
- **I file remoti non si scaricano dalla sola visualizzazione (FR-016, NFR-S1).** Su volumi di rete e cartelle sincronizzate i file non materializzati vanno mostrati come tali, e nessuna operazione di sola visualizzazione deve provocare un trasferimento.
- **Classi diverse possono richiedere meccanismi diversi (FR-017, NFR-I6).** Notifiche, riconciliazione periodica o aggiornamento manuale; dove il supporto è limitato, l'app lo dichiara sulla cartella aperta.
- **Il cancello ha mandato di concludere «limitato».** ADR-015 rende ADR-012 provvisorio fino al cancello n°2, che ha il mandato esplicito di nominare le classi che richiedono riconciliazione periodica, aggiornamento manuale o supporto dichiarato limitato, fino a «non supportato».
- **La scelta tocca la semantica di consistenza e di fallimento** della vista e il **confine di integrazione** con FSEvents, File Provider e SMB.

La regola che sceglie il meccanismo è stata fissata dal piano prima della misura ed è applicata da `MechanismRule.decide` sui dati grezzi, senza modifiche dopo la misura:

| Meccanismo | Condizione |
|---|---|
| `notifiche` | E01 ed E02 consegnati al 100%; E03 al 100% o non applicabile; E05 applicabile |
| `notifiche+riconciliazione-periodica` | E01 ed E02 al 100%, ma E03 sotto il 100% o E05 non applicabile; enumerazione di 1.000 file p95 ≤ 600 ms |
| `riconciliazione-periodica` | E01 o E02 sotto il 100%; enumerazione p95 ≤ 600 ms |
| `aggiornamento-manuale` | ogni altro caso |

Una classe è **limitata** se il meccanismo non è `notifiche`, se una riga di FR-054 che il PRD dà `supportato` scende di livello, oppure se un'operazione di sola visualizzazione (O1–O5) provoca un trasferimento. La soglia di 600 ms e il periodo di 30 s sono regole del cancello: la soglia tiene una riconciliazione periodica entro il 2% del periodo.

Il cancello n°2 ha registrato ADR-012 come **emendato**. La decisione descritta qui **sostituisce** la formulazione di ADR-012 nel PRD (`docs/PRD.md`, riga 535). Il testo di sostituzione completo è in `RESULT.md` § *Esito su ADR-012*, sotto *Testo di sostituzione*, ed è stato recepito in `docs/PRD.md` con la revisione 1.6, insieme ai requisiti che ne dipendono (FR-013, FR-014, FR-016, FR-017).

<!-- archetipo:wiki section=decision -->

## Decisione

Regge l'impianto di ADR-012: eventi come suggerimento, riconciliazione come verità, avvio garantito e completamento no, stati di freschezza come requisito. Cambiano quattro cose, tutte misurate: il **meccanismo è stabilito per classe di volume**; l'identificatore d'evento persistito è legato **all'UUID del volume e all'UUID dell'archivio degli eventi** (`FSEventsCopyUUIDForDevice`) e si applica solo se entrambi coincidono con quelli salvati; la **cronologia mancante si riconosce dagli UUID**, non da un flag; lo smontaggio si osserva **sul genitore** del punto di montaggio, e per una cartella sincronizzata l'indisponibilità del servizio si ricava dallo stato del servizio, non dagli eventi.

### Meccanismo e supporto per classe

| Classe | Consegna dal banco (E01) | Da altro processo (E02) | Da altro client (E03) | Id persistito (E05) | Enumerazione 1.000 file p95 | Meccanismo | Supporto |
|---|---|---|---|---|---|---|---|
| `apfs-local` | 5/5 | 5/5 | n/a | applicabile 5/5 | 21.7 ms | notifiche | completo |
| `external-apfs` | 5/5 | 5/5 | n/a | applicabile 5/5 | 78.7 ms | notifiche | completo |
| `external-exfat` | 5/5 | 5/5 | n/a | applicabile 0/5 | 7765.5 ms | aggiornamento-manuale | **limitato** |
| `sync-gdrive` | 5/5 | 5/5 | 3/3 | applicabile 5/5 | 25.3 ms | notifiche | **limitato** |
| `network-smb` | 5/5 | 5/5 | 0/5 | applicabile 0/5 | 95.2 ms | notifiche+riconciliazione-periodica | **limitato** |

E03 è `n/a` su APFS locale e sugli esterni perché c'è un solo Mac. Su Drive è la rinomina dal sito web, con latenza da 18332.7 a 26678.9 ms che comprende il tempo umano; su SMB è una scrittura diretta nella cartella condivisa, e nessuna delle quattro operazioni produce un evento.

Le ragioni del supporto limitato, nell'ordine del JSON:

- **`external-exfat`** — `E05 applicabile 0/5`; `enumerazione p95 7765.5 ms > 600 ms`. L'archivio degli eventi cambia a ogni rimontaggio (5 su 5) mentre l'UUID del volume resta lo stesso. Il p95 è il primo dei 5 campioni, freddo (7765.5, 438.7, 293.1, 420.4, 358.4 ms; p50 420.4 ms): senza di esso la regola avrebbe dato `notifiche+riconciliazione-periodica`, ma la regola non è stata cambiata, e la classe resterebbe comunque limitata per E05.
- **`sync-gdrive`** — `O5-image-metadata trasferisce`. Il meccanismo è `notifiche`, ma leggere i metadati dell'immagine di un file non materializzato lo scarica. A questa ragione si aggiunge un fatto che la regola non conta: la chiusura del servizio non produce eventi.
- **`network-smb`** — `E03 consegnato 0/5`; `E05 applicabile 0/5`. Le modifiche di un altro client non producono eventi e l'archivio degli eventi non esiste: le notifiche coprono solo le scritture di questo Mac. Il testo di sostituzione di ADR-012 adotta qui la riconciliazione periodica con periodo di 30 s.

Nessuna classe è limitata perché una riga `supportato` di FR-054 scenda di livello (vedi [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md)), e nessuna classe è risultata non supportata.

### Che cosa riceve l'osservatore a smontaggio e rimontaggio

Un flusso osserva la radice della classe e un secondo il genitore del punto di montaggio (per Drive, `~/Library/CloudStorage`).

- **Esterni (APFS ed ExFAT).** La radice non riceve **nessun flag** a smontaggio e rimontaggio, 5 su 5, né all'estrazione fisica senza espulsione, 3 su 3. Il genitore riceve `Unmount` (5/5, estrazione 3/3) e poi `Mount` (5/5, estrazione 3/3).
- **Volume di rete.** La radice riceve `MustScanSubDirs` allo smontaggio, 5 su 5; il genitore `Unmount` e poi `Mount`, 5 su 5.
- **Google Drive, servizio chiuso e riaperto.** Nessun `Unmount` né `Mount` in 5 ripetizioni su 5; alla chiusura un solo evento di metadati in 1 ripetizione su 5. La condizione «volume non disponibile» di FR-011, per questa classe, non si ricava dagli eventi.
- **Dopo il rimontaggio** il flusso aperto prima continua a consegnare su ogni classe che si smonta, e su Drive dopo la riapertura (5/5; estrazione 3/3).

### Identificatore persistito e cronologia non disponibile

- **Applicabile** su `apfs-local` e `sync-gdrive` (5/5, senza ciclo di smontaggio o di chiusura del servizio) e su `external-apfs` (5/5, con un ciclo di smontaggio): UUID dell'archivio invariato e 3 modifiche su 3 riprodotte prima di `HistoryDone`.
- **Non applicabile** su `external-exfat` (0/5: l'UUID dell'archivio cambia a ogni rimontaggio, benché le 3 modifiche siano riprodotte) e su `network-smb` (0/5: archivio assente, UUID nullo, 0 modifiche riprodotte su 3).
- **La cronologia perduta non si annuncia.** Nessuna provocazione consegna `MustScanSubDirs`, `UserDropped`, `KernelDropped`, `EventIdsWrapped` o `RootChanged`. H1, la riproduzione da `sinceWhen = 1`, restituisce gli eventi conservati e poi `HistoryDone` (530 su APFS locale, 428 su esterno APFS, 11 su ExFAT, 5444 su Drive, nessuno su SMB). H2, dopo `diskutil eraseVolume` della partizione, cambia l'UUID dell'archivio e quello del volume, e la riproduzione con l'id salvato restituisce 1 evento e `HistoryDone` come una riproduzione riuscita. H3, su SMB, osserva l'archivio assente e il solo `HistoryDone`. L'unico segnale osservato è il **cambio dell'UUID dell'archivio**.

### Condizioni che impongono la riconciliazione completa

Dalla misura e dal testo di sostituzione: un UUID dell'archivio assente o diverso da quello salvato, un UUID del volume diverso, identificatori eliminati o riavvolti, volumi smontati o ripristinati, cambio della radice, segnalazioni di eventi persi, e `MustScanSubDirs` sulla radice, osservato allo smontaggio del volume di rete. Gli UUID si confrontano **prima** di ogni riproduzione (FR-013, FR-014).

### File non materializzati e distinguibilità

| Operazione di sola visualizzazione | Google Drive | SMB |
|---|---|---|
| `O1-enumerate`, `O2-stat`, `O3-type`, `O4-bookmark` | nessun trasferimento, 3/3 ciascuna (`SF_DATALESS` ancora impostato) | nessun trasferimento, 3/3 ciascuna (`lo0` netto da 3072 a 6144 B) |
| `O5-image-metadata` (`CGImageSourceCopyPropertiesAtIndex`, `kCGImageSourceShouldCache = false`) | **trasferisce**, 3/3 (`SF_DATALESS` azzerato) | nessun trasferimento per la regola, 3/3, ma da 22528 a 23552 B per file attraversano la rete: l'intestazione, circa l'1.8% del file |
| `O6-read-content`, controllo positivo | trasferisce, 3/3 | trasferisce, 3/3 |

- Con la materializzazione disattivata per il thread (`IOPOL_MATERIALIZE_DATALESS_FILES_OFF`), su Drive O1–O4 riescono senza scaricare; O5 fallisce senza scaricare (`NSCocoaErrorDomain` 259) e O6 anche (`NSCocoaErrorDomain` 256), 1 su 1.
- **Su Drive** un file non materializzato si riconosce senza scaricarlo da `SF_DATALESS` in `st_flags`, da `st_blocks == 0` e da `ubiquitousItemDownloadingStatus` (`NotDownloaded`); la dimensione logica resta quella del file, e non lo distingue.
- **Su SMB** il segnale è di classe, non di file: `volumeIsLocal = false` dice che nessun file del volume è locale. Il banco non ha trovato un segnale per singolo file.
- Per questo ogni operazione di sola visualizzazione che legge il file, come i metadati dell'immagine, si esegue con la materializzazione disattivata e tratta il fallimento come «file non materializzato».

### Effetto di `UF_TRACKED` sugli eventi (E07)

`sys/stat.h` dichiara che per i file con `UF_TRACKED` non si emettono più notifiche di eliminazione o rinomina. La misura **non lo conferma**: su `apfs-local`, `external-apfs` e `sync-gdrive`, con il flag impostato, rinomina ed eliminazione sono consegnate in 5 ripetizioni su 5. Su `external-exfat` e `network-smb` il flag non si imposta (5 su 5), e gli eventi sono consegnati come per un file qualsiasi. Il flag che l'identità richiede non toglie quindi eventi all'osservatore.

<!-- archetipo:wiki section=alternatives -->

## Alternative valutate

Le alternative sono quelle fissate dal piano prima della misura; la misura dice che cosa le sostiene o le scarta.

- **(a) Notifiche uniformi su tutte le classi.** È l'ipotesi che il cancello metteva alla prova, ed è scartata: le notifiche consegnano le scritture di questo Mac su ogni classe (E01 ed E02 5/5), ma non le modifiche di un altro client su SMB (E03 0/5), e l'id persistito non è applicabile su ExFAT né su SMB (E05 0/5). Il contratto delle notifiche cambia anche a smontaggio (nessun flag sulla radice degli esterni, `MustScanSubDirs` su SMB, nessun segnale su Drive). Regge invece dove la regola lo assegna: APFS locale, esterno APFS e Drive.
- **(b) Sola riconciliazione periodica, ovunque.** Contraddice la quiete a riposo e il costo per raffica di ADR-012, e la misura non la richiede dove le notifiche reggono: su APFS locale, esterno APFS e Drive ogni operazione di E01 ed E02 è consegnata in 5 su 5, e l'id persistito è applicabile. È adottata solo come complemento delle notifiche su SMB, dove l'enumerazione di 1.000 file costa 95.2 ms al p95.
- **(c) Solo aggiornamento manuale.** Rinuncia a FR-006, il rilevamento delle modifiche senza intervento dell'utente, anche dove le notifiche reggono, ed è scartata come scelta generale. Resta il meccanismo di una sola classe, ExFAT, dove la regola la assegna per l'id persistito non applicabile e per l'enumerazione oltre la soglia.

<!-- archetipo:wiki section=consequences -->

## Conseguenze

**Vantaggi.**

- Gli stati di freschezza (FR-011) e la dichiarazione di supporto limitato sulla cartella aperta (FR-017) hanno classi nominate, ciascuna con il proprio motivo misurato: ExFAT, Drive e SMB.
- Le condizioni che portano a riconciliazione completa (FR-013, FR-014) hanno i flag e gli UUID osservati, invece di un elenco atteso: il confronto dei due UUID salvati è l'unico modo osservato di accorgersi della cronologia perduta.
- Il flag `UF_TRACKED` che l'identità richiede non toglie eventi di rinomina né di eliminazione.

**Svantaggi.**

- L'osservatore della Tappa 1 non è uniforme: tre meccanismi, due flussi per lo smontaggio (radice e genitore) e lo stato del servizio per Drive.
- Su Drive la condizione «volume non disponibile» non viene dagli eventi, e la lettura dei metadati dell'immagine richiede una politica esplicita di materializzazione disattivata.
- Su SMB l'intestazione dell'immagine attraversa comunque la rete, da 22528 a 23552 B per file: il costo per una griglia grande non è misurato.
- Su ExFAT l'aggiornamento è manuale finché il costo di enumerazione non viene rimisurato.

**Implicazioni operative per la Tappa 1.**

- **L'id persistito si salva con due UUID**, volume e archivio, e si confronta prima di ogni riproduzione; un UUID diverso o nullo porta alla riconciliazione completa.
- **Lo smontaggio si osserva sul genitore** del punto di montaggio (`Unmount`/`Mount`) per gli esterni, con `MustScanSubDirs` sulla radice per SMB, e dallo stato del servizio per Drive.
- **Come il prodotto riconosca la classe di una cartella resta da decidere.** Il banco ha usato il formato, `volumeIsLocal`, l'archivio FSEvents e il percorso sotto `~/Library/CloudStorage`.
- **Il costo di enumerazione su ExFAT va rimisurato** con un campione di riscaldamento prima di decidere se l'aggiornamento manuale possa diventare riconciliazione periodica: i campioni successivi al primo stanno fra 293.1 e 438.7 ms.
- **Il test di lunga durata sugli eventi prescritto dal PRD resta da costruire**, ed è la prima occasione per misurare `UserDropped` e `KernelDropped` sotto raffica.

**Limiti di attribuzione.**

- **Nessuna raffica di eventi provata.** Le perdite sotto carico non sono nella misura, e la frase di ADR-012 sul costo di una raffica resta quella del PRD, non verificata da questo cancello.
- **Cronologia eliminata con `root` non provata.** `FSEventsPurgeEventsForDeviceUpToEventId` non è usato; H1 non assicura che la cronologia sia davvero scaduta, e misura che cosa restituisce una richiesta più vecchia della cronologia conservata.
- **Un solo Mac, e il loopback.** Nessuna modifica di un volume esterno da un altro computer e nessuna rete reale: SMB passa da `127.0.0.1`, e la «modifica da un altro client» su SMB è una scrittura diretta nella cartella condivisa. I contatori di `lo0` sono condivisi con gli altri processi; il rumore, da 1024 a 2048 B, è misurato da `O0-idle`.
- **Un solo servizio e un solo protocollo**: Google Drive per desktop e SMB. Drive non si smonta, e il suo «smontaggio» è l'analogo «servizio chiuso e riaperto»; l'applicabilità dell'id persistito attraverso una chiusura del servizio non è misurata.
- **H2 una sola volta per classe esterna**, e l'esito vale per l'hardware, la versione di macOS e la chiavetta USB dichiarati.

<!-- archetipo:wiki section=verification -->

## Verifica

- `Spikes/02-fsevents-identity/RESULT.md` contiene la configurazione, i limiti dichiarati, la tabella di smontaggio, rimontaggio e cronologia, il meccanismo per classe con le classi a supporto limitato, i file non materializzati con i segnali di distinguibilità, l'esito su ADR-012 con il testo di sostituzione e le conseguenze per la costruzione.
- `Spikes/02-fsevents-identity/measurements/fsprobe-20261201T105053Z-92443ce6.json` è la misura versionata: registra ogni ripetizione, `mechanisms` con le ragioni del supporto limitato, `dataless`, `datalessSignals` ed `enumeration`, con impronta dell'host e digest del manifest delle fixture.
- I sottocomandi che producono l'evidenza si eseguono secondo `Spikes/02-fsevents-identity/PROCEDURE.md`:
  - `fsbench events` esegue le prove E01–E07 per classe;
  - `fsbench remote-change` la rinomina manuale dal sito web di Drive (E03);
  - `fsbench unplug-cycle` l'estrazione fisica senza espulsione degli esterni (A5 ed E04 manuale);
  - `fsbench erase-history` la provocazione distruttiva H2, che richiede `--consenti-cancellazione`;
  - `fsbench dataless prepare` e `fsbench dataless run` le operazioni O0–O6 sui file non materializzati;
  - `fsbench enumeration` il costo di enumerazione, e `fsbench combine` applica `MechanismRule` ai parziali.
- `Sources/ProbeKit/EventTrials.swift` esegue le prove sugli eventi con `FSEventStream` sulla radice e sul genitore del punto di montaggio; `Sources/ProbeKit/MechanismRule.swift` è la regola del meccanismo e del supporto limitato, funzione pura; `Sources/ProbeKit/DatalessTrials.swift` esegue le operazioni O0–O6 con gli oracoli `SF_DATALESS` e `lo0`.
- La suite `EventRecorderTests` prova consegna, latenza, UUID dell'archivio e riproduzione su `apfs-local`, e i cicli di smontaggio, estrazione e cancellazione su un'immagine APFS di prova. `MechanismRuleTests` fissa ogni ramo della regola, il bordo della soglia (600,0 ms ammesso, 600,1 no) e la ragione di ogni condizione di «limitato»; `DatalessProbeTests` la decodifica di `SF_DATALESS` e la politica di materializzazione del thread.
- La suite `ResultTraceabilityTests` verifica che ogni flag, conteggio, meccanismo e trasferimento di `RESULT.md` trovi la propria ripetizione nel JSON versionato, e viceversa.

Il codice di prodotto che adotterà questa osservazione, l'osservatore e il riconciliatore del catalogo della Tappa 1, non esiste ancora. Quando esisterà, la verifica di adozione passerà dai suoi test sulle stesse classi di volume e dal test di lunga durata sugli eventi.

## Concetti collegati

- [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) — la combinazione di primitive, `UF_TRACKED` e la matrice di FR-054 per classe
- [Mappa dei contesti](/architecture/context-map.md) — l'area prevista *Catalogo cartella*
- [PRD di iMAGE Surfer](/references/prd.md) — ADR-012, ADR-015, FR-006, FR-011, FR-013, FR-014, FR-016, FR-017, NFR-S1, NFR-I6
