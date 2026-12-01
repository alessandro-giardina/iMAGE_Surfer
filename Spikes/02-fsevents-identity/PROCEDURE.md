# Cancello 2 — Procedura delle primitive di identità e degli eventi per classe di volume

Questa procedura permette a un altro sviluppatore di ripetere il banco del cancello n°2 (US-002): predisporre i quattro tipi di volume di prova, eseguire le prove automatiche e manuali, e produrre la misura citata da [`RESULT.md`](RESULT.md).

I quattro tipi di volume sono realizzati così:

- **APFS locale**: una directory sul volume dati interno.
- **Volume esterno**: un disco USB fisico dedicato, con due partizioni, una APFS e una ExFAT.
- **Cartella sincronizzata**: il servizio di sincronizzazione è **Google Drive per desktop** (File Provider, modalità streaming).
- **Volume di rete**: il protocollo è **SMB**, in loopback da `127.0.0.1` sulla Condivisione file di macOS.

**Nessun contenuto dei volumi è versionato.**

- `.data/` e `runs/` sono esclusi da `.gitignore`.
- Il disco USB e la cartella di Google Drive stanno fuori dal repository.
- `.data/volumes.json` contiene il percorso con l'account Drive e non si versiona.
- Si versionano solo questa procedura, le fixture e l'unica misura in `measurements/`.

Tutti i comandi si lanciano dalla **radice del repository**, sempre nella **stessa finestra di terminale**, da Terminale o dal terminale integrato di VS Code:

- le prove manuali stampano righe `AZIONE` e attendono che tu agisca;
- il montaggio SMB usa la password esportata in quella finestra (§ 6);
- la variabile `B` del § 2 vale solo nella finestra in cui l'hai definita.

**Permessi di macOS.** macOS concede i permessi all'**app** da cui lanci il banco, e quell'app deve averne tre, da verificare in **Impostazioni di Sistema → Privacy e sicurezza**:

| Permesso | Dove si concede | Sintomo se manca |
|---|---|---|
| File di Google Drive | **File e cartelle**, voce di Google Drive | `ls` sulla cartella di Drive risponde `Operation not permitted` |
| Volumi di rete | **File e cartelle**, voce **Volumi di rete** | `check-volumes` rifiuta `network-smb` perché non può leggere la radice, anche a volume montato |
| Controllo di «Google Drive» | **Automazione** | `osascript` non può chiudere Google Drive |

Se una voce manca, perché in passato hai negato la richiesta, macOS non la ripropone: usa **Accesso completo al disco** per quell'app. Dopo aver cambiato un permesso, **chiudi e riapri l'app**.

Nella misura versionata il banco è stato eseguito dal terminale integrato di VS Code.

Il materiale sotto `Spikes/02-fsevents-identity/` è **usa-e-getta**: osservatore, guardie e regole esistono qui nella forma minima che serve a misurare, e non vanno riusati nel prodotto.

## 1. Prerequisiti

- macOS 15 o successivo su Apple Silicon. La misura versionata è stata presa sulla versione dichiarata in `RESULT.md` § *Configurazione*.
- La toolchain Swift 6 dei Command Line Tools (`xcode-select --install`). **Xcode non è richiesto**.
- Un **disco USB dedicato** da almeno 1 GB: disco rigido, SSD o chiavetta. Ciò che si misura dipende dal file system e dal collegamento esterno, non dal supporto.

  > ⚠️ **La partizione del § 4 cancella il disco per intero.** Usa un disco che non contiene nulla che ti serve.
- **Condivisione file** di macOS da attivare (§ 6). Serve la password del tuo account, e l'attivazione può chiedere la password di amministratore.
- **Google Drive per desktop** installato, con un account personale, e accesso al sito web drive.google.com (§ 5).
- Circa 100 MB liberi sul volume del repository, e circa 30 MB di spazio sul tuo Google Drive.
- **Nessun `sudo`**, salvo ciò che Condivisione file richiede alle Impostazioni di Sistema. Se `diskutil partitionDisk` rifiuta per permessi, il § 4 dice come ripeterlo.

## 2. Build

```sh
swift build --package-path Spikes/02-fsevents-identity
B=Spikes/02-fsevents-identity/.build/debug/fsbench
$B verify-fixtures        # FIXTURE ok file=2, stato 0
```

