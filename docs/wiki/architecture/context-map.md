---
type: context-map
title: Mappa dei contesti
description: Confini logici di iMAGE Surfer; nessun contesto è evidenziato da codice di prodotto, le dodici aree previste dal PRD sono registrate come non risolte, ADR-009, ADR-007, ADR-011 e ADR-012 sono chiusi dai cancelli n°1, n°4 e n°2 e resta provvisorio il solo ADR-013
status: reviewed
sources:
    - path: .
      role: repository-inventory
    - path: docs/PRD.md
      role: product-intent
review:
    content_hash: sha256:143833e0db070996a120b164e9372c935f122fa1e97fd3910a5c157892179702
    evidence_revision: 80fa34970f115aa109fd2a7c0800a216ad45aafe
    evidence_hash: sha256:dc05d93ff30fb15119ada5c671923746ed98d2e94fa9be6ff71cb3d24af09a78
    reviewed_at: "2026-12-01T14:07:57Z"
---
# Mappa dei contesti

<!-- archetipo:wiki section=contexts -->

## Contesti

**Nessun contesto delimitato e nessun candidato di capacità è oggi supportato da evidenza di codice di prodotto.** Non esistono sorgenti di prodotto, punti di ingresso dell'applicazione o schemi. L'unico codice del repository sono i banchi di misura usa-e-getta dei cancelli tecnici, quello del cancello n°1 (`Spikes/01-scale-memory/`), quello del cancello n°2 (`Spikes/02-fsevents-identity/`) e quello del cancello n°4 (`Spikes/04-crash-recovery/`), deliberatamente fuori dalla mappa dei domini: vedi [Mappa del codice](/engineering/code-map.md).

Le aree di capacità **previste** dal PRD sono elencate qui sotto come attese di progettazione, non come contesti. Non hanno una pagina di dominio propria, e non ne avranno una fino a quando esisterà codice che ne dimostri il comportamento.

| Area prevista | Responsabilità attesa | Evidenza attuale |
|---|---|---|
| Catalogo cartella | enumerazione, filtro per tipo immagine, identità dalle primitive di sistema e validità come chiavi distinte, osservazione con riconciliazione per differenza e tempo massimo, ordinamenti | nessun codice di prodotto, ma una **combinazione di primitive e un meccanismo per classe misurati e chiusi** dal cancello n°2: [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) e [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md). Identità su identificatore di file e di documento (`documentId` + `fileId`) qualificati dall'identificatore di volume; classi a supporto limitato `external-exfat` (aggiornamento manuale), `sync-gdrive` (notifiche) e `network-smb` (notifiche e riconciliazione periodica), da `Spikes/02-fsevents-identity/RESULT.md` |
| Metadati | lettura e normalizzazione di EXIF/IPTC/GPS e proprietà immagine | nessuna |
| Sidecar | scrittura atomica del singolo file XMP affiancato, coordinamento **cooperativo** con controllo della versione dentro l'accesso coordinato, verifica dopo la sostituzione, recupero da scritture non coordinate, conservazione dei campi di terzi | nessuna |
| Anteprime | generazione, cache su disco, decodifica sempre ridimensionata | nessuna |
| Ammissione del lavoro | code specializzate per tipo sotto budget comune; **stime al p95 misurato per tipo di lavoro, formato e classe**, con margine 1,5, riserva fissa per tipo di lavoro e limite per singolo elemento; banda di ritenzione con isteresi a soglie dichiarate, entrata 0,5 e uscita 1,0 schermate | nessun codice di prodotto, ma una **politica misurata e chiusa** dal cancello n°1: [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md) |
| Duplicati | duplicati esatti per contenuto a stadi di costo crescente e gruppi di quasi-duplicati | nessuna |
| Qualità e selezione | soggetto, qualità tecnica, punteggio estetico, punteggio scomposto con sovrapposizioni dichiarate e versionamento semantico | nessuna |
| Accesso al filesystem | punto unico di scrittura, bookmark delle cartelle, richiesta contestuale dei permessi. Confine **di codice**, non di sicurezza | nessuna |
| Operazioni su file | lotto recuperabile e non atomico: macchina a stati con log di intenti scritto prima dell'azione, ricontrollo delle precondizioni, passi idempotenti; **sei esiti**, i cinque del PRD con «compensato» che riporta all'origine ogni passo eseguito e dichiara gli scostamenti, più «interrotto prima di agire»; stato riconosciuto **dal disco** e file cercati per digest, anche nel Cestino; errori **classificati per ambito**, nell'ordine volume, scrittura, spazio e cause locali e mai dal solo errno: tre classi sistemiche sospendono il lotto, cinque locali fanno saltare il file; eliminazioni dal Cestino | nessun codice di prodotto, ma una **semantica di recupero misurata e chiusa** dal cancello n°4: [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md) |
| Cache derivata | archivio eliminabile dei soli dati ricalcolabili; **non autorevole**, può restare indietro ed essere riallineata | nessuna |
| Stato durevole | archivio non eliminabile **con contratto operativo proprio** (integrità, recupero da corruzione, retention limitata, disco pieno definito): registro, lotti aperti, scritture in attesa o fallite, stato di sincronizzazione | nessuna. Il cancello n°4 ha usato un registro sostitutivo, un file JSONL scritto con una sola `write(2)` per record seguita da `F_FULLFSYNC`, e **non** prova il contratto operativo di durabilità di ADR-003. La frase di ADR-007 «il registro vive in `DurableState`» resta quella del PRD, non verificata |
| Interfaccia | griglia, anteprima grande, pannello metadati, mappa dei tasti | nessuna |

