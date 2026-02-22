#!/bin/bash
set -euo pipefail

# BIND9 configuration update script for Azure Private Endpoint DNS forwarding
# Use this script to update BIND9 configuration without reinstalling
# Tested on Ubuntu 20.04/22.04 LTS

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "BIND9 configuration (Tested on Ubuntu 20.04/22.04 LTS)"
echo "Checking for sudo access."
if ! sudo -n true 2>/dev/null; then
    echo "Error: you need sudo privilege to run this script" >&2
    exit 1
fi

echo "you have 5 seconds to proceed ..."
echo "or"
echo "hit Ctrl+C to quit"
echo ""
sleep 5

## Checking if script has recorded a completed flag to stop overwriting configuration
if test -f /etc/bind/.config.done; then
    echo "Install Done check for file flag exists"
    exit 0
fi

# Variables
ALLOWEDNETWORK="any;"                # Any IP Address
# ALLOWEDNETWORK="192.168.1.0/24;"  # Restrict to local network (recommended)
FORWARDER1="8.8.8.8"                 # Google DNS Server
FORWARDER2="1.1.1.1"                 # Cloudflare DNS Server
FORWARDER3="168.63.129.16"           # Azure DNS Server

echo "[+] Creating BIND9 Configuration"
echo " - Creating backup of bind conf"
sudo cp /etc/bind/named.conf /etc/bind/named.conf.bak
sudo cp /etc/bind/named.conf.default-zones /etc/bind/named.conf.default-zones.bak
sudo cp /etc/bind/named.conf.local /etc/bind/named.conf.local.bak
sudo cp /etc/bind/named.conf.options /etc/bind/named.conf.options.bak

echo "[+] Creating BIND Configuration"

echo " - Writing /etc/bind/named.conf.options"
sudo tee /etc/bind/named.conf.options > /dev/null <<EOF
options {
    directory "/var/cache/bind";
    forwarders {
        ${FORWARDER1};
        ${FORWARDER2};
        ${FORWARDER3};
    };
    dnssec-validation auto;
    forward only;
    allow-query { ${ALLOWEDNETWORK} };
    auth-nxdomain no;
    version "Not Disclosed";

    // Rate limiting to mitigate DNS amplification attacks
    rate-limit {
        responses-per-second 10;
    };
};
EOF

echo " - Writing /etc/bind/named.conf.local (zones and logging)"
sudo tee /etc/bind/named.conf.local > /dev/null < "${SCRIPT_DIR}/zones.conf"
sudo tee -a /etc/bind/named.conf.local > /dev/null < "${SCRIPT_DIR}/logging.conf"

echo "[+] Restarting BIND Service"
sudo systemctl stop bind9
sudo systemctl start bind9
sudo systemctl status bind9

echo "[+] Creating file to record completed setup"
sudo touch /etc/bind/.config.done

echo "[+] Setup completed"
