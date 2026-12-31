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

# --- parches
export CIFRADO="$T/parches.cifrado" ORIGEN_PARCHES="$T/origen" CLAVE_PARCHES="clave-de-prueba-0123456789-0123456789"
sella() { # cifra lo que haya en $T/origen, como hace cifrado.sh
  (source ./cifrado.sh; COPYFILE_DISABLE=1 tar -C "$ORIGEN_PARCHES/uno" -czf - . | cifrar > "$CIFRADO")
}
codigo="$TRABAJO/chromium/src"
mkdir -p "$ORIGEN_PARCHES/uno" "$codigo/media"
sella
prueba "sin parches no se compila" 1 "No hay parches" ./compilar.sh aplicar_parches
printf 'uno\ndos\ntres\n' > "$codigo/media/a.cc"
cat > "$ORIGEN_PARCHES/uno/p.patch" <<'FIN'
diff --git media/a.cc media/a.cc
--- media/a.cc
+++ media/a.cc
@@ -1,3 +1,3 @@
 uno
-dos
+SECRETO
 tres
diff --git media/nuevo.mm media/nuevo.mm
new file mode 100644
--- /dev/null
+++ media/nuevo.mm
@@ -0,0 +1 @@
+nuevo
diff --git media/nuevo.h media/nuevo.h
new file mode 100644
--- /dev/null
+++ media/nuevo.h
@@ -0,0 +1 @@
+nuevo
FIN
sella
prueba "sin la clave no se empieza" 1 "CLAVE_PARCHES" env -u CLAVE_PARCHES ./compilar.sh descargar
prueba "con otra clave tampoco" 1 "CLAVE_PARCHES" env CLAVE_PARCHES=otra-clave-0123456789-0123456789-0123 ./compilar.sh descargar
prueba "el parche se aplica" 0 "Parches aplicados: 1" ./compilar.sh aplicar_parches
prueba "y cambia el código" 0 "SECRETO" cat "$codigo/media/a.cc" "$codigo/media/nuevo.mm"
prueba "si no encaja, se para" 1 "no encaja" ./compilar.sh aplicar_parches

# --- tramos
export INICIO MINUTO_LIMITE=1
INICIO=$(date +%s)
ninja_falso 'exit 0'
prueba "una compilación completa termina" 0 "situacion=terminado" ./compilar.sh compilar
ninja_falso 'echo "$*" >> "${0%/*}/ordenes"; echo "clave=$CLAVE_PARCHES$CLAVE" >> "${0%/*}/ordenes"'
rm -f "$T/ordenes"
prueba "se compila primero lo del parche" 0 "El código de los parches compila" ./compilar.sh compilar
prueba "solo sus archivos de código" 0 "-k 0 ../../media/a.cc^ ../../media/nuevo.mm^" sed -n 1p "$T/ordenes"
prueba "y después lo demás" 0 "cefclient" sed -n 3p "$T/ordenes"
prueba "los programas de Chromium no reciben la clave" 1 "" grep "clave=." "$T/ordenes"
ninja_falso '[[ "$*" == *cefclient* ]]'
prueba "si el parche no compila, se para ahí" 1 "El código de los parches falló" ./compilar.sh compilar
ninja_falso '[[ "$*" != *cefclient* ]]'
prueba "un error de compilación no se confunde con un corte" 1 "falló (código 1)" ./compilar.sh compilar
INICIO=$(($(date +%s) - 57)) # quedan 3 s
ninja_falso 'trap "exit 130" TERM; for i in $(seq 200); do sleep 0.1; done'
prueba "al acabarse el tiempo se corta y sigue en otro tramo" 0 "situacion=sigue" ./compilar.sh compilar
INICIO=$(($(date +%s) - 120))
prueba "sin tiempo no empieza" 1 "No queda tiempo" ./compilar.sh compilar

# --- nada a la vista
INICIO=$(date +%s)
ninja_falso 'echo "[7/90] CXX a.o"; echo "a.cc:2: error: SECRETO"; sleep 2; exit 1'
rm -rf "$RUNNER_TEMP/registro"*
visto="$(CADA=1 ./compilar.sh compilar 2>&1)"
prueba "se ve cuánto lleva" 0 "[7/90]" echo "$visto"
prueba "pero no el código ni los archivos" 1 "" grep -E "SECRETO|a\.cc" <<< "$visto"
prueba "el registro de un fallo va cifrado" 1 "" grep -a SECRETO "$RUNNER_TEMP/registro-cifrado/registro.gz.cifrado"
prueba "y se puede leer con la clave" 0 "" ./cifrado.sh abrir "$RUNNER_TEMP/registro-cifrado/registro.gz.cifrado" "$T/registro.gz"
prueba "con el error dentro" 0 "a.cc:2: error: SECRETO" gzip -dc "$T/registro.gz"

