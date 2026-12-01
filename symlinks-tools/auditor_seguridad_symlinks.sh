#!/bin/bash
### Nombre: auditor_seguridad_symlinks.sh
### Autor: kdefsys
### Descripcion: En entornos multiusuario o servidores expuestos, los enlaces simbólicos y duros pueden ser aprovechados por atacantes para realizar ataques de tipo Symlink Race
### Condition (Symlink Poisoning) o evasión de restricciones. Este script actúa como una herramienta de auditoría de seguridad y hardening del sistema de archivos.
### Uso: ./auditor_seguridad_symlinks.sh -d <directorio_objetivo> -r <ruta_archivo> [-q] [-h]

function help {
	echo "El script debe de ejecutarse asi: ./auditor_seguridad_symlinks.sh -d <directorio_objetivo> -r <ruta_archivo> [--quarantine] [-h]"
	echo "DESCRIPCION: Audita un directorio objetivo para detectar riesgos de seguridad asociados a enlaces simbolicos y enlaces duros"
	echo "(como enlaces simbolicos que apuntan a rutas sensibles del sistema, enlaces duros multiples sobre ejecutables privilegiados"
	echo "en ubicaciones no autorizadas y enlaces simbolicos que cruzan hacia distintos dispositivos o puntos de montaje). El script"
	echo "registra todos los hallazgos y acciones en un archivo de reporte con marca de tiempo, permitiendo eliminar de forma"
	echo "automatica los enlaces simbolicos de riesgo alto cuando se active el modo de cuarentena."
	echo -e "\n"
	echo "	 -d : Directorio objetivo a inspeccionar"
	echo "	 -r : Ruta del archivo que contiene los enlaces simbolicos"
	echo "   --quarantine : Modo estricto que elimina automaticamente symlinks de Riesgo Alto (apuntando a /etc o /root)"
	echo "	 -h : Imprime esta guia"
}

DIRECTORIO="$(pwd)"
RUTA_ENLACES="$(pwd)"
CUARENTENA="NO"

while getopts :d:r:qh opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		r)
		  RUTA_ENLACES="$OPTARG"
		  if [[ ! -d "$RUTA_ENLACES" ]]; then
			echo "El directorio que deberia de contener los enlaces no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		q)
		  CUARENTENA="SI"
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
	exit 1
}

trap salida SIGTERM SIGINT

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="reporte_seguridad_symlinks_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"

echo "================================================ AUDITOR SEGURIDAD SYMLINKS ============================================" >&3
echo "SCRIPT: auditor_seguridad_symlinks.sh" >&3
echo "HOSTNAME : $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "DIRECTORIO OBJETIVO: $DIRECTORIO" >&3
echo "RUTA DE ENLACES: $RUTA_ENLACES" >&3
echo "FECHA: $FECHA" >&3
echo "MODO CUARENTENA: $CUARENTENA" >&3
echo "========================================================================================================================" >&3

### RASTREO DE ENLACES SIMBOLICOS PELIGROSOS

echo "======================== RASTREO DE ENLACES SIMBOLICOS PELIGROSOS ===========================" >&3

mapfile -t enlaces_simbolicos < <(find "$DIRECTORIO" -type l 2>/dev/null)
CANTIDAD="${#enlaces_simbolicos[@]}"
if (( CANTIDAD == 0 )); then
	echo "No hay enlaces simbolicos en el directorio objetivo $DIRECTORIO" >&3
else
	RUTAS_SENSIBLES=("/etc/passwd" "/etc/shadow" "/etc/sudoers" "/root/.ssh" "/proc/" "/sys/")
	for enlace in "${enlaces_simbolicos[@]}"; do
		error=0
		ruta_enlace="$(readlink -f "$enlace")"
		echo "-----------------------------------------------------------------------------------------------" >&3
		for ruta in "${RUTAS_SENSIBLES[@]}"; do
			if [[ "$ruta_enlace" =~ ^"${ruta}".*$ ]]; then
				echo "ENLACE: $enlace  USUARIO: $(stat -c '%U' "${enlace}")  DESTINO: ${ruta_enlace}  ESTADO: PELIGRO" >&3
				if [[ "$CUARENTENA" == "SI" ]]; then
					if rm -vf "$enlace" 2>/dev/null; then
						echo "El enlace se elimino correctamente por apuntar a una ruta critica" >&3
					else
						echo "El enlace no se pudo eliminar correctamente" >&3
					fi
				fi
				error=$(( error + 1 ))
				break
			fi
		done
		if (( error == 0 )); then
			echo "ENLACE: $enlace  USUARIO: $(stat -c '%U' "${enlace}")  DESTINO: ${ruta_enlace}  ESTADO: OKEY" >&3
		fi
		echo "-----------------------------------------------------------------------------------------------" >&3
	done
