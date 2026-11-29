#!/bin/bash
### Nombre: gestor_entornos.sh
### Autor: kdefsys
### Descripción: En arquitecturas de software modernas, es muy común tener múltiples archivos o directorios de configuración correspondientes a distintos entornos
### (por ejemplo: config.prod, config.dev, config.qa).Para evitar modificar el código fuente de las aplicaciones, los sistemas de despliegue emplean un enlace simbólico maestro
### (como config.active o current_env) que apunta directamente al entorno deseado en cada momento.
### Este script es capaz de conmutar de forma segura la configuración activa mediante el uso de argumentos en linea de comandos.
### Uso: ./gestor_entornos.sh -s <directorio_fuente> -t <enlace simbolico objetivo> -e <entorno_objetivo> -h [help]

function help {
	echo "Se debe de ejecutar asi: ./gestor_entornos.sh -s <directorio_fuente> -t <enlace simbolico objetivo> -e <entorno_objetvio> -h [help]"
	echo "DESCRIPCION: Administra la conmutacion segura de un symlink maestro hacia distintos entornos almacenados dentro de un"
	echo "directorio fuente. Valida los parámetros recibidos, comprueba la existencia del entorno seleccionado, crea"
	echo "o actualiza el enlace simbolico segun corresponda sin sobrescribir archivos o carpetas reales, y registra el resultado"
	echo "en un archivo de reporte."
	echo "   -s: Directorio fuente"
	echo "   -t: Enlace simbolico objetivo"
	echo "   -e: Entorno objetivo"
	echo "   -h: Imprime esta guia "
}

DIRECTORIO="$(pwd)"
ENLACE_OBJETIVO=""
RUTA=""
ENTORNO=""

while getopts :s:t:e:h opt; do
	case "$opt" in
		s)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script." >&2
			exit 1
		  fi
		  ;;
		t)
		  ENLACE_OBJETIVO="$OPTARG"
		  ;;
		e)
		  RUTA="$OPTARG"
		  ;;
		h)
		  help
		  exit 0
		  ;;
		*)
		  echo "Opcion ingresada no valida" >&2
		  help
		  exit 1
		  ;;
	esac
done


if [[ -z "$ENLACE_OBJETIVO" || -z "$RUTA" ]]; then
	echo "Valores insuficientes para el arranque del script" >&2
	exit 1
fi

ENTORNO="${DIRECTORIO}/${RUTA}"
if [[ ! -e "$ENTORNO" ]]; then
	echo "El entorno no existe. Saliendo del script" >&2
	exit 1
fi

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="reporte_gestor_entorno.log"
>"$REPORTE"
exec 3>>"$REPORTE"

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Se activo la salida de emergencia" >&2
	exit 1
}

trap salida SIGTERM SIGINT

echo "=========================================== GESTOR DE ENTORNOS =====================================" >&3
echo "SCRIPT: gestor_entornos.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "FECHA: $FECHA" >&3
echo "ENTORNO: $ENTORNO" >&3
echo "ENLACE SIMBOLICO: $ENLACE_OBJETIVO" >&3
echo "====================================================================================================" >&3

if [[ -L "$ENLACE_OBJETIVO" ]]; then
	echo "La ruta $ENLACE_OBJETIVO es un enlace simbolico" >&3
	ruta_enlace="$(readlink -f "$ENLACE_OBJETIVO")"
	if [[ "$ruta_enlace" == "$ENTORNO" ]]; then
		echo "Ademas, ya apunta al entorno: $ENTORNO" >&3
	else
		echo "No apunta, al entorno. Vamos a hacer que apunte" >&3
		if ln -sf "$ENTORNO" "$ENLACE_OBJETIVO" 2>/dev/null; then
			echo "[OK] Ahora nuestro enlace ya apunta al entorno" >&3
		else
			echo "[ERROR] No se pudo redireccionar nuestro enlace, su ruta sigue siendo $ruta_enlace" >&3
		fi
	fi
elif [[ -f "$ENLACE_OBJETIVO" || -d "$ENLACE_OBJETIVO" ]]; then
	echo "El objetivo $ENLACE_OBJETIVO no es un enlace simbolico. No hacemos ningun cambio" >&3
elif [[ ! -e "$ENLACE_OBJETIVO" ]]; then
	echo "El objetivo $ENLACE_OBJETIVO no existe. Procedemos a crearlo." >&3
	if ln -s "$ENTORNO" "$ENLACE_OBJETIVO" 2>/dev/null; then
		echo "[OK] El enlace fue creado y apunta al entorno" >&3
	else
		echo "[ERROR] El enlace no pudo ser creado correctamente" >&3
	fi
fi

exec 3>&-
echo "El script finalizo con exito. Ver el reporte en $REPORTE"
