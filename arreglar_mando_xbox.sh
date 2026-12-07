#!/bin/bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Ejecuta este script con sudo:"
    echo "  sudo bash $0"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${SUDO_USER:-$USER}"
XPADNEO="${XPADNEO:-$SCRIPT_DIR/xpadneo}"
MAIN_CONF="/etc/bluetooth/main.conf"

echo "==> 1. Instalando dependencias si hace falta"
for pkg in dkms python3-pexpect; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
        apt-get update
        apt-get install -y "$pkg"
    fi
done

echo "==> 2. Preparando xpadneo"
if [ ! -d "$XPADNEO" ]; then
    if ! command -v git >/dev/null 2>&1; then
        apt-get install -y git
    fi
    sudo -u "$TARGET_USER" git clone https://github.com/atar-axis/xpadneo.git "$XPADNEO"
fi

echo "==> 3. Instalando xpadneo con DKMS"
cd "$XPADNEO"
./install.sh
modprobe hid-xpadneo 2>/dev/null || true

echo "==> 4. Configurando BlueZ para el mando Xbox (BLE)"
cp -a "$MAIN_CONF" "${MAIN_CONF}.bak.$(date +%Y%m%d-%H%M%S)"

python3 - <<'PY'
from pathlib import Path
import re

p = Path('/etc/bluetooth/main.conf')
lines = p.read_text().splitlines()

def set_key(section, key, value):
    start = None
    for i, line in enumerate(lines):
        if line.strip() == '[' + section + ']':
            start = i
            break

    if start is None:
        lines.append('[' + section + ']')
        lines.append(key + ' = ' + value)
        return

    end = len(lines)
    for j in range(start + 1, len(lines)):
        s = lines[j].strip()
        if s.startswith('[') and s.endswith(']'):
            end = j
            break

    pattern = re.compile(r'^\s*#?\s*' + re.escape(key) + r'\s*=')
    for j in range(start + 1, end):
        if pattern.match(lines[j]):
            lines[j] = key + ' = ' + value
            return

    lines.insert(end, key + ' = ' + value)

for key, value in (
    ('ControllerMode', 'dual'),
    ('JustWorksRepairing', 'confirm'),
    ('Privacy', 'device'),
):
    set_key('General', key, value)

for key, value in (
    ('MinConnectionInterval', '7'),
    ('MaxConnectionInterval', '9'),
    ('ConnectionLatency', '0'),
    ('ConnectionSupervisionTimeout', '200'),
):
    set_key('LE', key, value)

p.write_text('\n'.join(lines) + '\n')
print('main.conf actualizado')
PY

echo "==> 5. Evitando que el adaptador Bluetooth Realtek se suspenda"
if [ -e /sys/bus/usb/devices/3-4/power/control ]; then
    echo on > /sys/bus/usb/devices/3-4/power/control
fi

cat > /etc/udev/rules.d/99-xbox-bluetooth-no-autosuspend.rules <<'EOF'
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0bda", ATTR{idProduct}=="c123", ATTR{power/control}="on"
EOF
udevadm control --reload-rules
udevadm trigger --subsystem-match=usb

echo "==> 6. Borrando emparejamientos antiguos del mando Xbox"
while read -r mac; do
    [ -n "$mac" ] || continue
    bluetoothctl remove "$mac" 2>/dev/null || true
done < <(bluetoothctl devices 2>/dev/null | awk '/Xbox Wireless Controller/ {print $2}')

echo "==> 7. Reiniciando Bluetooth"
systemctl restart bluetooth
sleep 2

cat <<'EOF'

Listo. Ahora vuelve a emparejar el mando:

1. Pon el mando en modo emparejamiento (boton superior hasta que parpadee rapido).
2. Ejecuta:
     bluetoothctl
     scan on
     pair AA:BB:CC:DD:EE:FF
     trust AA:BB:CC:DD:EE:FF
     connect AA:BB:CC:DD:EE:FF
   (usa la MAC que aparezca como "Xbox Wireless Controller")

Comprueba:
     dmesg | grep -i xpadneo
     evtest

Si sigue parpadeando sin enviar botones, actualiza el firmware del mando:
- Con una Xbox: Ajustes > Dispositivos y conexiones > Accesorios.
- O con Windows y la app Xbox Accessories.
Despues borra el emparejamiento y vuelve a emparejar.

Si con "JustWorksRepairing = confirm" sigue fallando, prueba:
     sudo sed -i 's/^JustWorksRepairing = confirm/JustWorksRepairing = always/' /etc/bluetooth/main.conf
     sudo systemctl restart bluetooth
y vuelve a emparejar.
EOF
