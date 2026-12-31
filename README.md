# cef-zodd — nuestro CEF, con H.264, AAC y los parches de Zodd

Receta para que GitHub compile el motor de Zodd (CEF, que es Chromium) con los formatos de vídeo y audio que la
versión oficial no trae. Sin ellos no funcionan Twitch ni las webs que solo ofrecen vídeo MP4.

El código es el oficial, de los servidores de CEF y Google, más unos cambios propios que van **cifrados** en `parches.cifrado`.

| Archivo | Para qué |
|---|---|
| `version.sh` | Qué versión se compila. Debe ser la que pide Zodd. |
| `compilar.sh` | Cada paso: preparar, descargar o continuar, compilar, guardar, recuperar y empaquetar. |
| `parches.cifrado` | Los cambios propios, cifrados. |
| `cifrado.sh` | Crea la clave, cifra los cambios y abre lo que se descarga. |
| `.github/workflows/compilar.yml` | El orden de los pasos en GitHub. |
| `relanzar.py`, `relanzar.yml` | Relanzan solos la compilación si GitHub no tenía un Mac libre. |
| `instalar.sh` | Coloca el resultado en este Mac, sin tocar el CEF oficial. |
| `pruebas.sh` | Comprueba los guiones en segundos, sin compilar. |

## Cómo funciona
Chromium tarda unas 12 horas y GitHub corta cada trabajo a las 6, así que se compila en tramos de 5 horas: al acabar uno
se guarda todo comprimido y el siguiente continúa. Hay 4 tramos previstos y se esperan 3.

Si solo han cambiado los parches, no hace falta empezar de cero: `continuar` parte de lo guardado por otra ejecución de la misma versión, le pone los parches que falten y
compila el resto. Por eso un cambio va en un parche nuevo, sin tocar los anteriores.

Para no descubrir un problema 12 horas después:
- Antes de compilar se comprueba que H.264 y AAC están en el plan, y que los parches encajan exactos y quedan puestos.
- Lo primero que se compila son los archivos de los parches, con todos sus errores de una vez. Si hay un fallo, sale en el primer tramo.

## Uso
1. Subir **esta carpeta** a un repositorio público propio (en los privados, los minutos gratuitos de Mac no alcanzan).
2. Pestaña *Actions* → *Compilar CEF* → *Run workflow*. Los dos campos son para aprovechar lo guardado: el número de la ejecución
   (el del final de su dirección) y su último `estado-…`, que dura 5 días. Con el primero vacío, empieza de cero. Si GitHub no tiene un Mac libre, cancela a los
   15 minutos y se relanza solo. Si un tramo falla por otra cosa: icono de relanzar **junto a ese tramo**, antes de 5 días
   (*Re-run all jobs* empezaría de cero).
3. Al terminar, descargar `cef-con-codecs`, descomprimir el `.zip` y copiar el SHA-256 del resumen de la ejecución.
4. `./instalar.sh ruta/al/cef_binary_….tar.bz2.cifrado SHA-256`. Toma la clave del llavero. No pisa uno ya instalado; para probar otro a su lado,
   elegir carpeta: `DESTINO=~/.local/share/cef-zodd-nuevo ./instalar.sh …`
5. En `navegador/.cargo/config.toml`, poner en `CEF_PATH` la ruta que indica el instalador. Para volver atrás, la anterior.

## Qué va cifrado
Mientras este repositorio sea público, cualquiera puede ver sus archivos y registros, y con cuenta de GitHub, descargar lo que guarda. Por eso van cifrados
(AES-256) los cambios propios, lo que pasa de un tramo a otro, el resultado y el registro del compilador; a la vista queda solo cuánto lleva.

- **Una sola vez:** `./cifrado.sh crear`, y pegar la clave en GitHub: *Settings* → *Secrets and variables* → *Actions* → *New repository secret*, con el nombre
  `CLAVE_PARCHES`.
- **Al cambiar los parches de Zodd:** `./cifrado.sh parches`, y subir `parches.cifrado`. `./cifrado.sh comprobar` dice si hace falta.
- **Si la compilación falla:** descargar `registro-…` y `./cifrado.sh abrir registro.gz.cifrado registro.gz`.
- **Si se pierde la clave:** borrarla del llavero, crear otra, cambiar el secreto y volver a cifrar. Lo cifrado con la anterior ya no se podrá abrir.

Lo que protege: que se lea el código. Lo que no: quien entre en la cuenta de GitHub podría cambiar la receta para sacarlo; conviene tener verificación en dos pasos.

## Al terminar, si se quiere volver privado
1. Descargar `cef-con-codecs`, instalarlo y comprobar que funciona.
2. En *Actions*, borrar la ejecución.
3. Desactivar *Relanzar*: en privado se cobra, y se ejecuta cada 15 minutos.
4. *Settings* → *General* → *Change repository visibility*. Nunca a mitad de una compilación: los tramos que falten se cobrarían.

## Al actualizar CEF
Cambiar los tres datos de `version.sh`, rehacer los parches si ya no encajan (la compilación se para y lo dice) y lanzar la compilación otra vez. Las actualizaciones de Chromium corrigen fallos de
seguridad: quedarse en una versión vieja por no compilar sería peor que no tener H.264.

## Patentes
H.264, HEVC y AAC están sujetos a patentes en muchos países. El resultado no se publica como versión descargable, pero en un
repositorio público cualquiera con cuenta de GitHub puede bajar los archivos de una ejecución durante 30 días: conviene
borrarlo de *Actions* tras instalarlo. Antes de distribuir Zodd habría que revisar las licencias.

---
La división en tramos sigue la idea de [vetra-browser/cef-builds](https://github.com/vetra-browser/cef-builds) (MIT).
