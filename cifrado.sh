#!/bin/bash
# Cifra lo que este repositorio público no debe enseñar. La clave está en dos sitios y en ningún archivo:
#   - en el llavero de este Mac ("Zodd: clave de los parches")
#   - en GitHub: Settings → Secrets and variables → Actions → CLAVE_PARCHES
#
#   ./cifrado.sh crear                  crea la clave, la guarda en el llavero y la copia para pegarla en GitHub
#   ./cifrado.sh copiar                 vuelve a copiarla
#   ./cifrado.sh parches                cifra los parches de Zodd en parches.cifrado
#   ./cifrado.sh comprobar              ¿parches.cifrado está al día con los de Zodd?
#   ./cifrado.sh abrir origen destino   descifra un archivo descargado de GitHub

LLAVERO="Zodd: clave de los parches"
ORIGEN_PARCHES="${ORIGEN_PARCHES:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../navegador/patches}"
OPENSSL="/usr/bin/openssl" # el de macOS: el mismo aquí y en GitHub

# La clave se retira del entorno nada más leerla: los programas que descarga Chromium no deben heredarla.
CLAVE="${CLAVE_PARCHES:-}"
unset CLAVE_PARCHES

con_clave() { # de la entrada a la salida; la clave no aparece en la lista de procesos
  [[ ${#CLAVE} -ge 32 ]] || {
    echo "Falta la clave (CLAVE_PARCHES)." >&2
    return 1
  }
  CLAVE_OPENSSL="$CLAVE" "$OPENSSL" enc "$@" -aes-256-cbc -pbkdf2 -iter 100000 -md sha256 -pass env:CLAVE_OPENSSL
}
cifrar() { con_clave -e -salt; }
descifrar() { con_clave -d; }

de_llavero() {
  [[ -n "$CLAVE" ]] || CLAVE="$(security find-generic-password -s "$LLAVERO" -w 2> /dev/null)" || {
    echo "No hay clave en el llavero. Primero: ./cifrado.sh crear" >&2
    return 1
  }
}

juntar_parches() { # copia los parches de Zodd en una carpeta
  cp "$ORIGEN_PARCHES"/*/*.patch "$1/"
}

principal() {
  set -euo pipefail
  cd "$(dirname "${BASH_SOURCE[0]}")"
  local t
  t="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$t'" EXIT
  case "${1:-}" in
    crear)
      if security find-generic-password -s "$LLAVERO" > /dev/null 2>&1; then
        echo "Ya hay una clave en el llavero. Para copiarla: ./cifrado.sh copiar" >&2
        exit 1
      fi
      CLAVE="$("$OPENSSL" rand -hex 32)"
      printf 'add-generic-password -a zodd -s "%s" -w %s\n' "$LLAVERO" "$CLAVE" | security -i
      [[ "$(security find-generic-password -s "$LLAVERO" -w)" == "$CLAVE" ]]
      printf %s "$CLAVE" | pbcopy
      echo "Clave creada, guardada en el llavero y copiada. Pégala en GitHub, en un secreto llamado CLAVE_PARCHES."
      ;;
    copiar)
      de_llavero
      printf %s "$CLAVE" | pbcopy
      echo "Clave copiada."
      ;;
    parches)
      de_llavero
      mkdir "$t/p" "$t/q"
      juntar_parches "$t/p"
      COPYFILE_DISABLE=1 tar -C "$t/p" -czf - . | cifrar > "$t/cifrado"
      descifrar < "$t/cifrado" | tar -C "$t/q" -xzf -
      diff -r "$t/p" "$t/q" # que se pueda abrir, antes de darlo por bueno
      mv "$t/cifrado" parches.cifrado
      echo "Cifrado en parches.cifrado: $(ls "$t/p" | wc -l | tr -d ' ') parche(s)."
      ;;
    comprobar)
      de_llavero
      mkdir "$t/p" "$t/q"
      juntar_parches "$t/p"
      descifrar < parches.cifrado | tar -C "$t/q" -xzf -
      diff -rq "$t/p" "$t/q" > /dev/null || { echo "No están al día: ./cifrado.sh parches" >&2; exit 1; }
      echo "Al día."
      ;;
    abrir)
      [[ $# -eq 3 ]] || { echo "Uso: ./cifrado.sh abrir origen destino" >&2; exit 1; }
      [[ ! -e "$3" ]] || { echo "Ya existe $3" >&2; exit 1; }
      de_llavero
      descifrar < "$2" > "$t/abierto" || { echo "No se puede abrir: ¿otra clave?" >&2; exit 1; }
      mv "$t/abierto" "$3"
      ;;
    *)
      sed -n '6,11p' "$(basename "${BASH_SOURCE[0]}")" | cut -c3-
      exit 1
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then principal "$@"; fi