- **`B` va ridefinita in ogni nuova finestra di terminale.** Se un comando risponde `zsh: command not found: configure`, `B` non è definita: rilancia la riga `B=…` dalla radice del repository.
- Al collegamento il linker stampa `ld: warning: search path '…' not found`: sono percorsi della toolchain assenti nei Command Line Tools, senza effetto.
- `$B` senza argomenti stampa l'uso di ogni sottocomando.
- La suite dello strumento si esegue con `swift test --package-path Spikes/02-fsevents-identity`. Dura circa 2 minuti e monta immagini disco di prova sotto `.data/tests/`, che espelle da sé.

## 3. APFS locale

```sh
$B configure apfs-local   # CONFIGURATO apfs-local …
```

La radice di prova è `Spikes/02-fsevents-identity/.data/local/spike02/`. È il volume dati di sistema, che non si smonta: le celle di smontaggio di questa classe sono `non-applicabile`, con il motivo.

## 4. Volume esterno

> **Preparare la chiavetta o il disco USB (passo passo, una sola volta, circa 5 minuti)**
>
> 1. Scegli una chiavetta o un disco USB da almeno 1 GB che **non contiene nulla che ti serve**: il punto 5 lo cancella per intero.
> 2. **Prima** di collegarlo, esegui nel Terminale `diskutil list external physical` e guarda l'output: elenca i dischi esterni già collegati, e di solito è vuoto.
> 3. Collega la chiavetta, attendi una decina di secondi e riesegui `diskutil list external physical`. Il disco comparso adesso, nella forma `/dev/diskN (external, physical)`, è la chiavetta: annota il numero `N`.
> 4. Controlla che sia il disco giusto con `diskutil info diskN | grep -E "Media Name|Protocol|Disk Size|Device Location"`, sostituendo `N`: `Protocol` deve essere `USB`, `Device Location` deve essere `External`, e nome e dimensione devono corrispondere alla chiavetta. Se qualcosa non torna, fermati.
> 5. Esegui **tu** la partizione, sostituendo `N`: `diskutil partitionDisk diskN GPT APFS SPIKE02APFS 50% ExFAT SPIKE02EXFA R`. Il comando cancella il disco e crea due volumi, metà APFS e metà ExFAT. Se risponde con un errore di permessi, ripetilo con `sudo` davanti.
> 6. Se macOS chiede se usare i nuovi volumi con **Time Machine**, rispondi di no.
> 7. Escludi i due volumi da Spotlight, così l'indicizzazione non li tiene occupati durante gli smontaggi: apri **Impostazioni di Sistema → Spotlight → Privacy della ricerca…**, fai clic su **+**, scegli `SPIKE02APFS`, ripeti per `SPIKE02EXFA`, poi fai clic su **Fine**.
> 8. Verifica nel Terminale:
>    - `ls /Volumes | grep SPIKE02` deve elencare `SPIKE02APFS` e `SPIKE02EXFA`;
>    - `diskutil info /Volumes/SPIKE02EXFA | grep "File System Personality"` deve riportare `ExFAT`.
> 9. Lascia la chiavetta collegata, senza espellerla, per tutta la durata delle prove. La estrarrai solo quando una prova manuale te lo chiederà.

**Perché `SPIKE02EXFA` e non `SPIKE02EXFAT`.** macOS rifiuta un nome di volume ExFAT più lungo di 11 caratteri.

Poi:

```sh
$B configure external --apfs /Volumes/SPIKE02APFS --exfat /Volumes/SPIKE02EXFA
```

La guardia accetta i due volumi solo se il **disco fisico** che li ospita è esterno (`Internal = false`) e non è un'immagine disco (`BusProtocol ≠ Disk Image`).

## 5. Cartella sincronizzata

Il servizio è **Google Drive per desktop**, account personale, con **Il mio Drive** in modalità streaming. Nel testo l'account resta il segnaposto `<account>`: nessun indirizzo va scritto in un file del repository.

