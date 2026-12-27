# cef-zodd — nuestro CEF, con H.264 y AAC

Receta para que GitHub compile el motor de Zodd (CEF, que es Chromium) con los formatos de vídeo y audio que la
versión oficial no trae. Sin ellos no funcionan Twitch ni las webs que solo ofrecen vídeo MP4.

El código es el oficial, de los servidores de CEF y Google, y **no se modifica**: solo cambian las opciones de compilación.

| Archivo | Para qué |
|---|---|
| `version.sh` | Qué versión se compila. Debe ser la que pide Zodd. |
| `compilar.sh` | Cada paso: preparar, descargar, compilar, guardar, recuperar y empaquetar. |
| `.github/workflows/compilar.yml` | El orden de los pasos en GitHub. |
| `relanzar.py`, `relanzar.yml` | Relanzan solos la compilación si GitHub no tenía un Mac libre. |
| `instalar.sh` | Coloca el resultado en este Mac, sin tocar el CEF oficial. |
| `pruebas.sh` | Comprueba los guiones en segundos, sin compilar. |

## Cómo funciona
Chromium tarda unas 12 horas y GitHub corta cada trabajo a las 6, así que se compila en tramos de 5 horas: al acabar uno
se guarda todo comprimido y el siguiente continúa. Hay 4 tramos previstos y se esperan 3.

Antes de compilar se comprueba que H.264 y AAC están en el plan, para no descubrirlo 12 horas después.

## Uso
1. Subir **esta carpeta** a un repositorio público propio (en los privados, los minutos gratuitos de Mac no alcanzan).
2. Pestaña *Actions* → *Compilar CEF* → *Run workflow*. Si GitHub no tiene un Mac libre, cancela a los
   15 minutos y se relanza solo. Si un tramo falla por otra cosa: icono de relanzar **junto a ese tramo**, antes de 5 días
   (*Re-run all jobs* empezaría de cero).
3. Al terminar, descargar `cef-con-codecs`, descomprimir el `.zip` y copiar el SHA-256 del resumen de la ejecución.
4. `./instalar.sh ruta/al/cef_binary_….tar.bz2 SHA-256`
5. En `navegador/.cargo/config.toml`, poner en `CEF_PATH` la ruta que indica el instalador. Para volver atrás, la anterior.

## Al actualizar CEF
Cambiar los tres datos de `version.sh` y lanzar la compilación otra vez. Las actualizaciones de Chromium corrigen fallos de
seguridad: quedarse en una versión vieja por no compilar sería peor que no tener H.264.

## Patentes
H.264, HEVC y AAC están sujetos a patentes en muchos países. El resultado no se publica como versión descargable, pero en un
repositorio público cualquiera con cuenta de GitHub puede bajar los archivos de una ejecución durante 30 días: conviene
borrarlo de *Actions* tras instalarlo. Antes de distribuir Zodd habría que revisar las licencias.

---
La división en tramos sigue la idea de [vetra-browser/cef-builds](https://github.com/vetra-browser/cef-builds) (MIT).