<!-- archetipo:wiki section=relationships -->

## Relazioni

Nessuna relazione tra contesti è osservabile: non esistendo codice, non esistono collaborazioni, contratti o dipendenze da classificare. **Nessun nome di relazione DDD viene assegnato**, in nessun caso, perché nessuno sarebbe supportato da evidenza.

La sola dipendenza direzionale documentata nel PRD, e da verificare quando il codice esisterà, è che le aree previste consumano servizi del sistema operativo (anteprime, lettura immagini, visione artificiale, Cestino, eventi del filesystem) e non li incapsulano in un livello proprio, tranne che per l'accesso in scrittura al filesystem, che il PRD prescrive concentrato in un unico punto.

<!-- archetipo:wiki section=shared -->

## Infrastruttura condivisa

Nessuna infrastruttura condivisa è presente nel repository. Il PRD 1.2 distingue **tre nature di dato** con garanzie diverse e prescrive quattro elementi trasversali che, quando esisteranno, andranno mappati qui:

- la **cache derivata**, archivio eliminabile dei soli dati **ricalcolabili** (metadati, hash già calcolati, dati di similarità, anteprime, punteggi), più una copia dei giudizi per filtrare e ordinare;
- lo **stato durevole**, archivio **fisicamente separato e non eliminabile dall'interfaccia**: registro delle operazioni, lotti non completati, giudizi non ancora scritti nei sidecar o con scrittura fallita, stato di sincronizzazione. La separazione fisica, e non solo logica, è deliberata: il comando di svuotamento agisce su un file, quindi un archivio unico renderebbe impossibile offrirlo senza distruggere il registro;
- il **sidecar XMP affiancato**, sede portabile dei giudizi, che il PRD distingue dalla cache perché non è ricostruibile da nessuna sorgente;
- il **livello unico di accesso in scrittura al filesystem**, punto d'innesto dichiarato per una futura sandbox e sede della richiesta contestuale dei permessi;
- l'**ammissione del lavoro**, che il PRD 1.2 non modella più come coda unica ma come code specializzate per tipo sotto una politica di budget comune. Il cancello n°1 ha **emendato** ADR-009: i costi sono ora **stime calibrate su misura**, non costi misurati al momento dell'ammissione. Ogni stima è il p95 della propria cella, con margine 1,5 e riserva fissa per le allocazioni una tantum dei framework. Un limite per singolo elemento ferma l'elemento anomalo, definito dal costo e non dai pixel. Attorno alla parte visibile resta una banda di ritenzione 0,5/1,0 schermate. I valori sono in `Spikes/01-scale-memory/RESULT.md` e valgono per l'hardware lì dichiarato.

Le tre sedi non sono tenute insieme da transazioni — il filesystem non ne offre — ma da un **invariante direzionale**: stato durevole e sidecar sono autorevoli, la cache può restare indietro ed essere riallineata, con ordine di scrittura dichiarato e riconciliazione delle righe non allineate al riavvio. Il PRD 1.2 affermava che i due archivi non condividessero invarianti; la 1.3 corregge: l'invariante esiste ed è direzionale.

Il vocabolario dei contratti è dichiarato e va rispettato quando la Wiki descriverà il codice: **ricostruibile** per la cache derivata, **recuperabile** (non atomico e non sempre concludibile) per un lotto di operazioni su file, **best-effort** per il recupero dell'associazione tra giudizio e immagine e per la protezione della scrittura del sidecar verso applicazioni che non si coordinano. Nessuno dei tre è *garantito*, e il PRD dichiara come regola che **un meccanismo cooperativo o best-effort non venga mai descritto come se fosse impositivo**.

<!-- archetipo:wiki section=uncertainties -->

## Incertezze

