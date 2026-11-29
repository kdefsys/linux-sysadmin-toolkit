#!/bin/bash
### Nombre: verificar_y_reconstruir_symlinks.sh
### Autor: kdefsys
### Descripción: En un entorno de producción, múltiples despliegues de software dependen de enlaces simbólicos estandarizados para apuntar a las versiones activas
### (por ejemplo, /opt/app/current apunte a la versión de producción /opt/app/release/v3.2). Tras un proceso de actualización o rollback defectuoso, varios enlaces quedaron
### apuntando a versiones obsoletas o rutas incorrectas.
### El script toma un archivo de configuracion estructurado en formato par clave:valor (del tipo enlace_a_verificar:nuevo_destino_esperado) y fuerce la reorientación de cada enlace
### únicamente cuando este apunte a una ruta distinta a la deseada
### Uso: ./verificar_y_reconstruir_symlinks.sh -f <archivo> -h [help]

function help {
	echo "Debe ejecutar el script asi: $0 -f <ruta_archivo> [-h]"
	echo "DESCRIPCION: Lee un archivo de configuracion con pares enlace:destino_esperado y verifica el estado de cada enlace"
	echo "indicado. Cuando un enlace exista pero apunte a un destino distinto al esperado (por ejemplo, tras una actualizacion"
	echo "o rollback fallido), el script reorientarlo hacia la ruta deseada, dejando constancia de lo ocurrido en un archivo de"
	echo "registro y mostrando el resultado final"
	echo -e "\n"
	echo "     -f <archivo>: Ruta del archivo de configuracion objtivo"
	echo "     -h: Imprime esta guia"
}

FILE=""

while getopts :f:h opt; do
	case "$opt" in
		f)
		  FILE="$OPTARG"
		  if [[ ! -f "$FILE" ]]; then
			echo "El archivo ingresado no existe. Saliendo del script" >&2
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

if [[ -z "$FILE" ]]; then
	echo "No se especifico ningun archivo de configuracion. Saliendo del script" >&2
	exit 1
fi

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
DIRECTORIO="$(dirname "$FILE")"
REPORTE="${DIRECTORIO}/cambios_enlace.log"
>"$REPORTE"
exec 3>>"$REPORTE"

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Se activo la salida forzada" >&2
	exit 1
}

trap salida SIGTERM SIGINT

echo "============================================= VERIFICACION Y RECONSTRUCCION DE SYMLINKS ===================================" >&3
echo "SCRIPT: verificar_y_reconstruir_symlinks.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "FECHA: $FECHA" >&3
echo "RUTA DE ARCHIVO DE CONFIGURACION: $FILE" >&3
echo "===========================================================================================================================" >&3

while IFS=":" read -r enlace ruta || [[ -n "$enlace" ]]; do
	enlace="${enlace#"${enlace%%[![:space:]]*}"}"
	enlace="${enlace%"${enlace##*[![:space:]]}"}"

	ruta="${ruta#"${ruta%%[![:space:]]*}"}"
	ruta="${ruta%"${ruta##*[![:space:]]}"}"

	if [ -z "$enlace" ] || [ -z "$ruta" ]; then continue; fi

	echo "----------------------------------------------------------------------------" | tee -a "$REPORTE"
	echo "ANALISIS ENLACE: $enlace" | tee -a "$REPORTE"
	echo -e "\n" | tee -a "$REPORTE"

	if [[ ! -L "$enlace" ]]; then
		echo "La ruta no es un enlace. Pasamos al otro registro." | tee -a "$REPORTE"
		echo "------------------------------------------------------------------" | tee -a "$REPORTE"
		continue
	fi

	ruta_actual="$(readlink -f "$enlace")"

	if [[ "$ruta_actual" == "$ruta" ]]; then
		echo "La ruta actual coincide con la ruta esperada. No es necesario redireccionar" | tee -a "$REPORTE"
	else
		echo "La ruta actual no coincide con la ruta esperada. Vamos a redireccionar" | tee -a "$REPORTE"
		if ln -sf "$ruta" "$enlace" 2>/dev/null; then
			echo "La redireccion funciono, ahora $enlace apunta a $(readlink -f "$enlace")" | tee -a "$REPORTE"
		else
			echo "La redireccion no funciono" | tee -a "$REPORTE"
		fi
	fi
	echo "-------------------------------------------------------------------------------------" | tee -a "$REPORTE"
done < <(cat "$FILE")

exec 3>&-
echo "El script finalizo correctamente. Puede ver el reporte en $REPORTE"
