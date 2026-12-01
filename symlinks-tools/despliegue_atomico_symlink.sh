#!/bin/bash
### Nombre: despliegue_atomico_symlink.sh
### Autor: kdefsys
### Descripcion: En entornos de producción (como servidores web o despliegues de aplicaciones), actualizar una aplicación copiando o sobrescribiendo archivos directamente en el
### directorio activo puede provocar fallos temporales, lecturas incompletas por parte de los usuarios o tiempos de parada (downtime).
### Para evitar esto, las metodologías modernas de SysAdmin y DevOps emplean despliegues atómicos: se prepara la nueva versión en un directorio independiente y, en un único paso
### instantáneo (atómico), se conmuta un enlace simbólico principal que apunta a la versión activa. Si la nueva versión presenta fallos críticos, el sistema debe ser capaz de
### revertir el cambio (rollback) de forma igualmente instantánea hacia la versión estable anterior.
### Uso: ./despliegue_atomico_symlink.sh -p <Ruta_base> -n <name_nueva_version> [-b] -k <limite_versiones_anteriores> [-h]

function help {
	echo "El script se debe de ejecutar asi: ./despliegue_atomico_symlink.sh -p <ruta> -n <nombre> [-b] -k <limite> [-h]"
	echo "DESCRIPCION: Gestiona despliegues sin interrupcuones (atomicos) y reversiones rapidas (rollback) sobre un enlace simbolico"
	echo "activo que apunta a distintas versiones de una aplicacion. Valida la estructura base de despliegues, conmuta de forma segura"
	echo "el enlace activo hacia una nueva version, conserva un historial de versiones previas, permitiendo retroceder a una version"
	echo "anterior valida y depura versiones antiguas excedentes segun un limite configurable"
	echo -e "\n"
	echo "   -p : Ruta base que contiene las carpetas de versiones (release/) y el enlace activo (current). Si no se especifica toma el directorio actual"
	echo "   -n : Nombre o etiqueta de la nueva version a activar (ejemplo: v1.2.0 o release_2026-07-26)"
	echo "   -b : Flag tipo switch (sin argumento) que indica que se debe deshacer el ultimo cambio y apuntar a la version inmediatamente anterior."
	echo "   -k : Numero maximo de versiones antiguas que se deben conservar en el servidor (por defecto 3)"
	echo "   -h : Imprime esta guia"
	echo -e "\n"
}

DIRECTORIO="$(pwd)"
NAME_VERSION=""
DESPLIEGUE="NO"
ROLLBACK="NO"
LIMITE=3
ELIMINAR="NO"

while getopts :p:n:bk:h opt; do
	case "$opt" in
		p)
		  DIRECTORIO="$OPTARG"
		  if [[ ! -d "$DIRECTORIO" ]]; then
			echo "El directorio base no existe. Saliendo del script" >&2
			exit 1
		  fi
		  ;;
		n)
		  NAME_VERSION="$OPTARG"
		  DESPLIEGUE="SI"
		  ;;
		b)
		  ROLLBACK="SI"
		  ;;
		k)
		  LIMITE="$OPTARG"
		  if ! [[ "$LIMITE" =~ ^[0-9]+$ ]]; then
			echo "El valor ingresado como limite no es un numero. Saliendo del script" >&2
			exit 1
		  fi
		  ELIMINAR="SI"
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

ESTRUCTURA="${DIRECTORIO}/releases"
if [[ ! -d "$ESTRUCTURA" ]]; then
	echo "No existe la estructura. Saliendo del script" >&2
	exit 1
fi
ESTRUCTURA_HAY="SI"
ENLACE="${ESTRUCTURA}/current"
if [[ ! -L "$ENLACE" ]]; then
	echo "No existe el enlace activo current. Saliendo del script" >&2
	exit 1
else
	ENLACE_TMP="${ENLACE}_TMP"
fi
HISTORIAL="${ESTRUCTURA}/archivo_historial.txt"

