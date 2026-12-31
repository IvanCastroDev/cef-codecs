#!/bin/bash
# Compila CEF (Chromium) para Mac con Apple Silicon, con H.264, AAC y los parches de Zodd. Se ejecuta en GitHub Actions.
#
# GitHub corta cada trabajo a las 6 h y Chromium tarda unas 12, así que se compila por tramos:
#   tramo 1:   preparar → descargar → compilar → guardar
#              (o preparar → continuar → …, para aprovechar lo guardado por otra ejecución)
#   siguientes: preparar → recuperar → compilar → guardar, hasta que termine → empaquetar
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")" && pwd)"
source "$RAIZ/version.sh"
source "$RAIZ/cifrado.sh"

TEMP="${RUNNER_TEMP:-/tmp}"
TRABAJO="${TRABAJO:-$HOME/cef}" # la misma ruta en todos los tramos: Chromium la guarda en sus archivos
CODIGO="$TRABAJO/chromium/src"
SALIDA="$CODIGO/out/Release_GN_arm64"
NINJA="${NINJA:-$CODIGO/third_party/ninja/ninja}"
CIFRADO="${CIFRADO:-$RAIZ/parches.cifrado}"
PARCHES="$TEMP/parches" # ya abiertos; solo existen en la máquina de GitHub, que se borra al acabar
# El registro de GitHub es público, y los avisos del compilador enseñan trozos de código: van a este archivo.
REGISTRO="$TEMP/registro"
ESTADO="$TEMP/estado"
RESULTADO="$TEMP/resultado"
XCODE="/Applications/Xcode_27.0.app" # el SDK 27.0 es el que usa Chromium 158
NOMBRE="cef_binary_${CEF_VERSION}_macosarm64_minimal"

# is_official_build  → optimizado, como el CEF que se descarga hoy.
# proprietary_codecs → Chromium admite H.264, HEVC y AAC.
# ffmpeg_branding    → incluye sus decodificadores. Es la pareja que exige Chromium: con "Chromium"
#                      la compilación se niega a seguir.
# symbol_level       → sin símbolos de depuración: ocupan muchos GB.
export GN_DEFINES="is_official_build=true proprietary_codecs=true ffmpeg_branding=Chrome symbol_level=0 treat_warnings_as_errors=false"
export GN_OUT_CONFIGS="Release_GN_arm64"
export CEF_ENABLE_ARM64=1

fallar() {
  echo "::error::$*" >&2
  exit 1
}

# Si algo falla, el registro se sube cifrado.
sellar_registro() {
  local codigo=$?
  if ((codigo != 0)) && [[ -s "$REGISTRO" && -n "$CLAVE" ]]; then
    mkdir -p "$TEMP/registro-cifrado"
    gzip -c "$REGISTRO" | cifrar > "$TEMP/registro-cifrado/registro.gz.cifrado"
    echo "Los detalles están en el registro cifrado de esta ejecución. Para leerlo: ./cifrado.sh abrir"
  fi
  exit "$codigo"
}
trap sellar_registro EXIT

anotar() { # dato que leen los pasos siguientes del trabajo
  echo "$1"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then echo "$1" >> "$GITHUB_OUTPUT"; fi
}

espacio() { echo "Espacio libre: $(df -h "$TEMP" | awk 'NR == 2 { print $4 }')"; }

# Deja solo el Xcode necesario y borra simuladores: sin eso no caben Chromium y lo compilado.
preparar() {
  [[ "${GITHUB_ACTIONS:-}" == true ]] || fallar "'preparar' borra programas: solo se puede usar en GitHub Actions."
  [[ -d "$XCODE" ]] || fallar "La máquina no tiene $XCODE; hay: $(ls -d /Applications/Xcode*)"
  local elegido app
  elegido="$(cd "$XCODE" && pwd -P)"
  sudo xcode-select --switch "$elegido"
  for app in /Applications/Xcode*.app; do
    if [[ ! -L "$app" && "$app" != "$elegido" ]]; then sudo rm -rf "$app"; fi
  done
  sudo xcrun simctl runtime delete all > /dev/null 2>&1 || true
  command -v gtar > /dev/null || brew install gnu-tar
  command -v zstd > /dev/null || brew install zstd
  xcodebuild -version
  espacio
}