> **Preparare Google Drive (passo passo, una sola volta, circa 10 minuti più il caricamento)**
>
> 1. Avvia Google Drive per desktop con `open -a "Google Drive"` e attendi che la sua icona compaia nella barra dei menu.
> 2. Fai clic sull'icona nella barra dei menu, poi sull'ingranaggio, e scegli **Preferenze**. Controlla che sia collegato il tuo account **personale**; se ce n'è più di uno, ricorda quale userai.
> 3. Sempre nelle Preferenze, nella sezione di **Il mio Drive**, scegli **Streaming dei file** (in inglese *Stream files*), non il mirroring. Salva, se richiesto.
> 4. Trova la cartella di Il mio Drive dell'account personale con `ls -d ~/Library/CloudStorage/GoogleDrive-*/"My Drive"`. Ogni percorso contiene l'indirizzo del proprio account: scegli quello personale e copia il percorso completo. Non va scritto in nessun file del repository.
> 5. Verifica lo streaming con `find "<percorso del punto 4>" -maxdepth 3 -type f -exec stat -f %Sf {} + | sort | uniq -c`. Se il tuo Drive contiene file, deve comparire almeno una riga con `dataless`, cioè file che non sono scaricati sul Mac. Se non compare mai, torna al punto 3.
> 6. Concedi i permessi adesso, così non interrompono le prove automatiche:
>    - esegui `ls "<percorso del punto 4>"`. Se macOS chiede di consentire all'app da cui lanci i comandi (Terminale o VS Code) di accedere ai file di Google Drive, scegli **Consenti**;
>    - esegui `osascript -e 'quit app "Google Drive"'` e poi `open -a "Google Drive"`. Se macOS chiede che l'app possa controllare «Google Drive», scegli **OK**. È ciò che il banco fa per simulare il servizio non disponibile;
>    - se hai negato un permesso per errore, riattivalo in **Impostazioni di Sistema → Privacy e sicurezza → File e cartelle** oppure **→ Automazione**, alla voce dell'app da cui lanci i comandi.
> 7. Apri nel browser drive.google.com con l'account personale e lascia la scheda aperta: servirà più avanti, nella prova manuale della rinomina.
> 8. Configura la classe con `$B configure sync-gdrive --my-drive "<percorso del punto 4>"`. Deve stampare `CONFIGURATO sync-gdrive`.
> 9. Prepara i file non materializzati con `$B dataless prepare --class sync-gdrive`. Il banco crea 24 immagini di circa 1 MB, cioè circa 24 MB caricati sul tuo Drive, e attende il caricamento. Se stampa una riga `AZIONE` che chiede di rimuovere il download:
>    - in Finder premi **⌘⇧G** (Cmd+Shift+G), incolla `<percorso del punto 4>/iMAGE-Surfer-Spike02` e premi Invio;
>    - fai Ctrl-clic sulla cartella `dataless` e scegli **Rimuovi download**. Se la voce non c'è, apri il sottomenu di Google Drive e togli **Disponibile offline**;
>    - torna al Terminale: il banco prosegue da solo quando tutti i 24 file risultano non materializzati.

**Più account Google Drive sul Mac.** Se uno dei percorsi del punto 4 risponde `Operation not permitted` da qualunque app, è un account su cui l'accesso è bloccato, per esempio un account gestito: usa l'altro. Un errore che compare solo da un'app è invece un permesso mancante; vedi la tabella dei permessi all'inizio della procedura.

La radice di prova è `<Il mio Drive>/iMAGE-Surfer-Spike02/`. La classe sta sullo stesso volume e sullo stesso archivio FSEvents del volume dati interno: ciò che la distingue è il File Provider. Per questo il suo «smontaggio» è un **analogo dichiarato**: il banco chiude e riapre l'app Google Drive, cioè il «servizio di sincronizzazione non disponibile» di ADR-012.

## 6. Volume di rete

Il protocollo è **SMB in loopback**: la Condivisione file di macOS su una cartella dedicata, montata da `127.0.0.1`.

- Scrivere direttamente nella cartella condivisa, e non attraverso il montaggio, è ciò che il client vede come la modifica di un altro client.
- Il traffico passa solo dall'interfaccia `lo0`, i cui contatori misurano i trasferimenti.

> **Attivare Condivisione file (passo passo, una sola volta, circa 5 minuti)**
>
> 1. Nel Terminale, dalla radice del repository, crea la cartella da condividere: `mkdir -p Spikes/02-fsevents-identity/.data/smb-share`. Poi stampa il suo percorso assoluto con `(cd Spikes/02-fsevents-identity/.data/smb-share && pwd)` e tienilo a portata di mano: serve al punto 6.
> 2. Apri il menu Apple e scegli **Impostazioni di Sistema…**.
> 3. Nella barra laterale scegli **Generali**, poi **Condivisione**.
> 4. Attiva l'interruttore **Condivisione file**. Se macOS lo chiede, inserisci la password di amministratore.
> 5. Fai clic sul pulsante **ⓘ** a destra di «Condivisione file».
> 6. Sotto **Cartelle condivise** fai clic su **+**. La cartella `.data` è nascosta: nella finestra di scelta premi **⌘⇧G** (Cmd+Shift+G), incolla il percorso assoluto del punto 1, premi Invio, poi fai clic su **Aggiungi**. La condivisione prende il nome della cartella, `smb-share`, e non va rinominata.
> 7. Con `smb-share` selezionata, controlla sotto **Utenti** che il tuo utente abbia **Lettura e scrittura**. Se non compare, aggiungilo con **+** e scegli «Lettura e scrittura».
> 8. Nello stesso pannello fai clic su **Opzioni…**:
>    - spunta **Condividi file e cartelle usando SMB**;
>    - sotto **Condivisione file Windows** spunta il tuo account e inserisci la sua password. Serve perché il montaggio da `127.0.0.1` si autentica con la password dell'account; macOS la conserva in una forma meno protetta, ed è per questo che la chiusura la disattiva;
>    - fai clic su **Fine**, poi di nuovo su **Fine**.
> 9. Verifica nel Terminale:
>    - `nc -z -G 2 127.0.0.1 445 && echo "SMB in ascolto"` deve stampare `SMB in ascolto`;
>    - `smbutil view "//$(whoami)@127.0.0.1"` chiede la password dell'account e deve elencare `smb-share` di tipo `Disk`.
>
> Se una delle due verifiche fallisce, ricontrolla i punti 4 e 8 prima di andare avanti.

