#!/bin/bash
### Nombre: kernel_dependency_cascade_analyzer.sh
### Autor: kdefsys
### Descripcion: En la gestión de incidentes de seguridad o en tareas de optimización de sistemas, remover un módulo del kernel crítico o sospechoso suele fallar porque otros módulos
### dependen de él para funcionar. Intentar remover directamente un módulo "raíz" provocará errores de recurso ocupado o dependencias retenidas.
### Uso: sudo ./kernel_dependency_cascade_analyzer.sh -m <modulo> [-h]

if [[ "$EUID" -ne 0 ]]; then
	echo "El script debe de ejecutarse con permisos de superusuario (sudo)" >&2
	exit 1
fi

function help {
	echo "El script debe de ejecutarse asi: sudo $0 -m <modulo> [-h]"
	echo "DESCRIPCION: Analiza el modulo del kernel recibido por linea de comandos antes de intentar retirarlo de memoria."
	echo "Cuando el modulo este activo en la RAM, el script debe de inspeccionar sus metadatos, identificar que otros modulos"
	echo "dependen de el, planificar y ejecutar una descarga en cascada (primero los dependientes y luego el objetivo) y abortar"
	echo "de forma limpia si alguno bloquea el proceso. Si el modulo no esta cargado, debe diagnosticar su presencia en disco y sus"
	echo "prerrequisitos"
	echo "   -m : Modulo a analizar"
	echo "   -h : Imprime esta guia"
}

MODULO=""

while getopts :m:h opt; do
	case "$opt" in
		m)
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

if [[ -z "$MODULO" ]]; then echo "No se introdujo el modulo. Saliendo del script" >&2; exit 1; fi

echo "============================ DEPENDENCIAS DE MODULOS DEL KERNEL EN CASCADA ==========================="
echo "SCRIPT: kernel_dependency_cascade_analyzer.sh"
echo "HOSTNAME: $HOSTNAME"
echo "USUARIO: ${SUDO_USER:-$USER}"
echo "FECHA: $(date '+%Y-%m-%d_%H-%M-%S')"
echo "MODULO: $MODULO"
echo "======================================================================================================"
echo "[+] Iniciando Analizador Dinamico de modulos del kernel"
echo "[*] Analizando el modulo objetivo: $MODULO"
echo "[+] FASE 01: Inspeccion de Metadatos y Dependencias en RAM"
echo "======================================================================================================"

if lsmod 2>/dev/null | gawk '{print $1}' | grep -qxi "$MODULO" 2>/dev/null; then
	ruta_disco="$(modinfo -F filename "$MODULO")"
	autor="$(modinfo -F author "$MODULO")"
	echo "		-> Estado en RAM:	[CARGADO]"
	echo "		-> Ruta en disco:	<${ruta_disco}>"
	echo "		-> Autor:		<${autor}>"
	mapfile -t dependientes < <(lsmod 2>/dev/null | gawk -v mod="$MODULO" '{
		if ( tolower($1) == tolower(mod) ){
			if ($4 == "" || $4 == "-") next
			n = split($4, arreglo_dependencias, ",")
			for (i = 1; i <= n; i++) {
				if (arreglo_dependencias[i] != "" && arreglo_dependencias[i] != "-") {
					print arreglo_dependencias[i]
				}
			}
		}
	}')
	CANTIDAD="${#dependientes[@]}"
	if (( CANTIDAD == 0 )); then
		echo "		-> Dependientes: No tiene"
	else
		echo "		-> Dependientes: ${dependientes[*]}"
	fi
	echo "======================================================================================================"
	echo "[+] FASE 02: Ejecutando Descara en cascada"
	echo "======================================================================================================"
	if (( CANTIDAD > 0 )); then
		echo "[TREE] Secuencia calculada de remocion"
		numeracion=1
		for dependiente in "${dependientes[@]}"; do
			printf "    %s.   %s\n" "$numeracion" "$dependiente"
			numeracion=$(( numeracion + 1 ))
		done
		printf "    %s.  %s\n (OBJETIVO)" "$numeracion" "$MODULO"
		numeracion=0
		salida=0
		for dependiente in "${dependientes[@]}"; do
			numeracion=$(( numeracion + 1 ))
			echo "[*] Intentando remover dependiente ($numeracion/$CANTIDAD): $dependiente"
			if modprobe -r "$dependiente" 2>/dev/null; then
				echo "[SUCCESS] Modulo $dependiente removido de la RAM"
			else
				echo "[ERROR] No se pudo remover $dependiente. El dispositivo esta en uso."
				salida=$(( salida + 1 ))
				break
			fi
		done
		if (( salida == 1 )); then
			echo "[WARN] Proceso abortado..."
			echo "[-] Operacion finalizada con errrores"
			exit 1
		fi
	else
		echo "[INFORME] No hay ninguna dependencia"
		echo "=========================================================================================================="
	fi
	echo "[*] Intentando remover módulo objetivo: $MODULO ..."
	if modprobe -r "$MODULO" 2>/dev/null; then
		echo "[SUCCESS] El modulo objetivo $MODULO fue removido de la RAM."
		echo "[+] Operacion finalizada con exito."
	else
		echo "[ERROR] El modulo objetivo $MODULO no se pudo remover de la RAM."
		echo "[-] Operacion finalizada con errores."
		exit 1
	fi
else
	echo "		-> Estado en RAM:	[NO CARGADO]"
	echo "==========================================================================================="
	echo "[+] FASE 03: Diagnostico en Disco y prerrequisitos"
	echo "==========================================================================================="
	cadena="$(modinfo "$MODULO" | head -n 1 2>/dev/null)"
	if [[ -n "$cadena" ]]; then
		echo "		-> Existe en el kernel: SI"
		echo "		-> Ruta en disco: $(modinfo -F filename "$MODULO")"
		prerrequisitos="$(modinfo -F depends "$MODULO")"
		if [[ -n "$prerrequisitos" ]]; then
			echo "		-> Prerrequisitos: $prerrequisitos"
		else
			echo "		-> Prerrequisitos: no tiene"
		fi
		echo "		-> Estado actual: El modulo esta listo para cargarse si el hardware lo requiere"
	else
		echo "	-> Existe en kernel: NO"
		echo "	-> Estado actual: No existe el modulo en el kernel"
	fi
	echo "==============================================================================================="
	echo "[+] Analisis finalizdo con exito"
fi
