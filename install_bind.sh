#!/bin/bash
set -euo pipefail

# BIND9 install and configuration for Azure Private Endpoint DNS forwarding
# Tested on Ubuntu 20.04/22.04 LTS

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "BIND9 install and configuration (Tested on Ubuntu 20.04/22.04 LTS)"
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

# Updating server install and BIND
echo "[+] Performing Update to system"
echo " - Updating system"
sudo apt update && sudo apt -y upgrade
echo "[+] Performing BIND9 Install"
echo " - Installing BIND9"
sudo apt-get install -y bind9

# Creating BIND9 Configuration and logging folders
echo "[+] Creating BIND9 Configuration"
echo " - Creating backup of bind conf"
sudo cp /etc/bind/named.conf /etc/bind/named.conf.bak
sudo cp /etc/bind/named.conf.default-zones /etc/bind/named.conf.default-zones.bak
sudo cp /etc/bind/named.conf.local /etc/bind/named.conf.local.bak
sudo cp /etc/bind/named.conf.options /etc/bind/named.conf.options.bak

# Creating logging folders
echo "[+] Creating BIND logging folders"
echo " - Creating /var/log/bind"
sudo mkdir -p /var/log/bind
echo " - Changing ownership of /var/log/bind to bind"
sudo chown bind:bind /var/log/bind

# Permitting BIND to save logs in apparmor
echo "[+] Permitting BIND to save logs"
echo " - Creating backup of /etc/apparmor.d/usr.sbin.named"
sudo cp /etc/apparmor.d/usr.sbin.named /etc/apparmor.d/usr.sbin.named.bak

echo " - Adding /var/log/bind/ rw, to apparmor"
# Check if the line already exists in main profile before adding it
if ! grep -qF "/var/log/bind/ rw," /etc/apparmor.d/usr.sbin.named; then
     sudo sed -i '/\/var\/cache\/bind\/ rw,/a\  /var/log/bind/ rw,' /etc/apparmor.d/usr.sbin.named
fi
# Check if the line already exists in local profile before adding it
if ! grep -qF "/var/log/bind/ rw," /etc/apparmor.d/local/usr.sbin.named; then
     echo "/var/log/bind/ rw," | sudo tee -a /etc/apparmor.d/local/usr.sbin.named
fi

echo " - Adding /var/log/bind/** rw, to apparmor"
# Check if the line already exists before adding it
if ! grep -qF "/var/log/bind/** rw," /etc/apparmor.d/usr.sbin.named; then
     sudo sed -i '/\/var\/cache\/bind\/ rw,/a\  /var/log/bind/** rw,' /etc/apparmor.d/usr.sbin.named
fi
# Check if the line already exists in local profile before adding it
if ! grep -qF "/var/log/bind/** rw," /etc/apparmor.d/local/usr.sbin.named; then
     echo "/var/log/bind/** rw," | sudo tee -a /etc/apparmor.d/local/usr.sbin.named
fi

# Forcing update to apparmor
echo " - Forcing apparmor to reload"
sudo touch /etc/apparmor.d/local/usr.sbin.named
sudo apparmor_parser -r /etc/apparmor.d/usr.sbin.named
sudo systemctl reload apparmor

echo "[+] Restarting apparmor"
echo " - Stopping apparmor"
sudo systemctl stop apparmor
echo " - Starting apparmor"
sudo systemctl start apparmor
echo " - Checking apparmor status"
sudo systemctl status apparmor

# Creating BIND9 Configuration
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

# Restarting BIND service
echo "[+] Restarting BIND Service"
sudo systemctl stop bind9
sudo systemctl start bind9
sudo systemctl status bind9

# Setting up local firewall rules
echo "[+] Creating local firewall rules"
echo " - DNS TCP"
sudo ufw allow 53/tcp
echo " - DNS UDP"
sudo ufw allow 53/udp
echo " - SSH TCP"
sudo ufw allow 22/tcp

# Marking the setup as completed
echo "[+] Creating file to record completed setup"
sudo touch /etc/bind/.config.done

echo "[+] Setup completed"
