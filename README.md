# Solución: mando Xbox Series X|S por Bluetooth en Ubuntu

**Equipo:** portátil con Ubuntu 24.04  
**Sistema:** Ubuntu 24.04, kernel 7.0.0-43-generic  
**Adaptador Bluetooth:** Realtek RTL8822CU (`0bda:c123`)  
**Mando:** Xbox Wireless Controller (`045E:0B13`, firmware 5.09, MAC `AA:BB:CC:DD:EE:FF`)

> Nota: sustituye `AA:BB:CC:DD:EE:FF` por la MAC de tu mando (la puedes ver con `bluetoothctl devices`).

---

## Inicio rápido

```bash
git clone https://github.com/Koifajardo/xbox-mando-fix.git
cd xbox-mando-fix
sudo bash arreglar_mando_xbox.sh
# edita la MAC del mando en emparejar_xbox_agente.py
sudo python3 emparejar_xbox_agente.py
```

Requisitos: Ubuntu/Debian con BlueZ, `dkms`, `git` y `python3-pexpect` (el script de arreglo los instala si faltan).

---

## 1. Síntomas

- El mando aparecía como conectado, pero no funcionaba como mando Xbox.
- El LED azul del adaptador quedaba encendido, pero el logo del mando seguía parpadeando.
- No se creaba un dispositivo de entrada estable.
- En el log del kernel se repetía un dispositivo nuevo cada segundo:

```text
input: Xbox Wireless Controller ... input37
input: Xbox Wireless Controller ... input38
...
```

- Al intentar emparejar desde el script:

```text
Failed to pair: org.bluez.Error.AuthenticationFailed
```

- En el log de Bluetooth:

```text
src/device.c:new_auth() No agent available for request type 2
device_confirm_passkey: Operation not permitted
```

---

## 2. Causas

1. **Driver incorrecto:** el mando se estaba gestionando con `microsoft`/`hid-generic`, no con `xpadneo`. Por eso los botones no funcionaban bien.
2. **Emparejamiento incompleto:** el mando pedía confirmar un *passkey* y BlueZ no tenía ningún agente que lo confirmara. El dispositivo quedaba conectado a nivel Bluetooth, pero sin `Bonded` ni servicios HID resueltos.
3. **Configuración BLE por defecto:** faltaban parámetros de privacidad, reparación y conexión LE para el mando.
4. **Posible suspensión del adaptador USB Realtek.**
5. **Firmware antiguo:** el mando tiene firmware 5.09, conocido por dar problemas de reconexión con algunos adaptadores.

---

## 3. Solución aplicada

### 3.1 Instalar `xpadneo`

`xpadneo` es el driver específico para mandos Xbox One/Series por Bluetooth. Aporta mapeo correcto, rumble y batería.

```bash
sudo apt update
sudo apt install dkms
git clone https://github.com/atar-axis/xpadneo.git xpadneo
cd xpadneo
sudo ./install.sh
```

Comprobar:

```bash
dkms status | grep -i xpadneo
modinfo hid-xpadneo | head
```

En este equipo quedó:

```text
hid-xpadneo/v0.11-pre-99-g56b538d, 7.0.0-43-generic, x86_64: installed
```

### 3.2 Cargar `xpadneo` al arrancar

```bash
echo hid_xpadneo | sudo tee /etc/modules-load.d/xpadneo.conf
sudo modprobe hid_xpadneo
```

Comprobar:

```bash
lsmod | grep xpadneo
```

### 3.3 Configurar BlueZ

Editar:

```bash
sudo cp /etc/bluetooth/main.conf /etc/bluetooth/main.conf.bak
sudoedit /etc/bluetooth/main.conf
```

En `[General]`:

```ini
ControllerMode = dual
Privacy = device
JustWorksRepairing = always
```

En `[LE]`:

```ini
MinConnectionInterval = 7
MaxConnectionInterval = 9
ConnectionLatency = 0
ConnectionSupervisionTimeout = 200
```

Reiniciar:

```bash
sudo systemctl restart bluetooth
```

Notas:

- `Privacy = device` ayuda a que el mando complete el bond. Si impide emparejar otros dispositivos BLE, se puede poner temporalmente `Privacy = off`.
- `JustWorksRepairing = always` fuerza un emparejamiento limpio; si da problemas con otros dispositivos, usar `confirm`.

