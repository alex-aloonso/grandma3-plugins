# Actualizador de plugins grandMA3 - repositorio del catalogo

Catalogo estatico (sin servidor ni API) servido por GitHub Pages desde la carpeta `docs/`.

## Puesta en marcha (una sola vez)
0. Python 3 (sin librerias extra). `python3 tools/keygen.py` crea tu clave de firma:
   la PRIVADA queda en `~/.plugin-updater/private.key` (copia de seguridad, nunca al repo) y la publica en `keys/`.
   Si la pierdes o la cambias, todos los usuarios tendran que reinstalar el actualizador.
1. Crea un repositorio publico en GitHub y sube esta carpeta.
2. Settings > Pages > Source: `Deploy from a branch`, rama `main`, carpeta `/docs`.
3. Edita `config.json`: `base_url` = `https://TU-USUARIO.github.io/TU-REPO`.
4. Genera el actualizador: `python3 tools/build_updater.py 0.1.0.0` -> `dist/Plugin_Updater.xml` (lleva base_url y clave publica incrustadas). Publicalo tambien como paquete `plugins/plugin-updater/` para que se actualice a si mismo.

## Publicar una version nueva
1. Genera el XML con tu proceso habitual, o desde un .lua:
   `python3 tools/build_xml.py mi.lua --name "Mi Plugin" --version 1.4.0.0 -o plugins/mi-plugin/mi-plugin-1.4.0.0.xml`
2. Nombre obligatorio: `plugins/<id>/<id>-<version>.xml` (id en minusculas y guiones; version de 4 numeros).
   El Guid del plugin debe ser el mismo en todas las versiones (build_xml.py lo deriva del nombre).
3. `python3 tools/publish.py` (firma el catalogo con tu clave privada; `--no-sign` solo para pruebas) (crea o actualiza `plugins/<id>/plugin.json`; rellena `changelog`, `ma3_min`,
   `category`, `description` y vuelve a ejecutarlo).
4. `git add -A && git commit -m "Mi Plugin 1.4.0.0" && git push`. Pages tarda unos minutos en refrescar.

`python3 tools/publish.py --check` solo valida. Para retirar una version: `"withdrawn": true` en su entrada de `plugin.json`.

## Salidas (`docs/`)
| Fichero | Uso |
|---|---|
| `catalog.tsv` | lo lee el actualizador en grandMA3 (columnas separadas por tabulador, sin JSON) |
| `catalog.json` | copia completa |
| `catalog.csv` | hoja de Google |
| `index.html` | pagina publica de novedades |
| `packages/<id>/<id>-<version>.xml` | paquetes con SHA-256 en el catalogo |

## Hoja de Google (solo vista)
En una hoja nueva, celda A1: `=IMPORTDATA("https://TU-USUARIO.github.io/TU-REPO/catalog.csv")`.
Se actualiza sola (Google refresca cada cierto tiempo); no hay que editarla a mano.

## Etapa 0: diagnostico en la consola
`dist/Updater_Diag.xml` se importa como cualquier plugin. Ver instrucciones en el chat.

## Publicar una version con un solo comando (release.py)
```
py tools/release.py "C:\ruta\MiPlugin.xml" --id mi-plugin --note "Arreglado X" --note "Nuevo Y" --push
py tools/release.py MiPlugin.lua --id mi-plugin --name "Mi Plugin" --version 1.5.0.0 --note "..." --push
```
Copia el paquete, actualiza `plugin.json`, regenera y firma el catalogo y (con `--push`) lo sube a GitHub.
Una version publicada es inmutable: para cambiar algo, sube el numero de version.
