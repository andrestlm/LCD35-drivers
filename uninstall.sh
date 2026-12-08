#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# LCD35 drivers - https://github.com/andrestlm/LCD35-drivers
# uninstall.sh - Quita todo lo que instaló install.sh y deja el sistema como estaba.
# Uso: sudo ./uninstall.sh [-n|--dry-run] [-y|--si] [--borrar-overlay]
#
# - Quita el bloque lcd35 de config.txt (el resto de líneas no se toca)
# - Quita fbcon=map:1 de cmdline.txt si lo puso el instalador
# - Borra los ficheros de Xorg, udev, autostart y el comando lcd35
# - Las copias de seguridad de /var/backups/lcd35 NO se borran

set -uo pipefail
SRC="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
for d in "$SRC/lib" "$SRC" /usr/local/lib/lcd35; do
    [ -f "$d/common.sh" ] && { . "$d/common.sh"; break; }
done
command -v detect_system >/dev/null || { echo "No encuentro common.sh" >&2; exit 1; }

YES=0; BORRAR_OVERLAY=0
while [ $# -gt 0 ]; do
    case "$1" in
        -n|--dry-run) DRY_RUN=1 ;;
        -y|--si|--yes) YES=1 ;;
        --borrar-overlay) BORRAR_OVERLAY=1 ;;
        -h|--help) sed -n '4,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "Opción desconocida: $1" ;;
    esac
    shift
done
export DRY_RUN
[ "$DRY_RUN" = "1" ] || need_root
detect_system

echo "== Desinstalador lcd35 =="
print_system
CAMBIADO_X11="$(state_get CAMBIADO_A_X11 || true)"
CONSOLA="$(state_get CONSOLA || true)"

if [ "$YES" != 1 ] && [ "$DRY_RUN" != 1 ]; then
    read -r -p "¿Desinstalar la pantalla de 3,5\"? [s/N] " r
    case "$r" in s|S|si|SI|sí|y|Y) ;; *) echo "Cancelado."; exit 0 ;; esac
fi

backup_file "$CONFIG_TXT"
backup_file "$CMDLINE_TXT"

c_info "Quitando bloque lcd35 de $CONFIG_TXT"
config_remove_block

if [ "$CONSOLA" = 1 ] && [ -f "$CMDLINE_TXT" ]; then
    c_info "Quitando fbcon=map:1 de $CMDLINE_TXT"
    run sed -i 's/ fbcon=map:1//' "$CMDLINE_TXT"
fi

remove_dm_dropins
for f in "$LCD35_XORG" "$LCD35_XORG_OFF" "$LCD35_TOUCH" "$LCD35_UDEV" "$LCD35_AUTOSTART" \
         "$LCD35_PANEL" "$LCD35_DESKTOP" "$LCD35_POLKIT"; do
    if [ -e "$f" ]; then c_info "Borrando $f"; run rm -f "$f"; fi
done
if [ "$BORRAR_OVERLAY" = 1 ] && [ -n "$OVERLAYS_DIR" ] && [ -f "$OVERLAYS_DIR/mhs35.dtbo" ]; then
    c_info "Borrando $OVERLAYS_DIR/mhs35.dtbo"; run rm -f "$OVERLAYS_DIR/mhs35.dtbo"
fi

c_info "Borrando el comando lcd35"
run rm -f "$LCD35_BIN"
if [ -L "$LCD35_BIN_LINK" ] && [ "$(readlink "$LCD35_BIN_LINK")" = "$LCD35_BIN" ]; then
    run rm -f "$LCD35_BIN_LINK"
fi
run rm -rf "$LCD35_LIB"
run rm -f "$LCD35_STATE"
run rmdir "$LCD35_ETC" 2>/dev/null || true

echo
c_ok "Desinstalado. Copias de seguridad conservadas en $LCD35_BACKUPS"
if [ "$CAMBIADO_X11" = 1 ]; then
    echo "   El instalador cambió el escritorio de Wayland a X11. Si quieres volver:"
    echo "   sudo raspi-config  ->  Advanced Options  ->  Wayland  ->  labwc (o Wayfire)"
fi
echo "   Reinicia para aplicar: sudo reboot"
