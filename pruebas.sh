#!/bin/bash
# Prueba los guiones sin compilar Chromium: una carpeta pequeña y un ninja de mentira. Tarda segundos.
set -uo pipefail
cd "$(dirname "$0")"
source ./version.sh

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export RUNNER_TEMP="$T/temp" TRABAJO="$T/casa/cef" NINJA="$T/ninja" DESTINO="$T/instalado"
unset GITHUB_OUTPUT GITHUB_STEP_SUMMARY
SALIDA="$TRABAJO/chromium/src/out/Release_GN_arm64"
mkdir -p "$RUNNER_TEMP" "$SALIDA/obj/third_party/ffmpeg"
fallos=0

prueba() { # descripción, código esperado (0 = bien, 1 = error), texto esperado, orden…
  local que="$1" codigo="$2" texto="$3" salida real=0
  shift 3
  salida="$("$@" 2>&1)" || real=1
  if [[ $real == "$codigo" && "$salida" == *"$texto"* ]]; then
    echo "ok     $que"
  else
    echo "FALLA  $que"
    echo "$salida" | sed 's/^/         /'
    fallos=$((fallos + 1))
  fi
}
ninja_falso() { printf '#!/bin/bash\n%s\n' "$1" > "$NINJA"; chmod +x "$NINJA"; }

# --- plan de compilación
args() { printf 'proprietary_codecs=%s\nffmpeg_branding="%s"\n' "$1" "$2" > "$SALIDA/args.gn"; }
plan="$SALIDA/obj/third_party/ffmpeg/ffmpeg_internal.ninja"
echo "build a.o: cc ../../third_party/ffmpeg/libavcodec/h264dec.c" > "$plan"
args true Chrome
prueba "sin AAC en el plan no se compila" 1 "aacdec.c no está" ./compilar.sh comprobar_codecs
echo "build b.o: cc ../../third_party/ffmpeg/libavcodec/aac/aacdec.c" >> "$plan"
prueba "con los dos formatos se sigue" 0 "H.264 y AAC están" ./compilar.sh comprobar_codecs
args false Chrome
prueba "sin proprietary_codecs no se compila" 1 "proprietary_codecs" ./compilar.sh comprobar_codecs
args true Chromium
prueba "con la variante sin decodificadores no se compila" 1 "ffmpeg_branding" ./compilar.sh comprobar_codecs

# --- tramos
export INICIO MINUTO_LIMITE=1
INICIO=$(date +%s)
ninja_falso 'exit 0'
prueba "una compilación completa termina" 0 "situacion=terminado" ./compilar.sh compilar
ninja_falso 'exit 1'
prueba "un error de compilación no se confunde con un corte" 1 "falló (código 1)" ./compilar.sh compilar
INICIO=$(($(date +%s) - 57)) # quedan 3 s
ninja_falso 'trap "exit 130" TERM; for i in $(seq 200); do sleep 0.1; done'
prueba "al acabarse el tiempo se corta y sigue en otro tramo" 0 "situacion=sigue" ./compilar.sh compilar
INICIO=$(($(date +%s) - 120))
prueba "sin tiempo no empieza" 1 "No queda tiempo" ./compilar.sh compilar

# --- paso de un tramo a otro
echo plan > "$SALIDA/build.ninja"
echo 'con espacios' > "$TRABAJO/un archivo"
ln -s "un archivo" "$TRABAJO/enlace"
antes="$(stat -f '%Fm' "$SALIDA/build.ninja")"
prueba "se guarda lo compilado" 0 "" ./compilar.sh guardar
rm -rf "$T/casa"
prueba "y se recupera en otra máquina" 0 "Espacio libre" ./compilar.sh recuperar
prueba "con las mismas fechas" 0 "$antes" stat -f '%Fm' "$SALIDA/build.ninja"
prueba "y los mismos enlaces" 0 "con espacios" cat "$TRABAJO/enlace"

# --- seguridad en este equipo
prueba "'preparar' se niega a borrar nada fuera de GitHub" 1 "solo se puede usar" env -u GITHUB_ACTIONS ./compilar.sh preparar

# --- relanzar
relanza() { # conclusión, pasos, aviso → ¿se relanza?
  python3 -c "
import relanzar
t = [{'id': 1, 'name': 'tramo-2', 'conclusion': '$1', 'steps': $2}]
print('relanza' if relanzar.trabajo_sin_maquina(t, lambda id: [{'message': '$3'}]) else 'no toca')"
}
export PYTHONDONTWRITEBYTECODE=1
aviso="The job was not acquired by Runner of type hosted even after multiple attempts"
prueba "se relanza si no hubo máquina" 0 "relanza" relanza cancelled "[]" "$aviso"
prueba "no si se canceló a mano" 0 "no toca" relanza cancelled "[]" "The run was canceled"
prueba "ni si falló la compilación" 0 "no toca" relanza failure "[1]" "Process completed with exit code 1."

# --- instalación
nombre="cef_binary_${CEF_VERSION}_macosarm64_minimal"
mkdir -p "$T/$nombre/Release/Chromium Embedded Framework.framework" "$T/$nombre"/{cmake,include,libcef_dll}
touch "$T/$nombre"/{CMakeLists.txt,CREDITS.html}
tar -cjf "$T/$nombre.tar.bz2" -C "$T" "$nombre"
huella="$(shasum -a 256 "$T/$nombre.tar.bz2" | cut -d' ' -f1)"
final="$DESTINO/${CEF_VERSION%%+*}/cef_macos_aarch64"
prueba "no instala un archivo alterado" 1 "no coincide" ./instalar.sh "$T/$nombre.tar.bz2" 0000
prueba "ni deja restos" 1 "" test -e "$DESTINO"
prueba "instala el bueno" 0 "Instalado" ./instalar.sh "$T/$nombre.tar.bz2" "$huella"
prueba "en la forma que espera Zodd" 0 "archive.json" ls "$final" "$final/Chromium Embedded Framework.framework" "$final/include"
prueba "no pisa una instalación anterior" 1 "ya existe" ./instalar.sh "$T/$nombre.tar.bz2" "$huella"

((fallos == 0)) && echo "Todo bien." || { echo "$fallos fallos."; exit 1; }
