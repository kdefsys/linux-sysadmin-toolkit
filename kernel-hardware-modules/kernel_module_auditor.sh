#!/bin/bash
### Nombre: kernel_module_auditor.sh
### Autor: kdefsys
### Descripcion: En entornos de producción con altos requerimientos de seguridad (máquinas hardened o servidores críticos), mantener módulos del kernel cargados en memoria que no
### están en uso activo representa un riesgo innecesario. Cada módulo en la RAM no solo consume recursos del sistema, sino que expande la superficie de ataque al exponer más código
### en espacio de kernel susceptible de contener vulnerabilidades explotables.
### Este es un script de auditoria automatizada que analice una lista de modulos sospechosos o en desuso pasados como argumento por la linea de comandos.
### Uso: sudo ./kernel_module_auditor.sh modulo1 modulo2 modulo3 ... [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script si o si se debe de ejecutar con permisos de superusuario (sudo)" >&2
	exit 1
fi

function help {
	echo "El script se ejecuta asi: sudo $0 modulo1 modulo2 modulo3 ... "
	echo "Descripcion: Recibe por linea de comandos una lista de modulos del kerenl a revisar, verifica si alguno esta cargado"
	echo "actualmente en la RAM, registra su informacion basica en un archivo de reporte y, en caso de estar cargado, intenta descargarlo"
	echo "de forma segura"
	echo "   -h : Imprime esta guia"
}

while getopts :h opt; do
	case "$opt" in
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

shift $((OPTIND -1))
if [[ "$#" -eq 0 ]]; then
	echo "El script como minimo debe de introducir un modulo" >&2
	exit 1
fi

parametros=("$@")

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="estados_de_los_modulos_${FECHA}.log"

function salida {
	exec 3>&- || true
	echo "salida de emergencia activada" >&2
	echo "Ver el reporte en: $REPORTE"
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

trap salida SIGTERM SIGINT SIGHUP
>"$REPORTE"
exec 3>>"$REPORTE"
echo "======================================================= MOVIMIENTO DE MODULOS ===============================================" >&3
echo "SCRIPT: kernel_module_auditor.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "FECHA: $FECHA" >&3
echo "=============================================================================================================================" >&3
echo "MODULOS EXAMINADOS: ${parametros[*]}" >&3
echo "=============================================================================================================================" >&3

for modulo in "${parametros[@]}"; do
	echo "Comprobando si el modulo $modulo esta montado en la RAM" >&3
	if grep -qxi "$modulo" < <(lsmod | gawk '{print $1}') 2>/dev/null; then
		echo "[ALERTA] El modulo $modulo si esta cargado en la RAM" >&3
		echo "DESCRIPCION:" >&3
		modinfo -F description "$modulo" 2>/dev/null >&3
		echo "LICENSIA:" >&3
		modinfo -F license "$modulo" 2>/dev/null >&3
		echo "Procedemos a descargarlo de la RAM" >&3
		if modprobe -r "$modulo" 2>/dev/null; then
			echo "[OK] El descargo funciono correctamente" >&3
		else
			echo "[ERROR] El descargo fallo" >&3
		fi
	else
		echo "[OK] El modulo $modulo no esta cargado en la RAM" >&3
		echo "El estado es seguro" >&3
	fi
done

trap -- SIGTERM SIGINT SIGHUP
exec 3>&-
echo "El script finalizo con exito. Ver el reporte en $REPORTE"