- **Tutti i confini sono non risolti.** Le aree previste derivano dalla struttura di pacchetti proposta nel PRD, che è una proposta architetturale e non una constatazione. La loro effettiva granularità si deciderà su codice. Due revisioni successive hanno modificato l'elenco — la 1.1 ha estratto sidecar, pianificazione del lavoro e accesso al filesystem; la 1.2 ha scisso l'indice in due archivi — segno che la granularità proposta è ancora instabile.
- **Resta provvisorio il solo ADR-013.** Il PRD ne dichiarava provvisori cinque, subordinati all'esito di quattro cancelli tecnici che precedono la costruzione. Quattro sono ora chiusi. **ADR-009** (code e budget) ha un esito scritto dal cancello n°1, ed è **emendato** con valori misurati (`Spikes/01-scale-memory/RESULT.md`, [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md)). **ADR-007** (recuperabilità dei lotti) ha un esito scritto dal cancello n°4, ed è **emendato**: sei esiti invece di cinque, «compensato» ridefinito come ritorno all'origine di ogni passo con gli scostamenti dichiarati, file modificato dall'esterno e Cestino svuotato misurati come errori locali su un solo file (`Spikes/04-crash-recovery/RESULT.md`, [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md)). L'esito vale per un solo volume APFS locale su immagine disco e per l'arresto del processo con `SIGKILL`: non copre la perdita di alimentazione né il contratto di `DurableState`. **ADR-011** (identità e matrice dei casi) e **ADR-012** (eventi del filesystem) hanno un esito scritto dal cancello n°2, e sono entrambi **emendati**: l'identità poggia su identificatore di file e di documento, `documentId` + `fileId`, qualificati dall'identificatore di volume, e nessuna primitiva regge lo spostamento su un altro volume; il meccanismo di aggiornamento è stabilito per classe di volume, con `external-exfat`, `sync-gdrive` e `network-smb` a supporto limitato, e l'identificatore d'evento è legato anche all'UUID dell'archivio degli eventi, perché la cronologia perduta non si annuncia con alcun flag (`Spikes/02-fsevents-identity/RESULT.md`, [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md), [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md)). L'esito vale per un solo Mac, con il volume di rete raggiunto in loopback, un solo servizio di sincronizzazione (Google Drive per desktop) e un solo protocollo di rete (SMB), e senza raffiche di eventi: il comportamento sotto raffica di ADR-012 non è provato. Resta subordinato al cancello n°3, ancora aperto, il solo ADR-013 (sidecar XMP). Finché quel cancello non produce un esito scritto, le aree che ne dipendono, *Sidecar* in primo luogo, non sono solo prive di codice: sono prive di una decisione chiusa.
- **Una soglia del PRD è risultata non supportabile.** Su questa configurazione la sessione di lunga durata **cresce**: 6,75 MB/h, con intervallo di confidenza al 95% da 3,19 a 10,32 MB/h, distinguibile da zero. La parte di NFR-P9 «una sessione di lunga durata non mostra crescita monotona» è quindi registrata come non supportabile. La modifica proposta è una pendenza massima dichiarata di 16 MB/h su 60 minuti, sotto un tetto di picco di 560 MB. L'origine della crescita non è stata isolata. È un vincolo nuovo per l'area *Ammissione del lavoro* e per il test di lunga durata, non un'incertezza risolta.
- **Il confine più incerto è quello tra sidecar, cache e stato durevole.** Il PRD descrive tre sedi dello stesso giudizio con garanzie diverse, un invariante direzionale di autorità, uno stato di sincronizzazione esplicito e conflitti non risolvibili in silenzio nemmeno verso applicazioni che non si coordinano. Se sul codice quella macchina a stati risultasse sostanziale, la sincronizzazione dei giudizi diventerebbe una capacità a sé e non un dettaglio di tre componenti.
- **Il perimetro di sicurezza non coincide con nessun confine di questa mappa.** `Access` è un confine di codice; il processo resta unico, non in sandbox, e interpreta dati non fidati. ADR-016 registra il rischio come accettato per l'MVP e prevede l'isolamento futuro di decodifica e analisi in un processo separato: quando arriverà, sarà il primo confine **di sicurezza** del sistema e taglierà la mappa in modo trasversale alle aree qui elencate.
- Il PRD contiene assunti espressamente dichiarati da validare — convenzione di nome del sidecar, rappresentazione dello scarto, politica di conflitto in interfaccia, finestra di quiete e tempo massimo di riconciliazione, affidabilità dell'euristica sugli occhi, sovrapposizione tra qualità del volto e qualità tecnica, utilità del punteggio estetico, rinvio del supporto RAW, ricorsività delle operazioni massive — che possono modificare i confini prima che il codice esista. Sono attribuiti al PRD e non sono conoscenza verificata: vedi [PRD di iMAGE Surfer](/references/prd.md). Due assunti dell'elenco originale sono invece **risolti dal cancello n°2**: la combinazione di primitive di identità (`documentId` + `fileId`, vedi [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md)) e il comportamento su volumi di rete e cartelle sincronizzate (un meccanismo per classe, con `external-exfat`, `sync-gdrive` e `network-smb` a supporto limitato, vedi [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md)), entro i limiti di misura dichiarati alla voce precedente sugli ADR.

## Concetti collegati

- [Panoramica](/overview.md)
- [Mappa del codice](/engineering/code-map.md)
- [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md) — ADR-009 chiuso dal cancello n°1
- [Lotti di operazioni su file recuperabili con esiti dichiarati](/decisions/recoverable-file-batches.md) — ADR-007 chiuso dal cancello n°4
- [Identità dei file dalle primitive di sistema, misurata per classe di volume](/decisions/file-identity-primitives.md) — ADR-011 chiuso dal cancello n°2
- [Osservazione della cartella per classe di volume](/decisions/volume-class-observation.md) — ADR-012 chiuso dal cancello n°2