Poi:

```sh
$B configure network-smb \
  --share-dir "$(cd Spikes/02-fsevents-identity/.data/smb-share && pwd)" \
  --url "smb://$(whoami)@127.0.0.1/smb-share"
read -rs SPIKE02_SMB_PASSWORD && export SPIKE02_SMB_PASSWORD   # digita la password, poi Invio
$B mount-smb
```

Se `check-volumes` rifiuta `network-smb` dicendo che la radice non è accessibile, anche se `mount` mostra il volume montato, all'app da cui lanci il banco manca il permesso **Volumi di rete**: vedi la tabella dei permessi all'inizio della procedura.

La password non va mai scritta sulla riga di comando né in un file.

- `read -rs` la legge senza mostrarla e senza lasciarla nella cronologia.
- Senza la variabile, `mount-smb` la chiede con un prompt. Ma le prove di § 8 rimontano il volume circa 30 volte, e lo chiederebbero ogni volta: per questo la variabile va esportata **nella stessa finestra** in cui lanci le prove.

## 7. Verifica

```sh
$B check-volumes
```

Deve uscire con 0 e stampare **cinque** righe `VOLUME <classe> presente … guardia=ok`, una per classe:

- `apfs-local`
- `external-apfs`
- `external-exfat`
- `sync-gdrive`
- `network-smb`

Una guardia che rifiuta un volume nomina il motivo. Correggi la predisposizione e riesegui il comando.

## 8. Prove automatiche

```sh
mkdir -p Spikes/02-fsevents-identity/runs
$B run-all 2>&1 | tee Spikes/02-fsevents-identity/runs/run-all.log
```

Il comando esegue, classe per classe, nell'ordine `apfs-local`, `external-apfs`, `external-exfat`, `network-smb`, `sync-gdrive`:

- le prove di identità (`identity`, A1–A4);
- la matrice di FR-054 (`matrix`, M01–M10);
- gli eventi (`events`, E01–E07);
- il costo di enumerazione (`enumeration`);
- per SMB e Drive, anche le prove sui file non materializzati (`dataless`, O0–O6). Su SMB i 24 file si preparano da sé; su Drive servono quelli di § 5 punto 9.

Ogni ripetizione stampa una riga `PROVA <classe> <prova> #<n> <chiave>=<valore> …`, che è ciò che si osserva «prova per prova». Ogni passo scrive un JSON parziale in `runs/` e stampa `MISURA-PARZIALE <file>`. Ogni classe chiude con `RIEPILOGO <classe> prove=<n> parziali=…`.

- **Durata attesa:** da una a due ore, dominate dagli smontaggi delle classi esterne e dai rimontaggi di SMB.
- **Non toccare i volumi** durante l'esecuzione: le guardie la fermerebbero.
- Durante le prove di Drive il banco chiude e riapre Google Drive da sé.

Una riga `ERRORE <classe> <passo>: …` non ferma gli altri passi. Le anomalie si trattano così:

- **`MISURA NON VALIDA`**, oppure una guardia che rifiuta un volume predisposto correttamente: è un **difetto dello strumento**. Si corregge con un test che lo riproduce, si cancella da `runs/` il parziale del passo interessato, e si riesegue il solo passo, per esempio con `$B events --class network-smb`.
- **`PREPARAZIONE_MANCANTE`**: si ripete `$B dataless prepare --class sync-gdrive`.
- **Una primitiva `non-disponibile`, una consegna mancata, un trasferimento implicito, una classe limitata:** sono **misure**. Non si ripetono finché «passano», si riportano.

## 9. Prove manuali

