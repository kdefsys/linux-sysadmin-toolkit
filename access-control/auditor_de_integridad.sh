#!/bin/bash
### Nombre: auditor_de_integridad.sh
### Autor: kdefsys
### Descripcion: En la seguridad de sistemas Linux, los archivos que poseen permisos especiales (como SUID, SGID o el Sticky Bit) representan un vector de
### riesgo muy elevado. Si un atacante o un usuario malintencionado logra comprometer el sistema, una de las técnicas más comunes de persistencia o escalada de
### privilegios consiste en:
### 1. Otorgar permisos SUID/SGID a un binario o script ordinario para ejecutar órdenes como root.
### 2. Modificar los permisos de un archivo ejecutable existente que ya poseía permisos especiales.
### Para prevenir y detectar estas intrusiones, los administradores de sistemas suelen generar líneas base (baselines) de archivos confiables.
### Al comparar el estado actual del sistema de archivos contra esta base de datos preexistente, es posible identificar inmediatamente cualquier anomalía, alteración o
### aparición de binarios sospechosos.
### Uso: sudo ./auditor_de_integridad.sh -g -d <directorio_examinar> [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse con privilegios sudo" >&2
	exit 1
fi

function help {
	echo "El script debe de ejectuarse de esta forma: sudo ./auditor_de_integridad.sh -g -d <directorio_examinar> [-h]"
	echo "DESCRIPCION: Permite generar o actualizar una linea base de archivos con permisos especiales y verificar un directorio"
	echo "objetivo contra dicha linea base para detectar alteraciones o apariciones no registradas, guardando el resultado en un"
	echo "registro con marca de tiempo"
	echo "   -d : Directorio a eximnar."
	echo "   -g : Bandera que hace el escaneo y genera una base de datos en permitidos.db"
	echo "   -h : Imprime esta guia"
}

DIRECTORIO="$(pwd)"
ESCANEO="NO"
HAY_DIR="NO"

while getopts :gd:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "Directorio ingresado no valido. Saliendo del script" >&2
			exit 1
		  fi
		  HAY_DIR="SI"
		  ;;
		g)
		  ESCANEO="SI"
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

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

function escaneo {
	local directorio="$1"
	find "$directorio" -xdev -type f -perm /7000 -exec stat -c '%a|%n' {} \; 2>/dev/null
}

DIRECTORIO="$(realpath "$DIRECTORIO")"
FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="integridad_permisos_${FECHA}.log"
BASE_DATOS="permitidos.db"
>"$REPORTE"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT SIGHUP

echo "=============================================== AUITOR DE INTEGRIDAD ===========================================" >&3
echo "SCRIPT: auditor_de_integridad.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "DIRECTORIO OBJETIVO: $DIRECTORIO" >&3
echo "ESCANEO: $ESCANEO" >&3
echo "FECHA: $FECHA" >&3
echo "================================================================================================================" >&3

### =========================================================================================
### 			GENERACION Y ACTUALIZACION DE LA LINEA BASE
### =========================================================================================

if [[ "$ESCANEO" == "SI" ]]; then
	if [[ -f "$BASE_DATOS" ]]; then
		echo "El archivo permitidos.db existe"
		read -n1 -p "Desea reemplazarlo? (y|n): " op
		echo ""
		case "$op" in
			y|Y)
			  echo "Procedemos a reemplazarlo"
			  if escaneo "/" > "$BASE_DATOS"; then
				echo "[OK] El archivo permitidos.db fue reemplazado correctamente"
			  else
				echo "[ERROR] El archivo permitidos.db no fue reemplazado correctamente" >&2
			  fi
			  ;;
			*)
			  ;;
		esac
	else
		echo "El archivo permitidos.db no existe. Procedemos a crearlo"
		if escaneo "/" > "$BASE_DATOS"; then
			echo "[OK] El archivo permitidos.db fue creado exitosamente"
		else
			echo "[ERROR] El archivo permitidos.db no fue creado exitosamente" >&2
		fi
	fi
	echo "Termino la opcion de generacion/actualizacion correctamente"
fi

### =========================================================================================
### 			VERIFICACION DE INTEGRIDAD Y REPORTE
### =========================================================================================

if [[ "$HAY_DIR" == "SI" ]]; then
	echo "VERIFICACION DE INTEGRIDAD EN EL DIRECTORIO COMPARADO CON LA BASE DE DATOS" >&3
	echo "==========================================================================" >&3

	if [[ ! -f "$BASE_DATOS" ]]; then
		echo "No se puede realizar esta accion porque no existe una base de datos" >&2
		echo "Para crearla, active la bandera -g" >&2
		exec 3>&-
		trap -- SIGTERM SIGINT SIGHUP
		exit 1
	fi
	mapfile -t files_directorio < <(escaneo "$DIRECTORIO")
	for linea in "${files_directorio[@]}"; do
		ruta="${linea##*|}"
		permisos="${linea%%|*}"
		LINEA="$(grep -Fm1 "|${ruta}" "${BASE_DATOS}")"
		if [[ -n "$LINEA" ]]; then
			permisos_antes="${LINEA%%|*}"
			if [[ "$permisos_antes" == "$permisos" ]]; then
				echo "[OK] El archivo $ruta si esta en la base de datos permitidos.db y tiene los mismos permisos" >&3
			else
				echo "[ALERTA] El archivo $ruta si esta en la base de datos permitidos.db pero cambio en permisos" >&3
			fi
		else
			echo "[ALERTA] El archivo $ruta no se encuentra en la base de datos permitidos.db" >&3
		fi
	done
fi

exec 3>&-
echo "Escript finalizado con exito. Ver el reporte en $REPORTE"
trap -- SIGTERM SIGINT SIGHUP
