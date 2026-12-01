# Spike 02 — Identità dei file ed eventi per classe di volume

Banco del **cancello tecnico n°2** (US-002): stabilisce, osservandole ripetutamente sul volume reale, quali primitive di identità dei file e quali eventi FSEvents reggono su ciascuna classe di volume. Chiude **ADR-011** (identità di un file) e **ADR-012** (osservazione delle cartelle e meccanismo di aggiornamento), e conferma o sposta i livelli della matrice di **FR-054**.

- [`PROCEDURE.md`](PROCEDURE.md): predisposizione dei quattro tipi di volume, esecuzione delle prove automatiche e manuali, chiusura. Dichiara il servizio di sincronizzazione (Google Drive per desktop) e il protocollo di rete (SMB in loopback).
- [`RESULT.md`](RESULT.md): l'esito scritto del cancello, con le tabelle misurate per classe di volume e l'esito su ADR-011, ADR-012 e la matrice di FR-054. Entrambi gli ADR risultano **emendati**, con il testo di sostituzione; ogni cella rimanda alla misura versionata.
- [`SINTESI.md`](SINTESI.md): la versione in linguaggio semplice di `RESULT.md`, con i rimandi alle due pagine di decisione della Wiki.
- [`measurements/`](measurements/): l'**unica** misura versionata, [`fsprobe-20261201T105053Z-92443ce6.json`](measurements/fsprobe-20261201T105053Z-92443ce6.json), prodotta da `fsbench combine` e copiata da `runs/`. Una misura `testOnly` non si versiona.
- `fixtures/`: la coppia versionata `IMG_0001.jpg` (JPEG 64×48 con `DateTimeOriginal` EXIF) e `IMG_0001.xmp` (sidecar con `xmp:Rating` 3), più `MANIFEST.json` con SHA-256 e dimensione. Sono generati una volta da `fsbench make-fixtures`; `fsbench verify-fixtures` fallisce, nominando il file, se una fixture diverge dal manifest o se c'è un file non elencato.
- I dati generati (`.data/`: configurazione locale `volumes.json`, radice locale, montaggio SMB) e le esecuzioni di scarto (`runs/`) non sono versionati. `FSBENCH_DATA_DIR` e `FSBENCH_RUNS_DIR` li sostituiscono quando sono impostate, come fanno i test.

Struttura del pacchetto SwiftPM, senza dipendenze esterne, senza Xcode e senza dipendenze da `Spikes/01-scale-memory` o `Spikes/04-crash-recovery` (le parti riprese sono copiate, non importate):

| Target | Ruolo |
|---|---|
| `ProbeKit` | Libreria del banco: percorsi, fixture e manifest, impronta dell'host, schema del JSON di misura, righe `PROVA` e `VOLUME`; poi classi di volume, guardie, primitive, registratore FSEvents e regole pure. |
| `fsbench` | Eseguibile, un sottocomando per azione (`make-fixtures`, `verify-fixtures`, …). |
| `ProbeKitTests` | Suite Swift Testing dello strumento; dipende anche da `fsbench`, così `swift test` ricostruisce il binario usato dai test sul binario reale. |

Le cinque classi di volume misurate:

| Classe | Colonna di `RESULT.md` | Realizzazione |
|---|---|---|
| `apfs-local` | APFS locale | directory sul volume dati interno, `.data/local/spike02/` |
| `external-apfs` | Esterno APFS | partizione `SPIKE02APFS` di un disco USB fisico dedicato |
| `external-exfat` | Esterno ExFAT | partizione `SPIKE02EXFA` dello stesso disco (macOS limita a 11 caratteri il nome di un volume ExFAT) |
| `sync-gdrive` | Cartella sincronizzata | Google Drive per desktop, File Provider in modalità streaming |
| `network-smb` | Volume di rete | SMB in loopback: Condivisione file di macOS montata da `127.0.0.1` |

**Nome del sidecar.** La convenzione `<radice>.xmp` (`IMG_0001.jpg` con `IMG_0001.xmp`) è una scelta della **sola fixture**. La decisione sul nome del sidecar appartiene al cancello n°3, e nessun esito di questo cancello ne dipende.

Tutto il codice qui è **materiale di verifica usa-e-getta** e non anticipa la struttura dei pacchetti del prodotto.
