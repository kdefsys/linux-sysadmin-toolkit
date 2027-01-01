#!/bin/bash
#### Nombre: scsi_storage_auditor.sh
### Autor: kdefsys
### Descripcion: En el centro de datos de la empresa, los servidores Linux están conectados a una red SAN (Storage Area Network) desde la cual reciben constantemente LUNs
### (Logical Unit Numbers) de almacenamiento presentados desde cabinas externas.
### El equipo de Auditoría y Ciberoperaciones ha detectado que varios administradores cometen el error de montar o configurar el almacenamiento basándose en nombres de dispositivos
### tradicionales y volátiles (como /dev/sdb o /dev/sdc). Esto ha provocado incidentes graves de caídas de servicio (outages) tras los reinicios de los servidores, debido a que el
### orden de inicialización de los discos en el bus SCSI no es determinista y los nombres de bloque pueden cambiar dinámicamente.
### Este script actua como una herramienta de inspeccion en caliente y audita forense para alamcenaniento SCSI/SAN. El script analiza un dispositivo de bloque especifico ingresado
### como argumento y genera un reporte tecnico dividido en 3 fases de diagnostico.
###Uso: sudo ./scsi_storage_auditor.sh -b <nombre_dispositivo_bloque> [-h]

function help {
	echo "El script debe de ejecutarse asi: sudo $0 -b <nombre_dispositivo_bloque> [-h]"
	echo "DESCRIPCION: Inspecciona un dispositivo de bloque especifico conectado a un entorno SCSI/SAN y genera un reporte tecnico"
	echo "dividido en tres fases: direccionamiento jerarquico, telemetria desde el arbol virtual del kernl y descubrimiento de"
	echo "identificadores persistentes"
	echo "   -b : Nombre del dispositivo de bloque de referencia"
	echo "   -h : Imprime esta guia"
}

if [[ "$EUID" -ne 0 ]]; then
	echo "El script si o si debe de ejecutarse con permiso de superusuario (sudo)" >&2
	exit 1
fi

dispositivo=""

while getopts :b:h opt; do
	case "$opt" in
		b)
		  dispositivo="/dev/$OPTARG"
		  if [[ ! -b "$dispositivo" ]]; then
			echo "El dispositivo ingresado no existe. Saliendo del script" >&2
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

if [[ -z "$dispositivo" ]]; then echo "No se introdujo el dispositivo de bloque. Saliendo del script" >&2; exit 1; fi

echo "=================================================================================================="
echo "FASE 01: DIRECCIONAMIENTO JERARQUICO SCSI (HCTL)"
echo "=================================================================================================="
echo "Direccion HCTL del dispositivo $dispositivo: "

gawk -v dis="$dispositivo" '{
	split($1,arreglo,":")
	printf "Host Adapter: %s]\n", arreglo[1]
	printf "Bus/Channel: [%s]\n", arreglo[2]
	printf "Target ID: [%s]\n", arreglo[3]
	printf "LUN [%s\n", arreglo[4]
}' < <(lsscsi 2>/dev/null | grep -i "$dispositivo")

echo "==================================================================================================="
echo "FASE 02: TELEMETRIA DESDE EL SISTEMA DE ARCHIVOS VIRTUAL"
echo "==================================================================================================="
echo "Telemetria virtual cn /sys/"
echo "Disposivito: $dispositivo"
echo "==================================================================================================="

ruta_dispositivo="/sys$(udevadm info -q path -n "$dispositivo")"
modelo="$(cat "$ruta_dispositivo"/device/model)"
capacidad_sectores="$(cat "${ruta_dispositivo}"/size)"
if [[ "$(cat "${ruta_dispositivo}"/queue/rotational)" -eq 1 ]]; then
	naturaleza="[MECANICO/HDD]"
elif [[ "$(cat "${ruta_dispositivo}"/queue/rotational)" -eq 0 ]]; then
	naturaleza="[SSD/FLASH]"
else
	naturaleza="[OTRA]"
fi

echo "Ruta en sys: $ruta_dispositivo"
echo "Modelo: $modelo"
echo "Capacidad_sectores: $capacidad_sectores"
echo "Naturaleza: $naturaleza"

echo "==================================================================================================="
echo "FASE 03: ENLACES PERSISTENTES INMUNE A REINICIOS"
echo "==================================================================================================="
echo "-> Rutas detectadas en /dev/disk/by-id:"
base="$(basename "$dispositivo")"

ls -l /dev/disk/by-id | grep -iE "$base" | gawk '{print "	 -> /dev/disk/by-id/" $9}'

echo "[+] scsi_storage_auditor.sh finalizada con exito."
