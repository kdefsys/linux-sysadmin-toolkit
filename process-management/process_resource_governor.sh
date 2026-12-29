#!/bin/bash
### Nombre: process_resource_governor.sh
### Autor: kdefsys
### Descripcion: En servidores de producción y entornos multiusuario, es común que ciertos procesos (como scripts mal optimizados, tareas fuera de control o ataques de denegación de
### servicio local) consuman un porcentaje desmedido de procesamiento durante tiempos prolongados. Esto degrada el rendimiento general del sistema y afecta a otros servicios críticos.
### El equipo de administración de sistemas e infraestructura requiere un demonio / servicio de patrullaje en tiempo real que supervise la actividad de la CPU y aplique políticas de
### degradación progresiva de forma automatizada: primero reduciendo la prioridad del proceso ofensivo y, si este continúa monopolizando el procesador en lecturas subsecuentes, terminando
### su ejecución de manera forzada.
### Este script en Bash funciona como un gobernador de recursos en segundo plano. Debe patrillar de forma asincrona la tabla de procesos, verificar que procesos exceden las cotas de
### consumo y tiempo fijadas por el usuario, degradar o terminar los procesos infractores segun su reincidencia y, registrar toda la actividad en un archivo de auditoria.
### Uso: sudo ./process_resource_governor.sh -u <umbral_cpu> -t <tiempo_maximo> [-d <directorio_reporte>] [-h]

function help {
	echo "El script se debe de ejecutar asi: sudo $0 -u <umbral_cpu> -t <tiempo_maximo> [-d <directorio_reporte] [-h]"
	echo "DESCRIPCION: Funciona como un monitor continuo con privilegios administrativos para vigilar el uso de CPU de los procesos"
	echo "activos, aplica degradacion progesiva (primero bajar la prioridad, luego solicitar terminacion si reincide) y registra todas"
	echo "las acciones y el conteo total en un archivo de auditoria"
	echo "   -u : Porcentaje limite de CPU. Debe ser un numero entero entre 0 y 100 (obligatorio)"
	echo "   -t : Tiempo maximo activo permitido en minutos. Debe ser un numero entero no negativo (obligatorio)"
	echo "   -d : Carpeta donde se creara o actualizara el archivo governor.log. Si no se indica, se usa el directorio actual"
	echo "   -h : Imprime esta guia"
}

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse si o si con permisos de superusuario (sudo). Saliendo del script" >&2
	exit 1
fi

DIRECTORIO="$(pwd)"
LIMITE=""
TIEMPO=""

while getopts :u:t:d:h opt; do
	case "$opt" in
		u)
		  LIMITE="$OPTARG"
		  if ! [[ "$LIMITE" =~ ^[0-9]+$ ]]; then
			echo "El valor ingresado como porcentaje limite de CPU, no es un numero. Saliendo del script" >&2
			exit 1
		  fi
		  if (( LIMITE < 0 || LIMITE > 100 )); then
			echo "El valir ingresado como porcentaje limite de CPU, no esta dentro del rango de porcentajes. Saliendo" >&2
			exit 1
		  fi
		  ;;
		t)
		  TIEMPO="$OPTARG"
		  if ! [[ "$TIEMPO" =~ ^[0-9]+$ ]]; then
                        echo "El valor ingresado como tiempo maximo activo permitido, no es un numero. Saliendo del script" >&2
                        exit 1
                  fi
		  ;;
		d)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio ingresado para el governor.log no existe. Saliendo del script" >&2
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

if [[ -z "$LIMITE" || -z "$TIEMPO" ]]; then
	echo "Algunos o todos los campos obligatorios no fueron introducidos. Saliendo del script" >&2
	exit 1
fi

total_penalizaciones=0

function salida {
	echo "El script se cerro con un total de penalizaciones de: $total_penalizaciones" >&3
	echo "Ver el reporte en ${DIRECTORIO}/governor.log"
	exec 3>&- 2>/dev/null || true
	trap -- SIGTERM SIGINT SIGHUP
	exit 0
}

