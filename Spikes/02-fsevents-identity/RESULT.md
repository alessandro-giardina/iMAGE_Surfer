# Cancello 2 — Primitive di identità ed eventi per classe di volume

Esito scritto del cancello tecnico n°2 (spec US-002): il banco in `Spikes/02-fsevents-identity/` prova cinque primitive di identità dei file e il comportamento di FSEvents su cinque classi di volume reali, ripetendo ogni prova sul volume della classe.
Ogni conteggio, flag e livello di questo documento viene dalla misura versionata in [`measurements/`](measurements/), e `ResultTraceabilityTests` verifica la corrispondenza fra documento e JSON in entrambe le direzioni.
Il documento chiude ADR-011 e ADR-012 del PRD, ripubblica la matrice di FR-054 per classe di volume e propone i testi di sostituzione, senza applicarli al PRD; la procedura per ripetere la misura è in [`PROCEDURE.md`](PROCEDURE.md).

## Configurazione

- measurementId: `fsprobe-20261201T105053Z-92443ce6`
- JSON versionato: [`measurements/fsprobe-20261201T105053Z-92443ce6.json`](measurements/fsprobe-20261201T105053Z-92443ce6.json), `testOnly: false`, `invalid: []`, creato il 2026-12-01T10:50:53Z.
- Host: MacBookPro18,3, macOS `Version 27.2.1 (Build 26B131)`, uid 502.
- Servizio di sincronizzazione: Google Drive per desktop (File Provider, streaming)
- Protocollo di rete: SMB `SMB_3.0.2` in loopback su 127.0.0.1 (versione negoziata letta da `smbutil statshares -m`)
- Digest del manifest delle fixture: `79496fc8c4b5b93d73fa561f3d3c199e65f00570d21084a3334c725cb2dddde4` (SHA-256 di `fixtures/MANIFEST.json`).
- Ripetizioni: 5 per le prove automatiche; 3 per l'estrazione senza espulsione (A5 ed E04 manuale), per la rinomina dal sito web di Drive (E03) e per le provocazioni H1 e H3; 1 per la cancellazione della partizione (H2).
- I decimali delle misure sono scritti con il punto, come nel JSON e nelle ragioni che il JSON riporta.

| Classe | Realizzazione | Formato | Locale | Interno | Fisico | Archivio FSEvents | ID persistenti |
|---|---|---|---|---|---|---|---|
| `apfs-local` | directory sul volume dati interno, `.data/local/spike02/` | apfs | sì | sì | n/d | 2ACBD5DE-7FE1-4DF5-A9BA-B2C0AD780AAC | sì |
| `external-apfs` | partizione `SPIKE02APFS` della chiavetta USB `DataTraveler 3.0` (`MediaName` del disco fisico `disk4`; `SolidState` non registrato) | apfs | sì | no | USB, Physical | 370DCAE8-E87F-4E09-99E5-016384AE59AD | sì |
| `external-exfat` | partizione `SPIKE02EXFA` della stessa chiavetta `DataTraveler 3.0` (`disk4`; `SolidState` non registrato) | exfat | sì | no | USB, Physical | DC3502D7-B8F5-4566-AAA1-1969EBB38FFF | no |
| `sync-gdrive` | Google Drive per desktop, `My Drive` in streaming, `~/Library/CloudStorage/GoogleDrive-<account>/My Drive/iMAGE-Surfer-Spike02/`, sul volume dati interno | apfs | sì | sì | n/d | 2ACBD5DE-7FE1-4DF5-A9BA-B2C0AD780AAC | sì |
| `network-smb` | Condivisione file di macOS su `.data/smb-share/`, montata da `127.0.0.1` in `.data/mnt-smb/` | smbfs | no | n/d | n/d | assente | sì |

- «Fisico» è `BusProtocol` e `VirtualOrPhysical` del **disco fisico** che ospita il volume; `n/d` dove il disco fisico non esiste nella misura (cartella interna, condivisione di rete). «Interno» è `Internal` del disco fisico, oppure `volumeIsInternalKey` quando il disco fisico non c'è; per SMB il valore non è registrato.
- `sync-gdrive` ha lo stesso UUID di volume (`A329F285-DADB-4D8B-A53B-746FD09BB7D6`) e lo stesso archivio FSEvents di `apfs-local`: la classe si distingue per il File Provider, non per il volume.
- Il volume di rete non ha UUID di volume né archivio FSEvents (`volumeUUID` e `fsEventsStoreUUID` nulli).
- L'UUID dell'archivio di `external-exfat` è quello letto dal parziale da cui `combine` prende i fatti del volume: su ExFAT cambia a ogni rimontaggio (§ *Smontaggio, rimontaggio e cronologia*).
- L'account di Google Drive compare nel JSON solo come `GoogleDrive-<account>`: `combine` lo sostituisce in ogni percorso prima di scrivere la misura.

### Regole applicate, e un emendamento deciso prima della misura

Le conclusioni del documento vengono da tre funzioni pure, con le regole fissate dal piano prima della misura: `MatrixRule.level` (livello di una prova della matrice), `IdentityCombination.best` (combinazione adottata) e `MechanismRule.decide` (meccanismo e supporto limitato). `combine` le ha applicate ai dati grezzi, e il JSON ne registra il risultato in `matrixLevels`, `adoptedCombination` e `mechanisms`.

**La regola della combinazione è stata emendata il 2026-11-29, prima della misura reale, per decisione dell'utente.** Il piano diceva: la combinazione adottata è l'insieme minimo di primitive che massimizza le celle `supportato`, scelto fra **tutte** le primitive. L'emendamento esclude dalle candidate l'identificatore di volume (`volumeUuid`).

- **Motivo.** L'UUID del volume sopravvive per costruzione a ogni operazione nello stesso volume e non identifica alcun file: da solo fa risultare `supportato` una riga in cui nessuna identità del file è stata conservata. In un'esecuzione locale di prova del banco, prima della misura, la regola non emendata aveva scelto `["volumeUuid"]`.
- **Che cosa cambia.** Le candidate sono le quattro primitive per file (`bookmark`, `documentId`, `fileId`, `resourceId`), cioè 15 sottoinsiemi non vuoti. L'identificatore di volume resta misurato nella tabella di AC-2, come qualificatore: con l'identificatore di file forma la coppia `volume + inode`.
- **Effetto sulla misura.** Sui dati di questa misura la regola non emendata avrebbe scelto `fileId` + `volumeUuid`, con 49 celle `supportato` invece di 48. La cella in più è `M08b-ext-modify-atomic` su `external-exfat`, in cui identificatore di file e di documento sono persi o non disponibili in 5 ripetizioni su 5 e sopravvive soltanto l'UUID del volume: proprio il caso che l'emendamento esclude.
- **Spareggio.** A parità di celle e di numero di primitive, la regola preferisce l'insieme senza identificatore di documento, poi, per determinismo, il primo in ordine lessicografico. In questa misura `documentId` + `fileId` e `documentId` + `resourceId` hanno entrambe 48 celle su 60: vince la prima per ordine lessicografico. § *Esito su ADR-011* riporta la misura che distingue le due coppie.

Nessuna soglia di `MechanismRule` e nessuna regola di `MatrixRule` è stata cambiata dopo la misura.

### Esecuzione

La misura è una sola, unita da `fsbench combine` a partire dai parziali di `runs/`, con questi passi (orari UTC, dal nome dei parziali):

- **Prove automatiche** (`fsbench run-all`, log `runs/run-all.log`): `apfs-local`, `external-apfs`, `external-exfat` e `network-smb` dalle 09:03 alle 09:29. La parte `sync-gdrive` di questa esecuzione **non è valida** ed è scartata (§ *Limiti dichiarati*, punto 15).
- **Prove automatiche di `sync-gdrive`, rieseguite** dopo la correzione dello strumento (log `runs/drive-2.log`): dalle 10:03 alle 10:17.
- **Prove manuali:** `remote-change` su `sync-gdrive` alle 10:33; `unplug-cycle` su `external-apfs` alle 10:43 e su `external-exfat` alle 10:46; `erase-history` su `external-apfs` alle 10:48 e su `external-exfat` alle 10:49.
- **Misura unica:** `combine` alle 10:50:53.

Restano in `runs/scartati/`, non versionati e fuori dalla misura: i parziali di `sync-gdrive` della prima esecuzione e il suo log, il parziale del primo `unplug-cycle` su `external-exfat`, e la prima misura unita, `fsprobe-20261201T104942Z-484b1c4e`, scartata perché conteneva l'indirizzo dell'account di Drive (§ *Limiti dichiarati*, punto 18). Il banco è stato eseguito dal terminale integrato di VS Code.

## Limiti dichiarati

Ogni limite è dichiarato per intero. I primi otto sono quelli fissati dal piano prima della misura; seguono il costo di `UF_TRACKED` e i limiti emersi durante l'esecuzione e la revisione.

