#!/bin/bash
### Nombre: kernel_boot_persister.sh
### Autor: kdefsys
### Descripcion: Los cambios realizados dinámicamente en el kernel de Linux (como cargar o descargar módulos en caliente) son volátiles y se pierden tras reiniciar el sistema.
### En entornos de servidores es fundamental garantizar la persistencia de la configuración: por un lado, auto-cargar módulos críticos requeridos por el sistema al iniciar; por el
### otro, bloquear permanente (blacklist) controladores vulnerables, innecesarios o que representen un riesgo de seguridad. Además, para evitar configuraciones ciegas o incoherentes,
### se requiere verificar primero si existe hardware físico en el equipo vinculado al módulo que se desea gestionar antes de escribir cualquier regla permanente.
### Uso: sudo ./kernel_boot_persister.sh [--blacklist | --enable] <modulo> [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "EL script debe de ejecutarse si o si con permiso de superusuaio (sudo)" >&2
	exit 1
fi

function help {
	echo "El script debe de ejecutarse asi: sudo $0 [--blacklist | --enable] <modulo>"
	echo "DESCRIPCION: Gestiona de forma persistente el estado de modulos del kernel al iniciar el equipo, permitiendo bloquear"
	echo "modulos innecesarios o riesgosos o habilitar la autocarga de modulos criticos. Antes de aplicar cualquier regla de persistencia"
	echo "este script realiza una inspeccion previa del hardware para advertir si existe compativilidaad fisica en el sistema y evitar"
	echo "configuraciones ciegas"
	echo "    [--blacklist] (-b): Para bloquear el modulo en el arranque"
	echo "    [--enable] (-e): Para activar el modulo en el arranque"
	echo "    -h : Imprime esta guia"
}

MODULO=""
ACCION=""

while getopts :b:e:h opt; do
	case "$opt" in
		b)
		  ACCION="BLOQUEO"
		  MODULO="$OPTARG"
		  ;;
		e)
		  ACCION="ACTIVACION"
		  MODULO="$OPTARG"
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

if [[ -z "$MODULO" ]]; then echo "No se introdujo un modulo. Saliendo del script" >&2; exit 1; fi

echo "========================================================================="
echo "[+] Iniciando Gestor de Persistencia del kernel ..."
echo "========================================================================="

echo "[+] Escaneando presencia de hardware fisico ..."
HW_DETECTADO=0

case "$MODULO" in
	*usb*|*vide*|joydev|ath9k|rtw*)
		if lsusb 2>/dev/null | grep -qiE "video|camera|wireless|wlan|media|input"; then
			HW_DETECTADO=1
		fi
		;;
	*e1000e*|*r8169*|*nvme*|*tg3*)
		if lspci 2>/dev/null | grep -qiE "ethernet|network|audio|vga|non-volatile"; then
			HW_DETECTADO=1
		fi
		;;
	*)
		ALIAS_HW=$(modinfo -F alias "$MODULO" 2>/dev/null)
		if [[ -n "$ALIAS_HW" ]]; then
			HW_DETECTADO=1
		fi
		;;
esac

if [[ "$HW_DETECTADO" -eq 1 ]]; then
	echo "		-> [INFO] Se detectaron indicios de hardware compatible en los buses del sistema"
else
	echo "		-> [ADVERTENCIA] No se detecto hardware fisico activo directamente vinculado a $MODULO"
fi

echo "[+] Aplicando directivas de persistencia en el almacenamiento"

case "$ACCION" in
	BLOQUEO)
		DESTINO="/etc/modprobe.d/blacklist-$MODULO.conf"
		>"$DESTINO"
		echo "blacklist $MODULO" >> "$DESTINO"
		if [[ -f "$DESTINO" ]]; then
			echo "[SUCCESS] Modulo $MODULO bloqueado permanentemente en boot"
			echo "[CONF] Archivo generado en: $DESTINO"
			echo "[*] Sincronizando estado de la memoria RAM..."
			if modprobe -r "$MODULO" 2>/dev/null; then
				echo "[SUCCESS] Modulo $MODULO descargado de la RAM en caliente"
			else
				echo "[INFO] El modulo $MODULO no estaba activo en la RAM o esta siendo retenido por el sistema"
			fi
		else
			echo "[ERROR] No se pudo escribir la directiva blacklist"
		fi
		;;
	ACTIVACION)
		DESTINO="/etc/modules-load.d/$MODULO.conf"
		>"$DESTINO"
		echo "$MODULO" >> "$DESTINO"
		if [[ -f "$DESTINO" ]]; then
			echo "[SUCCESS] Modulo $MODULO configurado para autocarga en el arranque"
			echo "[CONF] Archivo generado en: $DESTINO"
			echo "[*] Sincronizando estado en la memoria RAM..."
			if modprobe "$MODULO" 2>/dev/null; then
				echo "[SUCCESS] Modulo $MODULO inyectado en la RAM en caliente"
			else
				echo "[ERROR] No se pudo cargar el modulo en la RAM. Verifique con 'modinfo'"
			fi
		else
			echo "[ERROR] No se pudo escribir la directiva de carga automatica"
		fi
esac
