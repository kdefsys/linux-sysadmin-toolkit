#!/bin/bash
### Nombre: pci_network_monitor.sh
### Autor: kdefsys
### Descripcion: En una auditoría de seguridad física, el equipo de respuesta a incidentes sospecha que un atacante o empleado descontento está conectando tarjetas de red no
### autorizadas (adaptadores Ethernet PCIe dedicados, interfaces USB-to-Ethernet o tarjetas Wi-Fi M.2/PCIe) en los servidores para crear puertas traseras físicas (out-of-band
### management) o puentear la segmentación de red empresarial.
### Este script analiza una interfaz de red especifica pasada como parametro ( por ejemplo eth0, wlan0, enp3s0 y eth1 ) y valida si la tarjeta esta conectada mediante un bus PCI/PCIe
### o USB, extrayendo su telemetria directamente del hardware.
### Uso: sudo ./pci_network_monitor.sh -i <interfaz_de_red> [-h]

function help {
	echo "El script debe de ejecutarse asi: sudo $0 -i <interfaz_de_red> [-h]"
	echo "DESCRIPCION: Inspecciona una interfaz de red especifica para determinar si corresponde a un adaptador fisico conectado"
	echo "por bus PIC/PCIe, un adaptador USB (posible vector de fuga o puerta trasera fisica) o una interfaz virtual. Para los"
	echo "dispositivos fisicos detectados, extrae su telemetria de hardware (MAC, ubicacion en bus, driver e identificadores de"
	echo "fabricante/producto) y emitir una clasificacion final de seguridad"
	echo "   -i : Interfaz de red a analizar"
	echo "   -h : Imprime esta guia"
}

if [[ "$EUID" -ne 0 ]]; then
	echo "El script si o si debe de ejecutarse con permiso de superusuario (sudo). Saliendo del script" >&2
	exit 1
fi

red=""

while getopts :i:h opt; do
	case "$opt" in
		i)
		  red="$OPTARG"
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

ruta_red="/sys/class/net/$red"

if [[ ! -d "$ruta_red" ]]; then
	echo "La interfaz de red no tiene directorio en /sys/class/net." >&2
	exit 1
fi

echo "==================================================================================================="
echo "FASE 01: IDENTIFIACION DEL BUS DE CONEXION"
echo "==================================================================================================="

enlace="$(readlink -f "$ruta_red")"

if echo "$enlace" | grep -qi "pci" 2>/dev/null; then
	if echo "$enlace" | grep -qi "usb" 2>/dev/null; then
		BUS="USB Bus"
	else
		BUS="PCI Express"
	fi
elif echo "$enlace" | grep -qi "usb" 2>/dev/null; then
	BUS="USB Bus"
elif echo "$enlace" | grep -qi "virtual" 2>/dev/null; then
	BUS="Virtual"
	exit 0
fi

echo "==================================================================================================="
echo "FASE 02: INSPECCION Y EXTRACCION DE ATRIBUTOS DE HARDWARE solo para PCIs o USB"
echo "==================================================================================================="

echo " -> Estado: Dispositivo fisico detectado"
DIRECCION_MAC="$(cat "${ruta_red}"/address)"
ruta_driver="$(readlink -f "${ruta_red}"/device/driver)"
if [[ -n "$ruta_driver" ]]; then
	DRIVER="$(basename "$ruta_driver")"
else
	DRIVER="$(udevadm info -q property -p "$ruta_red" | grep "ID_NET_DRIVER" | cut -d "=" -f 2)"
fi

ID_VENDOR="$(udevadm info -q property -p "$ruta_red" | grep "ID_VENDOR_ID" | cut -d "=" -f 2)"
ID_DEVICE="$(udevadm info -q property -p "$ruta_red" | grep "ID_MODEL_ID" | cut -d "=" -f 2)"
RUTA_DEV="${ruta_red}/device"
if [[ -z "$ID_VENDOR" && -f "${RUTA_DEV}/vendor" ]]; then
	ID_VENDOR="$(cat "${RUTA_DEV}/vendor")"
fi
if [[ -z "$ID_DEVICE" ]]; then
	if [[ -f "${RUTA_DEV}/device" ]]; then
		ID_DEVICE="$(cat "${RUTA_DEV}/device")"
	elif [[ -f "${RUTA_DEV}/idProduct" ]]; then
		ID_DEVICE="$(cat "${RUTA_DEV}/idProduct")"
	fi
fi
UBICACION_BUS="$(basename "$(readlink -f "${RUTA_DEV}")")"
echo "-> Direccion MAC permanente: ${DIRECCION_MAC:-Desconocida}"
echo "-> Bus de conexion: $BUS ($UBICACION_BUS)"
echo "-> Driver del kernel en uso: ${DRIVER:-Desconocido}"
echo "-> Vendor ID: ${ID_VENDOR:-Desconocido}"
echo "-> Device/Product ID: ${ID_DEVICE:-Desconocido}"

echo "==================================================================================================="
echo "FASE 03: ALERTA DE AUDITORIA"
echo "==================================================================================================="

if [[ "$BUS" == *"USB"* ]]; then
	echo "[ALERTA DE SEGURIDAD]: Interfaz de red extraible/USB detectado."
else
	echo "[INFO]: Interfaz de red fija integrada/PCIe"
fi
