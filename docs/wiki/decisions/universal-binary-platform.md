---
type: decision
title: Binario universale, Apple Silicon come piattaforma di riferimento
description: ADR-017 dal PRD 1.7; un solo binario arm64 e x86_64 con macOS 15 come minimo, API successive solo dietro un controllo di disponibilità con alternativa, prestazioni su Intel non misurate e verifica su hardware Intel con un job a ogni push di codice, più i tre job completi su richiesta, ogni settimana e sui tag
status: reviewed
decision_status: accepted
sources:
    - path: docs/PRD.md
      role: product-intent
    - path: iMAGESurfer.xcodeproj/project.pbxproj
      role: implementation
    - path: Scripts/build-and-test.sh
      role: verification
    - path: .github/workflows/ci.yml
      role: verification
    - path: .github/workflows/full.yml
      role: verification
review:
    content_hash: sha256:8308e5a17cd7f9c1575eb3a54a03c95ea9291bdb06927bc07bdcd3a5db7d40cc
    evidence_revision: 63a22d9632cd2b2c5940a569cc96561c2df5a5c2
    evidence_hash: sha256:00277ffdbdf1d6f9ab02f781c142872045a6a10df4c05b66e765110ff41ebcf9
    reviewed_at: "2026-12-20T11:06:26Z"
---
# Binario universale, Apple Silicon come piattaforma di riferimento

Questa pagina registra la decisione di piattaforma di iMAGE Surfer, **ADR-017**, presa dall'utente il 2026-12-16 nella pianificazione di US-005 e registrata nella revisione 1.7 del PRD ([PRD di iMAGE Surfer](/references/prd.md)). Le motivazioni vengono dal PRD e dal piano di US-005. La decisione **non è misurata** sulle prestazioni: nessun valore numerico è stato rilevato su un Mac Intel.

<!-- archetipo:wiki section=context -->

## Contesto

Fino alla revisione 1.6 il PRD prevedeva solo Apple Silicon. Le forze che hanno riaperto la scelta:

- i Mac Intel sono ancora in uso, ma macOS 26 è l'ultima versione che li supporta;
- le API più recenti di macOS arrivano solo su Apple Silicon, e il prodotto non vuole rinunciarvi;
- tutti i valori numerici del PRD sono stati calibrati dal cancello n°1 su un solo Mac Apple Silicon (Apple M1 Pro, 32 GB): su Intel non esiste alcuna misura;
- la distribuzione prevista è un `.dmg` notarizzato, da firmare e notarizzare per ogni binario distribuito.

Ambito: l'intera applicazione e ogni spec successiva, perché la decisione fissa sia la topologia di distribuzione sia una regola di scrittura del codice.

<!-- archetipo:wiki section=decision -->

## Decisione

- L'app è **un solo binario universale**, `arm64` + `x86_64`, con **macOS 15** come sistema minimo, compilato con l'SDK più recente.
- Le API introdotte dopo macOS 15 si usano **solo dietro `if #available`**, con un'alternativa funzionante.
- Il codice decide in base a ciò che il sistema offre, non al processore: `#if arch` è ammesso **solo dove il motivo è l'architettura stessa**.
- **Apple Silicon è la piattaforma di riferimento**: lì si calibrano i valori numerici. Su Intel valgono come ipotesi (NFR-P13).

<!-- archetipo:wiki section=alternatives -->

## Alternative

- **Solo Apple Silicon**, come nel PRD fino alla 1.6: scartata perché esclude un pubblico ancora in uso.
- **Due binari separati**, uno per architettura: scartata perché richiede due distribuzioni da firmare e notarizzare, senza vantaggi per l'utente.
- **Fermarsi alle API di macOS 26**, l'ultima versione dei Mac Intel: scartata perché rinuncia a ciò che il sistema aggiunge in seguito su Apple Silicon.

<!-- archetipo:wiki section=consequences -->

## Conseguenze

**Positive.**

- Un solo `.dmg` da firmare, notarizzare e pubblicare.
- Un pubblico più ampio, che comprende i Mac Intel con macOS 15 o successivo.

**Negative.**

- Le alternative a `if #available` non sono facoltative: su Intel girano sempre, quindi vanno scritte e provate.
- Su Intel la visione artificiale gira senza Neural Engine, su CPU e GPU, e la selezione assistita può essere sensibilmente più lenta.
- I valori di prestazione calibrati su Apple Silicon restano **ipotesi** su Intel, con ogni grandezza per elemento moltiplicata per il fattore di scarto 1,5, fino alla prima misura (NFR-P13).
- La build Release compila due architetture e dura circa il doppio.

**Operative.**

