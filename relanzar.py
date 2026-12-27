#!/usr/bin/env python3
"""Relanza la compilación si GitHub la canceló por no tener un Mac libre (y solo por eso).

Repite únicamente el tramo que se quedó sin máquina: lo compilado en los anteriores se conserva.
Con --simular solo dice lo que haría.
"""
import json
import os
import sys
import urllib.request

API = "https://api.github.com/repos/" + os.environ.get("GITHUB_REPOSITORY", "IvanCastroDev/cef-codecs")
SIN_MAQUINA = "not acquired by Runner"
MAX_INTENTOS = 45  # GitHub admite 50 por ejecución; se dejan unos pocos para lanzarlos a mano


def pedir(ruta, metodo="GET"):
    peticion = urllib.request.Request(API + ruta, method=metodo)
    if os.environ.get("GH_TOKEN"):
        peticion.add_header("Authorization", "Bearer " + os.environ["GH_TOKEN"])
    with urllib.request.urlopen(peticion, timeout=30) as respuesta:
        cuerpo = respuesta.read()
    return json.loads(cuerpo) if cuerpo else None


def trabajo_sin_maquina(trabajos, avisos_de):
    """El primer trabajo cancelado por falta de máquina. Uno cancelado a mano no lleva ese aviso."""
    for trabajo in trabajos:
        if trabajo["conclusion"] == "cancelled" and not trabajo["steps"]:
            if any(SIN_MAQUINA in aviso["message"] for aviso in avisos_de(trabajo["id"])):
                return trabajo
    return None


def main():
    ejecuciones = pedir("/actions/workflows/compilar.yml/runs?per_page=1")["workflow_runs"]
    if not ejecuciones or ejecuciones[0]["status"] != "completed" or ejecuciones[0]["conclusion"] == "success":
        return print("Nada que relanzar.")
    ejecucion = ejecuciones[0]
    trabajos = pedir(f"/actions/runs/{ejecucion['id']}/jobs?per_page=50")["jobs"]
    trabajo = trabajo_sin_maquina(trabajos, lambda id: pedir(f"/check-runs/{id}/annotations"))
    if trabajo is None:
        return print("Nada que relanzar: la última no paró por falta de máquina.")
    if ejecucion["run_attempt"] >= MAX_INTENTOS:
        sys.exit(f"Van {ejecucion['run_attempt']} intentos: hay que relanzarla a mano o empezar otra.")
    print(f"Relanzando {trabajo['name']} (intento {ejecucion['run_attempt'] + 1}).")
    if "--simular" not in sys.argv:
        pedir(f"/actions/jobs/{trabajo['id']}/rerun", "POST")


if __name__ == "__main__":
    main()
