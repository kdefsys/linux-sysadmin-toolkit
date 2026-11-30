#!/bin/bash
### Nombre: optimizador_alamcenamiento_dedup.sh
### Autor: kdefsys
### Descripcion: En entornos con grandes volúmenes de datos (como servidores de respaldos o repositorios de activos), es habitual encontrar archivos completamente idénticos
### duplicados en diferentes rutas. Esto desperdicia almacenamiento físico y recursos del sistema de archivos.
### Este script de deduplicacion identifica archivos identicos entre dos directorios ( un directorio de referencia y uno de destino) y reemplaza las copias repetidas por enlaces duros
### hacia la version original, liberando espacio en disco de forma transparente
### Uso: ./optimizador_alamcenamiento_dedup.sh -r <directorio_de_referencia> -d <directorio_destino> -m <tamaño_minimo> -s -h [help]

function help {
	echo "El script se ejecuta asi: $0 -r <directorio_de_referencia> -d <directorio_destino> -m <tamaño_minimo> -s <modo_simulacro> -h"
	echo "DESCRIPCION: Identifica archivos identicos entre un directorio de referencia (archivos originales) y un directorio destino,"
	echo "y reemplaza las copias duplicadas en el destino por enlaces duros hacia el archivo original. El objetivo es recuperar"
	echo "espacio en disco de forma segura y transparente, soportando filtrado por tamaño minimo, modo simulacro sin modificar el"
	echo "sistema de archivos y un resumen del espacio ahorrado"
	echo "   -r: Directorio de referencia (contiene los archivos originales), si se omite se toma el directorio actual"
	echo "   -d: Directorio destino donde se buscara y se reemplazaran los archivos duplicados. Si no existe se cancela la ejecucion"
	echo "   -m: Tamaño minimo, un umbral en bytes a partir del cual se consideraran los archivos para el analisis, por defecto es 0"
	echo "   -s: Modo simulacro, un flag tipo switch sin argumentos que, si esta presente, activa el modo prueba"
	echo "   -h: Imprime esta guia "
}

function filtrado {
	local -n arreglo_asociativo=$1
	local -n arreglo=$2

	for file in "${arreglo[@]}"; do
		tamanio=$(stat -c '%s' "$file")
		arreglo_asociativo["$tamanio"]="${arreglo_asociativo["$tamanio"]}|$file"
	done
}


DIRECTORIO_REFERENCIA="$(pwd)"
DIRECTORIO_DESTINO=""
TAMANIO_MINIMO=0
SIMULACRO="NO"

while getopts :r:d:m:sh opt; do
	case "$opt" in
		r)
		  DIRECTORIO_REFERENCIA="$OPTARG"
		  if [[ ! -d "$DIRECTORIO_REFERENCIA" ]]; then
		  	echo "El directorio de referencia ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		d)
		  DIRECTORIO_DESTINO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO_DESTINO" ]]; then
			echo "El directorio destino ingresado no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		m)
		  TAMANIO_MINIMO="$OPTARG"
		  if ! [[ "$TAMANIO_MINIMO" =~ ^[0-9]+$ ]]; then
			echo "El valor ingrasado para el tamaño minimo no es un numero. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		s)
		  SIMULACRO="SI"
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

FECHA=$(date '+%Y-%m-%d_%H-%M-%S')

if [[ -z "$DIRECTORIO_DESTINO" ]]; then
	echo "No hay valores suficientes para hacer correr al script. Saliendo del script" >&2
	exit 1
fi

echo "======================================= OPTIMIZADOR DE ALMACENAMIENTO CON DEDUP ============================="
echo "SCRIPT: optimizador_almacenamiento_dedup.sh"
echo "HOSTNAME: $HOSTNAME"
echo "USUARIO: $USER"
echo "DIRECTORIO DE REFERENCIA: $DIRECTORIO_REFERENCIA"
echo "DIRECTORIO DESTINO: $DIRECTORIO_DESTINO"
echo "FECHA: $FECHA"
echo "============================================================================================================="

if [[ "$SIMULACRO" == "SI" ]]; then
	echo "[INFO] El script esta corriendo en modo simulacro"
	echo "======================================================================================="
fi

mapfile -t files_referencia < <(find "$DIRECTORIO_REFERENCIA" -type f -size +"${TAMANIO_MINIMO}"c)
mapfile -t files_destino < <(find "$DIRECTORIO_DESTINO" -type f -size +"${TAMANIO_MINIMO}"c)
CANTIDAD_REFERENCIA="${#files_referencia[@]}"
CANTIDAD_DESTINO="${#files_destino[@]}"

if (( CANTIDAD_REFERENCIA == 0 || CANTIDAD_DESTINO == 0 )); then
	echo "No hay archivos necesarios" >&2
	exit 0
fi

## Filtrando por tamaño ambos mapfile

declare -A files_filtrado_referencia

filtrado files_filtrado_referencia files_referencia

total_simulacro=0
total_ahorrado=0

for file in "${files_destino[@]}"; do

	tamanio_file_destino=$(stat -c '%s' "$file")
	hash_destino="$(sha256sum "$file" | gawk '{print $1}')"
	inode_destino="$(stat -c '%i' "${file}")"

	if [[ -n "${files_filtrado_referencia["$tamanio_file_destino"]}" ]]; then

		cadena="${files_filtrado_referencia["$tamanio_file_destino"]}"
		cadena="${cadena#|}"
		### Aplicamos un here string con una lectura con salida a arreglo
		IFS="|" read -r -a files_de_tamanio <<< "${cadena}"

		for archivo_de_tamanio in "${files_de_tamanio[@]}"; do

			inode_archivo_tamanio="$(stat -c '%i' "${archivo_de_tamanio}")"
			hash_archivo_tamanio="$(sha256sum "${archivo_de_tamanio}" | gawk '{print $1}')"

			if (( inode_destino == inode_archivo_tamanio )); then
				echo "El archivo '$file' es un enlace duro del archivo '$archivo_de_tamanio'"
				break
			elif [[ "$hash_destino" == "$hash_archivo_tamanio" ]]; then
				echo "El archivo ${file} es una copia del archivo ${archivo_de_tamanio}"
				if [[ "$SIMULACRO" == "SI" ]]; then
					echo "Como es un simulacro no modificamos nada"
					total_simulacro=$(( total_simulacro + tamanio_file_destino ))
				else
					if rm -vf "$file" 2>/dev/null; then
						echo "Eliminamos correctamente la copia: $file"
						echo "Y ahora crearemos un enlace duro"
						if ln "${archivo_de_tamanio}" "${file}" 2>/dev/null; then
							echo "Ahora $file es un enlace duro a ${archivo_de_tamanio}"
							total_ahorrado=$(( total_ahorrado + tamanio_file_destino ))
						else
							echo "No se pudo crear el enlace duro"
						fi
					else
						echo "No se pudo eliminar la copia ${file}"
					fi
				fi
				break
			fi
		done
	else
		echo "No hay archivos de referencia en el orgien de ese tamaño"
	fi
done

if [[ "$SIMULACRO" == "SI" ]]; then
	echo "Si no estuvieramos en simulacro, nos hubieramos ahorrado $total_simulacro bytes"
elif [[ "$SIMULACRO" == "NO" ]]; then
	echo "Nos ahorramos $total_ahorrado bytes"
fi
