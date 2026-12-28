#!/bin/bash
### Nombre: monitoreo_cpu_memoria.sh
### Autor: kdefsys
### Descripcion: En entornos de producción, el consumo desmedido de recursos por parte de un solo proceso puede desestabilizar el servidor completo. Para prevenir caídas de servicio,
### el equipo de operaciones requiere una herramienta de auditoría automatizada que analice la tabla de procesos en tiempo real, identifique aquellos que sobrepasen umbrales de uso
### de CPU o Memoria RAM predefinidos, y los clasifique dinámicamente según la severidad del exceso.
### Este script recibe parametros de tolerancia de recursos (CPU y Memoria), audita los procesos activos en el sistema descartando la propia ejecucion de la auditoria, evala la
### severidad del consumo de cada proceso mediante el uso de calculo con decimales, suma el impacto total de los procesos excedidos y guarda los hallazgos ordenados en un reporte de
### salida.
### Uso: ./monitoreo_cpu_memoria.sh [-d <directorio_salida>] -m <umbral_memoria> -p <umbral_cpu> [-h]

function help {
	echo "El script debe de ejecutarse asi: $0 -d <directorio_salida> -m <umbral_memoria> -p <umbral_cpu> [-h]"
	echo "DESCRIPCION: Audita los procesos activos del sistema en tiempo real, detecta aquellos que superen umbrales porcentuales de"
	echo "CPU o memoria RAM (excluyendo la propia ejecucion de la auditoria), clasifica la severidad de cada hallazgo con precision"
	echo "decimal, calcula el impacto acumulado y guarda un reporte ordenado en disco"
	echo "   -d : Ruta donde se guardara el reporte. Si se omite, debe usarse el directorio de trabajo actual"
	echo "   -m : Umbral maximo permitido de memoria RAM en porcentaje (obligatorio)"
	echo "   -p : Umbral maximo permitido de CPU en porcentaje (obligatorio)"
	echo "   -h : Imprime esta guia"
}

DIRECTORIO="$(pwd)"
UMBRAL_MEM=""
UMBRAL_CPU=""

while getopts :d:m:p:h opt; do
	case "$opt" in
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		m)
		  UMBRAL_MEM="$OPTARG"
		  if ! [[ "$UMBRAL_MEM" =~ ^[0-9]+$ ]]; then
			echo "El valor ingresado como umbral de memoria RAM no es un numero entero" >&2
			exit 1
		  fi
		  if (( UMBRAL_MEM < 0 || UMBRAL_MEM > 100 )); then
			echo "El valor ingresado como umbral de memoria RAM no esta dentro del rango de porcentaje" >&2
			exit 1
		  fi
		  ;;
		p)
		  UMBRAL_CPU="$OPTARG"
		  if ! [[ "$UMBRAL_CPU" =~ ^[0-9]+$ ]]; then
                        echo "El valor ingresado como umbral de cpu no es un numero entero" >&2
                        exit 1
                  fi
		  if (( UMBRAL_CPU < 0 || UMBRAL_CPU > 100 )); then
			echo "El valor ingresado por umbral de cpu, no esta dentro del rango de porcentaje" >&2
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

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	trap -- SIGTERM SIGINT SIGHUP
	exit 1
}

if [[ -z "$UMBRAL_MEM" || -z "$UMBRAL_CPU" ]]; then
	echo "No hay datos suficientes para los umbrales. Saliendo del script" >&2
	exit 1
fi

function clasificacion_umbral {
	local dato="$1"
	local indice="$2"
	local UMBRAL=""
	if (( indice == 1 )); then
		UMBRAL="$UMBRAL_CPU"
	else
		UMBRAL="$UMBRAL_MEM"
	fi
	local media="$(echo "$UMBRAL * 1.5" | bc -l)"
	if [[ $(echo "$dato <= $UMBRAL" | bc -l 2>/dev/null) -eq 1 ]]; then
		echo "[OK]"
	elif [[ $(echo "$dato > $UMBRAL && $dato <= $media" | bc -l 2>/dev/null) -eq 1 ]]; then
		echo "[OBSERVACION]"
	else
		echo "[CRITICO]"
	fi
}

CANTIDAD_CPU=0
CANTIDAD_MEM=0

function total {
	local -n arreglo=$1
	local cpu
	local mem
	for registro in "${arreglo[@]}"; do
		cpu="$(echo "$registro" | gawk -F "|" '{print $3}')"
		mem="$(echo "$registro" | gawk -F "|" '{print $4}')"
		CANTIDAD_CPU=$(echo "$CANTIDAD_CPU + $cpu" | bc -l)
		CANTIDAD_MEM=$(echo "$CANTIDAD_MEM + $mem" | bc -l)
	done
}

DIRECTORIO="$(realpath "$DIRECTORIO")"
FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="${DIRECTORIO}/cpu_mem_monitor_${HOSTNAME}_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT SIGHUP

echo "========================================== MONITOREO CPU Y MEMORIA CON UMBRALES ============================================" >&3
echo "SCRIPT: monitoreo_cpu_memoria.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "FECHA: $FECHA" >&3
echo "USUARIO: $USER" >&3
echo "UMBRAL_CPU: $UMBRAL_CPU" >&3
echo "UMBRAL_MEM: $UMBRAL_MEM" >&3
echo "============================================================================================================================" >&3

pid_script="$$"
mapfile -t procesos < <(ps -eo pid,ppid,pcpu,pmem,etimes,cmd --no-header \
	| gawk -v pid_script="$pid_script" 'BEGIN{OFS="|"} $1 != pid_script{
	  r="";for(i=6;i<=NF;++i) r=(i==6 ? "" : r " ") $i; print $1, $2, $3, $4, $5, r
	}' \
	| while IFS="|" read -r pid ppid pcpu pmem etimes cmd; do
	   estado_cpu="$(clasificacion_umbral "$pcpu" "1")"
	   estado_mem="$(clasificacion_umbral "$pmem" "2")"
	   if [[ "$estado_cpu" != "[OK]" || "$estado_mem" != "[OK]" ]]; then
		echo "$pid|$ppid|$pcpu|$pmem|$etimes|$cmd|$estado_cpu|$estado_mem"
	   fi
	  done)

CANTIDAD="${#procesos[@]}"
if (( CANTIDAD == 0 )); then
	echo "No hay procesos que alteren sus umbrales" >&3
else
	echo "Si hay procesos que alteren sus umbrales. Estos son:" >&3
	echo -e "PID\t\tPPID\t\tCPU\t\tMEM\t\tTIME\t\tCMD\t\tESTADO CPU\t\tESTADO MEM" >&3
	printf "%s\n" "${procesos[@]}" | LC_ALL=C sort -t "|" -k 3,3nr -k 4,4nr | gawk -F "|" 'BEGIN{OFS="\t"} {print $1, $2, $3, $4, $5, $6, $7, $8}' >&3
	echo "========================================================================================================================" >&3
	total procesos
	echo "El total de CPU es: $CANTIDAD_CPU" >&3
	echo "El todal de MEMORIA RAM es: $CANTIDAD_MEM" >&3
fi

exec 3>&-
echo "Script concluido con exito. Ver el reporte en $REPORTE"