1. **Un solo Mac.** Nessuna modifica di un volume esterno da un altro computer, e nessuna rete reale: SMB passa dal loopback `127.0.0.1`, e la «modifica da un altro client» su SMB è una scrittura diretta nella cartella condivisa. E03 è quindi `non-applicabile` su APFS locale e sugli esterni.
2. **Un solo servizio e un solo protocollo.** Google Drive per desktop per la sincronizzazione, SMB per la rete. Altri servizi di sincronizzazione (iCloud Drive, Dropbox, OneDrive) e altri protocolli (NFS, AFP, WebDAV) non sono misurati, e nessun esito di questo documento vale per loro.
3. **`sync-gdrive` non si smonta.** Il suo «smontaggio» (`smo` in AC-2, E04 in AC-3) è l'analogo dichiarato «servizio chiuso e riaperto»: chiusura di Google Drive per desktop e riapertura, con attesa che la radice torni leggibile. Nella misura valida ogni chiusura ha richiesto il ripiego `SIGTERM` dopo `osascript`, e l'attesa dei caricamenti in corso prima della chiusura è sempre scaduta: le ripetizioni di A4 ed E04 portano la nota `chiusura=sigterm attesaCaricamenti=scaduta` in 5 su 5, ed E04 `tentativiSmontaggio=2`. Inoltre E05 su `sync-gdrive` non ha un ciclo di chiusura fra il salvataggio dell'id e la riproduzione (`ciclo=no`): l'applicabilità dell'id persistito attraverso una chiusura del servizio non è misurata.
4. **Cronologia eliminata non provata.** Eliminarla richiede `root` (`FSEventsPurgeEventsForDeviceUpToEventId`), che il banco non usa. La provocazione H1, riproduzione da `sinceWhen = 1`, non assicura che la cronologia sia davvero scaduta: misura che cosa restituisce una richiesta più vecchia della cronologia conservata.
5. **Nessuna raffica di eventi.** Le perdite di eventi sotto carico (`UserDropped`, `KernelDropped`) non sono provate, e nessuna ripetizione della misura le contiene.
6. **Contatori di `lo0` condivisi** con gli altri processi del Mac. Il rumore è misurato da `O0-idle`: da 1024 a 2048 B nelle 3 ripetizioni su SMB.
7. **Validità dell'esito.** Vale per l'hardware e la versione di macOS dichiarati in § *Configurazione*.
8. **Supporto del disco esterno.** Il costo di enumerazione delle classi esterne dipende anche dal supporto usato: qui una chiavetta USB `DataTraveler 3.0`. Un disco rigido o un SSD esterni possono dare tempi diversi.
9. **Il costo di `UF_TRACKED` rispetto a FR-047.** L'identificatore di documento esiste solo dopo `chflags(UF_TRACKED)` sul file, e la combinazione adottata lo comprende. È una **scrittura di metadati sul file dell'utente**: non apre l'immagine in scrittura e non ne tocca il contenuto, ma cambia `st_flags` e il `ctime`. FR-047 vieta di aprire in scrittura il file immagine per registrare un giudizio; se impostare il flag sia ammesso è una decisione di prodotto che questo cancello non prende. La misura non osserva se Google Drive sincronizzi il flag. Su ExFAT e SMB il flag non si imposta (E07: `UF_TRACKED=no` in 5 ripetizioni su 5 per classe).
10. **L'identificatore di file su ExFAT non è dichiarato persistente.** Su `external-exfat` `fileIdentifierKey` non è nullo (coincide con `st_ino`) mentre il volume dichiara `volumeSupportsPersistentIDs = false`. Le celle `fileId` di ExFAT riportano ciò che è stato misurato, ma il sistema non dichiara persistenti questi identificatori: la loro sopravvivenza in queste prove non è un contratto. Lo stesso vale per i livelli `supportato` della matrice che su ExFAT poggiano sull'identificatore di file.
11. **Il primo campione dell'enumerazione è freddo.** I 1.000 file di `enum/` si creano nello stesso passo, subito prima delle 5 enumerazioni, e il protocollo non scarta un campione di riscaldamento. Su `external-exfat` i campioni sono 7765.5, 438.7, 293.1, 420.4 e 358.4 ms: il p95, che con 5 campioni e il metodo nearest-rank è il massimo, è il primo campione, e il p50 è 420.4 ms. La regola è applicata senza modifiche e porta la classe ad `aggiornamento-manuale` (§ *Meccanismo di aggiornamento per classe*); il primo campione è anche il massimo su `external-apfs` (78.7 ms), `sync-gdrive` e `network-smb`, ma solo su ExFAT supera la soglia.
12. **E05 attende 5 s prima della riproduzione.** Dopo le 3 modifiche il banco attende 5 s prima di aprire il nuovo flusso, perché `fseventsd` scrive la cronologia con un ritardo di circa 1 s. Gli eventi arrivati dopo `HistoryDone` si contano nella nota `dopoHistoryDone`, che vale 0 in tutte le ripetizioni di ogni classe.
13. **La latenza di E03 su Drive è un limite superiore.** La rinomina dal sito web la esegue il revisore, e la latenza si misura dalla stampa della riga `AZIONE`: comprende il tempo umano.
14. **H2 una volta per classe esterna.** La cancellazione della partizione è distruttiva, e si è eseguita una sola volta su `external-apfs` e una su `external-exfat`.
15. **La prima esecuzione di Drive è scartata, per un difetto dello strumento.** La chiusura di Google Drive con `osascript` ha restituito `-128` perché l'app mostra un avviso di conferma, a cui il revisore ha risposto in ritardo: il ciclo è fallito, Drive è rimasto chiuso e il controllo positivo `O6-read-content` è risultato cieco. Lo strumento è stato corretto (attesa dei caricamenti al più 120 s, un solo `osascript` poi `SIGTERM`, riapertura sempre, guardia «servizio Google Drive non in esecuzione») e le sole prove di `sync-gdrive` sono state rieseguite. I parziali della prima esecuzione non entrano nella misura.
16. **Estrazione senza espulsione: un'osservazione aneddotica e un protocollo corretto.** Al primo tentativo su `external-apfs`, la cartella `unplug/` creata pochi secondi prima dell'estrazione è andata persa, perché non ancora scritta sul supporto; su ExFAT era sopravvissuta. È **una sola osservazione, non una misura**. Il protocollo è stato corretto con `F_FULLFSYNC` del file, della cartella e della radice prima della richiesta di estrazione, ed entrambe le classi esterne sono state rieseguite con lo stesso protocollo: le 3 ripetizioni di ciascuna portano `persistito=F_FULLFSYNC; fileDopo=sì`.
17. **Nome della partizione ExFAT.** È `SPIKE02EXFA` e non `SPIKE02EXFAT`: macOS rifiuta un nome di volume ExFAT più lungo di 11 caratteri.
18. **Account di Drive.** La prima misura unita conteneva l'indirizzo dell'account di Drive nei percorsi (radice della classe e motivi del bookmark di M05). `combine` è stato corretto per sostituirlo con `GoogleDrive-<account>`, e la misura è stata rifatta dagli stessi parziali: è stata scartata solo per questo motivo.
19. **Permessi di macOS.** Il banco è stato eseguito dal terminale integrato di VS Code, a cui macOS ha concesso l'accesso ai file di Google Drive, ai volumi di rete e il controllo di «Google Drive» (Automazione). Senza questi permessi le prove si fermano: non cambiano gli esiti.
20. **Il marcatore della guardia di SMB entra nei flag di E04.** Su `network-smb` la guardia verifica il montaggio scrivendo e rimuovendo `.fsbench-guardia-<UUID>` nella radice di prova, e `MountControl` la riesegue subito prima dello smontaggio e subito dopo il rimontaggio, mentre i due flussi di E04 registrano. `ItemCreated`, `ItemRemoved`, `ItemModified`, `ItemXattrMod` e `ItemIsFile` di E04 su SMB, sulla radice e sul genitore, non sono quindi attribuibili al ciclo; poiché il JSON non conserva i percorsi, nemmeno i flag di cartella della riga lo sono. Gli unici segnali attribuibili allo smontaggio e al rimontaggio di SMB sono `MustScanSubDirs`, `Unmount` e `Mount`, e solo su questi poggiano le conclusioni. Lo strumento ora esclude dai flag gli eventi sui marcatori della guardia; la misura versionata è stata prodotta prima della correzione e non è stata rifatta.

## Primitive per classe di volume

| Primitiva | APFS locale | Esterno APFS | Esterno ExFAT | Cartella sincronizzata | Volume di rete |
|---|---|---|---|---|---|
| identificatore di risorsa | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 0/5 · estr 0/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 0/5 · estr 0/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 0/5 |
| identificatore di file | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 |
| identificatore di documento | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin n/d · stesso n/d · tra n/d · smo n/d · estr n/d | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin n/d · stesso n/d · tra n/d · smo n/d |
| identificatore di volume | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin n/d · stesso n/d · tra n/d · smo n/d |
| bookmark persistente | rin 5/5 · stesso 5/5 · tra 0/5 · smo n/a | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 0/5 · stesso 0/5 · tra 0/5 · smo 5/5 · estr 3/3 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 | rin 5/5 · stesso 5/5 · tra 0/5 · smo 5/5 |

