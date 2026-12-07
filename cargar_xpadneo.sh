#!/bin/bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Ejecuta con sudo:"
    echo "  sudo bash $0"
    exit 1
fi

modprobe hid_xpadneo
echo hid_xpadneo > /etc/modules-load.d/xpadneo.conf
echo "hid_xpadneo cargado y configurado para cargarse al arrancar."
lsmod | grep -i xpadneo
