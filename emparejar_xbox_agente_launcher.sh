#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
sudo python3 "$SCRIPT_DIR/emparejar_xbox_agente.py"
echo
read -rp "Pulsa Enter para cerrar..."