fi

### AUDITORIA DE ENLACES DUROS SOBRE EJECUTABLES PRIVILEGIADOS

echo "================ AUDITORIA DE ENLACES DUROS SOBRE EJECUTABLES PRIVILEGIADOS ====================" >&3
mapfile -t files_privilegiados < <(find "$DIRECTORIO" -type f \( -perm -4000 -o -perm -2000 \) -exec test -x {} \; -print 2>/dev/null)
CANTIDAD2="${#files_privilegiados[@]}"
if (( CANTIDAD2 == 0 )); then
	echo "No hay archivos privilegiados en este directorio objetivo $DIRECTORIO" >&3
else
	declare -A registro_inodos
	for file in "${files_privilegiados[@]}"; do
		enlaces_duros="$(stat -c '%h' "${file}")"
		inodo="$(stat -c '%i' "${file}")"
		if [[ "${registro_inodos["$inodo"]}" != "HAY" ]]; then
			registro_inodos["$inodo"]="HAY"
		else
			continue
		fi
		echo "----------------------------------------------------------------------------" >&3
		if (( enlaces_duros > 1 )); then
			echo "[ALERTA] ARCHIVO: $file  ENLACES_DUROS: $enlaces_duros" >&3
			echo "ENLACES DUROS: " >&3
			mapfile -t referencias < <(find "$DIRECTORIO" -samefile "${file}" 2>/dev/null)
			for ref in "${referencias[@]}"; do
				if [[ "$ref" != "$file" ]]; then
					echo "-> Enlace duro detectado en: $ref" >&3
					if [[ "$ref" =~ ^(/tmp/|/var/tmp/|/home/|tmp/|var/tmp/|home/) ]]; then
						echo "[ALERT]Se encontro un hard link a un binario SUID en una ruta no autorizada: $ref" >&3
					else
						echo "[OK]" >&3
					fi
				fi
			done
		fi
		echo "----------------------------------------------------------------------------" >&3
	done
fi

### IDENTIFICACION DE ENLACES SIMBOLICOS ENTRE DISTINTOS DISPOSITIVOS

echo "=========================== IDENTIFICACION DE ENLACES SIMBOLICOS ENTRE DISTITNOS DISPOSITIVOS =========================" >&3

mapfile -t enlaces_simbolicos < <(find "$DIRECTORIO" -type l 2>/dev/null)
CANTIDAD="${#enlaces_simbolicos[@]}"
if (( CANTIDAD == 0 )); then
	echo "No hay enlaces simbolicos en ese directorio objetivo $DIRECTORIO" >&3
else
	for enlace in "${enlaces_simbolicos[@]}"; do
		dev_enlace="$(stat -c '%d' "${enlace}")"
		destino="$(readlink -f "${enlace}")"
		echo "---------------------------------------------------------------------------------------------" >&3
		if [[ ! -e "$destino" || -z "$destino" ]]; then
			echo "El destino no existe. El enlace $enlace es un enlace roto" >&3
		else
			dev_destino="$(stat -c '%d' "${destino}")"
			if [[ -n "$dev_enlace" && -n "$dev_destino" && "$dev_destino" != "$dev_enlace" ]]; then
				echo "[ALERT] El enlace y el destino difieraen en el punto de montaje" >&3
				echo "ENLACE: $enlace   DISPOSITIVO: $dev_enlace" >&3
				echo "DESTINO: $destino   DISPOSITIVO: $dev_destino" >&3
			fi
		fi
		echo "---------------------------------------------------------------------------------------------" >&3
	done
fi

exec 3>&-
echo "El script finalizo con exito. Ver el reporte en $REPORTE"