abrir_parches() {
  rm -rf "$PARCHES"
  mkdir -p "$PARCHES"
  { descifrar < "$CIFRADO" | tar -C "$PARCHES" -xzf -; } 2> /dev/null ||
    fallar "No se pueden abrir los parches: ¿falta el secreto CLAVE_PARCHES en GitHub, o es de otra clave?"
  ls "$PARCHES"/*.patch > /dev/null 2>&1 || fallar "No hay parches."
}

descargar() {
  abrir_parches # lo primero: si la clave está mal, que se sepa antes de descargar nada
  mkdir -p "$TRABAJO"
  curl -fsSL -o "$TRABAJO/automate-git.py" \
    "https://raw.githubusercontent.com/chromiumembedded/cef/$CEF_COMMIT/tools/automate/automate-git.py"
  # Descarga CEF y la versión de Chromium que CEF tiene apuntada, sin compilar.
  python3 "$TRABAJO/automate-git.py" \
    --download-dir="$TRABAJO" --depot-tools-dir="$TRABAJO/depot_tools" \
    --branch="$CEF_RAMA" --checkout="$CEF_COMMIT" --no-chromium-history --with-pgo-profiles \
    --arm64-build --no-debug-build --no-build --no-distrib
  rm -rf "$TRABAJO/cef" # copia sobrante: la buena está dentro de Chromium
  export PATH="$TRABAJO/depot_tools:$PATH"

  local descargada
  descargada="$(python3 "$CODIGO/cef/tools/cef_version.py" current)"
  [[ "$descargada" == "$CEF_VERSION" ]] || fallar "Se descargó CEF $descargada y se esperaba $CEF_VERSION."

  aplicar_parches # antes de preparar: añaden archivos a la compilación
  # Aplica los parches de CEF y prepara la compilación.
  (cd "$CODIGO/cef" && python3 tools/gclient_hook.py) >> "$REGISTRO" 2>&1 || fallar "No se pudo preparar la compilación."
  comprobar_codecs
  espacio
}

# Antes de gastar 12 horas: ¿están los decodificadores en el plan de compilación?
comprobar_codecs() {
  cat "$SALIDA/args.gn"
  grep -q '^proprietary_codecs *= *true' "$SALIDA/args.gn" || fallar "Falta proprietary_codecs en args.gn."
  grep -q '^ffmpeg_branding *= *"Chrome"' "$SALIDA/args.gn" || fallar "Falta ffmpeg_branding en args.gn."
  local fuente
  for fuente in libavcodec/h264dec.c libavcodec/aac/aacdec.c; do
    grep -rqF --include='*.ninja' "$fuente" "$SALIDA/obj/third_party/ffmpeg" ||
      fallar "$fuente no está en el plan de compilación."
  done
  echo "H.264 y AAC están en el plan de compilación."
}

# Para no empezar de cero cuando solo han cambiado los parches: sobre lo guardado por otra ejecución, que ya lleva los
# primeros, pone los que falten. Solo cambia la fecha de los archivos que tocan, así que ninja recompila lo justo.
continuar() {
  recuperar
  export DEPOT_TOOLS_UPDATE=0 PATH="$TRABAJO/depot_tools:$PATH"
  local guardada parches n puestos=0
  guardada="$(python3 "$CODIGO/cef/tools/cef_version.py" current)"
  [[ "$guardada" == "$CEF_VERSION" ]] || fallar "Lo guardado es CEF $guardada y se esperaba $CEF_VERSION."
  abrir_parches
  parches=("$PARCHES"/*.patch)
  # Un parche puede cambiar lo que puso otro anterior: solo el último puesto se reconoce seguro. Se busca desde el final.
  for ((n = ${#parches[@]}; n > 0; n--)); do
    if puesto "${parches[n - 1]}"; then
      puestos=$n
      break
    fi
  done
  ((puestos > 0)) || fallar "Lo guardado no lleva ninguno de los parches: hay que empezar de cero."
  echo "Parches ya puestos: $puestos"
  poner_parches "${parches[@]:puestos}"
  comprobar_codecs
}

puesto() { (cd "$CODIGO" && git apply -p0 -R --check "$1") >> "$REGISTRO" 2>&1; }

# Añade a Chromium los cambios de Zodd. Si uno no encaja exacto, para: mejor eso que compilar otra cosa.
aplicar_parches() {
  abrir_parches
  poner_parches "$PARCHES"/*.patch
}

poner_parches() {
  local parche n=0
  for parche in "$@"; do
    n=$((n + 1))
    (cd "$CODIGO" && git apply -p0 --check "$parche" && git apply -p0 "$parche") >> "$REGISTRO" 2>&1 ||
      fallar "El parche $n no encaja en esta versión de Chromium."
    # git no se queja si está en la carpeta equivocada y no hace nada: comprobar que ha quedado puesto.
    [[ -n "$(cd "$CODIGO" && git apply -p0 -R --numstat "$parche" 2>> "$REGISTRO")" ]] &&
      puesto "$parche" ||
      fallar "El parche $n no ha quedado aplicado."
  done
  echo "Parches aplicados: $n"
}

# Los archivos de código que tocan los parches, como los nombra ninja: "archivo^" es "lo que sale de él".
archivos_parcheados() {
  sed -nE 's|^\+\+\+ ([^[:space:]]+\.(cc\|mm))$|../../\1^|p' "$PARCHES"/*.patch
}

# ninja con reloj. Devuelve 0 si termina y 1 si llega la hora; si la compilación falla, se acaba todo.
ninja_con_reloj() { # qué es, argumentos de ninja…
  local que="$1" quedan ninja reloj avance codigo=0 cortado="$TEMP/cortado"
  shift
  quedan=$((INICIO + ${MINUTO_LIMITE:-300} * 60 - $(date +%s)))
  ((quedan > 0)) || return 1
  rm -f "$cortado"

  # Un proceso por núcleo: la máquina gratuita tiene poca memoria.
  "$NINJA" -C "$SALIDA" -j "$(sysctl -n hw.ncpu)" "$@" >> "$REGISTRO" 2>&1 &
  ninja=$!
  # A la vista, solo cuánto lleva: "[1234/56789]".
  (while sleep "${CADA:-300}"; do tail -n 200 "$REGISTRO" | grep -aoE '^\[[0-9]+/[0-9]+\]' | tail -n 1 || true; done) 2> /dev/null &
  avance=$!
  # Al llegar la hora pide a ninja que pare: borra lo que tenga a medias y conserva lo demás.
  (sleep "$quedan" && touch "$cortado" && kill -TERM "$ninja") > /dev/null 2>&1 &
  reloj=$!
  wait "$ninja" || codigo=$?
  for reloj in "$reloj" "$avance"; do
    pkill -P "$reloj" 2> /dev/null || true
    kill "$reloj" 2> /dev/null || true
    wait "$reloj" 2> /dev/null || true
  done

  ((codigo == 0)) && return 0
  [[ -f "$cortado" ]] && return 1
  fallar "$que falló (código $codigo)."
}

# Compila hasta terminar o hasta el minuto MINUTO_LIMITE del trabajo. Anota situacion=terminado|sigue.
compilar() {
  export DEPOT_TOOLS_UPDATE=0 PATH="$TRABAJO/depot_tools:$PATH"
  local parcheados situacion=sigue
  abrir_parches
  ((${INICIO:?} + ${MINUTO_LIMITE:-300} * 60 > $(date +%s))) || fallar "No queda tiempo en este tramo para compilar."

  # Primero lo nuestro, y con todos los errores de una vez (-k 0): si hay un fallo, que salga al principio y no a las
  # 12 horas. En los tramos siguientes ya está hecho y tarda segundos.
  parcheados="$(archivos_parcheados)"
  [[ -n "$parcheados" ]] || fallar "Los parches no contienen código."
  # shellcheck disable=SC2086 # un argumento por archivo
  if ninja_con_reloj "El código de los parches" -k 0 $parcheados; then
    echo "El código de los parches compila."
    if ninja_con_reloj "La compilación" cefclient; then situacion=terminado; fi
  fi
  espacio
  anotar "situacion=$situacion"
}

# Comprime todo en trozos de 1 GB. gtar va borrando lo ya guardado para no llenar el disco; el formato
# posix conserva las fechas exactas, que es como ninja sabe qué está ya compilado. Va cifrado: dentro está el código
# con los parches puestos, y en un repositorio público cualquiera puede descargarlo.
guardar() {
  rm -rf "$ESTADO"
  mkdir -p "$ESTADO"
  local tar=(tar --format=pax) zip=(gzip -1)
  if command -v gtar > /dev/null; then tar=(gtar --format=posix --remove-files); fi
  if command -v zstd > /dev/null; then zip=(zstd -q -T0 -6); fi
  "${tar[@]}" -C "$(dirname "$TRABAJO")" -cf - "$(basename "$TRABAJO")" |
    "${zip[@]}" | cifrar | split -a 3 -b 1000m - "$ESTADO/parte-"
  du -sh "$ESTADO"
}

recuperar() {
  local tar=(tar) unzip=(gzip -dc) parte
  if command -v gtar > /dev/null; then tar=(gtar); fi
  if command -v zstd > /dev/null; then unzip=(zstd -dc); fi
  mkdir -p "$(dirname "$TRABAJO")"
  for parte in "$ESTADO"/parte-*; do
    cat "$parte"
    rm "$parte"
  done | descifrar | "${unzip[@]}" | "${tar[@]}" -C "$(dirname "$TRABAJO")" -xf -
  [[ -f "$SALIDA/build.ninja" ]] || fallar "Lo recuperado no contiene la compilación."
  espacio
}

empaquetar() {
  export DEPOT_TOOLS_UPDATE=0 PATH="$TRABAJO/depot_tools:$PATH"
  rm -rf "$RESULTADO" "$TRABAJO/paquete"
  mkdir -p "$RESULTADO" "$TRABAJO/paquete"
  (cd "$CODIGO/cef/tools" && CEF_ARCHIVE_FORMAT=tar.bz2 python3 make_distrib.py \
    --output-dir="$TRABAJO/paquete" --ninja-build --arm64-build --minimal --no-symbols --no-docs) >> "$REGISTRO" 2>&1 || fallar "No se pudo empaquetar."
  cifrar < "$TRABAJO/paquete/$NOMBRE.tar.bz2" > "$RESULTADO/$NOMBRE.tar.bz2.cifrado"
  cp "$SALIDA/args.gn" "$RESULTADO/"
  # Solo avisa: a estas alturas es mejor tener el archivo y mirarlo.
  local marca
  abrir_parches
  for marca in $(sed -nE 's/^\+BASE_FEATURE\(k([A-Za-z0-9]+),.*/\1/p' "$PARCHES"/*.patch); do
    grep -rqF "$marca" "$TRABAJO/paquete/$NOMBRE/Release" || echo "::warning::El resultado no parece llevar todos los parches."
  done
  local huella
  huella="$(shasum -a 256 "$RESULTADO/$NOMBRE.tar.bz2.cifrado" | cut -d' ' -f1)"
  echo "SHA-256: $huella"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    printf 'CEF %s\n\nSHA-256: `%s`\n' "$CEF_VERSION" "$huella" >> "$GITHUB_STEP_SUMMARY"
  fi
}

case "${1:-}" in
  preparar | descargar | continuar | aplicar_parches | comprobar_codecs | compilar | guardar | recuperar | empaquetar) "$1" ;;
  *) fallar "Uso: compilar.sh preparar|descargar|continuar|compilar|guardar|recuperar|empaquetar" ;;
esac
