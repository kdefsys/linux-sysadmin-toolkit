#!/bin/bash
### Nombre: project_jailor.sh
### Autor: kdefsys
### Descripcion: En la empresa CloudOps Solutions, se gestionan múltiples proyectos simultáneos donde colaboran desarrolladores y auditores. Han notado que cuando los desarrolladores
### crean archivos manualmente en carpetas compartidas, a menudo olvidan restringir los permisos predeterminados (umask), dejando archivos legibles o escribibles por cualquier otro
### usuario del sistema. Además, algunos usuarios eliminan por accidente archivos de configuración o logs históricos que deberían ser de solo lectura e inmodificables.
### Para resolver esto, el equipo de Ciberseguridad necesita una herramienta automatizada llamada project_jailor.sh que gestione el ciclo de vida de los proyectos seguros, aplique
### políticas de creación con atributos especiales y configure entornos compartidos aislados.
### Uso: sudo ./project_jailor.sh [-p <alpha>] [-g devops] [-i file.json] [-u file.json] [-a <directorio>] [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse con permisos sudo" >&2
	exit 1
fi

function help {
	echo "El script se debe de ejecutar asi: sudo $0 [-p <alpha>] [-g devops] [-i file.json] [-u file.json] [-a <directorio>] [-h]"
	echo "DESCRIPCION: Administra directorios compartidos de proyectos en Linux mediante cuatro modos operativos: Creacion de espacios"
	echo "de proyecto aislados, proteccion de archivos contra modificaciones o borrado, liberacion de esa proteccion y auditoria de "
	echo "atributos especiales y permisos hacia otros usuarios"
	echo "======================================== MODO CREACION DE PROYECTO ========================================================="
	echo "   -p : nombre del proyecto"
	echo "   -g : grupo indicado"
	echo "======================================== MODO PROTECCION CONTRA BORRADO/MODIFICACION ======================================="
	echo "   -i : ruta del archivo"
	echo "======================================== MODO DE DESCONGELAMIENTO / LIBERACION ============================================="
	echo "   -u : ruta del archivo"
	echo "======================================== MODO DE AUDITORIA DE ATRIBUTOS E INMUTABILIDAD ===================================="
	echo "   -a : directorio_proyecto"
	echo "============================================================================================================================"
	echo "   -h : Imprime esta guia"
}

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

trap salida SIGTERM SIGINT SIGHUP

MODO_CREACION=0
MODO_PROTECCION=0
MODO_DESCONGELAMIENTO=0
AUDITORIA=0

while getopts :p:g:i:u:a:h opt; do
	case "$opt" in
		p)
		  PROYECTO="$OPTARG"
		  MODO_CREACION=$(( MODO_CREACION + 1 ))
		  ;;
		g)
		  GRUPO="$OPTARG"
		  if ! getent group "$GRUPO" &>/dev/null; then
			echo "El grupo ingresado no existe en la base de datos del sistema. Saliendo del script" >&2
			exit 1
		  fi
		  MODO_CREACION=$(( MODO_CREACION +1 ))
		  ;;
		i)
		  RUTA_FILE="$OPTARG"
		  if [[ ! -f "$RUTA_FILE" ]]; then
			echo "La ruta del archivo no existe. Saliendo del script" >&2
			exit 1
		  fi
		  MODO_PROTECCION=1
		  ;;
		u)
		  RUTA_FILE_DES="$OPTARG"
		  if [[ ! -f "$RUTA_FILE_DES" ]]; then
			echo "La ruta del archivo para descongelar no existe. Saliendo del script" >&2
			exit 1
		  fi
		  MODO_DESCONGELAMIENTO=1
		  ;;
		a)
		  DIRECTORIO_PROYECTO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO_PROYECTO" ]]; then
			echo "La ruta del directorio ingresado para auditoria no existe. Saliendo del script" >&2
			exit 1
		  fi
		  AUDITORIA=1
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

echo "=========================================== PROJECTO CON JAULA ============================================"
echo "SCRIPT: project_jailor.sh"
echo "HOSTNAME: $HOSTNAME"
echo "USUARIO: ${SUDO_USER:-$USER}"
echo "FECHA: $FECHA"
echo "==========================================================================================================="

### ==============================================================================================
###			MODULO DE CREACION DE PROYECTO
### ==============================================================================================

