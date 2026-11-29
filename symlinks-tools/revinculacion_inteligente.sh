#!/bin/bash
### Nombre: revinculacion_inteligente.sh
### Autor: kdefsys
### Descripcion: La reestructuración de directorios o migración de archivos suele romper enlaces simbolicos existentes.
### En lugar de limitarse a borrar los enlaces dañados, este script es una herramienta de "autorrecuperacion" que intente
### localizar archivos huerfanos con el mismo nombre dentro del sistema para reparar la vinculacion automaticamente, tambien
### ofrece la opcion de borrarlos o simplemente ignorarlos.
### Uso: ./revinculacion_inteligente.sh -d <directorio_objetivo> -f <ruta_destino> -h [help]

function help {
	echo "El script debe ejecutarse asi: $0 -d <directorio_objetivo> -f <ruta_destino> -h"
	echo "DESCRIPCION: Actua como una herramienta interactiva de auditoria y autorrecuperacion para enlaces simbolicos rotos dentro"
	echo "de un directorio objetivo. Cuando un enlace simbolico apunte a un destino inexistente por traslados o reorganizaciones, el"
	echo "script debe permitir al usuario intentar localizar automaticamente un archivo con el mismo nombre en el sistema para"
	echo "reorientar el enlace, eliminarlo o dejarlo intacto, registrando las acciones y hallazgos en un archivo de log con marca"
	echo "de tiempo"
	echo "   -d: El directorio objetivo donde vamos a buscar los enlaces simbólicos rotos"
	echo "   -f: La ruta destino donde vamos a guardar nuestro log de auditoria"
	echo "   -h: Imprime esta ayuda"
}

DIRECTORIO="$(pwd)"
RUTA="$(pwd)"

while getopts :d:f:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		f)
		  RUTA="$OPTARG"
		  if [[ ! -d "$RUTA" ]]; then
			echo "La ruta ingresada no existe. Saliendo del script" >&2
			exit 1
		  fi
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

mapfile -t enlaces_rotos < <(find "$DIRECTORIO" -type l ! -exec test -e {} \; -print)
CANTIDAD="${#enlaces_rotos[@]}"
if (( CANTIDAD == 0 )); then
	echo "No hay enlaces rotos en el directorio"
	exit 0
fi

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="${RUTA}/auditoria_enlaces_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"

function salida {
	exec 3>&-
	echo "Salida brusca, se cerro el descriptor" >&2
	exit 1
}

trap salida SIGTERM SIGINT

echo "============================================ REVINCULACION INTELIGENTE ===================================" >&3
echo "SCRIPT: revinculacion_inteligente.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "DIRECTORIO OBJETIVO: $DIRECTORIO" >&3
echo "FECHA: $FECHA" >&3
echo "==========================================================================================================" >&3
echo "Los enlaces rotos encontrados son: " | tee -a "$REPORTE"
printf "%s\n" "${enlaces_rotos[@]}" | tee -a "$REPORTE"
echo "==========================================================================================================" >&3
echo "OPERACIONES DE REPARACION, ELIMINACION O IGNORAR" >&3
echo "==========================================================================================================" >&3

for enlace in "${enlaces_rotos[@]}"; do
	ruta_enlace="$(readlink -f "$enlace")"
	echo "Tenemos el enlace roto: $enlace con ruta destino: $ruta_enlace"
	read -n1 -p "Desea Repararlo(R), Eliminarlo(E) o Ignorarlo(I): " op
	echo ""
	case "$op" in
		r|R)
		  File_base="$(basename "$ruta_enlace")"
		  File_nuevo="$(find "/" -xdev -type f -regextype posix-extended -regex ".*/"$File_base"$" 2>/dev/null | head -n 1)"
		  if [[ -z "${File_nuevo}" ]]; then
		  	echo "No es posible redireccionar $enlace porque no existe un archivo con ese nombre destino" | tee -a "$REPORTE"
		  else
			if ln -sf "${File_nuevo}" "$enlace" 2>/dev/null; then
				echo "El enlace: $enlace se redirecciono correctamente, ahora apunta a: ${File_nuevo}" | tee -a "$REPORTE"
			else
				echo "El enlace: $enlace no se pudo redireccionar correctamente" | tee -a "$REPORTE"
			fi
		  fi
		  ;;
		e|E)
		  if rm -vf "$enlace" 2>/dev/null; then
			echo "El enlace: $enlace fue eliminado correctamente" | tee -a "$REPORTE"
		  else
			echo "El enlace: $enlace no fue eliminado" | tee -a "$REPORTE"
		  fi
		  ;;
		i|I)
		  echo "No se hizo nada, el enlace $enlace sigue existiendo tal y como estaba" | tee -a "$REPORTE"
		  ;;
		*)
		  echo "Opcion no valida"
		  ;;
	esac
done

echo "==========================================================================================================" >&3

exec 3>&-
echo "El script finalizo con exito. Ver el reporte en: $REPORTE"
