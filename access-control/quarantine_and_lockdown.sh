#!/bin/bash
### Nombre: quarantine_and_lockdown.sh
### Autor: kdefsys
### Descripcion: En el centro de operaciones de seguridad (SOC) de una organización, se ha detectado una intrusión activa en uno de los servidores críticos. El equipo de respuesta
### ante incidentes necesita una herramienta automatizada en Bash que permita realizar acciones inmediatas de contención y remediación cuando se identifica un vector de compromiso.
### Para contener el impacto y mitigar la persistencia del atacante de manera rápida y trazable, el administrador de sistemas debe implementar un script de contención llamado
### quarantine_and_lockdown.sh que ejecute tres módulos clave de respuesta rápida:
### 1. Cuarentena de Artefactos Sospechosos: Aislar archivos maliciosos neutralizando sus capacidades de ejecución o escalada de privilegios.
### 2. Bloqueo Inmediato de Cuentas Comprometiendo el Sistema: Revocar inmediatamente el acceso a un usuario sospechoso en múltiples niveles.
### 3. Hardening y Remediación de Directorios: Restaurar permisos seguros por defecto en directorios donde un atacante pudo haber alterado permisos para establecer persistencia.
### Uso: sudo ./quarantine_and_lockdown.sh -q <ruta_archivo> -u <nombre_usuario> -d <directorio> [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse con privilegios sudo" >&2
	exit 1
fi

function help {
	echo "El script debe de ejecutarse asi: sudo $0 -q <ruta_archivo> -u <nombre_usuario> -d <directorio> [-h]"
	echo "DESCRIPCION: Permite ejecutar acciones inmediatas de repuesta ante incidentes en un servidor Linux mediante tres modulos"
	echo "independientes: poner en cuarentena un archivo sospechoso, bloquear una cuenta de usuario comprometida y aplicar permisos"
	echo "estandar de endurecimiento sobre un directorio"
	echo "   -q : Para poner en cuarentena a ese archivo sospechoso"
	echo "   -u : Bloquear al usuario comprometido"
	echo "   -d : Sospecha de persistencia o alteracion de permisos en directorio criticos"
	echo "   -h : Imprime esta guia"
}

function salida {
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

trap salida SIGTERM SIGINT SIGHUP
CUARENTENA="NO"
BLOQUEO="NO"
ENDURECIMIENTO="NO"

while getopts :q:u:d:h opt; do
	case "$opt" in
		q)
		  RUTA_ARCHIVO="$OPTARG"
		  if [[ ! -f "$RUTA_ARCHIVO" ]]; then
			echo "El archivo ingresado no existe en el sistema. Saliendo del script" >&2
			exit 1
		  fi
		  CUARENTENA="SI"
		  ;;
		u)
		  NAME_USUARIO="$OPTARG"
		  if ! getent passwd "$NAME_USUARIO" &>/dev/null; then
			echo "El usuario ingresado no existe en la base de datos del sistema. Saliendo del script" >&2
			exit 1
		  fi
		  BLOQUEO="SI"
		  ;;
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ENDURECIMIENTO="SI"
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
echo "============================================= QUARANTINE AND LOCKDOWN ======================================"
echo "SCRIPT: quarantine_and_lockdown.sh"
echo "FECHA: $FECHA"
echo "HOSTNAME: $HOSTNAME"
echo "USUARIO: ${SUDO_USER:-$USER}"
echo "CUARENTENA: $CUARENTENA"
echo "BLOQUEO: $BLOQUEO"
echo "ENDURECIMIENTO: $ENDURECIMIENTO"
echo "============================================================================================================"

### ===================================================================================
### 			MODULO DE CUARENTENA DE ARCHIVOS
### ===================================================================================

