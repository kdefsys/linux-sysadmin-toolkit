#!/bin/bash
### Nombre: thread_leak_watchdog.sh
### Autor: kdefsys
### Descripcion: En entornos de servidores que ejecutan aplicaciones concurrentes de alto rendimiento (servidores web, microservicios en contenedores, bases de datos o scripts mal
### optimizados), pueden surgir errores de programación conocidos como fugas de hilos (thread leaks).
### Cuando una aplicación comienza a generar hilos de ejecución de manera descontrolada sin liberarlos, la cantidad de tareas activas por proceso (NLWP o Number of Light Weight Processes)
### se dispara. Aunque el consumo total de CPU o memoria RAM parezca moderado al principio, agotar el límite de hilos permitidos por usuario o por el sistema operativo (kernel.threads-max
### o max user processes) puede provocar la caída total del servidor al impedir la creación de nuevos procesos (incluso bloqueando el acceso por SSH).
### El equipo de infraestructura requiere un script en Bash que funcione como un monitor especializado en la concurrencia de hilos para detectar y reportar procesos anómalos antes de
### que colapsen el sistema.
### Desarrollar un script en Bash de monitoreo continuo que inspeccione la tabla de procesos del sistema enfocándose en la cantidad de hilos activos por proceso, valide contra un
### umbral de tolerancia configurable, descarte hilos del kernel y procesos protegidos mediante una lista blanca, y registre un reporte de auditoría detallado con clasificaciones de
### severidad.
### Uso: sudo ./thread_leak_watchdog.sh -t <umbral_maximo_hilos> [-d <directorio_salida>] -f <ruta_lista_blanca> [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse si o si con permisos de superusuario (sudo)." >&2
	exit 1
fi

function help {
	echo "El script debe de ejecutarse asi: sudo $0 -t <umbral_maximo_hilos> -d <directorio_salida> -f <ruta_lista_blanca> [-h]"
	echo "DESCRIPCION: Vigila de forma continua la cantidada de hilos (NLWP) por proceso, excluye hilos del kernel, el propio monitor"
	echo "y entradas de lista blanca, clasifica cada proceso frente a un umbral configurable y escribe un reporte de auditoria"
	echo "   -t : Numero entero no negativo que define el limite maximo de hilos (NLWP) considerado normal (OBLIGATORIO)"
	echo "   -d : Directorio donde se creara el archivo reporte_thread_<FECHA>.log. Si no se inidca, el directorio actual (OPCIONAL)"
	echo "   -f : Ruta a un archivo existente con procesos o identificadores exentos de la auditoria (OBLIGATORIO)"
	echo "   -h : Imprime esta guia"
}

DIRECTORIO="$(pwd)"
UMBRAL=""
RUTA=""

while getopts :t:d:f:h opt; do
	case "$opt" in
		t)
		  UMBRAL="$OPTARG"
		  if ! [[ "$UMBRAL" =~ ^[0-9]+$ ]]; then
			echo "El valor ingresado como umbral no es un numero entero. Saliendo del scrip" >&2
			exit 1
		  fi
		  ;;
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		f)
		  RUTA="$OPTARG"
		  if [[ ! -f "$RUTA" ]]; then
			echo "La ruta ingresada de la lista blanca, no existe. Saliendo del script" >&2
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

if [[ -z "$UMBRAL" || -z "$RUTA" ]]; then
	echo "Valores obligatorios no intrucidos. Saliendo del script" >&2
	exit 1
fi

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')

function salida {
	exec 3>&- 2>/dev/null || true
	echo "Salida de emergencia activada" >&2
	echo "Ver el reporte en: ${DIRECTORIO}/reporte_thread_${FECHA}.log"
	exit 0
}

DIRECTORIO="$(realpath "$DIRECTORIO")"
REPORTE="${DIRECTORIO}/reporte_thread_${FECHA}.log"
>"$REPORTE"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT SIGHUP

echo "============================================ AUDITORIA DE HILOS POR PROCESOS ==============================================" >&3
echo "SCRIPT: thread_leak_watchdog.sh" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "FECHA: $FECHA" >&3
echo "UMBRAL: $UMBRAL" >&3
echo "RUTA_LISTA_BLANCA: $RUTA" >&3
echo "===========================================================================================================================" >&3

pid_script="$$"
ppid_script="$(gawk '{print $4}' /proc/${pid_script}/stat)"

function verificar_lista_blanca {
	local pid="$1"
	local comando=""
	[[ -r "/proc/$pid/comm" ]] && comando=$(<"/proc/$pid/comm")

	if grep -qxE "($pid|$comando)" "$RUTA" 2>/dev/null; then
		return 0
	fi
	return 1
}

function estados {
	local numero_hilos="$1"
	if (( numero_hilos <= UMBRAL )); then
		echo "[OK]"
	elif (( numero_hilos > UMBRAL && numero_hilos <= UMBRAL * 2 )); then
		echo "[OBSERVACION]"
	else
		echo "[CRITICO]"
	fi
}

while true; do
	mapfile -t procesos < <(ps -eo pid,ppid,uid,stat,nlwp,cmd --no-headers \
	| gawk -v pid_s="$pid_script" -v ppid_s="$ppid_script" 'BEGIN{OFS="|"} $6!~/^\[.*\]$/{
		if($1!=pid_s && $1!=ppid_s){
			rt="";for(i=6;i<=NF;++i) rt=(i==6 ? "" : rt " ") $i;
			print $1, $2, $3, $4, $5, rt
		}
	}')
	CANTIDAD="${#procesos[@]}"
	if [[ -z "${procesos[@]}" || "$CANTIDAD" -eq 0 ]]; then
		echo "En esta pasada no hubo procesos" >&3
	else
		while IFS="|" read -r pid ppid uid stat nlwp cmd; do
			if ! verificar_lista_blanca "$pid" 2>/dev/null; then
				estado_hilo="$(estados "$nlwp")"
				echo "-----------------------------------------------------------------------------------" >&3
				echo "PID: $pid  PPID: $ppid  UID: $uid  STAT: $stat  NLWP: $nlwp  COMANDO: $cmd  ESTADO: $estado_hilo " >&3
				echo "-----------------------------------------------------------------------------------" >&3
			fi
		done < <(printf "%s\n" "${procesos[@]}")
	fi
	sleep 2
done
