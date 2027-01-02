#!/bin/bash
###Nombre: usb_security_guard.sh
###Autor: kdefsys
###Descripcion: En la infraestructura de la empresa, la fuga de información sensible (Data Loss Prevention - DLP) y la inyección de vectores de ataque físicos mediante memorias USB
###(como BadUSB o ejecuciones no autorizadas) representan un riesgo de alta prioridad.
###El equipo de SOC (Security Operations Center) y Ciberseguridad necesita un mecanismo de auditoría en caliente para inspeccionar cualquier dispositivo de bloques que se conecte a
###los equipos de la red. Se requiere distinguir inmediatamente si un disco es parte de la infraestructura interna fija del sistema o si se trata de un medio extraíble que deba ser
###rastreado, extrayendo sus credenciales únicas de hardware para su posterior integración con el sistema SIEM (Security Information and Event Management).
###Este script actua como un sensor de auditoria y telemetria de hardware extraible. El scrtipt recibe como argumento el nombre de un dispositivo de bloque (ejemplo sdb, sdc) y
###determina su naturaleza, origen de bus y firma forense de fabricante.
###Uso: sudo ./usb_security_guard.sh -b <nombre_del_dispositivo> [-h]

function help {
	echo "El script debe de ejecutarse asi: sudo $0 -b <nombre_del_dispositivo> [-h]"
	echo "DESCRIPCION: Actua como sensor en caliente para dispositivos de bloque. El script distinguie si el dispositivo es"
	echo "fijo o extraible, rastrea su ubicacion en el subsistema de buses (enfocado en USB) y extrae identificadores forenses de"
	echo "hardware (fabricante, producto y numero de serie) para su posterior integracion con un sistema SIEM"
	echo "   -b : Nombre del disposivito a inspeccionar"
	echo "   -h : Imprime esta guia"
}

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse si o si con permisos de superusuario (sudo). Saliendo del script" >&2
	exit 1
fi

dispositivo=""

while getopts :b:h opt; do
	case "$opt" in
		b)
		  dispositivo="/dev/$OPTARG"
		  [[ ! -b "$dispositivo" ]] && { echo "El dispositivo ingresado no existe. Saliendo del script" >&2; exit 1; }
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

if [[ -z "$dispositivo" ]]; then echo "No se ingreso el nombre del dispositivo. Saliendo del script" >&2; exit 1; fi

echo "==========================================================================================================="
echo "FASE 01: IDENTIFICACION DE LA NATURALEZA (FIJO vs EXTRAIBLE)"
echo "==========================================================================================================="
echo "Identificando la naturaleza del dispositivo"
ruta_dispositivo="/sys$(udevadm info -q path -n "$dispositivo")"
if [[ -f "${ruta_dispositivo}/removable" ]]; then
	if [[ "$(cat "${ruta_dispositivo}"/removable)" -eq 0 ]]; then
		echo "[OK] Es un dispositivo fijo interno, pertenece a la infraestructura y no requiere acciones de contencion"
		exit 0
	else
		echo "[ALERTA] Es un dispositivo extraible o memoria pendrive"
	fi
else
	echo "[-] El archivo removable no existe para el dispositivo"
	exit 1
fi

echo "==========================================================================================================="
echo "FASE 02: RASTREO DEL BUS PADRE Y JERARQUIA FISICA (SOLO EXTRAIBLES)"
echo "==========================================================================================================="

coincide_bus="$(echo "$ruta_dispositivo" | grep -i "USB")"
if [[ -n "$coincide_bus" ]]; then
	echo " -> Bus detectado: Subsistema de transferencia USB."
	echo " -> Interfaz del kernel en RAM: $ruta_dispositivo"
	parte="$(echo "$ruta_dispositivo" | gawk -F "/" '{
		for(i=1;i<=NF;++i){
			if($i ~ .*(usb|USB).*){
				print $i
				break
			}
		}
	}')"
	echo " -> Puerto de conexion fisica: Controlador Maestro $parte"

else
	echo " -> Bus no detectado"
fi

echo "==========================================================================================================="
echo "FASE 03: CREDENCIALES FORENSES DE HARDWARE (SOLO EXTRAIBLES)"
echo "==========================================================================================================="

ID_VENDEDOR=$(udevadm info -a -n "$dispositivo" | grep -m1 -i "ATTRS{idVendor}" | gawk -F '"' '{print $2}')
ID_PRODUCTO=$(udevadm info -a -n "$dispositivo" | grep -m1 -i "ATTRS{idProduct}"| gawk -F '"' '{print $2}')
ID_SERIE=$(udevadm info -a -n "$dispositivo" | grep -m1 -i "ATTRS{serial}"| gawk -F '"' '{print $2}')

if [[ -z "$ID_VENDEDOR" ]]; then

	ID_VENDEDOR="$(udevadm info -q property -n "$dispositivo" | grep -i "ID_VENDOR_ID" | gawk -F "=" '{print $2}')"
	ID_PRODUCTO="$(udevadm info -q property -n "$dispositivo" | grep -i "ID_MODEL_ID" | gawk -F "=" '{print $2}')"
	ID_SERIE="$(udevadm info -q property -n "$dispositivo" | grep -i "ID_SERIAL_SHORT" | gawk -F "=" '{print $2}')"

fi

echo " -> Firma del Fabricante (Vendendor ID): ${ID_VENDEDOR:-Desconocido}"
echo " -> Identificador del producto (Product ID): ${ID_PRODUCTO:-Desconocido}"
echo " -> Numero de Serie de Fabrica: ${ID_SERIE:-Desconocido}"

echo "Reporte de auditoria USB generado"
