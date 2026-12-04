#!/bin/bash
### Nombre: access_guard.sh
### Autor: kdefsys
### Descripcion: La empresa TechSecure Labs está reorganizando sus servidores de desarrollo y producción. Han detectado que varios desarrolladores tienen permisos excesivos sobre
### archivos confidenciales y que usuarios antiguos aún conservan acceso a carpetas críticas.
### Este script es una herramienta de administración y auditoría llamada access_guard.sh que automatiza el aprovisionamiento de accesos, audita permisos inseguros y aplica políticas
### de control de acceso estrictas (Least Privilege).
### Uso: sudo ./access_guard.sh -a <usuario> -g <grupo> -d <directorio> //Modulo de Aprovisiamiento
### Uso: sudo ./access_guard.sh -c <directorio> -u <usuario_auditor> //Modulo de Control Fino con ACLs
### Uso: sudo ./access_guard.sh -s <directorio> // Modulo de Auditoria de Permisos Peligrosos
### Uso: sudo ./access_guard.sh -r <usuario> // Modulo de Revocacion y Blindaje

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse si o si con privilegios de superusuario" >&2
	exit 1
fi

function help {
	echo "El script se puede ejecutar asi: sudo $0"
	echo "Descripcion: Reune cuatro funciones de administracion y seguridad en sistemas linux; aprovisiona cuentas y directorios"
	echo "compartidos con privilegio minimo, asigna permisos granulares sobre directorios; audita elementos con permisos o propiedades"
	echo "riesgosas y revoca accesos de una cuenta de usuario"
	echo "==============================================================================================================================="
	echo "							Modulo de Aprovisionamiento						     "
	echo "==============================================================================================================================="
	echo "   -a : Usuario a crear y que le voy a signar el grupo especificado"
	echo "   -g : Grupo especificado"
	echo "   -d : Directorio con propietario root y como grupo al especificado, al cual le cambiaremos los permisos y activaremos el SGID"
	echo "==============================================================================================================================="
	echo "							Modulo de ACLs								     "
	echo "==============================================================================================================================="
	echo "   -c : Directorio a cambiar permisos"
	echo "   -u : Usuario que se concedera permisos a traves de el control de acceso Posix(ACLs)"
	echo "==============================================================================================================================="
	echo "						Modulo de Auditoria Permisos Peligrosos						     "
	echo "==============================================================================================================================="
	echo "   -s : Directorio a escanear vulnerabilidades"
	echo "==============================================================================================================================="
	echo "						Modulo de Revocacion y Blindaje							     "
	echo "==============================================================================================================================="
	echo "   -r : Usuario a revocar"
	echo "==============================================================================================================================="
	echo "   -h : Imprime esta guia"
}

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

trap salida SIGTERM SIGINT SIGHUP

APROVISIONAMIENTO=0
ACLs=0
AUDITORIA=0
BLINDAJE=0

while getopts :a:g:d:c:u:s:r:h opt; do
	case "$opt" in
		a)
		  USUARIO="$OPTARG"
		  APROVISIONAMIENTO=$(( APROVISIONAMIENTO + 1 ))
		  ;;
		g)
		  GRUPO="$OPTARG"
		  APROVISIONAMIENTO=$(( APROVISIONAMIENTO +1 ))
		  ;;
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  APROVISIONAMIENTO=$(( APROVISIONAMIENTO + 1 ))
		  ;;
		c)
		  DIRECTORIO_GRA="$OPTARG"
		  if [[ ! -d "$DIRECTORIO_GRA" ]]; then
			echo "El directorio ingresado para granular no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ACLs=$(( ACLs + 1 ))
		  ;;
		u)
		  USUARIO_ACL="$OPTARG"
		  if ! getent passwd "$USUARIO_ACL" &>/dev/null; then
			echo "El usuario no existe en la base de datos del sistema . Saliendo del script" >&2
			exit 1
		  fi
		  ACLs=$(( ACLs + 1 ))
		  ;;
		s)
		  DIRECTORIO_ES="$OPTARG"
		  if [[ ! -d "$DIRECTORIO_ES" ]]; then
			echo "El directorio ingresado para escanear no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		r)
		  USUARIO_RE="$OPTARG"
		  if ! getent passwd "$USUARIO_RE" &>/dev/null; then
			echo "El usuario ingresado para ser revocado no existe en la base de datos del sistema. Saliendo del script" >&2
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