if [[ "$ESTRUCTURA_HAY" == "SI" && "$DESPLIEGUE" == "SI" ]]; then
	NOMBRE_COMPLETO="${ESTRUCTURA}/$NAME_VERSION"
	if [[ ! -e "$NOMBRE_COMPLETO" ]]; then
		echo "No existe la carpeta $NAME_VERSION"
		echo "No se puede continuar. Saliendo del script" >&2
		exit 1
	fi
	DESTINO_ANTERIOR="$(readlink -f "$ENLACE")"
	if ln -snf "$NOMBRE_COMPLETO" "$ENLACE_TMP" && mv -Tf "$ENLACE_TMP" "$ENLACE" 2>/dev/null; then
		if [[ ! -f "$HISTORIAL" ]]; then touch "$HISTORIAL"; fi
		if [[ -n "$DESTINO_ANTERIOR" && "$DESTINO_ANTERIOR" != "$NOMBRE_COMPLETO" ]]; then
			echo "[EXITO] El enlace $ENLACE apunta a la nueva version $NOMBRE_COMPLETO"
			echo "$DESTINO_ANTERIOR" >> "$HISTORIAL"
		fi

		DESTINO_ACTUAL="$(readlink -f "$ENLACE")"

		if [[ "$ELIMINAR" == "SI" ]]; then
			echo "Como la bandera de eliminar fue introducida vamos a examinar la cantidad de versiones"
			mapfile -t directorio_versiones < <(find "$ESTRUCTURA" -maxdepth 1 -mindepth 1 -type d \
				! -path "$DESTINO_ACTUAL" -exec stat -c '%Y %n' {} \;)
			CANTIDAD="${#directorio_versiones[@]}"
			if [[ "$CANTIDAD" -gt "$LIMITE" ]]; then
				echo "La cantidad de versiones excedio al limite"
				echo "Procedemos a eliminar las mas antiguas hasta volver al limite permitido"
				CANTIDAD_A_ELIMINAR=$(( CANTIDAD - LIMITE ))
				printf "%s\n" "${directorio_versiones[@]}" | sort -k1,1n | head -n "$CANTIDAD_A_ELIMINAR" \
					| gawk '{rt="";for(i=2;i<=NF;++i) rt = (i==2 ? "": rt " ") $i; print rt}' | tr "\n" "\0" \
					| xargs -0 rm -rfv
				echo "[EXITO] Fueron eliminados con exito, regresamos a la normalidad dentro del limite"
			fi
		fi
	else
		echo "El enlace $ENLACE no pudo apuntar correctamente a la nueva version $NOMBRE_COMPLETO"
	fi
fi
if [[ "$ROLLBACK" == "SI" ]]; then
	if [[ -n "$HISTORIAL" && -f "$HISTORIAL" ]]; then
		LINEAS=$(wc -l < "$HISTORIAL")
		CONTEO=1
		HUBO_ROLLBACK="NO"
		while (( CONTEO <= LINEAS )); do
			VERSION_ANTERIOR="$(tail -n "$CONTEO" "$HISTORIAL" | head -n 1)"
			if [[ ! -e "$VERSION_ANTERIOR" ]]; then
				(( ++CONTEO ))
				continue
			fi
			if ln -snf "$VERSION_ANTERIOR" "${ENLACE_TMP}" && mv -Tf "$ENLACE_TMP" "$ENLACE" 2>/dev/null; then
				echo "[EXITO] El enlace $ENLACE volvio a apuntar a la version anterior $VERSION_ANTERIOR"
				HUBO_ROLLBACK="SI"
				sed -i "$(( LINEAS - CONTEO + 1 )),\$d" "$HISTORIAL"
				break
			else
				echo "[ERROR] El enlace $ENLACE no pudo volver a apuntar a la version anterior $VERSION_ANTERIOR"
				break
			fi
		done
		if [[ "$HUBO_ROLLBACK" == "NO" ]]; then
			echo "Todo el historial tiene rutas que ya no existen"
			echo "No pudo ser posible realizar el Rollback"
			echo "Pasamos a eliminar el historial"
			rm -fv "$HISTORIAL"
		fi
	else
		echo "No existe ningun archivo de historial"
	fi
fi
