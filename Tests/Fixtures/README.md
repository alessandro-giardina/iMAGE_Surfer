# Fixture

## `mixed-folder/`

Cartella mista di US-006: 20 file, tutti versionati. L'app deve mostrare 12 celle e l'indicazione
«12 immagini · 3 file collegati · 5 altri elementi».

| Classe | File |
|---|---|
| Immagini (12) | `autunno.tiff`, `colline.heic`, `DSC_0101.JPG`, `DSC_0102.JPG`, `fiume.png`, `lago.heif`, `mercato.jpeg`, `non-immagine.jpg` (contenuto di testo), `ponte.jpg`, `portico.jpg`, `schermata.png`, `tramonto.HEIC` |
| File collegati (3) | `DSC_0101.JPG.xmp`, `colline.heic.xmp`, `ponte.jpg.xmp` |
| Altri elementi (5) | `scomparsa.jpg.xmp` (orfano), `listino.pdf`, `archivio.zip`, `.DS_Store`, `camuffata.dat` (contenuto JPEG) |

Il tipo di un file viene dal sistema, senza leggerne il contenuto: per questo `non-immagine.jpg` è
un'immagine e `camuffata.dat` no.

**Attenzione:** il Finder può riscrivere `.DS_Store` quando si apre la cartella. Per ripristinarlo:

```bash
git checkout -- Tests/Fixtures/mixed-folder/.DS_Store
```
