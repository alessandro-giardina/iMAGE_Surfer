# Spike 03 — Protocollo di scrittura del sidecar XMP

Banco del **cancello tecnico n°3** (US-003): prova il protocollo di scrittura del sidecar XMP deciso per **ADR-013** — nome `foto.jpg.xmp`, scarto come etichetta `xmp:Label = Reject` indipendente dalle stelle, campi sconosciuti conservati — contro uno **scrittore simulato** che sostituisce lo stesso sidecar sia partecipando al coordinamento di sistema (`NSFileCoordinator`) sia ignorandolo deliberatamente. L'esito conferma o emenda ADR-013 con valori misurati.

- [`PROCEDURE.md`](PROCEDURE.md): prerequisiti, build e test, dimostrazione manuale, misura completa e chiusura, senza `sudo`.
- [`RESULT.md`](RESULT.md): l'esito scritto del cancello, con le tabelle misurate e l'esito su ADR-013, **emendato**, con il testo di sostituzione proposto; ogni numero viene dalla misura versionata.
- [`SINTESI.md`](SINTESI.md): la sintesi in linguaggio semplice, in una pagina.
- [`measurements/xmp-roundtrip-20261202T091709Z-0fee7ad9.json`](measurements/xmp-roundtrip-20261202T091709Z-0fee7ad9.json): l'**unica** misura versionata, prodotta da `xmpbench run-all` e copiata a mano da `runs/`.
- [`fixtures/`](fixtures/): le dieci fixture versionate di AC-1, più `MANIFEST.json` con percorso, SHA-256 e dimensione di ciascuna, ordinati per percorso.
- I dati generati (`.data/`: copie di lavoro, copie delle versioni precedenti, intrusi) e le esecuzioni di scarto (`runs/`) non sono versionati. `XMPBENCH_DATA_DIR` e `XMPBENCH_RUNS_DIR` li sostituiscono quando sono impostate, come fanno i test; `XMPWRITER_PATH` sostituisce l'eseguibile dello scrittore simulato.

Struttura del pacchetto SwiftPM, senza dipendenze esterne, senza Xcode e senza dipendenze da `Spikes/01-scale-memory`, `Spikes/02-fsevents-identity` o `Spikes/04-crash-recovery` (le parti riprese sono copiate, non importate, e lo dichiarano nel commento d'intestazione):

| Target | Ruolo |
|---|---|
| `XMPKit` | Libreria del banco: percorsi, fixture e manifest, impronta dell'host, schema del JSON di misura; poi pacchetto XMP, giudizio, campi sconosciuti, nome del sidecar, protocollo di scrittura, prove e regola di esito. |
| `xmpbench` | Eseguibile del banco, che fa la parte dell'app: un sottocomando per azione (`make-fixtures`, `verify-fixtures`, …). |
| `xmpwriter` | Eseguibile dello **scrittore simulato**, in modalità `coordinata` o `non-coordinata`. È uno scrittore **generico** e non imita alcuno strumento reale: Bridge, Lightroom, darktable e digiKam non sono usati né riprodotti. |
| `XMPKitTests` | Suite Swift Testing; dipende anche da `xmpbench` e `xmpwriter`, così `swift test` ricostruisce i binari usati dai test di integrazione. |

Le fixture:

| File | Origine | Ruolo |
|---|---|---|
| `foto.jpg`, `foto.heic` | generate da `xmpbench make-fixtures` (64×48, ImageIO, colore pieno) | stessa radice, formati diversi |
| `rosso.jpg` + `rosso.jpg.xmp` | immagine generata; sidecar scritto a mano con `xmp:Rating="2"` e `xmp:Label="Red"` | etichetta di terzi |
| `ignoti.jpg` + `ignoti.jpg.xmp` | immagine generata; sidecar scritto a mano con campi sconosciuti all'app, commento, secondo `rdf:Description` e riempimento | conservazione dei campi sconosciuti, intrusioni |
| `estraneo.jpg` + `estraneo.jpg.xmp` | immagine generata; sidecar scritto a mano con `<xmp:Label>Reject</xmp:Label>` come elemento | lettura di uno scarto non scritto dal banco |
| `rotto.jpg` + `rotto.jpg.xmp` | immagine generata; sidecar troncato a metà di `rdf:Description` | sidecar malformato |

`xmpbench make-fixtures` genera le sei immagini e riscrive `MANIFEST.json`, ma non tocca i quattro sidecar, e fallisce se uno manca. `xmpbench verify-fixtures` fallisce, nominando il file, se una fixture diverge dal manifest o se c'è un file non elencato.

```sh
swift build --package-path Spikes/03-xmp-roundtrip
Spikes/03-xmp-roundtrip/.build/debug/xmpbench verify-fixtures
swift test --package-path Spikes/03-xmp-roundtrip
```

Tutto il codice qui è **materiale di verifica usa-e-getta, non anticipa il pacchetto `Sidecar` del prodotto**.
