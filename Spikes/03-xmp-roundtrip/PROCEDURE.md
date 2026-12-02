# Cancello 3 — Procedura del protocollo di scrittura del sidecar XMP

Questa procedura permette a un altro sviluppatore di ripetere il banco del cancello n°3 (US-003): eseguire le prove di andata e ritorno sul sidecar XMP, lanciare lo scrittore simulato in modalità coordinata e non coordinata contro una scrittura del banco, ed eseguire la misura completa citata da [`RESULT.md`](RESULT.md).

Tutti i comandi si lanciano dalla **radice del repository**. Il binario risolve fixture, dati ed esecuzioni dalla posizione dei propri sorgenti, quindi funziona da qualunque directory, ma i percorsi di questa pagina presuppongono la radice.

Il materiale sotto `Spikes/03-xmp-roundtrip/` è **usa-e-getta**: pacchetto XMP, protocollo di scrittura e scrittore simulato esistono qui nella forma minima che serve a misurare, e non anticipano il pacchetto `Sidecar` del prodotto.

**Nessuno strumento reale è coinvolto.** Bridge, Lightroom, darktable e digiKam non si installano e non si aprono. Lo scrittore simulato `xmpwriter` è generico e non imita nessuno di essi.

## 1. Prerequisiti

- macOS 15 o successivo su Apple Silicon. La misura versionata è stata presa sulla versione dichiarata in `RESULT.md` § *Configurazione*.
- La toolchain Swift 6 dei Command Line Tools (`xcode-select --install`), verificata con Swift 6.4.2. **Xcode non è richiesto**: il banco è un pacchetto SwiftPM senza dipendenze esterne.
- Il repository su un **disco interno APFS**. Il banco lavora sotto `Spikes/03-xmp-roundtrip/.data/`, sullo stesso volume del repository, e la strategia `swap` usa `renamex_np(…, RENAME_SWAP)`, che APFS offre.
- Qualche MB libero sul volume del repository: le copie di lavoro si rimuovono alla fine di ogni esecuzione.
- **Nessun `sudo`**, nessuna rete, nessun volume esterno, nessun servizio, nessun permesso di sistema da concedere.

## 2. Build e test

```sh
swift build --package-path Spikes/03-xmp-roundtrip
B=Spikes/03-xmp-roundtrip/.build/debug/xmpbench
$B verify-fixtures                                   # FIXTURE ok 10 file, stato 0
swift test --package-path Spikes/03-xmp-roundtrip    # circa 20 s
```

- **`B` va ridefinita in ogni nuova finestra di terminale.** Se un comando risponde `zsh: command not found`, `B` non è definita: rilancia la riga `B=…` dalla radice del repository.
- `$B` senza argomenti stampa l'uso completo di ogni sottocomando.
- Lo scrittore simulato è `Spikes/03-xmp-roundtrip/.build/debug/xmpwriter`. Il banco lo trova accanto a sé; `XMPWRITER_PATH` lo sostituisce.
- Al collegamento il linker stampa `ld: warning: search path '/Library/Developer/CommandLineTools/Developer/Library/Frameworks' not found`: è un percorso che la toolchain aggiunge da sé e che i Command Line Tools non contengono, senza effetto.
- `swift test` ricostruisce anche `xmpbench` e `xmpwriter`, perché i test di integrazione li eseguono. Le esecuzioni dei test usano directory temporanee sotto `.data/tests/`, mai `runs/` né `measurements/`.
- `verify-fixtures` esce con 1, nominando il file, se una fixture diverge da `fixtures/MANIFEST.json` o se c'è un file non elencato. Ogni esecuzione di misura lo ripete da sé, e si ferma se le fixture divergono.

## 3. Dimostrazione manuale

La sequenza mostra, con poche ripetizioni, ciò che la misura completa ripete su tutte le celle. Ogni comando scrive un JSON parziale in `runs/`, non versionato, e stampa `MISURA-PARZIALE <percorso>`.

### 3.1 Prove di andata e ritorno

```sh
$B roundtrip --repetitions 1
```

Dura meno di un secondo e stampa, nell'ordine:

- una riga `PROVA <id> #1 esito=ok|fallita <oracoli>` per ciascuna prova da `R01-nome` a `R07-malformato`. Ogni oracolo è `<nome>=<osservato>`, oppure `<nome>=<osservato>≠<atteso>` quando fallisce. Si legge, per esempio:
  - in `R01-nome`: `foto.jpg.xmp=presente foto.xmp=assente`, e lo SHA-256 di `foto.jpg` uguale al manifest;
  - in `R03-scarto-indipendente`: `dopo-scarto-label=Reject dopo-scarto-rating=1`, poi `dopo-rimozione-label=assente dopo-rimozione-rating=1`;
  - in `R04-etichetta-di-terzi`: `dopo-scarto-label=Reject dopo-scarto-etichetta-precedente=Red`, poi `dopo-rimozione-label=Red`, con `pid-diversi=si` e i due pid dei processi figli;
