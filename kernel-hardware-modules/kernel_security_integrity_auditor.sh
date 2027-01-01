#!/bin/bash
### Nombre: kernel_security_integrity_auditor.sh
### Autor: kdefsys
### Descripcion: En entornos corporativos con altos estándares de ciberseguridad, la carga de módulos del kernel no autorizados o sin firma digital representa un riesgo crítico de
### ejecución de rootkits o drivers no probados.
### Este script de auditoria analiza de forma integral el estado de los modulos cargados en la memoria RAM, verifica si cumplen con las politicas de firma digital (Tainted Kernel),
### detecta configuraciones huerfanas en /etc/modprobe.d/ y toma acciones correctivas automaticas.
### Uso: sudo ./kernel_security_integrity_auditor.sh [--strict] [-h]

function help {
	echo "El script se debe de ejecutar asi: sudo $0 [--strict|-s] [-h]"
	echo "DESCRIPCION: Evalua la integridad de los modulos del kerenl cargados en la RAM (firma, licencia y banderas de contaminacion)"
	echo "detecta conflictos entre memoria y reglas de bloqueo persistentes, identifica configuraciones huerfanas o invalidas en los"
	echo "directorios de persistencia y, opcionalmente, aplica descarga automatica en modo estricto"
	echo "   -s: Activa el modo estricto"
	echo "   -h : Imprime esta guia"
}

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse si o si con permisos de superusuario" >&2
	exit 1
fi

MODO="NORMAL"

while getopts :sh opt; do
	case "$opt" in
		s)
		  MODO="ESTRICTO"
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

echo "====================================== SEGURIDAD E INTEGRACION DE UN AUDITOR DEL KERNEL ==================================="
echo "SCRIPT: kernel_security_integrity_auditor.sh"
echo "HOSTNAME: $HOSTNAME"
echo "USUARIO: ${SUDO_USER:-$USER}"
echo "FECHA: $(date '+%Y-%m-%d_%H-%M-%S')"
echo "MODO: $MODO"
echo "==========================================================================================================================="
echo "FASE 01: AUDITORIA DE SEGURIDAD Y MODULOS 'TAINTED' (CONTAMINADOS) QUE CONTAMINAN LA RAM"
echo "==========================================================================================================================="

contaminacion="$(cat /proc/sys/kernel/tainted)"

if [[ "$contaminacion" -ne 0 ]]; then
	echo "[WARN] El kernel esta CONTAMINADO (tainted flag: $contaminacion)"
	echo "Vamos a ver cual de los modulos esta alterando la RAM"
	mapfile -t modulos < <(lsmod 2>/dev/null | gawk 'NR>1{print $1}')
	for modulo in "${modulos[@]}"; do
		contaminado=0
		licencia="$(modinfo -F license "$modulo")"
		if [[ -z "$licencia" ]] || ! [[ "$licencia" =~ ^.*"GPL".*$ ]]; then
			echo "[SECURITY_RISK] Modulo Propietario / No GLP ($licencia) : $modulo  [RIESGO]"
			contaminado=1
		fi
		if ! modinfo "$modulo" 2>/dev/null | grep -qi "signer"; then
			echo "[SECURITY_RISK] Modulo no firmado: $modulo"
			contaminado=1
		fi
		if [[ -f "/sys/module/$modulo/taint" ]]; then
			TAINT_INDIVIDUAL="$(cat /sys/module/$modulo/taint)"
			if [[ -n "$TAINT_INDIVIDUAL" ]]; then
				echo "[TAINTED] El modulo $modulo tiene banderas de contaminacion: $TAINT_INDIVIDUAL."
				contaminado=1
			fi
		fi
		if [[ "$MODO" == "ESTRICTO" && "$contaminado" -eq 1 ]]; then
			echo "Anunciando la descarga del modulo para que deje de contaminar"
			if modprobe -r "$modulo" 2>/dev/null; then
				echo "[SUCCESS] El modulo $modulo ha sido descargado de la RAM correctamente"
			else
				echo "[ERROR] El modulo $modulo no ha sido descargado de la RAM, sigue contaminando"
			fi
		fi
	done
else
	echo "[OK] El kernel esta limpio (sin flags de contaminacion)"
fi

echo "================================================================================================================="
echo "FASE 02: VERIFICACION DE REGLAS Y PERSISTENCIA (/etc/modprobe.d y /etc/modules-load.d)"
echo "================================================================================================================="

unset modulos

mapfile -t modulos < <(lsmod 2>/dev/null | gawk 'NR>1{print $1}')

for modulo in "${modulos[@]}"; do
	if grep -rqE "^\s*blacklist\s+${modulo}\b" /etc/modprobe.d/*.conf 2>/dev/null; then
		echo "[WARN] El modulo $modulo esta ejecutandose en la RAM y a la vez esta en el blacklist de modprobe.d"
		if [[ "$MODO" == "ESTRICTO" ]]; then
			echo "Activado el modo estricto, vamos a descargarlo rapidamente"
			if modprobe -r "$modulo" 2>/dev/null; then
				echo "Modulo: $modulo descargado correctamente de la RAM."
			else
				echo "No se pudo descargar el modulo $modulo correctamente. Saliendo del script" >&2
				exit 1
			fi
		fi
	fi
done


echo "[+] Buscando archivos de configuracion huerfanos..."
DIRECTORIOS=("/etc/modules-load.d" "/etc/modprobe.d")

for directorio in "${DIRECTORIOS[@]}"; do
	if [[ -d "$directorio" ]]; then
		for archivo in "${directorio}"/*.conf; do
			[[ -f "$archivo" ]] || continue
			grep -vE "^\s*#|^\s*$" "$archivo" | while read -r LINEA; do
				MODULO=$(echo "$LINEA" | gawk '{
					if($1 == "blacklist" || $1 == "options" || $1 == "install" || $1 == "remove") print $2;
					else if ($1 == "alias") print $3;
					else print $1;
				}')
				[[ -z "$MODULO" ]] && continue
				if ! modinfo "$MODULO" &>/dev/null; then
					echo "[WARN] Archivo Huerfano/Invalido detectado:"
					echo "         -> Archivo: $archivo"
					echo "         -> Modulo no encontrado: $MODULO"
					echo "-------------------------------------------"
				fi
			done
		done
	fi
done