Le prove manuali si eseguono in quest'ordine, con la stessa finestra e la variabile della password ancora esportata. Ciascuna stampa le righe `AZIONE` che dicono che cosa fare, e attende l'effetto per al massimo 120 s.

1. **Modifica da un altro client su Drive (E03).**

   ```sh
   $B remote-change --class sync-gdrive
   ```

   Quando richiesto, nel sito web di Google Drive rinomina il file indicato dalla riga `AZIONE`. Si ripete 3 volte.

2. **Estrazione senza espulsione (E04 manuale e A5).**

   ```sh
   $B unplug-cycle --class external-apfs
   $B unplug-cycle --class external-exfat
   ```

   Quando richiesto, **estrai fisicamente** il disco USB **senza espellerlo**, poi ricollegalo. Si ripete 3 volte per classe. macOS mostrerà l'avviso «Disco non espulso correttamente»: è atteso.

3. **Cronologia non più disponibile per cancellazione della partizione (E06-H2).** Va eseguita **per ultima**, perché **cancella** la partizione:

   ```sh
   $B erase-history --class external-apfs --consenti-cancellazione
   $B erase-history --class external-exfat --consenti-cancellazione
   ```

   Il banco riverifica la guardia subito prima di `diskutil eraseVolume`. Senza `--consenti-cancellazione` esce con 2 senza agire.

## 10. Misura

```sh
$B combine Spikes/02-fsevents-identity/runs/*.json
```

- Unisce i parziali e calcola con le funzioni pure:
  - i livelli della matrice di FR-054;
  - la combinazione adottata;
  - il meccanismo di aggiornamento per classe.
- Scrive `runs/fsprobe-<UTC>-<8 esadecimali>.json` e stampa:
  - `MISURA <percorso>`;
  - `COMBINAZIONE …`;
  - una riga `MECCANISMO <classe> <meccanismo> limitato=sì|no ragione=…` per classe.
- Se l'oracolo del trasferimento è cieco (`O6-read-content` non trasferito), stampa `MISURA NON VALIDA` ed esce con 1.

Una misura valida si versiona: deve avere `testOnly: false` e `invalid: []`. Si copia da `runs/` in `measurements/`:

```sh
cp Spikes/02-fsevents-identity/runs/fsprobe-<UTC>-<hex>.json Spikes/02-fsevents-identity/measurements/
```

`measurements/` contiene **una sola** misura, ed è quella che `RESULT.md` cita con il suo `measurementId`.

## 11. Chiusura

1. **Radici di prova e montaggio SMB.**

   ```sh
   $B teardown --all
   unset SPIKE02_SMB_PASSWORD
   ```

   Rimuove solo le radici di prova (`spike02`, `iMAGE-Surfer-Spike02`), dopo la guardia, e smonta SMB. Non tocca mai le partizioni. La cartella di Drive va nel cestino di Drive.

2. **Condivisione file**, con i passi inversi:
   1. **Impostazioni di Sistema → Generali → Condivisione**, pulsante **ⓘ** accanto a «Condivisione file».
   2. **Opzioni…**: sotto **Condivisione file Windows** togli la spunta al tuo account, poi **Fine**.
   3. Sotto **Cartelle condivise** seleziona `smb-share` e fai clic su **−**.
   4. Fai clic su **Fine** e spegni l'interruttore **Condivisione file**.
   5. Verifica: `nc -z -G 2 127.0.0.1 445 || echo "SMB spento"` deve stampare `SMB spento`.

3. **Google Drive**, passo per passo:
   1. `teardown` ha spostato `iMAGE-Surfer-Spike02` nel cestino di Drive. Per liberare lo spazio apri drive.google.com → **Cestino**, seleziona `iMAGE-Surfer-Spike02` e scegli **Elimina definitivamente**.
   2. Se prima delle prove Google Drive per desktop non era in esecuzione, chiudilo con `osascript -e 'quit app "Google Drive"'`.

4. **Chiavetta o disco USB**, passo per passo:
   1. Togli `SPIKE02APFS` e `SPIKE02EXFA` da **Impostazioni di Sistema → Spotlight → Privacy della ricerca…** con **−**.
   2. Identifica di nuovo il disco come ai punti 2–4 della preparazione del § 4, e annota `N`.
   3. A scelta:
      - espellilo con `diskutil eject diskN`;
      - oppure riportalo a un solo volume con `diskutil eraseDisk ExFAT CHIAVETTA GPT diskN`. Questo comando **cancella tutto**, e lo esegui tu.

5. **Verifica finale:** `mount | grep -c -E "02-fsevents-identity/.data|SPIKE02"` deve stampare `0`.