- una riga `CAMPO <chiave> prove=20 invariato=<n>` per ciascuno dei 12 campi sconosciuti di `ignoti.jpg.xmp`, dopo 20 riscritture del rating;
- la riga `MALFORMATO rotto.jpg.xmp motivo="<testo>" riscritto=no invariato=si`: il motivo è quello del parser, e il sidecar troncato resta byte per byte identico.

`R06-campi-sconosciuti` fa sempre una ripetizione di 20 riscritture, indipendente da `--repetitions`; `--unknown-trials` ne cambia il numero.

### 3.2 Scrittore simulato coordinato

```sh
$B interference --mode coordinata --repetitions 3
```

Esegue le 16 celle coordinate, cioè 4 punti × 2 strategie × 2 contenuti, con 3 ripetizioni ciascuna, in circa 7 s. In ogni ripetizione il banco chiede il rating 4 su una copia nuova di `ignoti.jpg.xmp` e, al punto della cella, avvia `xmpwriter` come **processo separato**. Ai punti P2 e P3 l'intruso coordinato chiede l'accesso mentre il banco lo tiene: il banco legge `PRONTO`, attende 200 ms e prosegue, e l'intruso entra solo dopo il rilascio.

### 3.3 Scrittore simulato non coordinato

```sh
$B interference --mode non-coordinata --repetitions 3
```

Esegue le 16 celle non coordinate, con 3 ripetizioni ciascuna, in circa 2 s. L'intruso ignora il coordinamento e scrive subito, nel punto della cella.

### 3.4 Come leggere le righe `INTERFERENZA`

Una riga per ripetizione:

```text
INTERFERENZA <modalità> <punto> <strategia> <contenuto> #<n> esito=<esito> rilevata=<livello|no> perdita-silenziosa=si|no precedente=recuperata|non-recuperata|assente accesso-successivo=si|no|non-pertinente
```

| Campo | Valori | Significato |
|---|---|---|
| `<modalità>` | `coordinata`, `non-coordinata` | se lo scrittore simulato partecipa a `NSFileCoordinator` |
| `<punto>` | `P1-prima-del-controllo`, `P2-fra-controllo-e-sostituzione`, `P3-fra-sostituzione-e-verifica`, `P4-dopo-la-verifica` | il gancio del protocollo in cui l'intruso entra |
| `<strategia>` | `rename`, `swap` | la sostituzione del banco: `rename(2)`, come scrive ADR-013, oppure `renamex_np(…, RENAME_SWAP)` |
| `<contenuto>` | `conserva`, `cieco` | l'intruso rilegge il sidecar e aggiunge solo il proprio marchio, oppure scrive un pacchetto fisso con `xmp:Rating="5"` e `xmp:Label="Green"` senza leggere nulla |
| `esito` | `scritto`, `ribasato`, `conflitto-al-controllo`, `interferenza-alla-sostituzione`, `interferenza-alla-verifica` | l'esito del protocollo del banco |
| `rilevata` | `al-controllo`, `alla-sostituzione`, `alla-verifica`, `no` | il livello del protocollo che si è accorto dell'intruso; `no` per l'esito `scritto` |
| `perdita-silenziosa` | `si`, `no` | il valore del banco o il marchio dell'intruso manca dal sidecar finale, e la scrittura non ha dichiarato alcun conflitto |
| `precedente` | `recuperata`, `non-recuperata`, `assente` | la copia temporanea della versione precedente esiste ed è stata recuperata con lo SHA-256 osservato al controllo; `assente` quando il protocollo l'ha eliminata, perché l'esito è pulito, o non l'ha mai fatta |
| `accesso-successivo` | `si`, `no`, `non-pertinente` | un nuovo controllo della versione, dopo l'uscita dell'intruso, trova un sidecar diverso da quello scritto dal banco; `non-pertinente` quando la scrittura ha già dichiarato il conflitto |

Le due righe da guardare per prime, nella dimostrazione non coordinata, sono P2 con le due strategie:

```text
INTERFERENZA non-coordinata P2-fra-controllo-e-sostituzione rename conserva #1 esito=scritto rilevata=no perdita-silenziosa=si precedente=assente accesso-successivo=no
INTERFERENZA non-coordinata P2-fra-controllo-e-sostituzione swap conserva #1 esito=interferenza-alla-sostituzione rilevata=alla-sostituzione perdita-silenziosa=no precedente=recuperata accesso-successivo=non-pertinente
```

