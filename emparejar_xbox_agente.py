#!/usr/bin/env python3
import os
import subprocess
import sys
import time

try:
    import pexpect
except ImportError:
    sys.exit("Falta el modulo pexpect: sudo apt install python3-pexpect")

MAC = "AA:BB:CC:DD:EE:FF"  # sustituye por la MAC de tu mando
PROMPT = r"\[bluetooth\](?:\x1b\[[0-9;]*m)*# "


def main():
    print("Borrando emparejamiento viejo...")
    subprocess.run(["bluetoothctl", "remove", MAC],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    print()
    print("Pon el mando en modo emparejamiento AHORA:")
    print("  apagalo, y manten pulsado el boton del lateral superior")
    print("  hasta que el logo Xbox parpadee MUY rapido.")
    print()
    print("Empiezo a escanear en 15 segundos...")
    time.sleep(15)

    env = dict(os.environ)
    env["TERM"] = "dumb"
    env["NO_COLOR"] = "1"

    child = pexpect.spawn("bluetoothctl", encoding="utf-8", timeout=30,
                          dimensions=(30, 120), env=env)
    child.logfile = sys.stdout

    child.expect(PROMPT)
    for cmd in ("agent on", "default-agent", "scan on"):
        child.sendline(cmd)
        child.expect(PROMPT)

    print("Escaneando 15 segundos...")
    time.sleep(15)

    print("Emparejando...")
    child.sendline("pair " + MAC)

    paired = False
    failed = False
    for _ in range(20):
        i = child.expect([
            r"Confirm passkey",
            r"yes/no",
            r"Authorize service",
            r"Paired: yes",
            r"Failed to pair",
            r"AuthenticationFailed",
            pexpect.TIMEOUT,
        ], timeout=20)

        if i in (0, 1, 2):
            print("Confirmando passkey...")
            child.sendline("yes")
        elif i == 3:
            paired = True
            break
        elif i in (4, 5):
            failed = True
            break
        elif i == 6:
            break

    if not paired:
        child.sendline("quit")
        print()
        print("No se pudo emparejar.")
        print("Si el logo no parpadea MUY rapido, el mando no esta en modo emparejamiento.")
        print("Si aun asi falla, el firmware 5.09 es el problema: actualizalo")
        print("con una Xbox o con Windows + Xbox Accessories.")
        return 2

    child.sendline("trust " + MAC)
    child.expect(PROMPT)
    child.sendline("connect " + MAC)
    time.sleep(3)
    child.sendline("quit")

    print()
    print("Emparejado. Estado:")
    subprocess.run(["bluetoothctl", "info", MAC])
    print()
    print("Comprueba: dmesg | grep -i xpadneo")
    return 0


if __name__ == "__main__":
    sys.exit(main())