### 3.4 Evitar que el adaptador Realtek se suspenda

Regla udev:

```bash
sudo tee /etc/udev/rules.d/99-xbox-bluetooth-no-autosuspend.rules >/dev/null <<'EOF'
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0bda", ATTR{idProduct}=="c123", ATTR{power/control}="on"
EOF

sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=usb
```

También se aplicó en caliente:

```bash
echo on | sudo tee /sys/bus/usb/devices/3-4/power/control
```

### 3.5 Emparejar con agente de confirmación

El paso clave: el mando pide confirmar un passkey y hay que tener un agente Bluetooth registrado. El script usa `bluetoothctl` interactivo mediante `pexpect` y responde `yes` automáticamente.

```bash
sudo python3 emparejar_xbox_agente.py
# o, desde el lanzador con pausa final:
sudo bash emparejar_xbox_agente_launcher.sh
```

Antes de ejecutarlo:

1. Apagar el mando.
2. Mantener pulsado el botón del lateral superior hasta que el logo Xbox parpadee **muy rápido**.
3. Ejecutar el script.

El script:

- Borra el emparejamiento viejo.
- Espera 15 segundos.
- Escanea.
- Empareja.
- Confirma el passkey.
- Hace `trust` y `connect`.

Resultado esperado:

```text
Paired: yes
Bonded: yes
Trusted: yes
Connected: yes
ServicesResolved: yes
```

---

## 4. Verificación

```bash
bluetoothctl info AA:BB:CC:DD:EE:FF | grep -E 'Paired|Bonded|Trusted|Connected|ServicesResolved'
lsmod | grep xpadneo
ls -l /sys/bus/hid/drivers/xpadneo/
grep -i -A8 Xbox /proc/bus/input/devices
dmesg | grep -i xpadneo | tail -30
```

Debe aparecer:

- `xpadneo` enlazado a `0005:045E:0B13`.
- Dispositivos `js0` y `event16` (los números pueden variar).
- En el log:

```text
xpadneo ...: gamepad detected
xpadneo ...: Xbox Wireless Controller ... connected
```

Prueba de botones:

```bash
sudo apt install evtest
sudo evtest
```

Seleccionar el dispositivo `Xbox Wireless Controller` y comprobar que los botones generan eventos.

---

## 5. Scripts creados

| Archivo | Uso |
|---|---|
| `arreglar_mando_xbox.sh` | Instala/configura xpadneo, BlueZ y autosuspend |
| `cargar_xpadneo.sh` | Carga `xpadneo` y lo deja persistente |
| `emparejar_xbox_agente.py` | Empareja con agente y confirma el passkey |
| `emparejar_xbox_agente_launcher.sh` | Lanzador con pausa final |

Para tenerlo en el menú de aplicaciones puedes crear `~/.local/share/applications/emparejar-xbox.desktop` apuntando con una ruta absoluta a `emparejar_xbox_agente_launcher.sh` y con `Terminal=true`.

Uso normal: encender el mando y conectarlo desde el menú Bluetooth de Ubuntu. El script solo hace falta para el emparejamiento inicial o si se borra el dispositivo.

---

## 6. Si vuelve a fallar

1. **Comprobar que el mando está en modo emparejamiento real:** logo parpadeando muy rápido, no lento.
2. **Comprobar batería:** sustituir pilas o cargar.
3. **Acercar el mando** al portátil y evitar interferencias 2.4 GHz.
4. **Actualizar el firmware del mando.** Es la solución documentada para el firmware 5.09:
   - Xbox: Ajustes → Dispositivos y conexiones → Accesorios.
   - Windows: app **Xbox Accessories**.
   - Tras actualizar: borrar el emparejamiento y volver a emparejar.
5. **Alternativas inmediatas:**
   - Cable USB-C: funciona con el driver `xpad`, sin Bluetooth.
   - Adaptador inalámbrico oficial de Xbox por USB: funciona de forma estable.

---

## 7. Resumen

La combinación que lo hizo funcionar fue:

```text
xpadneo + emparejamiento completo con agente + BlueZ configurado para BLE
```

Sin el bond completo, el mando se conectaba pero no enviaba botones. Sin `xpadneo`, los botones no se mapeaban correctamente. Con ambas cosas, Ubuntu lo reconoce como mando Xbox y funciona por Bluetooth.