Con `rename` la scrittura dell'intruso sparisce senza che nessun livello se ne accorga; con `swap` il file uscito dalla sostituzione rivela l'intruso, che il banco sposta intatto in `stato/intrusi/` della cartella della ripetizione. L'area di lavoro si rimuove alla fine dell'esecuzione: per ispezionarla serve `run-all --keep-work`.

## 4. Misura completa

```sh
mkdir -p Spikes/03-xmp-roundtrip/runs
swift build --package-path Spikes/03-xmp-roundtrip -c debug \
  && Spikes/03-xmp-roundtrip/.build/debug/xmpbench run-all --repetitions 20 --unknown-trials 20 --grace-ms 200 \
  > Spikes/03-xmp-roundtrip/runs/run-all.log 2>&1
tail -6 Spikes/03-xmp-roundtrip/runs/run-all.log
```

- Esegue le prove da `R01` a `R07` (5 ripetizioni ciascuna, salvo `R06`, che fa 20 riscritture) e le 32 celle delle intrusioni, cioè 2 modalità × 4 punti × 2 strategie × 2 contenuti, con 20 ripetizioni ciascuna.
- **Durata attesa:** circa un minuto. Lanciare il comando con un tetto di almeno 30 minuti, se l'ambiente ne impone uno.
- Lavora in `Spikes/03-xmp-roundtrip/.data/lavoro/<measurementId>/`, che rimuove alla fine; `--keep-work` la conserva.
- Le ultime righe sono:
  - `ESITO ADR-013 <esito>`, con `confermato`, `emendato` oppure `non-supportabile`;
  - una riga `MOTIVO <testo>` per motivo della regola;
  - `MISURA <percorso>`, il JSON `runs/xmp-roundtrip-<UTC>-<8 esadecimali>.json`.
- Un intruso che non parte, non esce entro 10 s o esce con uno stato diverso da 0 è un **errore del banco**: l'esecuzione si interrompe nominando la cella e la ripetizione, senza scrivere il JSON. Si corregge il banco con un test che lo riproduce, e si ripete l'intera misura.
- Un esito sfavorevole, come una perdita silenziosa, è una **misura**: non si ripete finché «passa», si riporta.

Il log si rinomina con il `measurementId`, così resta associato alla sua misura, e il JSON si copia **a mano** in `measurements/`:

```sh
ID=xmp-roundtrip-<UTC>-<hex>     # il nome del file della riga MISURA, senza .json
mv Spikes/03-xmp-roundtrip/runs/run-all.log Spikes/03-xmp-roundtrip/runs/run-all-$ID.log
mkdir -p Spikes/03-xmp-roundtrip/measurements
cp Spikes/03-xmp-roundtrip/runs/$ID.json Spikes/03-xmp-roundtrip/measurements/
```

`measurements/` contiene **una sola** misura, ed è quella che `RESULT.md` cita con il suo `measurementId`. Il JSON non si corregge mai a mano: se un numero di `RESULT.md` non torna, si corregge il documento, oppure si ripete la misura e si sostituisce il file.

Verifica rapida della misura copiata:

```sh
ls Spikes/03-xmp-roundtrip/measurements/ | wc -l     # 1
python3 -c "import json,sys; m=json.load(open(sys.argv[1])); print(len(m['roundtrip']), len(m['unknownFields']), len(m['interference']), set(len(c['reps']) for c in m['interference']), m['decision']['outcome'])" Spikes/03-xmp-roundtrip/measurements/*.json
# 7 12 32 {20} <esito>
swift test --package-path Spikes/03-xmp-roundtrip    # anche la tracciabilità di RESULT.md
```

## 5. Chiusura

1. Si versionano soltanto:
   - `Spikes/03-xmp-roundtrip/measurements/<measurementId>.json`, l'unica misura;
   - `RESULT.md`, `SINTESI.md`, questa procedura e `README.md`;
   - il pacchetto: `Package.swift`, `Sources/`, `Tests/` e `fixtures/`, se sono cambiati.
2. Non si versionano `.data/` e `runs/`, esclusi da `.gitignore`: copie di lavoro, copie delle versioni precedenti, intrusi conservati, JSON parziali e log. Si possono rimuovere con:

   ```sh
   rm -rf Spikes/03-xmp-roundtrip/.data Spikes/03-xmp-roundtrip/runs
   ```

3. Verifica finale: `git status --short Spikes/03-xmp-roundtrip` non elenca nulla sotto `.data/` o `runs/`, e `git diff --name-only -- docs/PRD.md` non stampa nulla, perché il testo di sostituzione di ADR-013 resta in `RESULT.md`.
