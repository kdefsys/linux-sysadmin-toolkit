#!/bin/bash
### Nombre: auditoria_permisos_peligrosos.sh
### Autor: kdefsys
### Descripcion: En sistemas Linux, los archivos que tienen activos los bits SETUID o SETGID permiten a cualquier usuario ejecutarlos con los privilegios del dueño del archivo o del
### grupo, respectivamente. Si un atacante o usuario malintencionado coloca un archivo ejecutable con estos permisos en una ruta inusual (como carpetas temporales o de usuarios),
### podría aprovecharlo para escalar privilegios a root.
### Este script inspecciona una ruta del sistema y clasifica que binarios con permisos especiales estan en ubicaciones estandar (seguras) y cuales representan un riesgo potencial.
### Uso: sudo ./auditoria_permisos_peligrosos.sh -d <directorio> [-h]

function help {
	echo "El script debe de ejecutarse asi: sudo ./auditoria_permisos_peligrosos.sh -d <directorio> [-h]"
	echo "Es obligatorio que se ejecute con privilegio sudo"
	echo "DESCRIPCION: Inspecciona un directorio objetivo especificado para detectar archivos regulares con los bits SUID o SGID"
	echo "activos, y clasifica cada hallazgo segun si reside en rutas estandares del sistema o en ubicaciones fuera de ellas"
	echo "y genera un archivo de registro con el resumen de resultados."
	echo -e "\n"
	echo "   -d : Directorio objetivo. Si no se introduce la bandera, se asume el directorio actual."
	echo "   -h : Imprime esta guia"
	echo -e "\n"
}

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	exit 1
}

if [[ "$EUID" -ne 0 ]]; then
	echo "El script si o si debe de ejecutarse con permisos de superusuario" >&2
	exit 1
fi

DIRECTORIO="$(pwd)"

while getopts :d:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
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
FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="auditoria_setuid_setgid_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT

echo "==================================== AUDITORIA DE PERMISOS PELIGROSOS =================================" >&3
echo "SCRIPT: auditoria_permisos_peligrosos.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "FECHA: $FECHA" >&3
echo "DIRECTORIO OBJETIVO: $DIRECTORIO" >&3
echo "=======================================================================================================" >&3

mapfile -t files < <(find "$DIRECTORIO" -type f \( -perm -4000 -o -perm -2000 \) -exec stat -c '%a|%U|%G|%n' {} \; 2>/dev/null)
CANTIDAD="${#files[@]}"
archivos_criticos=0

if [[ "$CANTIDAD" -eq 0 || -z "${files[@]}" ]]; then
	echo "No hay archivos con permisos peligrosos en este directorio" >&3
else
	echo "Si se encontraron archivos con permisos peligrosos en este directorio. Estos son: " >&3
	printf "%s\n" "${files[@]}" >&3
	echo "===========================================================================================" >&3
	echo "Los directorios binarios aceptables para este script fueron: " >&3
	DIRECTORIOS_BINARIOS=("/bin/" "/sbin/" "/usr/bin/" "/usr/sbin/" "/lib/" "/lib64/" "/usr/lib/" "/usr/lib64/")
	printf "%s\n" "${DIRECTORIOS_BINARIOS[@]}" >&3
	echo "===========================================================================================" >&3

	for registro in "${files[@]}"; do
		ruta="$(echo "$registro" | gawk -F "|" '{print $4}')"
		encontro=0
		for ruta_especial in "${DIRECTORIOS_BINARIOS[@]}"; do
			if [[ "${ruta}" =~ ^"${ruta_especial}".* ]]; then
				echo "[OK] El archivo $ruta esta dentro de los directorios binarios" >&3
				encontro=1
				break
			fi
		done
		if (( encontro == 0 )); then
			archivos_criticos=$(( archivos_criticos + 1 ))
			echo "[CRITICO] El archivo $ruta no esta dentro de los directorios binarios" >&3
		fi
	done
fi
echo "=============================================================================================" >&3
echo "En total se encontraron $archivos_criticos archivos criticos en el directorio $DIRECTORIO del sistema" >&3
exec 3>&-
echo "El script finalizo con exito. Ver el reporte en $REPORTE"
trap -- SIGTERM SIGINT
