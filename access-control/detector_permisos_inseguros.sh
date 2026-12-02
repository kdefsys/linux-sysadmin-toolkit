#!/bin/bash
### Nombre: detector_permisos_inseguros.sh
### Autor: kdefsys
### Descripcion: En sistemas Linux multiusuario, existen dos riesgos comunes vinculados a la gestión de permisos:
### 1. Archivos World-Writable: Archivos regulares donde la categoría "otros" (others) tiene permisos de lectura y escritura. Cualquier usuario del sistema puede modificar
### su contenido, lo que representa un riesgo alto de manipulación o inyección de código.
### 2. Falta de Sticky Bit en Directorios Temporales: Directorios compartidos (como /tmp o /var/tmp) deben tener activo el Sticky Bit (+t). Sin este bit especial, cualquier
### usuario podría borrar o renombrar archivos creados por otros usuarios dentro de esas carpetas.
### Para automatizar la auditoría y solución de estos problemas, se requiere una herramienta modular basada en banderas (opciones de línea de comandos).
### Uso: sudo ./detector_permisos_inseguros.sh -d <directorio> -c -f <directorio> [-h]

if [[ "${EUID}" -ne 0 ]]; then
	echo "No hay privilegio de superusuario" >&2
	exit 1
fi

function help {
	echo "El script debe ejecutarse asi: sudo ./detector_permisos_inseguros.sh -d <directorio> -c -f <directorio> [-h]"
	echo "Si o si como superusuario"
	echo "DESCRIPCION: Detecta archivos regulares con permisos de lectura y escritura para otros usuarios, audita la proteccion"
	echo "contra borrado compartido en directorios criticos predefinidos y ofrece correcion interactiva en un directorio indicado"
	echo "registrando los resultados en un archivo de log con marca de tiempo"
	echo -e "\n"
	echo " -d : Directorio a examinar. Si no se introduce la bandera, se asumira que es el directorio actual"
	echo " -c : Ejecuta la auditoria de directorios criticos predefinidos /tmp/ , /var/tmp"
	echo " -f : Ejecuta la correcion interactiva sobre el directorio especificado"
	echo " -h : Imprime esta guia"
}

DIRECTORIO="$(pwd)"
AUDITORIA_DIRECTORIOS="NO"
DIRECTORIO_CORR=""

while getopts :d:cf:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
		 	exit 1
		  fi
		  ;;
		c)
		  AUDITORIA_DIRECTORIOS="SI"
		  ;;
		f)
		  DIRECTORIO_CORR="$OPTARG"
		  if [[ ! -d "$DIRECTORIO_CORR" ]]; then
			echo "El directorio ingresado para ser corregido de manera interactiva no existe. Saliendo del script" >&2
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

DIRECTORIO="$(realpath "$DIRECTORIO")"
if [[ -n "$DIRECTORIO_CORR" ]]; then
	DIRECTORIO_CORR="$(realpath "$DIRECTORIO_CORR")"
fi

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	exit 1
}

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="detector_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT SIGHUP
DIRECTORIOS_ESPECIALES=("/tmp/" "/var/tmp/")

echo "================================== DETECTOR DE PERMISOS INSEGUROS ====================================" >&3
echo "SCRIPT: detector_permisos_inseguros.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "DIRECTORIO OBJETIVO: $DIRECTORIO" >&3
echo "DIRECTORIO DE CORRECCION: $DIRECTORIO_CORR" >&3
echo "AUDITORIA DE DIRECTORIOS: $AUDITORIA_DIRECTORIOS" >&3
echo "DIRECTORIOS ESPECIALES PARA LA AUDITORIA DE DIRECTORIOS: ${DIRECTORIOS_ESPECIALES[*]}" >&3

### ======================================================================
### 		LOCALIZACION DE ARCHIVOS CON PERMISOS INSEGUROS
### ======================================================================

function busqueda_archivos_inseguros {
	echo "=================================================================================" >&3
	echo "Los archivos con permiso de lectura y escritura en el campo OTROS son: " >&3
	echo "=================================================================================" >&3
	local ruta_directorio="$1"
	mapfile -t files < <(find "${ruta_directorio}" -type f -perm -o=rw -exec stat -c '%a|%U|%G|%n' {} \; 2>/dev/null)
	CANTIDAD="${#files[@]}"
	if (( CANTIDAD == 0 )); then
		echo "No hay" >&3
	else
		echo -e "PERMISOS\t\tUSUARIO\t\tGRUPO\t\tRUTA" >&3
		printf "%s\n" "${files[@]}" | gawk -F "|" 'BEGIN{OFS="\t"}{print $1, $2, $3, $4}' >&3
	fi
}

### =======================================================================
### 		EVALUACION DE LOS DIRECTORIOS COMPARTIDOS
### =======================================================================

function auditoria_de_directorios_criticos {
	echo "==================================================================================" >&3
	echo "REPORTE DE STICKY BIT DE DIRECTORIOS ESPECIALES" >&3
	echo "==================================================================================" >&3
	for directorio in "${DIRECTORIOS_ESPECIALES[@]}"; do
		if [[ -d "$directorio" && -k "$directorio" ]]; then
			echo "[OK] EL directorio $directorio si tiene activado el sticky bit para evitar el borrado de contenido ajeno" >&3
		elif [[ ! -d "$directorio" ]]; then
			echo "[ERROR] El directorio especial $directorio implementado no existe" >&3
		elif [[ ! -k "$directorio" ]]; then
			echo "[CRITICO] El directorio especificado $directorio no tiene el sticky bit activado" >&3
		fi
	done
}

### =================================================================
### 		CORRECION INTERACTIVA DEL DIRECTORIO
### =================================================================

function correccion_interactiva {
	echo "==================================================================================" >&3
	echo "CORRECCION INTERACTIVA" >&3
	echo "==================================================================================" >&3
	local ruta_directorio="$1"
	if [[ -k "$ruta_directorio" ]]; then
		echo "[OK] El directorio $ruta_directorio ya contiene el sticky bit activado" >&3
	else
		echo "[ALERT] El directorio $ruta_directorio no tiene el sticky bit activado" >&3
		read -n1 -p "Desea activarlo? (y|n): " op
		echo ""
		case "$op" in
			y|Y)
			  if chmod +t "$ruta_directorio" 2>/dev/null; then
				echo "[OK] La activacion fue concluida con exito." >&3
			  else
				echo "[CRITICO] La activacion no se dio con exito." >&3
			  fi
			  ;;
			*)
			  echo "Operacion de activacion del sticky bit no realizada" >&3
			  ;;
		esac
	fi
}

busqueda_archivos_inseguros "$DIRECTORIO"

if [[ "$AUDITORIA_DIRECTORIOS" == "SI" ]]; then
	auditoria_de_directorios_criticos
fi

if [[ -n "$DIRECTORIO_CORR" ]]; then
	correccion_interactiva "$DIRECTORIO_CORR"
fi

exec 3>&-
echo "Script finalizado con exito. Ver el reporte en $REPORTE"
trap -- SIGTERM SIGINT SIGHUP