if [[ "$CUARENTENA" == "SI" ]]; then
	error=0
	RUTA_ARCHIVO="$(realpath "${RUTA_ARCHIVO}")"
	if [[ -u "$RUTA_ARCHIVO" || -g "$RUTA_ARCHIVO" ]]; then
		echo "El archivo $RUTA_ARCHIVO tiene permisos especiales"
		echo "Procedemos a desactivarlos"
		if chmod u-s,g-s "$RUTA_ARCHIVO" 2>/dev/null; then
			echo "Los permisos especiales fueron desactivados con exito"
		else
			echo "Los permisos especiales no se pudieron desactivar con exito" >&2
			error=1
		fi
	fi
	DIRECTORIO_CUARENTENA="/opt/quarantine/jaula"
	if [[ ! -d "$DIRECTORIO_CUARENTENA" && "$error" -eq 0 ]]; then
		echo "El directorio de cuarentena no existe. Procedemos a crearla"
		if mkdir -p "$DIRECTORIO_CUARENTENA" 2>/dev/null; then
			echo "Se creo correctamente el directorio de cuarentena"
		else
			echo "No se pudo crear correctamente el directorio de cuarentena" >&2
			error=1
		fi
	fi
	if [[ "$error" -eq 0 ]]; then
		file="$(basename "$RUTA_ARCHIVO")"
		if mv "$RUTA_ARCHIVO" "$DIRECTORIO_CUARENTENA" 2>/dev/null; then
			echo "El archivo $RUTA_ARCHIVO fue movido con exito"
			RUTA_ACTUAL="${DIRECTORIO_CUARENTENA}/${file}"
			if chown root:root "${RUTA_ACTUAL}" 2>/dev/null; then
				echo "Se cambiaron los dueños tanto de usuario como de grupo a root"
				if chmod 000 "${RUTA_ACTUAL}" 2>/dev/null; then
					echo "Se quitaron todos los permisos"
				else
					echo "No se pudo quitar los permisos" >&2
					error=1
				fi
			else
				echo "No se cambiaron los dueños. Proceso interrumpido" >&2
				error=1
			fi
		else
			echo "No se pudo mover el archivo $RUTA_ARCHIVO con exito" >&2
			error=1
		fi
	fi
	if [[ "$error" -eq 0 ]]; then
		echo "Proceso de cuarentena al archivo $RUTA_ARCHIVO concluida con exito"
	else
		echo "Hubo algun fallo en el proceso de cuarentena para el archivo $RUTA_ARCHIVO verificar eso" >&2
	fi
fi

### ===========================================================================
###		MODULO DE BLOQUEO DE CUENTAS DE USUARIO
### ===========================================================================

if [[ "$BLOQUEO" == "SI" ]]; then
	echo "========================================================================="
	echo "PROCESO DE BLOQUEO DE CUENTAS DE USUARIO"
	echo "========================================================================="
	error=0
	if usermod -L "$NAME_USUARIO" 2>/dev/null; then
		echo "Se bloqueo la contrasenia del usuario $NAME_USUARIO"
		if usermod -s "/usr/sbin/nologin" "$NAME_USUARIO" 2>/dev/null; then
			echo "Se cambio a un shell que no pueda iniciar sesion"
			if usermod -e now "$NAME_USUARIO" 2>/dev/null; then
				echo "El usuario fue expirado del sistema de archivo"
			else
				echo "No se pudo expirar el usuario. Proceso interrumpido" >&2
				error=1
			fi
		else
			echo "No se pudo cambiar a un shell que no pueda iniciar sesion. Proceso interrumpido" >&2
			error=1
		fi
	else
		echo "No se pudo bloquear la contrasenia del usuario. Proceso interrumpido" >&2
		error=1
	fi
	if (( error == 0 )); then
		echo "Proceso de bloqueo de cuenta del usuario $NAME_USUARIO conlcuyo con exito"
	fi
fi

### =============================================================================
### 		MODULO DE ENDURECIMIENTO (HARDENING) DE DIRECTORIO
### =============================================================================

if [[ "$ENDURECIMIENTO" == "SI" ]]; then
	echo "============================================================================"
	echo "ENDURECIMIENTO (HARDENING) DEL DIRECTORIO"
	echo "============================================================================"
	DIRECTORIO="$(realpath "${DIRECTORIO}")"
	mapfile -t contenidos < <(find "$DIRECTORIO" \( -type f -o -type d \))
	CANTIDAD="${#contenidos[@]}"
	if (( CANTIDAD == 0 )); then
		echo "No tiene subdirectorios ni archivos regulares el directorio $DIRECTORIO"
	else
		error=0
		for contenido in "${contenidos[@]}"; do
			if [[ -f "$contenido" ]]; then
				if chmod 644 "$contenido" 2>/dev/null; then
					echo "Se cambio los permisos del archivo regular $contenido a 644 con exito"
				else
					echo "No se pudo cambiar los permisos al archivo regular $contenido" >&2
					error=1
				fi
			else
				if chmod 755 "$contenido" 2>/dev/null; then
					echo "Se cambio los permisos del directorio $contenido a 755 con exito"
				else
					echo "No se pudo cambiar los permisos del directorio $contenido" >&2
					error=1
				fi
			fi
		done
		if (( error == 0 )); then
			echo "El proceso de Hardening al directorio $DIRECTORIO fue concluido con exito"
		else
			echo "No se pudo completar el proceso de Hardening al directorio $DIRECTORIO" >&2
		fi
	fi
fi

echo "Script concluido con exito"
trap -- SIGTERM SIGINT SIGHUP
