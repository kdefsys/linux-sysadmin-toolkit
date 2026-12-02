#!/bin/bash
### Nombre: auditoria_usuarios_privilegios.sh
### Autor: kdefsys
### Descripcion: En la administración de sistemas Linux, la gestión de identidades y accesos es una de las áreas más críticas de la seguridad. Configuración deficiente o ataques
### maliciosos suelen dejar huellas en los archivos /etc/passwd y /etc/shadow. Muchas de esas anomalias son:
### 1. Usuarios con UID 0 que no son root: Un usuario no legítimo con UID 0 obtiene privilegios totales sobre el kernel sin pasar por los mecanismos habituales de delegación (sudo).
### 2. Cuentas con contraseñas vacías: Permiten el acceso inmediato sin ningún tipo de autenticación.
### 3. Inconsistencias en el entorno del usuario: Shells configurados que apuntan a binarios inexistentes o directorios home asignados que no existen en el sistema de archivos.
### Para prevenir esto, este script analiza a todos los usuarios registrados en el sistema, evalua su estado de seguridad y genera un reporte consolidado
### Uso: sudo ./auditoria_usuarios_privilegios.sh [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse con privilegios sudo" >&2
	exit 1
fi

function help {
	echo "El script se debe de ejecutar asi: sudo $0 [-h]"
	echo "DESCRIPCION: Evalua todas las cuentas de usuario registradas en el sistema para detectar anomalias de privilegios"
	echo "autenticacion y configuracion de entorno, consolidando los resultados en un archivo de log con marca de tiempo"
	echo "   -h : Imprime esta guia"
	echo -e "\n"
}

while getopts :h opt; do
	case "$opt" in
		h)
		  help
		  exit 0
		  ;;
		*)
		  echo "Opcion ingresada invalida" >&2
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

function naturaleza {
	local id_user="$1"
	if (( id_user >= 0 && id_user < 1000 )); then
		echo "SISTEMA"
	else
		echo "CUENTA"
	fi
}

function seguridad {
	local nombre_usuario="$1"
	local id_usuario="$2"
	local contra_usuario="$3"
	local estado=""
	local error=0
	if [[ "$id_usuario" -eq 0 && "$nombre_usuario" != "root" ]]; then
		estado="$estado ---- [CRITICO] Tiene permisos de root sin ser root"
		error=1
	fi
	if [[ -z "$contra_usuario" ]]; then
		estado="$estado ---- [CRITICO] Tiene la contrasenia vacia"
		error=1
	elif [[ "$contra_usuario" =~ ^(!|\*) ]]; then
		estado="$estado ---- CONTRASENIA BLOQUEADA"
		error=1
	fi
	if (( error == 0 )); then
		estado="[OK]"
	fi
	echo "$estado"
}

function entorno {
	local personal="$1"
	local Shell="$2"
	local estado_configuracion=""
	local error=0
	if [[ ! -e "$Shell" ]]; then
		estado_configuracion="$estado_configuracion ---- SOSPECHOSO (shell no existente)"
		error=1
	fi
	if [[ ! -d "$personal" ]]; then
		estado_configuracion="$estado_configuracion ---- SOSPECHOSO (home no existente)"
		error=1
	fi
	if (( error == 0 )); then
		estado_configuracion="[OKEY]"
	fi
	echo "$estado_configuracion"
}

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="usuarios_privilegios_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT SIGHUP

echo "=========================================== AUDITORIA DE USUARIOS PRIVILEGIADOS ===========================================" >&3
echo "SCRIPT: auditoria_usuarios_privilegios.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "FECHA: $FECHA" >&3
echo "===========================================================================================================================" >&3

while IFS=":" read -r name _ id _ _ directorio_personal shell; do
	CONTRASENIA="$(getent shadow "$name" | gawk -F ":" '{print $2}')"
	ESTADO="$(naturaleza "$id")"
	MENSAJE_SEGURIDAD="$(seguridad "$name" "$id" "$CONTRASENIA")"
	MENSAJE_ENTORNO="$(entorno "$directorio_personal" "$shell")"
	printf "%s::%s::%s::%s::%s::%s::%s\n" "$name" "$id" "$directorio_personal" "$shell" "$MENSAJE_SEGURIDAD" "$MENSAJE_ENTORNO" "$ESTADO" >&3
done < /etc/passwd

exec 3>&-
echo "El script finalizo con exito. Ver el reporte en $REPORTE"
trap -- SIGTERM SIGINT SIGHUP