- A ogni push di codice la CI esegue **un solo job** su `macos-15-intel` con Xcode 16: lint, build dei pacchetti, test in `x86_64` nativo, build dell'app e build universale; un push di sola documentazione non avvia nulla. I **tre job completi** — l'Xcode più recente con la build universale, Xcode 16 su Apple Silicon e Intel — girano su avvio manuale, ogni settimana e sui tag di versione. L'Xcode più recente a ogni cambiamento è coperto dalla verifica locale prima del push (vedi [Sviluppo e operatività](/operations/development.md)). Decisione dell'utente del 2026-12-18, PRD 1.8, spec US-029.
- Motivo e alternative: i tre job a ogni push, come in US-005, sono scartati perché i runner Apple Silicon restavano in coda fino all'annullamento (tre esecuzioni su quattro, una sola verde dopo 4 tentativi in 18 ore); un solo job Apple Silicon a ogni push è scartato perché soffre la stessa coda e perderebbe `x86_64` e Xcode 16; un runner ospitato sul Mac Intel resta il piano di continuità. Costo accettato: a ogni push l'Xcode più recente e Xcode 16 su Apple Silicon non girano in CI.
- `macos-15-intel` è l'ultimo runner Intel di GitHub, con un ritiro annunciato per il 2027. Il piano di continuità è un runner ospitato sul Mac Intel del progetto, non ancora configurato.
- L'emulazione Rosetta su Apple Silicon serve solo come controllo preliminare: **non sostituisce l'hardware Intel**.
- La revisione su Intel richiede di copiare l'app sul Mac Intel del progetto; l'app firmata ad hoc può essere bloccata da Gatekeeper se arriva con l'attributo di quarantena.

<!-- archetipo:wiki section=verification -->

## Verifica

L'adozione è verificata da US-005 e, per la pipeline attuale, da US-029:

- **Progetto:** `iMAGESurfer.xcodeproj/project.pbxproj` dichiara `ARCHS = "$(ARCHS_STANDARD)"` e `MACOSX_DEPLOYMENT_TARGET = 15.0`, con `ONLY_ACTIVE_ARCH = YES` solo in Debug; nessuna impostazione per architettura e nessun `EXCLUDED_ARCHS`.
- **Build universale:** la fase `app-universal` di `Scripts/build-and-test.sh` compila l'app in Release per `arm64 x86_64` ed esce con 1 se `lipo -archs` sull'eseguibile non riporta entrambe le architetture. In locale `vtool -show-build` riporta `minos 15.0` per entrambe, e un controllo negativo su un binario solo `arm64` conferma che l'oracolo lo respinge.
- **CI:** con la pipeline di US-005, in `.github/workflows/ci.yml` il passo `Build universale` del job `latest` ripete la stessa fase; il job `minimum` compila e prova tutto con Xcode 16; il job `intel` esegue build dei pacchetti, test e build dell'app in `x86_64` nativo su hardware Intel. L'esecuzione GitHub Actions `49845175099` (https://github.com/alessandro-giardina/iMAGE_Surfer/actions/runs/49845175099) sul commit `5e44b2c` è **verde in tutti e tre i job**, con ogni passo `success`: `latest` su `xcode-27` (Lint, Build dei pacchetti, Test, Build dell'app, Build universale), `minimum` su `macos-15` con Xcode 16, `intel` su `macos-15-intel`.
- **CI a ogni push (US-029):** l'esecuzione `CI` [50331168816](https://github.com/alessandro-giardina/iMAGE_Surfer/actions/runs/50331168816) sul commit `83a9078` è **verde** con un solo job, `Intel x86_64 con Xcode 16 - lint, build, test, build universale`, su `macos-15-intel`: `Toolchain` (che pretende `Xcode 16.` e `x86_64`), `Installa SwiftLint`, `Lint`, `Build dei pacchetti`, `Test`, `Build dell'app` e `Build universale` tutti `success`, quindi `lipo -archs` riporta `x86_64 arm64`; durata 6 min 20 s dalla creazione dell'esecuzione, attesa del runner compresa (12 s). L'esecuzione [50331112363](https://github.com/alessandro-giardina/iMAGE_Surfer/actions/runs/50331112363) del commit precedente `4ae265a` è `cancelled` per effetto di quel push.
- **Pipeline completa avviata a mano (US-029):** l'esecuzione `CI completa` [50336556809](https://github.com/alessandro-giardina/iMAGE_Surfer/actions/runs/50336556809), evento `workflow_dispatch` su `main` al commit `83a9078`, è **verde in tutti e tre i job**, ogni passo `success`: `Xcode più recente - lint, build, test, build universale` su `xcode-27`, `success`; `Xcode 16 - build e test` su `macos-15`, `success`; `Intel x86_64 con Xcode 16 - lint, build, test, build universale` su `macos-15-intel`, `success`. Nessun job annullato per mancanza di runner; i due job Apple Silicon hanno atteso un runner circa 5 minuti.

**Non verificato:**

- l'**avvio dell'app su un Mac Intel reale** (AC-6 di US-005): il job `intel` compila e prova i pacchetti su hardware Intel ma non avvia l'app, quindi la finestra su Intel resta un'osservazione manuale della revisione;
- le **prestazioni su Intel**, che il PRD prevede di misurare ripetendo il banco del cancello n°1 sul Mac Intel del progetto;
- il comportamento delle **alternative a `if #available`**, che non esistono ancora: lo scheletro non usa API successive a macOS 15;
- le esecuzioni settimanale e sui tag di `CI completa`, configurate e non ancora osservate.

## Concetti collegati

- [Sviluppo e operatività](/operations/development.md) — comandi di build, controllo sotto Rosetta e job della CI
- [PRD di iMAGE Surfer](/references/prd.md) — ADR-017, NFR-P13 e le revisioni 1.7 e 1.8
- [Ammissione del lavoro con stime calibrate e banda di ritenzione](/decisions/work-admission-budget.md) — le stime calibrate su Apple Silicon, ipotesi su Intel fino alla misura