### ===========================================================================
### 			MODULO DE APROVISIONAMIENTO
### ===========================================================================

if (( APROVISIONAMIENTO == 3 )); then

	echo "===================================================================================="
	echo "[OK] BIENVENIDO AL MODULO DE APROVISIONAMIENTO"
	echo "===================================================================================="
	echo "USUARIO: $USUARIO"
	echo "DIRECTORIO: $DIRECTORIO"
	echo "GRUPO: $GRUPO"
	echo "===================================================================================="

	if ! getent group "$GRUPO" &>/dev/null; then
		echo "El grupo ingresado no existe. Vamos a crearlo"
		if groupadd "$GRUPO" 2>/dev/null; then
			echo "El grupo $GRUPO fue creado correctamente"
		else
			echo "El grupo $GRUPO no se pudo crear correctamente. Saliendo del script" >&2
			exit 1
		fi
	fi

	if ! getent passwd "$USUARIO" &>/dev/null; then
		echo "El usuario ingresado para el modulo de aprovisionamiento no existe. Vamos a crearlo"
		if useradd -d "/home/${USUARIO}" -m "$USUARIO" 2>/dev/null; then
			echo "[OK] El usuario $USUARIO fue creado correctamente con su directorio personal"
		else
			echo "[ERROR] El usuario $USUARIO no se pudo crear correctamente. Saliendo del script" >&2
			exit 1
		fi
	fi

	if usermod -aG "$GRUPO" "$USUARIO" 2>/dev/null; then
		echo "[OK] El usuario $USUARIO fue añadido correctamente al grupo $GRUPO"
	else
		echo "[ERROR] No se pudo añadir el usuario $USUARIO al grupo $GRUPO" >&2
		exit 1
	fi

	if chown root:"$GRUPO" "$DIRECTORIO" 2>/dev/null; then
		if chmod 770 "$DIRECTORIO" 2>/dev/null; then
			if chmod g+s "$DIRECTORIO" 2>/dev/null; then
				echo "[OK] Proceso de APROVISIONAMIENTO concluido con exito."
			else
				echo "[ERROR] No se pudo activar el bit SGID" >&2
				exit 1
			fi
		else
			echo "[ERROR] No se pudo cambiar los permisos al directorio $DIRECTORIO" >&2
			exit 1
		fi
	else
		echo "[ERROR] No se pudo añadir como dueño a root ni al grupo $GRUPO al directorio $DIRECTORIO" >&2
		exit 1
	fi
elif (( APROVISIONAMIENTO > 0 )); then
	echo "[ERROR] Faltaron banderas para poder activar el modulo de aprovisionamiento" >&2
fi

### ===========================================================================================
### 				MODULO DE ACCESO GRANULAR
### ===========================================================================================

if (( ACLs == 2 )); then

	echo "================================================================================="
	echo "[OK] BIENVENIDO AL MODULO DE ACCESO GRANULAR"
	echo "================================================================================="
	echo "USUARIO: $USUARIO_ACL"
	echo "DIRECTORIO: $DIRECTORIO_GRA"
	echo "================================================================================="

	if setfacl -R -m u:"$USUARIO_ACL":r-x "$DIRECTORIO_GRA" 2>/dev/null; then
		echo "[OK] ACLs de lectura y ejecucion (r-x) aplicadas recursivamente a $USUARIO_ACL"
		if setfacl -d -m u:"$USUARIO_ACL":r-x "$DIRECTORIO_GRA" 2>/dev/null; then
			echo "[OK] ACLs por defecto configuradas para futuros archivos dentro del directorio $DIRECTORIO_GRA"
		else
			echo "[ERROR] No se pudo aplicar los mismos permisos por defecto" >&2
		fi
	else
		echo "[ERROR] No se pudo aplicar los permisos ACLs de lectura y ejecucion, aplicadas a $USUARIO_ACL" >&2
	fi

elif (( ACLs > 0 )); then
	echo "[ERROR] Faltaron banderas para poder activar el modulo de acceso granular" >&2
fi

### ===========================================================================================
### 			MODULO DE AUDITORIA DE PERMISOS RIESGOSOS
### ===========================================================================================