**Legenda.**

- `k/n`: la primitiva sopravvive in `k` ripetizioni su `n`. Gli scenari sono `rin` (A1, rinomina nella stessa cartella), `stesso` (A2, spostamento in `altra/` sullo stesso volume), `tra` (A3, spostamento su un altro volume), `smo` (A4, smontaggio e rimontaggio) ed `estr` (A5, estrazione fisica senza espulsione e ricollegamento, manuale, solo per gli esterni).
- `n/d`: `non-disponibile`, la primitiva è nulla già prima dello scenario, in tutte le ripetizioni. Non è sostituita da un'altra.
- `n/a`: `non-applicabile`, lo scenario non si può eseguire sulla classe, in tutte le ripetizioni. Per `apfs-local` `smo` è `n/a` perché il volume dati di sistema interno non si smonta.
- Per `sync-gdrive` `smo` è l'analogo dichiarato: Google Drive per desktop chiuso e riaperto (§ *Limiti dichiarati*, punto 3). Il verdetto usa il campione letto dopo 15 s di assestamento; il campione letto subito dà lo stesso esito in ogni ripetizione.
- `tra` porta verso `external-apfs`, e da `external-apfs` verso `apfs-local`.
- «Sopravvive» significa: lo stesso valore prima e dopo, con `isEqual` per l'identificatore di risorsa e un valore non nullo per quello di documento; per il bookmark, la risoluzione al nuovo percorso atteso di un file con il digest originale.

**Che cosa mostra la tabella.**

- **Nessuna primitiva sopravvive allo spostamento su un altro volume**: `tra` è 0/5 per ogni primitiva su ogni classe in cui è disponibile. L'identificatore di documento è nullo sul file arrivato (motivo `valore diverso: … → n/d`), il bookmark non risolve (`The file doesn’t exist.`).
- **L'identificatore di risorsa non regge lo smontaggio**: 0/5 su `external-apfs`, `external-exfat` e `network-smb`, 0/3 all'estrazione. Regge la chiusura e riapertura di Drive (5/5), che non smonta il volume.
- **Identificatore di file e di documento** sopravvivono a rinomina, spostamento nello stesso volume, smontaggio ed estrazione su ogni classe in cui sono disponibili. Su ExFAT l'identificatore di file non è dichiarato persistente (§ *Limiti dichiarati*, punto 10).
- **L'identificatore di documento esiste solo su APFS** (APFS locale, esterno APFS, Drive) e solo con `UF_TRACKED`; su ExFAT e SMB è nullo in ogni ripetizione.
- **Il bookmark su ExFAT non regge rinomina né spostamento** (0/5 e 0/5, `risoluzione fallita: The file doesn’t exist.`): risolve solo finché il percorso non cambia, come allo smontaggio (5/5) e all'estrazione (3/3).
- **L'identificatore di volume** sopravvive a ogni operazione nello stesso volume per costruzione, e manca sul volume di rete.

## Smontaggio, rimontaggio e cronologia

| Classe | A smontaggio | A rimontaggio | Flusso dopo il rimontaggio | Identificatore persistito applicabile | Provocazione | Cronologia non disponibile: cosa si osserva |
|---|---|---|---|---|---|---|
| `apfs-local` | n/a: volume dati di sistema interno, non smontabile | n/a: volume dati di sistema interno, non smontabile | n/a | sì (5/5): UUID dell'archivio invariato 5/5, modifiche riprodotte prima di `HistoryDone` 3/3 in 5/5, senza ciclo di smontaggio | H1 (3/3): HistoryDone 3/3, ItemCreated 3/3, ItemRemoved 3/3, ItemInodeMetaMod 3/3, ItemRenamed 3/3, ItemModified 3/3, ItemChangeOwner 3/3, ItemXattrMod 3/3, ItemIsFile 3/3, ItemIsDir 3/3, ItemCloned 3/3 | La riproduzione da `sinceWhen = 1` restituisce 530 eventi e poi `HistoryDone`, uguale in 3 ripetizioni su 3; nessun flag segnala una cronologia incompleta. |
| `external-apfs` | radice: nessun flag (5/5); genitore: Unmount 5/5, ItemRemoved 5/5, ItemIsDir 5/5 · estrazione: radice nessun flag (3/3); genitore Unmount 3/3, ItemRemoved 3/3, ItemIsDir 3/3 | radice: nessun flag (5/5); genitore: Mount 5/5, ItemCreated 5/5, ItemIsDir 5/5 · estrazione: radice nessun flag (3/3); genitore Mount 3/3, ItemCreated 3/3, ItemChangeOwner 3/3, ItemIsDir 3/3 | consegna ancora: sì 5/5 · estrazione sì 3/3 | sì (5/5): UUID dell'archivio invariato 5/5, modifiche riprodotte prima di `HistoryDone` 3/3 in 5/5, con un ciclo di smontaggio | H1 (3/3): HistoryDone 3/3, ItemCreated 3/3, ItemRemoved 3/3, ItemInodeMetaMod 3/3, ItemRenamed 3/3, ItemModified 3/3, ItemChangeOwner 3/3, ItemXattrMod 3/3, ItemIsFile 3/3, ItemIsDir 3/3 · H2 (1/1): HistoryDone 1/1, ItemCreated 1/1, ItemXattrMod 1/1, ItemIsDir 1/1 | H1: 428 eventi e poi `HistoryDone` (3/3), nessun flag di cronologia incompleta. H2: dopo `diskutil eraseVolume` l'UUID dell'archivio cambia (08A3A556-7FA6-41BA-A8A1-7C73361F961C → 94930063-8428-444F-AE4A-67A1D0027C0E) e cambia l'UUID del volume; la riproduzione con l'id salvato restituisce 1 evento e `HistoryDone`, senza alcun flag di errore. |
| `external-exfat` | radice: nessun flag (5/5); genitore: Unmount 5/5, ItemRemoved 5/5, ItemIsDir 5/5 · estrazione: radice nessun flag (3/3); genitore Unmount 3/3, ItemRemoved 3/3, ItemIsDir 3/3 | radice: nessun flag (5/5); genitore: Mount 5/5, ItemCreated 5/5, ItemChangeOwner 5/5, ItemIsDir 5/5 · estrazione: radice nessun flag (3/3); genitore Mount 3/3, ItemCreated 3/3, ItemChangeOwner 2/3, ItemIsDir 3/3 | consegna ancora: sì 5/5 · estrazione sì 3/3 | no (0/5): l'UUID dell'archivio cambia a ogni rimontaggio (5/5), benché le 3 modifiche siano riprodotte prima di `HistoryDone` in 5/5 | H1 (3/3): HistoryDone 3/3, ItemCreated 3/3, ItemRemoved 3/3, ItemInodeMetaMod 3/3, ItemModified 3/3, ItemXattrMod 3/3, ItemIsFile 3/3 · H2 (1/1): HistoryDone 1/1, ItemCreated 1/1, ItemInodeMetaMod 1/1, ItemXattrMod 1/1, ItemIsDir 1/1 | H1: 11 eventi e poi `HistoryDone` (3/3), nessun flag di cronologia incompleta. H2: l'UUID dell'archivio cambia (C75CC676-25B5-47C8-90B6-EF41D8CB95EE → ED5D31CE-ECF8-4DA6-A676-170E4B33DBEB) e cambia l'UUID del volume; la riproduzione restituisce 1 evento e `HistoryDone`, senza alcun flag di errore. |
| `sync-gdrive` | analogo, servizio chiuso: radice: ItemInodeMetaMod 1/5, ItemIsDir 1/5; genitore: ItemInodeMetaMod 1/5, ItemRenamed 1/5, ItemIsFile 1/5, ItemIsDir 1/5; nessun Unmount (0/5) | analogo, servizio riaperto: radice: nessun flag (5/5); genitore: ItemInodeMetaMod 5/5, ItemXattrMod 5/5, ItemIsDir 5/5; nessun Mount (0/5) | consegna ancora: sì 5/5 | sì (5/5): UUID dell'archivio invariato 5/5, modifiche riprodotte prima di `HistoryDone` 3/3 in 5/5, senza ciclo di chiusura del servizio | H1 (3/3): HistoryDone 3/3, ItemCreated 3/3, ItemRemoved 3/3, ItemInodeMetaMod 3/3, ItemRenamed 3/3, ItemModified 3/3, ItemFinderInfoMod 3/3, ItemChangeOwner 3/3, ItemXattrMod 3/3, ItemIsFile 3/3, ItemIsDir 3/3, ItemCloned 3/3 | La riproduzione da `sinceWhen = 1` restituisce 5444 eventi e poi `HistoryDone` (3/3); nessun flag di cronologia incompleta. L'archivio è quello del volume dati interno. |
| `network-smb` | radice: MustScanSubDirs 5/5, ItemCreated 5/5, ItemRemoved 5/5, ItemModified 5/5, ItemXattrMod 5/5, ItemIsFile 5/5, ItemIsDir 5/5; genitore: MustScanSubDirs 5/5, Unmount 5/5, ItemCreated 5/5, ItemRemoved 5/5, ItemInodeMetaMod 5/5, ItemModified 5/5, ItemChangeOwner 5/5, ItemXattrMod 5/5, ItemIsFile 5/5, ItemIsDir 5/5 | radice: ItemCreated 5/5, ItemRemoved 5/5, ItemModified 5/5, ItemXattrMod 5/5, ItemIsFile 5/5; genitore: Mount 5/5, ItemCreated 5/5, ItemRemoved 5/5, ItemInodeMetaMod 5/5, ItemModified 5/5, ItemChangeOwner 5/5, ItemXattrMod 5/5, ItemIsFile 5/5 | consegna ancora: sì 5/5 | no (0/5): archivio assente (UUID nullo prima e dopo, 5/5), 0 modifiche riprodotte su 3 in 5/5 | H1 (3/3): HistoryDone 3/3 · H3 (3/3): HistoryDone 3/3 | H1: la riproduzione restituisce il solo `HistoryDone` (3/3). H3: l'archivio è assente (UUID nullo) in 3/3, e un flusso con `sinceWhen` restituisce solo `HistoryDone`. |