if (( MODO_CREACION == 2 )); then

	echo "===================================================================================="
	echo "[OK] BIENVENIDOS AL MODULO DE CREACION DE PROYECTO"
	echo "===================================================================================="
	PROYECTO="/srv/projects/"${PROYECTO}""
	echo "PROYECTO: $PROYECTO"
	echo "GRUPO: $GRUPO"
	echo "===================================================================================="

	creo=0
	if [[ ! -d "$PROYECTO" ]]; then
		echo "[ALERTA] El directorio para el proyecto no existe. Vamos a crearlo"
		if mkdir -p "$PROYECTO" 2>/dev/null; then
			echo "[OK] El directorio proyecto $PROYECTO se creo correctamente"
			creo=1
		else
			echo "[ERROR] El directorio proyecto $PROYECTO no se creo correctamente" >&2
		fi
	else
		echo "[OK] La ruta del directorio de proyecto $PROYECTO si existe en el sistema" >&2
		creo=1
	fi

	if (( creo == 1 )) && chown root:"$GRUPO" "$PROYECTO" 2>/dev/null; then
		if chmod 770 "$PROYECTO" 2>/dev/null; then
			if chmod +t "$PROYECTO" 2>/dev/null; then
				echo "[OK] Proceso de creacion de proyecto concluyo con exito"
				echo "     Dueño root y $GRUPO como grupo"
				echo "     Permisos 770"
				echo "     Sticky bit activado"
			else
				echo "[ERROR] No se pudo activar el sticky bit" >&2
			fi
		else
			echo "[ERROR] No se pudo cambiar los permisos a 770" >&2
		fi
	else
		echo "[ERROR] No se le pudo cambiar los propietarios correctamente" >&2
	fi
elif (( MODO_CREACION > 0 )); then
	echo "[ERROR] Faltaron banderas para activar el modulo de creacion" >&2
fi

### =================================================================================================
###		MODULO DE PROTECCION CONTRA BORRADO O MODIFICACION
### =================================================================================================

if (( MODO_PROTECCION == 1 )); then

	echo "==========================================================================="
	echo "[OK] BIENVENIDOS AL MODULO DE PROTECCION CONTRA BORRADO O MODIFICACIONES"
	echo "==========================================================================="
	echo "ARCHIVO: $RUTA_FILE"
	echo "==========================================================================="

	if chattr +i "$RUTA_FILE" 2>/dev/null; then
		echo "[OK] Aplicacion del atributo inmutable al archivo $RUTA_FILE concluyo con exito"
	else
		echo "[ERROR] No se pudo completar la aplicacion del atributo inmutable al archivo $RUTA_FILE" >&2
	fi

fi

### =============================================================================
### 			MODO DE DESCONGELAMIENTO O LIBERACION
### =============================================================================

if (( MODO_DESCONGELAMIENTO == 1 )); then

	echo "==========================================================================="
	echo "[OK] BIENVENIDOS AL MODO DE DESCONGELAMIENTO O LIBERACION"
	echo "==========================================================================="
	echo "ARCHIVO: $RUTA_FILE_DES"
	echo "==========================================================================="

	if chattr -i "$RUTA_FILE_DES" 2>/dev/null; then
		echo "[OK] Aplicacion de descongelamiento del atributo inmutable al archivo $RUTA_FILE_DES concluyo con exito"
	else
		echo "[ERROR] No se pudo completar el modo de descongelamiento al archivo $RUTA_FILE_DES" >&2
	fi
fi

### =============================================================================
###		MODO AUDITORIA DE ATRIBUTOS E INMUTABILIDAD
### =============================================================================

if (( AUDITORIA == 1 )); then

	echo "==========================================================================="
	echo "[OK] BIENVENIDOS AL MODO DE AUDITORIA DE ATRIBUTOS E INMUTABILIDAD"
	echo "==========================================================================="
	echo "DIRECTORIO_PROYECTO: $DIRECTORIO_PROYECTO"
	echo "==========================================================================="

	mapfile -t files_inmutables < <(find "$DIRECTORIO_PROYECTO" -type f -exec lsattr {} + 2>/dev/null | gawk '$1~/i/{print $2}')
	mapfile -t files_otros < <(find "$DIRECTORIO_PROYECTO" -type f \( -perm -o=r  -o -perm -o=w \) 2>/dev/null)
	CANTIDAD_INMUTABLES="${#files_inmutables[@]}"
	CANTIDAD_OTROS="${#files_otros[@]}"

	if [[ -k "$DIRECTORIO_PROYECTO" ]]; then
		echo "El directorio objetivo del proyecto $DIRECTORIO_PROYECTO si tiene activado el sticky bit"
	else
		echo "El directorio objetivo del proyecto $DIRECTORIO_PROYECTO no tiene activado el sticky bit"
	fi

	echo "============================================================================"
	if (( CANTIDAD_INMUTABLES == 0 )); then
		echo "No existen archivos inmutables en este directorio"
	else
		echo "Los archivos con atributo de inmutabilidad son:"
		printf "%s\n" "${files_inmutables[@]}"
	fi

	echo "============================================================================"
	if (( CANTIDAD_OTROS == 0 )); then
		echo "No existen archivos con permisos en otros de lectura o escritura"
	else
		echo "Los archivos con permiso de lectura o escritura en otros son:"
		printf "%s\n" "${files_otros[@]}"
	fi
fi
