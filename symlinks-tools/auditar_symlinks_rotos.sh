#!/bin/bash
### Nombre: auditar_symlinks_rotos.sh
### Autor: kdefsys
### Descripción: Los enlaces simbólicos pueden quedar "huérfanos" o "rotos" cuando el archivo o directorio de destino es movido o eliminado
### Este script escanea rutas, identifica estos enlaces dañados, genera un informe de registro (log) y permite limpiarlos de forma segura
### Uso: ./auditar_symlinks_rotos.sh -d <directorio_a_examinar>  -f <ruta_destino_log> -h [help]

##=================================================================
##		FUNCIÓN HELP
##=================================================================

function help {
	echo " Este script se debe de ejecutar asi: $0 -d <directorio_objetivo> -f <ruta_destino_log> [-h]"
	echo "DESCRIPCION: Audita un directorio para detectar enlaces simbolicos rotos (aquellos cuyo objetivo ya no existe o fue movido)"
	echo "registra los hallazgos y las acciones realizadas en un archivo de registro (.log) con marca de tiempo, y ofrece la opcion"
	echo "de eliminarlos de forma interactiva"
	echo -e "\n"
	echo "  -d : directorio base a examinar"
	echo "  -f : ruta de destino del archivo .log"
	echo "  -h : esta ayuda"
}

DIRECTORIO="$(pwd)"
RUTA="$(pwd)"

while getopts :d:f:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		f)
		  RUTA="$OPTARG"
		  if [[ ! -d "$RUTA" ]]; then
			echo "La ruta ingresada para los logs no existe. Saliendo del script" >&2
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

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="${RUTA}/enlaces_rotos_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"

echo "================================ AUDITORIA DE ENLACES ROTOS =============================" >&3
echo "SCRIPT: auditar_symlinks_rotos.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "DIRECTORIO OBJETIVO: $DIRECTORIO" >&3
echo "FECHA: $FECHA" >&3
echo "=========================================================================================" >&3

mapfile -t enlaces_rotos < <(find "$DIRECTORIO" -type l ! -exec test -e {} \; -print)
CANTIDAD="${#enlaces_rotos[@]}"

if (( CANTIDAD == 0 )); then
	echo "No se encontraron enlaces rotos" >&3
	exec 3>&-
	exit 0
else
	echo "Si se encontraron enlaces rotos en ese directorio" >&3

	for enlace in "${enlaces_rotos[@]}"; do
		echo "ENLACE: $enlace | RUTA: $(readlink -f "$enlace")" >&3
	done

	echo "Enlaces rotos encontrados: "
	printf "%s\n" "${enlaces_rotos[@]}"

	read -n1 -p "Desea eliminarlos a todos? (Y|n): " op
	echo ""
	echo "=======================================================================================" >&3

	case "$op" in
		y|Y)
		  if printf "%s\n" "${enlaces_rotos[@]}" | tr "\n" "\0" | xargs -0 rm -vf 2>/dev/null; then
			echo "Se eliminaron correctamente los enlaces simbolicos rotos"
			echo "Los enlaces simbolicos rotos encontrados fueron eliminados" >&3
		  else
			echo "No se pudieron eliminar correctamente los enlaces rotos" | tee -a "$REPORTE"
			exec 3>&-
			exit 1
		  fi
		  ;;
		*)
		  echo "No se eliminaron los enlaces rotos" | tee -a "$REPORTE"
		  ;;
	esac
fi

exec 3>&-
echo "El script finalizo con exito. Puede ver el reporte en $REPORTE"