TIEMPO=$(( TIEMPO * 60 )) ### Tiempo a segundos
FECHA=$(date '+%Y-%m-%d_%H-%M-%S')
REPORTE="${DIRECTORIO}/governor.log"
exec 3>>"$REPORTE"
trap salida SIGTERM SIGINT SIGHUP

echo "============================ GOBERNADOR DE RECURSOS DE CPU EN TIEMPO REAL ================================" >&3
echo "SCRIPT: process_resource_governor.sh" >&3
echo "FECHA: $FECHA" >&3
echo "HOSTNAME: $HOSTNAME" >&3
echo "USUARIO: ${SUDO_USER:-$USER}" >&3
echo "LIMITE DE CPU: $LIMITE" >&3
echo "TIEMPO ACTIVO: $TIEMPO segundos" >&3
echo "==========================================================================================================" >&3

declare -A pid_infractores
pid_script="$$"
ppid_script="$(gawk '{print $4}' /proc/$pid_script/stat)"

function evaluacion_cpu {
	local cpu="$1"
	valor="$(echo "$cpu > $LIMITE" | bc -l 2>/dev/null)"
	if [[ "$valor" == "1" ]]; then
		echo "PELIGRO"
	else
		echo "OK"
	fi
}

function evaluacion_tiempo {
	local tiempo="$1"
	if (( tiempo > TIEMPO )); then
		echo "PELIGRO"
	else
		echo "OK"
	fi
}

mostrar=0

while true; do
	### LIMPIEZA DE TABLA DE SEGUIMIENTO
	for pid in "${!pid_infractores[@]}"; do
		if ! kill -0 "$pid" 2>/dev/null; then
			unset "pid_infractores[$pid]"
		fi
	done
	mapfile -t procesos < <(ps -eo pid,ppid,pcpu,pmem,etimes,cmd --no-headers \
	| gawk -v pid_s="$pid_script" -v ppid_s="$ppid_script" 'BEGIN{OFS="|"} {
		if ($1 != pid_s && $1 != ppid_s){
			rt=""; for(i=6;i<=NF;++i) rt=(i==6 ? "" : rt " ") $i;
			print $1, $2, $3, $4, $5, rt
		}
	}')
	if [[ "$mostrar" -eq 0 ]]; then
		echo "Los procesos que vamos a analizar son: " >&3
		printf "%s\n" "${procesos[@]}" >&3
	fi
	echo "====================================================================================================================" >&3
	echo "EMPEZAMOS LA DEGRADACION DE PRIORIDAD A LOS QUE EXCEDEN EN PELIGRO" >&3
	echo "====================================================================================================================" >&3

	for registro in "${procesos[@]}"; do
		id="$(echo "$registro" | gawk -F "|" '{print $1}')"
		comando="$(echo "$registro" | gawk -F "|" '{print $6}')"
		tiempo="$(echo "$registro" | gawk -F "|" '{print $5}')"
		cantidad_cpu="$(echo "$registro" | gawk -F "|" '{print $3}')"
		evaluacion_c="$(evaluacion_cpu "$cantidad_cpu")"
		evaluacion_t="$(evaluacion_tiempo "$tiempo")"
		if [[ "$evaluacion_c" == "PELIGRO" && "$evaluacion_t" == "PELIGRO" ]]; then
			if [[ "${pid_infractores["$id"]}" != "REVISADO" ]]; then
				pid_infractores["$id"]="REVISADO"
				renice -n +19 "$id" 2>/dev/null
				echo "PID: $id  COMANDO: $comando  Se le aplico el degradando bajandolo a su prioridad minima" >&3
			else
				kill -TERM "$id"
				unset "pid_infractores[$id]"
				echo "PID: $id  COMANDO: $comando ya se le habia bajado la prioridad, pero seguia perjudicando, lo eliminamos" >&3
			fi
			total_penalizaciones=$(( total_penalizaciones + 1 ))
		fi
	done
	mostrar=$(( mostrar + 1 ))
	sleep 4
done