if [[ -n "$DIRECTORIO_ES" ]]; then

	echo "================================================================================"
	echo "[OK] BIENVENIDO AL MODULO DE AUDITORIA DE PERMISOS RIESGOSOS"
	echo "================================================================================"
	echo "DIRECTORIO: $DIRECTORIO_ES"
	echo "================================================================================"

	mapfile -t files_especiales < <(find "$DIRECTORIO_ES" -type f \( -perm -4000 -o -perm -2000 \) 2>/dev/null)
	mapfile -t escritura_otros < <(find "$DIRECTORIO_ES" \( -type f -o -type d \) -perm -o=w 2>/dev/null)
	mapfile -t files_huerfanos < <(find "$DIRECTORIO_ES" -type f \( -nouser -o -nogroup \) 2>/dev/null)
	REPORTE="auditoria_peligrosos_script_access_guard_${FECHA}.log"
	>"$REPORTE"
	exec 3>>"$REPORTE"
	echo "===================================== AUDITORIA DE PERMISOS RIESGOSOS ================================================" >&3
	echo "SCRIPT: access_guard.sh [MODULO DE PERMISOS RIESGOSOS]" >&3
	echo "HOSTNAME: $HOSTNAME" >&3
	echo "USUARIO: ${SUDO_USER:-$USER}" >&3
	echo "FECHA: $FECHA" >&3
	echo "DIRECTORIO OBJETIVO: $DIRECTORIO_ES" >&3
	echo "======================================================================================================================" >&3
	echo "ARCHIVOS ESPECIALES CON PERMISOS SUID o SGID" >&3
	if [[ "${#files_especiales[@]}" -eq 0 ]]; then
		echo "No hay archivos que cumplan con esa caracteristica" >&3
	else
		printf "%s\n" "${files_especiales[@]}" >&3
	fi
	echo "======================================================================================================================" >&3
	echo "======================================================================================================================" >&3
	echo "ARCHIVOS O DIRECTORIOS QUE TIENEN PERMISO DE ESCRITURA EN EL CAMPO DE OTROS" >&3
	if [[ "${#escritura_otros[@]}" -eq 0 ]]; then
		echo "No hay archivos ni directorios que cumplan con esa caracteristica" >&3
	else
		printf "%s\n" "${escritura_otros[@]}" >&3
	fi
	echo "======================================================================================================================" >&3
	echo "======================================================================================================================" >&3
	echo "ARCHIVOS HUERFANOS (NO TIENE USUARIO DUEÑO O NO TIENEN GRUPO DUEÑO)" >&3
	if [[ "${#files_huerfanos[@]}" -eq 0 ]]; then
		echo "NO hay archivos huerfanos en este directorio" >&3
	else
		printf "%s\n" "${files_huerfanos[@]}" >&3
	fi
	exec 3>&-
	echo "Se completo el modulo con exito. Ver el reporte en $REPORTE"
fi

### ==================================================================================================================
###					MODULO DE REVOCACION Y BLINDAJE
### ==================================================================================================================


if [[ -n "$USUARIO_RE" ]]; then

	echo "==========================================================================================="
	echo "[OK] BIENVENIDO AL MODULO DE REVOCACION Y BLINDAJE"
	echo "==========================================================================================="
	echo "USUARIO: $USUARIO_RE"
	echo "==========================================================================================="

	if find "/" -xdev \( -type f -o -type d \) -exec setfacl -x u:"$USUARIO_RE" {} + 2>/dev/null; then
		echo "[OK] ACLs explicitas removidas de los sistemas de archivos locales"
	else
		echo "[ERROR] Los ACLs no fueron removidos con exito" >&2
	fi
	if usermod -G "" "${USUARIO_RE}" 2>/dev/null; then
		echo "[OK] El usuario ${USUARIO_RE} fue removido con exito de todos sus grupos secundarios"
	else
		echo "[ERROR] El usuario no fue removido con exito de todos sus grupos secundarios" >&2
	fi
	if usermod -s "/usr/sbin/nologin" "$USUARIO_RE" 2>/dev/null; then
		echo "[OK] Cambiamos su shell para que no inicie sesion"
	else
		echo "[ERROR] No se pudo cambiar el shell" >&2
	fi
fi
