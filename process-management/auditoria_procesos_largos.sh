#!/bin/bash
### Nombre: auditoria_procesos_largos.sh
### Autor: kdefsys
### Descripcion: En servidores Linux, los procesos que permanecen mucho tiempo en ejecucion o espera pueden indicar fugas de recursos,
### bloqueos o consumo sostenido de CPU/memoria. Sin embargo, los hilos internos del kernel y tareas legitimas de corta duracion no deben
### contaminar el analisis operativo
### Uso: ./auditoria_procesos_largos.sh -d <directorio_log> -m <tiempo_maximo> -c <limite_tolerancia> [-h]

function help {
	echo "El script se debe de ejecutar asi: $0 -d <directorio_log> -m <tiempo_maximo> -c <limite_tolerancia> [-h]"
	echo "   -d : Ruta donde se guardara el reporte. Si no se omite o no se especifica, debe utilizarse el directorio actual"
	echo "   -m : Tiempo maximo en minutos (obligatorio)"
	echo "   -c : Cantidad maxima de procesos largos tolerables antes de escalar a alerta operativa (obligatorio)"
	echo "   -h : Imprime esta guia"
}

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

DIRECTORIO="$(pwd)"
TIEMPO_MAXIMO=""
TOLERANCIA=""

while getopts :d:m:c:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		m)
		  TIEMPO_MAXIMO="$OPTARG"
		  if ! [[ "$TIEMPO_MAXIMO" =~ ^[0-9]+$ ]]; then
			echo "El valor ingresado como tiempo maximo no es un numero" >&2
			exit 1
		  fi
		  ;;
		c)
		  TOLERANCIA="$OPTARG"
		  if ! [[ "$TOLERANCIA" =~ ^[0-9]+$ ]]; then
			echo "El valor ingresado como tolerancia no es un numero" >&2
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

if [[ -z "$TOLERANCIA" || -z "$TIEMPO_MAXIMO" ]]; then
	echo "No hay los argumentos necesarios para empezar a ejecutar el script. Saliendo del script" >&2
	exit 1
fi

trap salida SIGTERM SIGINT SIGHUP
TIEMPO_MAXIMO=$(( TIEMPO_MAXIMO * 60 ))
FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="${DIRECTORIO}/reporte_procesos_largos_${HOSTNAME}_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"
echo "============================================= REPORTE DE PROCESOS LARGOS ===========================================" >&3
echo "SCRIPT: auditoria_procesos_largos.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: $USER" >&3
echo "FECHA: $FECHA" >&3
echo "TIEMPO MAXIMO: $TIEMPO_MAXIMO segundos" >&3
echo "TOLERANCIA: $TOLERANCIA" >&3
echo "====================================================================================================================" >&3

SCRIPT="$(basename "$0")"

mapfile -t procesos < <(ps -eo pid,ppid,uid,etimes,start,pcpu,pmem,stat,cmd --no-header \
	| gawk -v lim="$TIEMPO_MAXIMO" -v script="$SCRIPT" 'BEGIN{OFS="\t"} $8~/^(R|S|D)/ && $4 > lim && $9!~/^\[.*\]$/ && $0!~script{
		rt="";for(i=9;i<=NF;++i) rt=(i==9 ? "" : rt " ") $i;
		print $1, $2, $3, $4, $5, $6, $7, $8, rt
	}')
CANTIDAD="${#procesos[@]}"
if (( CANTIDAD == 0 )); then
	echo "[OK] No hay procesos con esas condiciones de tiempo maximo de ejecucion o de espera" >&3
else
	echo "Los procesos con esas condiciones de tiempo maximo de ejecucion y de espera son: " >&3
	echo -e "PID\t\tPPID\t\tUID\t\tTIEMPO\t\tCOMIENZO\t\tCPU\t\tMEM\t\tESTADO\t\tCOMANDO\n" >&3
	printf "%s\n" "${procesos[@]}" >&3
	echo "===================================================================================================================" >&3
	echo "Se encontraron $CANTIDAD procesos largos" >&3
	if (( CANTIDAD <= TOLERANCIA )); then
		echo "[OBSERVACION]" >&3
	else
		echo "[ALERTA OPERATIVA]" >&3
	fi
fi

exec 3>&-
echo "Script finalizado con exito. Ver el reporte en $REPORTE"
