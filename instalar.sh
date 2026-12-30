#!/bin/bash
# Coloca en este Mac el CEF compilado en GitHub. No toca el oficial: va a otra carpeta.
# Uso: ./instalar.sh <cef_binary_….tar.bz2.cifrado> <SHA-256 que muestra GitHub en el resumen>
set -euo pipefail

source "$(cd "$(dirname "$0")" && pwd)/version.sh"
source "$(cd "$(dirname "$0")" && pwd)/cifrado.sh"
NOMBRE="cef_binary_${CEF_VERSION}_macosarm64_minimal"
BASE="${DESTINO:-$HOME/.local/share/cef-zodd}"
CARPETA="$BASE/${CEF_VERSION%%+*}"
FINAL="$CARPETA/cef_macos_aarch64"

fallar() {
  echo "Error: $*" >&2
  exit 1
}

[[ $# -eq 2 ]] || fallar "uso: $0 <archivo.tar.bz2.cifrado> <sha256>"
[[ "$(basename "$1")" == "$NOMBRE.tar.bz2.cifrado" ]] || fallar "se esperaba el archivo $NOMBRE.tar.bz2.cifrado"
[[ ! -e "$FINAL" ]] || fallar "ya existe $FINAL; muévelo antes a otro sitio"
[[ "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$2" ]] || fallar "el SHA-256 no coincide: no es el archivo que compiló GitHub"
de_llavero || exit 1

mkdir -p "$CARPETA"
paso="$(mktemp -d "$CARPETA/instalando.XXXXXX")"
trap 'rm -rf "$paso"' EXIT
descifrar < "$1" > "$paso/cef.tar.bz2" || fallar "no se puede abrir: ¿se cifró con otra clave?"
tar -xjf "$paso/cef.tar.bz2" -C "$paso"
# Mismo orden que deja la herramienta de cef-rs: lo de Release/ arriba y el resto al lado.
mv "$paso/$NOMBRE/Release" "$paso/listo"
for cosa in CMakeLists.txt cmake include libcef_dll CREDITS.html; do
  mv "$paso/$NOMBRE/$cosa" "$paso/listo/"
done
cat > "$paso/listo/archive.json" <<FIN
{
  "type": "minimal",
  "name": "$NOMBRE.tar.bz2",
  "sha1": "$(shasum "$paso/cef.tar.bz2" | cut -d' ' -f1)"
}
FIN
mv "$paso/listo" "$FINAL"
echo "Instalado en $FINAL"
echo "Para usarlo, en navegador/.cargo/config.toml:  CEF_PATH = \"$BASE\""