**Legenda.**

- «A smontaggio» e «A rimontaggio» sono i flag ricevuti dal flusso sulla **radice** della classe e dal flusso sul **genitore** del punto di montaggio (per Drive, `~/Library/CloudStorage`). `k/5` conta le ripetizioni di E04 automatico in cui il flag compare; «estrazione» conta le 3 ripetizioni di E04 manuale, con estrazione fisica senza espulsione.
- **Che cosa copre ogni fase.** In E04 automatico i due flussi si avviano prima del ciclo di `MountControl`. «A smontaggio» raccoglie gli eventi dall'avvio dei flussi all'istante che precede il comando di rimontaggio: la guardia che il ciclo riesegue prima dello smontaggio, lo smontaggio (per Drive, l'attesa dei caricamenti e la chiusura del servizio) e 10 s di osservazione a volume smontato. «A rimontaggio» raccoglie gli eventi da quell'istante alla fine dell'osservazione: il rimontaggio, l'attesa che la radice torni leggibile, la guardia riverificata dopo il rimontaggio e altri 10 s di osservazione. In E04 manuale la fase di smontaggio va dall'avvio dei flussi alla richiesta di ricollegamento, 10 s dopo l'estrazione osservata, e quella di rimontaggio fino a 10 s dopo che la radice torna leggibile; mentre i flussi registrano non gira alcuna guardia.
- **Su `network-smb` i flag di file non vengono dal ciclo.** La guardia di SMB scrive e rimuove un file marcatore (`.fsbench-guardia-<UUID>`) nella radice osservata, subito prima dello smontaggio e subito dopo il rimontaggio, cioè dentro entrambe le fasi. `ItemCreated`, `ItemRemoved`, `ItemModified`, `ItemXattrMod` e `ItemIsFile` della riga `network-smb`, sulla radice e sul genitore, sono l'impronta di quel marcatore e non sono attribuibili allo smontaggio né al rimontaggio. Il JSON non conserva i percorsi degli eventi, quindi neppure i flag di cartella della stessa riga (`ItemIsDir`, e sul genitore `ItemInodeMetaMod` e `ItemChangeOwner`) si possono separare dal marcatore: dal ciclo vengono solo `MustScanSubDirs`, `Unmount` e `Mount`. Le celle riportano comunque ogni flag del JSON (§ *Limiti dichiarati*, punto 20).
- «Flusso dopo il rimontaggio» dice se il flusso aperto prima dello smontaggio consegna ancora un evento dopo il rimontaggio (`streamSurvivesRemount`).
- «Identificatore persistito applicabile» è `sì` solo se in **tutte** le ripetizioni di E05 l'UUID dell'archivio prima e dopo coincide e le 3 modifiche fatte a flusso fermo arrivano prima di `HistoryDone`. Su `external-apfs`, `external-exfat` e `network-smb` fra il salvataggio dell'id e la riproduzione c'è un ciclo di smontaggio.
- Provocazioni: **H1**, riproduzione da `sinceWhen = 1`, su ogni classe; **H2**, `diskutil eraseVolume` della partizione e riproduzione con id e UUID salvati prima, solo esterni, manuale; **H3**, archivio assente, solo SMB.

**Che cosa mostra la tabella.**

- **Sugli esterni il flusso della radice non riceve nulla** a smontaggio e rimontaggio, né all'estrazione: nessun flag in 5 ripetizioni su 5 e in 3 su 3. Lo smontaggio si vede solo dal flusso sul genitore (`Unmount`, poi `Mount`). Il flusso aperto continua a consegnare dopo il rimontaggio.
- **Sul volume di rete il flusso della radice riceve `MustScanSubDirs`** allo smontaggio, in 5 ripetizioni su 5, e il genitore `Unmount` e poi `Mount`. Gli altri flag della riga sono l'impronta del marcatore della guardia, non del ciclo (legenda).
- **Su Drive la chiusura del servizio non produce alcun segnale di indisponibilità**: nessun `Unmount` né `Mount` in 5 ripetizioni su 5, e un solo evento di metadati in 1 ripetizione su 5. La condizione «volume non disponibile» di FR-011, per questa classe, non si ricava dagli eventi.
- **Su ExFAT l'UUID dell'archivio cambia a ogni rimontaggio** (E05, 5 su 5), mentre l'UUID del volume resta lo stesso (A4 `volumeUuid` 5/5). Le 3 modifiche sono comunque riprodotte in 5 su 5, ma con un archivio che il banco non può riconoscere come lo stesso: per la regola l'id persistito non è applicabile.
- **Nessuna provocazione produce un flag di errore.** Né H1 né H2 né H3 consegnano `MustScanSubDirs`, `UserDropped`, `KernelDropped`, `EventIdsWrapped` o `RootChanged`: dopo la cancellazione della partizione (H2) la riproduzione con l'id salvato termina con `HistoryDone` come una riproduzione riuscita. L'unico segnale osservato è il **cambio dell'UUID dell'archivio**, insieme a quello del volume.
- **Un'osservazione non misurata.** L'UUID dell'archivio di `external-apfs` letto all'inizio di H2 (08A3A556-7FA6-41BA-A8A1-7C73361F961C) è diverso da quello di E05 (370DCAE8-E87F-4E09-99E5-016384AE59AD, invariato in 5 ripetizioni). Fra le due prove ci sono le 3 estrazioni senza espulsione, ma la misura non registra l'UUID durante le estrazioni: la causa non è attribuita.

## Meccanismo di aggiornamento per classe

| Classe | Consegna dal banco | Consegna da altro processo | Consegna da altro client | Id persistito | Enumerazione 1.000 file p95 | Meccanismo | Supporto |
|---|---|---|---|---|---|---|---|
| `apfs-local` | 5/5 | 5/5 | n/a | applicabile 5/5 | 21.7 ms | notifiche | completo |
| `external-apfs` | 5/5 | 5/5 | n/a | applicabile 5/5 | 78.7 ms | notifiche | completo |
| `external-exfat` | 5/5 | 5/5 | n/a | applicabile 0/5 | 7765.5 ms | aggiornamento-manuale | **limitato** |
| `sync-gdrive` | 5/5 | 5/5 | 3/3 | applicabile 5/5 | 25.3 ms | notifiche | **limitato** |
| `network-smb` | 5/5 | 5/5 | 0/5 | applicabile 0/5 | 95.2 ms | notifiche+riconciliazione-periodica | **limitato** |

- «Consegna» conta le ripetizioni in cui creazione, rinomina, modifica ed eliminazione producono ciascuna l'evento atteso entro la scadenza: E01 dal banco, E02 da `fsbench external-op` come altro processo, E03 da un altro client. `n/a`: E03 è `non-applicabile` su APFS locale e sugli esterni, perché c'è un solo Mac.
- E03 su `sync-gdrive` è la rinomina dal sito web di Google Drive, 3 ripetizioni manuali, con flag `ItemRenamed` e `ItemIsFile` e una latenza da 18332.7 a 26678.9 ms dalla stampa dell'azione, limite superiore che comprende il tempo umano. E03 su `network-smb` è una scrittura diretta nella cartella condivisa: nessuna delle quattro operazioni produce un evento, in 5 ripetizioni su 5.
- L'enumerazione è di 1.000 file con le chiavi del catalogo, senza discendere, 5 ripetizioni; per SMB il volume si rimonta prima di ognuna. I p50 sono 16.3 ms (`apfs-local`), 13.2 ms (`external-apfs`), 420.4 ms (`external-exfat`), 19.7 ms (`sync-gdrive`) e 89.9 ms (`network-smb`). Il p95 di `external-exfat` è il primo campione, freddo (§ *Limiti dichiarati*, punto 11).
- Il meccanismo è quello di `MechanismRule.decide` sui dati grezzi, uguale a `mechanisms` del JSON. Le soglie sono quelle del piano: E01 ed E02 al 100%, E03 al 100% o non applicabile, E05 applicabile per `notifiche`; p95 ≤ 600 ms per la riconciliazione periodica, con periodo dichiarato di 30 s.

**Eventi sui file con `UF_TRACKED` (E07).** `sys/stat.h` dichiara che per i file con `UF_TRACKED` non si emettono più notifiche di eliminazione o rinomina. La misura non lo conferma: su `apfs-local`, `external-apfs` e `sync-gdrive`, con il flag impostato (`UF_TRACKED=sì`), rinomina ed eliminazione sono consegnate in 5 ripetizioni su 5. Su `external-exfat` e `network-smb` il flag non si imposta (`UF_TRACKED=no`, 5 su 5), e gli eventi sono consegnati come per un file qualsiasi.

### Classi a supporto limitato

- `external-exfat` — `aggiornamento-manuale`: `E05 applicabile 0/5`; `enumerazione p95 7765.5 ms > 600 ms`.
- `sync-gdrive` — `notifiche`: `O5-image-metadata trasferisce`.
- `network-smb` — `notifiche+riconciliazione-periodica`: `E03 consegnato 0/5`; `E05 applicabile 0/5`.

Le ragioni sono quelle del JSON, nell'ordine. Che cosa le sostiene:

- **`external-exfat`.** Le notifiche consegnano tutto (E01 ed E02 5/5), ma l'id persistito non è applicabile perché l'archivio cambia a ogni rimontaggio, e l'enumerazione supera la soglia. Senza il primo campione il massimo sarebbe 438.7 ms, sotto la soglia, e la regola avrebbe dato `notifiche+riconciliazione-periodica`: la regola non è stata cambiata, e il limite del protocollo è dichiarato (§ *Limiti dichiarati*, punto 11). In ogni caso la classe resta limitata per E05.
- **`sync-gdrive`.** Il meccanismo è `notifiche`, ma la lettura dei metadati dell'immagine di un file non materializzato lo scarica (O5, 3 su 3, § *File non materializzati*): una sola operazione di sola visualizzazione basta a rendere il supporto limitato. A questa ragione si aggiunge un fatto che la regola non conta: la chiusura del servizio non produce eventi (§ *Smontaggio, rimontaggio e cronologia*).
- **`network-smb`.** Le modifiche dell'altro client non producono eventi (E03 0/5) e l'archivio degli eventi non esiste (E05 0/5): le notifiche coprono solo le scritture fatte da questo Mac. L'enumerazione di 1.000 file costa 95.2 ms al p95, entro la soglia della riconciliazione periodica.

Nessuna classe è limitata perché una riga `supportato` di FR-054 scenda di livello: le righe 1–5 restano `supportato` su ogni classe (§ *Matrice dei casi di FR-054*).

## File non materializzati

| Classe | Operazione | Prove | Trasferimento | Oracolo |
|---|---|---|---|---|
| `network-smb` | `O0-idle` | 3 | no (0/3) | rumore di `lo0`: 2048, 1024, 2048 B |
| `network-smb` | `O1-enumerate` | 3 | no (0/3) | `lo0` netto 4096, 5120, 5120 B su file di 1.30 MB |
| `network-smb` | `O2-stat` | 3 | no (0/3) | `lo0` netto 4096, 3072, 4096 B |
| `network-smb` | `O3-type` | 3 | no (0/3) | `lo0` netto 4096, 4096, 4096 B |
| `network-smb` | `O4-bookmark` | 3 | no (0/3) | `lo0` netto 6144, 5120, 6144 B |
| `network-smb` | `O5-image-metadata` | 3 | no (0/3) | `lo0` netto 23552, 23552, 22528 B, sotto il 50% del file |
| `network-smb` | `O6-read-content` | 3 | sì (3/3) | controllo positivo: `lo0` netto 1314816, 1312768, 1313792 B |
| `sync-gdrive` | `O0-idle` | 3 | no (0/3) | `SF_DATALESS` prima 3/3, dopo 3/3 |
| `sync-gdrive` | `O1-enumerate` | 3 | no (0/3) | `SF_DATALESS` prima 3/3, dopo 3/3 |
| `sync-gdrive` | `O2-stat` | 3 | no (0/3) | `SF_DATALESS` prima 3/3, dopo 3/3 |
| `sync-gdrive` | `O3-type` | 3 | no (0/3) | `SF_DATALESS` prima 3/3, dopo 3/3 |
| `sync-gdrive` | `O4-bookmark` | 3 | no (0/3) | `SF_DATALESS` prima 3/3, dopo 3/3 |
| `sync-gdrive` | `O5-image-metadata` | 3 | sì (3/3) | `SF_DATALESS` prima 3/3, dopo 0/3 |
| `sync-gdrive` | `O6-read-content` | 3 | sì (3/3) | controllo positivo: `SF_DATALESS` prima 3/3, dopo 0/3 |
| `sync-gdrive` | `O1-enumerate` con `materialize-off` | 1 | no (0/1) | `SF_DATALESS` dopo 1/1, nessun errore |
| `sync-gdrive` | `O2-stat` con `materialize-off` | 1 | no (0/1) | `SF_DATALESS` dopo 1/1, nessun errore |
| `sync-gdrive` | `O3-type` con `materialize-off` | 1 | no (0/1) | `SF_DATALESS` dopo 1/1, nessun errore |
| `sync-gdrive` | `O4-bookmark` con `materialize-off` | 1 | no (0/1) | `SF_DATALESS` dopo 1/1, nessun errore |
| `sync-gdrive` | `O5-image-metadata` con `materialize-off` | 1 | no (0/1) | `SF_DATALESS` dopo 1/1; errore `NSCocoaErrorDomain#259`, il file «isn’t in the correct format» |
| `sync-gdrive` | `O6-read-content` con `materialize-off` | 1 | no (0/1) | `SF_DATALESS` dopo 1/1; errore `NSCocoaErrorDomain#256`, il file «couldn’t be opened» |

- Ogni operazione usa file dedicati di circa 1.30 MB (da 1301632 a 1302919 B), mai toccati prima dal client. Su Drive i 24 file sono stati resi non materializzati con `evictUbiquitousItem` (`evictionMethod: api`); su SMB sono stati scritti direttamente nella cartella condivisa.
- **Oracolo di Drive:** `SF_DATALESS` ancora impostato dopo l'operazione significa nessun trasferimento. Con `materialize-off` il thread esegue l'operazione con `IOPOL_MATERIALIZE_DATALESS_FILES_OFF`: un errore prova che l'operazione richiederebbe il contenuto.
- **Oracolo di SMB:** il volume si rimonta prima di ogni operazione, a cache fredda; l'operazione è un trasferimento se i byte in ingresso su `lo0`, al netto della mediana di `O0-idle`, sono almeno il 50% della dimensione del file.
- **Il controllo positivo regge:** `O6-read-content` è trasferito in 3 ripetizioni su 3 su entrambe le classi, e `invalid` è vuoto.
- **Su Drive O1–O4 non trasferiscono e O5 sì**, in 3 ripetizioni su 3: leggere i metadati dell'immagine con `CGImageSourceCopyPropertiesAtIndex`, anche con `kCGImageSourceShouldCache = false`, scarica il file. Con `materialize-off` la stessa lettura fallisce senza scaricare (1 su 1).
- **Su SMB nessuna operazione O1–O5 è un trasferimento** secondo la regola. O5 legge però da 22528 a 23552 B per file, circa l'1.8% del file: l'intestazione dell'immagine attraversa la rete, il contenuto no.

### Distinguibilità senza scaricare

| Classe | Segnale | Disponibile | Valore osservato |
|---|---|---|---|
| `network-smb` | `volumeIsLocal` | sì | false |
| `sync-gdrive` | `SF_DATALESS` | sì | sì |
| `sync-gdrive` | `st_blocks==0` | sì | sì |
| `sync-gdrive` | `ubiquitousItemDownloadingStatus` | sì | NSURLUbiquitousItemDownloadingStatusNotDownloaded |
| `sync-gdrive` | `isUbiquitousItem` | sì | sì |
| `sync-gdrive` | `dimensioneLogica` | sì | 1302808 |

- Su Drive un file non materializzato si riconosce senza scaricarlo da `SF_DATALESS` in `st_flags`, da `st_blocks == 0` e da `ubiquitousItemDownloadingStatus`; la dimensione logica resta quella del file, e non lo distingue.
- Su SMB il segnale è **di classe**, non di file: `volumeIsLocal = false` dice che nessun file del volume è locale. Il banco non ha trovato un segnale per singolo file, e il documento non ne inventa uno.

## Matrice dei casi di FR-054

Combinazione adottata: `documentId` + `fileId` (identificatore di documento e identificatore di file)

| Caso | Livello PRD | APFS locale | Esterno APFS | Esterno ExFAT | Cartella sincronizzata | Volume di rete | Esito |
|---|---|---|---|---|---|---|---|
| Rinomina o spostamento eseguiti dall'app | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| Rinomina nella cartella osservata, con sidecar presente accanto | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| Immagine e sidecar spostati insieme in un'altra cartella poi aperta nell'app | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| Salvataggio atomico dell'immagine da un'altra applicazione, sidecar intatto | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| Copia dell'immagine con il suo sidecar | supportato | supportato | supportato | supportato | supportato | supportato | confermata |
| Immagine spostata da sola, sidecar lasciato indietro | non supportato | supportato | supportato | supportato | supportato | supportato | spostata |
| Immagine spostata su un altro volume senza sidecar | non supportato | non supportato | non supportato | non supportato | non supportato | non supportato | confermata |
| Immagine con contenuto modificato e sidecar assente | non supportato | supportato | supportato | non supportato | supportato | non supportato | spostata |
| Immagine ritrovata in una cartella già indicizzata, senza sidecar | recupero best-effort | supportato | supportato | supportato | supportato | supportato | spostata |
| Sidecar orfano, immagine corrispondente non trovata | recupero best-effort, segnalato | non supportato | non supportato | non supportato | non supportato | non supportato | spostata |
| Immagine con contenuto modificato sul posto e sidecar assente (`M08a-ext-modify-in-place`) | non supportato | supportato | supportato | supportato | supportato | supportato | aggiunta |
| Immagine con contenuto modificato per sostituzione atomica e sidecar assente (`M08b-ext-modify-atomic`) | non supportato | supportato | supportato | non supportato | supportato | non supportato | aggiunta |

**Legenda.**

- Le prime 10 righe sono quelle di FR-054, nel testo e nell'ordine del PRD. Ogni riga ha una prova: `M01-app-rename-move`, `M02-ext-rename-pair`, `M03-ext-move-pair`, `M04a-ext-safe-save-cocoa` e `M04b-ext-safe-save-posix`, `M05-ext-copy-pair`, `M06-ext-move-image-alone`, `M07-ext-move-image-cross-volume`, `M08a-ext-modify-in-place` e `M08b-ext-modify-atomic`, `M09-ext-move-between-indexed`, `M10-ext-orphan-sidecar`. Ogni prova ha 5 ripetizioni per classe, e le operazioni da M02 a M10 le esegue un altro processo.
- Il livello per classe è quello di `MatrixRule.level` con la combinazione adottata, uguale a `matrixLevels` del JSON: **supportato** se in tutte le ripetizioni l'associazione si recupera per via diretta, cioè con il sidecar accanto all'immagine o con almeno una primitiva della combinazione che sopravvive (per M05 la copia deve avere inoltre identificatori distinti dall'originale); **best-effort** se ci riesce in alcune ripetizioni; **non supportato** altrimenti. Una primitiva `non-disponibile` non conta mai come via diretta.
- Una riga con due varianti (4 e 8) prende il livello peggiore delle due. M04a e M04b danno lo stesso livello su ogni classe; M08a e M08b no, e diventano le due righe `aggiunta`.
- `confermata`: il livello misurato coincide con quello del PRD su tutte le classi. `spostata`: no, con il livello per classe nella riga. `aggiunta`: un caso che la misura separa e il PRD non prevede.
- Il livello del PRD «recupero best-effort» delle righe 9 e 10 corrisponde a `best-effort` della regola.

**Che cosa sostiene ogni riga.**

- **Righe 1–5, confermate.** Il sidecar è accanto all'immagine in 5 ripetizioni su 5 su ogni classe, e in M05 la copia ha identificatori distinti dall'originale in 5 su 5. Su `external-exfat` e `network-smb` la riga 4 poggia sul solo sidecar: l'identificatore di file è perso in M04a e M04b (0/5) e quello di documento non è disponibile.
- **Riga 6, spostata a `supportato` su tutte le classi.** Il sidecar resta indietro (accanto 0/5), ma l'identificatore di file sopravvive allo spostamento in 5 ripetizioni su 5 su ogni classe, e quello di documento su APFS locale, esterno APFS e Drive. Perché il giudizio si ritrovi non basta che l'identificatore sopravviva: il catalogo deve vedere il file nella nuova posizione e tenere il giudizio legato all'identificatore di file. La misura prova la sopravvivenza dell'identificatore, non il recupero del giudizio. Il sidecar lasciato indietro diventa il caso della riga 10. Su ExFAT la riga poggia sull'identificatore di file, non dichiarato persistente (§ *Limiti dichiarati*, punto 10).
- **Riga 7, confermata.** Ogni primitiva è persa in 5 ripetizioni su 5 su ogni classe, e il sidecar non è accanto.
- **Riga 8, spostata, e due righe aggiunte.** La modifica sul posto (M08a) conserva l'identificatore di file in 5 su 5 su ogni classe: `supportato` ovunque. La sostituzione atomica (M08b) perde l'identificatore di file in 5 su 5 su ogni classe; regge l'identificatore di documento, 5 su 5, su APFS locale, esterno APFS e Drive, mentre su ExFAT e SMB non è disponibile, e la riga è `non supportato`. La riga separa quindi APFS da ExFAT e da SMB.
- **Riga 9, spostata a `supportato` su tutte le classi.** Lo spostamento da `indicizzata-a/` a `indicizzata-b/` sullo stesso volume conserva l'identificatore di file in 5 su 5 su ogni classe: la via diretta regge, senza ricorrere al recupero per contenuto.
- **Riga 10, spostata a `non supportato` per via diretta su tutte le classi.** L'immagine è portata sul volume di destinazione, ogni primitiva è persa in 5 su 5 e il sidecar non le è accanto. Il recupero per contenuto di FR-055, che non dipende da queste primitive e che questo cancello non misura, resta il livello del PRD, «recupero best-effort, segnalato», quando la via diretta non regge.

## Primitive e classi non supportate

| Elemento | Classe | Esito | Prova |
|---|---|---|---|
| identificatore di documento | `external-exfat` | non supportata | `documentId` `non-disponibile` in A1–A5, 23 ripetizioni su 23, motivo «documentId nullo prima dello scenario»; in E07 `UF_TRACKED=no` in 5 su 5 |
| identificatore di documento | `network-smb` | non supportata | `documentId` `non-disponibile` in A1–A4, 20 ripetizioni su 20, motivo «documentId nullo prima dello scenario»; in E07 `UF_TRACKED=no` in 5 su 5 |
| identificatore di volume | `network-smb` | non supportata | `volumeUuid` `non-disponibile` in A1–A4, 20 ripetizioni su 20, motivo «volumeUuid nullo prima dello scenario»; `volumeUUID` nullo nei fatti del volume |
| classe di volume | `external-exfat` | supporto limitato | `aggiornamento-manuale`: E05 applicabile 0/5 (UUID dell'archivio cambiato a ogni rimontaggio); enumerazione p95 7765.5 ms > 600 ms, primo di 5 campioni |
| classe di volume | `sync-gdrive` | supporto limitato | `notifiche`: O5-image-metadata trasferisce in 3 ripetizioni su 3 (`SF_DATALESS` azzerato) |
| classe di volume | `network-smb` | supporto limitato | `notifiche+riconciliazione-periodica`: E03 consegnato 0/5; E05 applicabile 0/5 (archivio assente) |

- Le tre righe `non supportata` sono tutte le coppie primitiva × classe senza alcuna sopravvivenza in AC-2. Ogni altra coppia sopravvive almeno in uno scenario.
- Senza essere `non supportata`, il **bookmark su ExFAT** non regge rinomina e spostamento nello stesso volume (A1 e A2, 0/5 e 0/5), e **nessuna primitiva** regge lo spostamento su un altro volume (A3, 0/5 su ogni classe).
- Nessuna cella `supportato` della matrice di FR-054 poggia su una primitiva `non-disponibile` per quella classe: su `external-exfat` e `network-smb` i livelli `supportato` vengono dal sidecar accanto o dall'identificatore di file.

**Nessuna primitiva non misurata ha sostituito una primitiva che ha fallito.** Dove l'identificatore di documento o di volume è `non-disponibile`, la cella resta `n/d` e la riga della matrice si valuta senza di esso; nessun'altra chiave è stata introdotta per chiudere una cella.

## Esito su ADR-011

ADR-011: **emendato**

Testo del PRD: `docs/PRD.md`, riga 534, «ADR-011 — Identità dalle primitive di sistema; conservazione dei giudizi come matrice di casi, non come promessa».

**Che cosa regge.**

- **L'identità dalle primitive di sistema.** La combinazione adottata, `documentId` + `fileId`, porta 48 delle 60 celle prova × classe a `supportato`, il massimo fra i 15 sottoinsiemi candidati; tutte le righe che il PRD dà `supportato` restano tali su ogni classe.
- **La matrice esplicita al posto della promessa.** Tre livelli bastano a descrivere ogni esito misurato; nessuna prova ha dato `best-effort` per via diretta.
- **L'hash non serve come identità** nei casi misurati: la via diretta regge o cade per primitive e sidecar, e il recupero per contenuto resta quello di FR-055.

**Che cosa non regge.**

1. **La combinazione non è quella del testo.** ADR-011 nomina identificatore di risorsa, di documento e di volume più i bookmark. La misura adotta **identificatore di file e identificatore di documento**, con l'identificatore di volume come qualificatore. L'identificatore di risorsa pareggia nel conteggio con l'identificatore di file (48 celle anche `documentId` + `resourceId`) ma si perde a ogni smontaggio e rimontaggio (A4 0/5 su `external-apfs`, `external-exfat` e `network-smb`; A5 0/3), mentre l'identificatore di file sopravvive (A4 5/5, A5 3/3): non può essere la chiave persistita. Il bookmark non entra nella combinazione e su ExFAT non regge rinomina né spostamento (A1 e A2 0/5).
2. **`volume + inode` non è un'alternativa artigianale.** È la coppia `volumeUUIDStringKey` + `fileIdentifierKey`, esposta dal sistema e misurata come le altre primitive. Il *Motivo* che la scarta non regge.
3. **La combinazione dipende dalla classe di volume.** L'identificatore di documento esiste solo su APFS e solo con `UF_TRACKED`; su ExFAT e SMB l'identità poggia sul solo identificatore di file, che su ExFAT il sistema non dichiara persistente, e sul volume di rete manca anche l'identificatore di volume.
4. **«Se l'utente sposta la sola immagine nessun meccanismo può recuperare quel caso» non regge nello stesso volume.** M06 è `supportato` su ogni classe: l'identificatore di file sopravvive in 5 su 5. Regge invece su un altro volume: M07 e M10 sono `non supportato` su ogni classe.
5. **`UF_TRACKED` ha un costo che il testo non dichiara.** È una scrittura di metadati sul file dell'utente, da leggere accanto a FR-047 (§ *Limiti dichiarati*, punto 9).

**Le domande del cancello** (`docs/PRD.md`, riga 173):

- **Quale combinazione regge sui casi reali.** Identificatore di file e identificatore di documento, `documentId` + `fileId`, con 48 celle `supportato` su 60; l'identificatore di volume ne qualifica il valore, e su ExFAT e SMB resta il solo identificatore di file.
- **Che cosa sopravvive a rinomina, spostamento, spostamento tra volumi, smontaggio e rimontaggio.** Rinomina e spostamento nello stesso volume: ogni primitiva disponibile, salvo il bookmark su ExFAT. Spostamento tra volumi: nessuna, 0/5 su ogni classe. Smontaggio ed estrazione: identificatore di file, di documento, di volume e bookmark; non l'identificatore di risorsa.
- **Quali primitive non reggono.** L'identificatore di documento su ExFAT e SMB, l'identificatore di volume su SMB (§ *Primitive e classi non supportate*), l'identificatore di risorsa a ogni smontaggio.
- **Come cambia la matrice di FR-054.** Righe 1–5 e 7 confermate; righe 6 e 9 spostate a `supportato`; riga 8 spostata, `non supportato` solo su ExFAT e SMB, con due righe aggiunte per le sue varianti; riga 10 `non supportato` per via diretta, con il recupero per contenuto di FR-055 come livello del PRD.

### Testo di sostituzione

> **ADR-011 — Identità dalle primitive di sistema, per classe di volume; conservazione dei giudizi come matrice di casi, non come promessa.** *Decisione:* l'identità di un file si costruisce su due chiavi di risorsa che il sistema espone, l'**identificatore di file** (`fileIdentifierKey`, `fileId`) e l'**identificatore di documento** (`documentIdentifierKey`, `documentId`, che esiste solo sui file con il flag `UF_TRACKED`), qualificate dall'**identificatore di volume** (`volumeUUIDStringKey`): è la combinazione stabilita dal cancello n°2. Un'associazione è recuperata per via diretta se il sidecar è accanto all'immagine oppure se almeno una delle due chiavi coincide sullo stesso volume. L'identificatore di risorsa non è una chiave persistita, perché cambia a ogni smontaggio e rimontaggio; il bookmark resta la forma persistente per ritrovare un percorso, non per dire se il file è lo stesso. La combinazione vale per classe di volume: su APFS (locale, esterno, cartella sincronizzata) valgono entrambe le chiavi; su ExFAT e sul volume di rete l'identificatore di documento non è disponibile e l'identità poggia sul solo identificatore di file, che su ExFAT il sistema non dichiara persistente; sul volume di rete manca anche l'identificatore di volume. La **validità** resta `mtime + size` e la sua scadenza non tocca mai i giudizi. L'hash è **recupero best-effort su materiale già indicizzato**, non identità. Al posto della promessa "i giudizi sopravvivono agli spostamenti esterni" il documento pubblica una **matrice esplicita per classe di volume** che classifica ogni caso come supportato, best-effort o non supportato (FR-054), nella forma misurata dal cancello n°2 in `Spikes/02-fsevents-identity/RESULT.md`, § *Matrice dei casi di FR-054*. *Motivo:* le primitive esposte dal sistema hanno proprietà di persistenza diverse, e la misura le separa. Identificatore di file e di documento sopravvivono a rinomina, spostamento nello stesso volume, smontaggio ed estrazione dove esistono; l'identificatore di documento sopravvive anche alla sostituzione atomica, che cambia l'identificatore di file; nessuna primitiva sopravvive allo spostamento su un altro volume. `volume + inode` non è una formulazione artigianale: è la coppia di chiavi che il sistema espone, misurata come le altre. L'hash era giustificato come "già calcolato" mentre i duplicati lo calcolano per intero solo su collisione, e comunque due duplicati esatti lo condividono. Se l'utente sposta la sola immagine nello stesso volume, il sidecar resta indietro ma l'identità del file regge; su un altro volume nessuna primitiva la conserva, e quel caso resta non supportato per via diretta. *Conseguenza:* la matrice è contenuto di prodotto visibile, per classe di volume, e non una nota tecnica; il catalogo persiste identificatore di file, identificatore di documento e identificatore di volume; impostare `UF_TRACKED` è una scrittura di metadati sul file dell'utente, da dichiarare accanto a FR-047, e senza di essa la sostituzione atomica non è riconoscibile; l'hash si calcola quando è già necessario per altro. Verificato dal cancello n°2.

Il testo non è applicato a `docs/PRD.md`.

## Esito su ADR-012

ADR-012: **emendato**

Testo del PRD: `docs/PRD.md`, riga 535, «ADR-012 — Eventi come suggerimento, riconciliazione come verità», con il mandato al cancello n°2 di nominare le classi che richiedono un meccanismo diverso.

**Che cosa regge.**

- **Gli eventi come suggerimento e la riconciliazione come verità.** Nessuna provocazione produce un flag che segnali la cronologia mancante, e le modifiche di un altro client su SMB non producono eventi (E03 0/5): la correttezza della vista non può dipendere dagli eventi, come il testo afferma.
- **Classi diverse richiedono meccanismi diversi.** La misura ne nomina tre su cinque classi: `notifiche`, `notifiche+riconciliazione-periodica`, `aggiornamento-manuale`.
- **I file non materializzati si riconoscono senza scaricarli** su Drive (`SF_DATALESS`, `st_blocks == 0`, `ubiquitousItemDownloadingStatus`), e su SMB la classe intera è non locale.

**Che cosa non regge.**

1. **L'identificatore d'evento legato al solo UUID del volume.** Su ExFAT l'UUID del volume resta lo stesso allo smontaggio (A4 5/5) mentre l'UUID dell'archivio degli eventi cambia a ogni rimontaggio (E05 5/5). Dopo la cancellazione della partizione (H2) la riproduzione con l'id salvato termina con `HistoryDone` come una riproduzione riuscita. Il solo segnale affidabile osservato è l'UUID dell'archivio (`FSEventsCopyUUIDForDevice`): l'id va legato anche a quello, e sul volume di rete l'archivio non esiste.
2. **La «cronologia non disponibile» non si annuncia.** H1, H2 e H3 non consegnano `MustScanSubDirs`, `UserDropped`, `KernelDropped`, `EventIdsWrapped` né `RootChanged`. La condizione si riconosce confrontando gli UUID salvati, non aspettando un flag.
3. **«Volume smontato» non è uniforme fra le classi.** Sugli esterni lo smontaggio si vede solo dal flusso sul genitore (`Unmount` 5/5; radice senza flag 5/5); su SMB la radice riceve `MustScanSubDirs` (5/5); su Drive la chiusura del servizio non produce alcun `Unmount` (0/5), e la condizione «volume non disponibile» va ricavata da altro.
4. **«Mai scaricati implicitamente» richiede una politica esplicita.** Su Drive la lettura dei metadati dell'immagine scarica il file (O5, 3 su 3); con la materializzazione disattivata per il thread la stessa lettura fallisce senza scaricare (1 su 1).
5. **Il mandato chiede di nominare il meccanismo per classe**, che il testo lascia aperto.

**Le domande del cancello** (`docs/PRD.md`, riga 174):

- **Le notifiche offrono lo stesso contratto su ogni classe?** No. Consegnano le scritture di questo Mac su ogni classe (E01 ed E02 5/5); le modifiche di un altro client arrivano da Drive (E03 3/3) ma non da SMB (0/5); l'id persistito è applicabile su APFS locale, esterno APFS e Drive (5/5) e non su ExFAT né su SMB (0/5).
- **Che cosa riceve l'osservatore a smontaggio e rimontaggio?** Sugli esterni nulla sulla radice e `Unmount`/`Mount` sul genitore; su SMB `MustScanSubDirs` sulla radice; su Drive nessun segnale di indisponibilità. In ogni classe che si smonta, e su Drive dopo la riapertura, il flusso aperto continua a consegnare dopo il rimontaggio (5/5).
- **Che cosa si osserva quando la cronologia non è più disponibile?** Nessun flag: `HistoryDone` dopo gli eventi conservati (H1), oppure dopo eventi di un archivio nuovo con UUID diverso (H2), oppure subito, con archivio assente (H3).
- **Quali classi richiedono riconciliazione periodica, aggiornamento manuale o supporto limitato?** `network-smb` richiede notifiche e riconciliazione periodica; `external-exfat` aggiornamento manuale; `external-exfat`, `sync-gdrive` e `network-smb` sono a supporto limitato (§ *Classi a supporto limitato*). Nessuna classe è risultata non supportata.

### Testo di sostituzione

> **ADR-012 — Eventi come suggerimento, riconciliazione come verità, si promette l'avvio e non il completamento; meccanismo di aggiornamento per classe di volume.** *Decisione:* l'osservatore non aggiorna mai il catalogo dal contenuto di un evento: raccoglie, smorza in una **finestra di quiete**, coalesce per ambito, e attiva un **riconciliatore** che rienumera e calcola la differenza. Oltre al debounce esiste un tempo massimo entro il quale la riconciliazione viene **avviata**, anche se gli eventi continuano ad arrivare; il suo I/O è **annullabile e soggetto a scadenza**, e l'interfaccia espone lo **stato di freschezza** — aggiornata, aggiornamento in corso, potenzialmente obsoleta, volume non disponibile. Sono esclusi i file di servizio, i temporanei, i nascosti e **le scritture prodotte dall'app stessa**. L'identificatore d'evento è persistito **legato all'UUID del volume e all'UUID dell'archivio degli eventi del volume**, e si applica solo se entrambi coincidono con quelli salvati: un archivio assente o cambiato, identificatori eliminati o riavvolti, volumi smontati o ripristinati, cambio della radice e segnalazioni di eventi persi portano alla riconciliazione completa. La cronologia mancante non si annuncia con un flag: si riconosce dagli UUID. Lo smontaggio si osserva sul genitore del punto di montaggio, e per una cartella sincronizzata l'indisponibilità del servizio si ricava dallo stato del servizio, non dagli eventi. Il meccanismo è stabilito per classe di volume dal cancello n°2: **notifiche** su APFS locale e su volume esterno APFS, con supporto completo; **notifiche** su cartella sincronizzata (Google Drive per desktop), con supporto **limitato** perché la lettura dei metadati dell'immagine di un file non materializzato lo scarica; **notifiche e riconciliazione periodica**, con periodo di 30 s, su volume di rete (SMB), con supporto **limitato** perché le modifiche di un altro client non producono eventi e l'archivio degli eventi non esiste; **aggiornamento manuale** su volume esterno ExFAT, con supporto **limitato** perché l'archivio degli eventi cambia a ogni rimontaggio e l'enumerazione di 1.000 file ha superato i 600 ms; con una riserva: il superamento poggia sul primo campione di enumerazione, freddo (7765.5 ms, mentre gli altri quattro stanno fra 293.1 e 438.7 ms), e il costo va rimisurato con un campione di riscaldamento prima di confermare l'aggiornamento manuale. Le classi a supporto limitato lo dichiarano sulla cartella aperta. Su volumi di rete e cartelle sincronizzate i file non materializzati sono mostrati come tali e mai scaricati implicitamente: ogni operazione di sola visualizzazione che legge il file, come i metadati dell'immagine, si esegue con la materializzazione disattivata e tratta il fallimento come «file non materializzato». *Motivo:* l'infrastruttura di notifica è rumorosa, coalescente e lacunosa: la misura mostra un contratto diverso per ogni classe di volume, modifiche di un altro client che non arrivano, un archivio degli eventi che cambia o manca, e nessun flag che annunci la cronologia perduta. La sola finestra di quiete ha un difetto proprio — una raffica continua non la raggiunge mai — ma il tempo massimo introdotto per correggerlo ne aveva uno simmetrico: su un volume di rete bloccato o un servizio di sincronizzazione non disponibile **nessun limite può assicurare che l'operazione termini**. Promettere un aggiornamento entro un tempo massimo non sarebbe mantenibile; promettere l'avvio, e dire onestamente quando la vista può essere obsoleta, è ciò che il sistema può reggere. *Conseguenza:* il costo di una raffica è limitato a una riconciliazione per finestra e l'attesa massima prima del **tentativo** è dichiarata; gli stati di freschezza sono requisiti funzionali e non note tecniche; la correttezza della vista non dipende mai dalla completezza degli eventi; le classi a supporto limitato sono volume esterno ExFAT, cartella sincronizzata e volume di rete, e ciascuna lo dichiara con il proprio motivo. Verificato dal cancello n°2, salvo il comportamento sotto raffica, che il cancello non prova.

Il testo non è applicato a `docs/PRD.md`. La frase sul costo di una raffica resta quella del PRD e non è verificata da questo cancello (§ *Limiti dichiarati*, punto 5).

## Conseguenze per la costruzione

Che cosa la Tappa 1 (apertura della cartella, griglia, stati di freschezza) e la Tappa 2 (giudizio, sidecar, matrice dei casi) ereditano, misurato invece che ipotizzato. Ogni regola vale per le cinque realizzazioni di § *Configurazione*.

**Tappa 1.**

1. **Le chiavi del catalogo.** Identificatore di file, identificatore di documento quando esiste, identificatore di volume. L'identificatore di risorsa serve solo dentro una sessione di montaggio; il bookmark serve a ritrovare un percorso.
2. **Il meccanismo per classe**, da § *Meccanismo di aggiornamento per classe*: notifiche su APFS locale, esterno APFS e Drive; notifiche e riconciliazione periodica a 30 s su SMB; aggiornamento manuale su ExFAT. I fatti che il banco ha registrato per distinguere le classi sono il formato, `volumeIsLocal`, l'archivio FSEvents e il percorso sotto `~/Library/CloudStorage`; come il prodotto riconosca la classe di una cartella resta da decidere.
3. **L'id persistito legato a due UUID**, volume e archivio, e confrontato prima di ogni riproduzione: un UUID diverso o nullo porta alla riconciliazione completa (FR-013, FR-014). È l'unico modo osservato di accorgersi della cronologia perduta.
4. **Lo smontaggio osservato sul genitore** del punto di montaggio (`Unmount`/`Mount`) per gli esterni, `MustScanSubDirs` sulla radice per SMB, e lo stato del servizio per Drive, che non produce eventi quando si chiude.
5. **La dichiarazione di supporto limitato** (FR-017) per ExFAT, Drive e SMB, con le ragioni di § *Classi a supporto limitato*.
6. **Nessun trasferimento dalla sola visualizzazione** (FR-016, NFR-S1). Su Drive i metadati dell'immagine si leggono con la materializzazione disattivata per il thread, e un file non materializzato si mostra come tale da `SF_DATALESS`. Su SMB l'intestazione dell'immagine attraversa comunque la rete, da 22528 a 23552 B per file: il costo per una griglia grande non è misurato.
7. **Il costo di enumerazione su ExFAT va rimisurato** con un campione di riscaldamento prima di decidere se l'aggiornamento manuale possa diventare riconciliazione periodica: i campioni successivi al primo stanno fra 293.1 e 438.7 ms.
8. **Le raffiche restano da provare.** Il test di lunga durata sugli eventi prescritto dal PRD è la prima occasione per misurare `UserDropped` e `KernelDropped`.

**Tappa 2.**

9. **La matrice di FR-054 per classe** di § *Matrice dei casi di FR-054*, con le due righe aggiunte, è il contenuto della matrice in interfaccia. La riga 10 resta affidata al recupero per contenuto di FR-055.
10. **La decisione su `UF_TRACKED`.** Senza il flag l'identificatore di documento non esiste, e la sostituzione atomica di un'altra applicazione (M08b) non è riconoscibile su nessuna classe: l'identificatore di file è perso in 5 su 5. Con il flag è una scrittura di metadati sul file dell'utente, da confrontare con FR-047; la misura non mostra se Drive la sincronizzi. Gli eventi di rinomina ed eliminazione dei file con il flag continuano ad arrivare (E07).
11. **ExFAT e SMB senza identificatore di documento.** Dopo un salvataggio atomico l'associazione regge solo per il sidecar accanto all'immagine (M04 su ExFAT e SMB). Su ExFAT l'identificatore di file non è dichiarato persistente dal sistema: il catalogo deve prevedere che cambi.
