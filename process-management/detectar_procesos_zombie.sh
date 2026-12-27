#!/bin/bash
### Nombre: detectar_procesos_zombie.sh
### Autor: kdefsys
### Descripcion: Los procesos Zombie no consumen tiempo en CPU ni memoria activa, pero mantienen ocupadas entradas en la tabla
### de procesos del sistema. Una acumulacion sostenida especialmente si proviene de uno o pocos procesos padre puede agotar los
### identificadores disponibles y degradar la estabilidad del servidor
### USO: ./detectar_procesos_zombie.sh -d <directorio_del_log> -s <umbral_de_alerta> [-h]

function help {
	echo "El script se debe de ejecutar asi: $0 -d <directorio_del_log> -s <umbral_de_alerta> [-h]"
	echo "DESCRIPCION: Audita el sistema en busca de procesos zombie (procesos finalizados cuyo padre aun no ha recolectado"
	echo "su estado de salida), genera un reporte cronologico en disco y evalua el nivel de riesgo operativo frente a un umbral"
	echo "   -d : Directorio donde se guardara el reporte. Si no se introduce se asume que es el directorio actual"
	echo "   -s : Cantidad maxima tolerable de zombies. Tiene que ser un numero entero"
	echo "   -h : Imprime esta guia"
}

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

trap salida SIGTERM SIGINT SIGHUP
DIRECTORIO="$(pwd)"
UMBRAL=""

while getopts :d:s:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado para guardar el reporte no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		s)
		  UMBRAL="$OPTARG"
		  if ! [[ "$UMBRAL" =~ ^[0-9]+$ ]]; then
			echo "El valor del umbral ingresado no es un numero entero. Saliendo del script" >&2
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

if [[ -z "$UMBRAL" ]]; then
	echo "No se introdujo un valor de umbral, asi que no podemos ejecutar el script" >&2
	exit 1
fi

DIRECTORIO="$(realpath "$DIRECTORIO")"
FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="${DIRECTORIO}/zombies_${HOSTNAME}_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"

echo "============================================== PROCESOS ZOMBIES ==========================================" >&3
echo "SCRIPT: detectar_procesos_zombie.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "FECHA: $FECHA" >&3
echo "DIRECTORIO DEL LOG: $DIRECTORIO" >&3
echo "UMBRAL LIMITE: $UMBRAL" >&3
echo "===========================================================================================================" >&3

mapfile -t procesos_zombies < <(ps -eo pid,ppid,uid,stat,start,cmd --no-header \
	| gawk 'BEGIN{OFS="|"} $4~/^Z/{r="";for(i=6;i<=NF;++i) r=(i==6 ? "" : r " ") $i; print $1, $2, $3, $4, $5, r}')
CANTIDAD="${#procesos_zombies[@]}"
if (( CANTIDAD == 0 )); then
	echo "No hay procesos zombies en el sistema" >&3
else
	echo "Si encontramos procesos zombies en el sistema" >&3
	printf "PID\t\tPPID\t\tUID\t\tSTAT\t\tSTART\t\tCMD\n" >&3
	printf "%s\n" "${procesos_zombies[@]}" | tr "|" "\t" >&3
	gawk -F "|" -v umbral="$UMBRAL" -v registro="$REPORTE" '{
		conteo[$2]++
	}END{
		total=0
		for(indice in conteo){
			total=total + conteo[indice]
			if(conteo[indice] >= 1 && conteo[indice] <=4)estado="OBSERVACION"
			else if(conteo[indice] >=5 && conteo[indice] <=19) estado="ADVERTENCIA"
			else estado="INCIDENTE"
			printf "PPID: %s       CANTIDAD: %s    ESTADO: %s \n", indice, conteo[indice], estado >> registro
		}
		if(total > umbral) print "[ALERTA] La cantidad de procesos zombies en el sistema excede al umbral" >> registro
		else print "[OK] La cantidad de procesos zombies en el sistema esta dentro de lo esperado" >> registro
	}' < <(printf "%s\n" "${procesos_zombies[@]}")
fi

exec 3>&-
echo "Script finalizo con exito. Ver el reporte en $REPORTE"