# --- paso de un tramo a otro
echo plan > "$SALIDA/build.ninja"
echo 'con espacios' > "$TRABAJO/un archivo"
ln -s "un archivo" "$TRABAJO/enlace"
antes="$(stat -f '%Fm' "$SALIDA/build.ninja")"
prueba "se guarda lo compilado" 0 "" ./compilar.sh guardar
prueba "y no se puede abrir sin la clave" 1 "" bash -c 'cat "$1"/estado/parte-* | { zstd -dc || gzip -dc; } 2> /dev/null | grep -a SECRETO' _ "$RUNNER_TEMP"
rm -rf "$T/casa"
prueba "y se recupera en otra máquina" 0 "Espacio libre" ./compilar.sh recuperar
prueba "con las mismas fechas" 0 "$antes" stat -f '%Fm' "$SALIDA/build.ninja"
prueba "y los mismos enlaces" 0 "con espacios" cat "$TRABAJO/enlace"

# --- aprovechar lo guardado por otra ejecución
mkdir -p "$codigo/cef/tools" "$ORIGEN_PARCHES/uno"
echo "print('$CEF_VERSION')" > "$codigo/cef/tools/cef_version.py"
args true Chrome
cat > "$ORIGEN_PARCHES/uno/q.patch" <<'FIN'
diff --git media/a.cc media/a.cc
--- media/a.cc
+++ media/a.cc
@@ -1,3 +1,3 @@
 uno
-SECRETO
+NUEVO
 tres
FIN
sella
touch -t 202001010000 "$codigo"/media/*
guardado() { ./compilar.sh guardar > /dev/null 2>&1; rm -rf "$T/casa"; }
guardado
prueba "sobre lo guardado se pone solo el parche que falta" 0 "Parches ya puestos: 1
Parches aplicados: 1" ./compilar.sh continuar
prueba "y cambia el código" 0 "NUEVO" cat "$codigo/media/a.cc"
prueba "lo que no toca conserva su fecha" 0 "2020" stat -f '%Sm' -t '%Y' "$codigo/media/nuevo.mm"
prueba "y lo que toca no" 1 "" bash -c '[[ "$(stat -f %Sm -t %Y "$1")" == 2020 ]]' _ "$codigo/media/a.cc"
guardado
prueba "si ya los lleva todos, no toca nada" 0 "Parches ya puestos: 2
Parches aplicados: 0" ./compilar.sh continuar
printf 'uno\ndos\ntres\n' > "$codigo/media/a.cc"
guardado
prueba "si no lleva ninguno, se para" 1 "empezar de cero" ./compilar.sh continuar
echo "print('1.2.3')" > "$codigo/cef/tools/cef_version.py"
guardado
prueba "si es de otra versión, se para" 1 "Lo guardado es CEF 1.2.3" ./compilar.sh continuar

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
(source ./cifrado.sh; cifrar < "$T/$nombre.tar.bz2" > "$T/$nombre.tar.bz2.cifrado")
huella="$(shasum -a 256 "$T/$nombre.tar.bz2.cifrado" | cut -d' ' -f1)"
final="$DESTINO/${CEF_VERSION%%+*}/cef_macos_aarch64"
prueba "no instala un archivo alterado" 1 "no coincide" ./instalar.sh "$T/$nombre.tar.bz2.cifrado" 0000
prueba "ni si la clave es otra" 1 "" env CLAVE_PARCHES=otra-clave-0123456789-0123456789-0123 DESTINO="$T/otro" ./instalar.sh "$T/$nombre.tar.bz2.cifrado" "$huella"
prueba "ni deja restos" 1 "" test -e "$DESTINO"
prueba "instala el bueno" 0 "Instalado" ./instalar.sh "$T/$nombre.tar.bz2.cifrado" "$huella"
prueba "en la forma que espera Zodd" 0 "archive.json" ls "$final" "$final/Chromium Embedded Framework.framework" "$final/include"
prueba "no pisa una instalación anterior" 1 "ya existe" ./instalar.sh "$T/$nombre.tar.bz2.cifrado" "$huella"

((fallos == 0)) && echo "Todo bien." || { echo "$fallos fallos."; exit 1; }
