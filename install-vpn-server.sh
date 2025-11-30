#!/bin/bash

VPN_IP="185.105.109.139"
VPN_DOMAIN="vm636643.eurodir.ru"
DOMAIN_MASK="vk.com"
PORT=443

echo "====================================="
echo "Установка VPN сервера VLESS + Reality"
echo "IP: $VPN_IP"
echo "Домен: $DOMAIN_MASK"
echo "====================================="

# Обновление системы
echo -e "\n[1/7] Обновление системы..."
apt update && apt upgrade -y

# Установка необходимых пакетов
echo -e "\n[2/7] Установка необходимых пакетов..."
apt install -y curl wget unzip certbot openssl

# Загрузка и установка XRay
echo -e "\n[3/7] Загрузка и установка XRay..."
cd /tmp
wget -q https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-64.zip
unzip -q Xray-linux-64.zip -d /usr/local/bin/
chmod +x /usr/local/bin/xray

# Создание директорий
echo -e "\n[4/7] Создание директорий..."
mkdir -p /etc/xray
mkdir -p /var/log/xray
mkdir -p /var/www/html

# Генерация ключей Reality
echo -e "\n[5/7] Генерация ключей Reality..."
/usr/local/bin/xray x25519 -i 1 > /tmp/keys.txt
PRIVATE_KEY=$(grep "Private" /tmp/keys.txt | cut -d' ' -f6)
PUBLIC_KEY=$(grep "Public" /tmp/keys.txt | cut -d' ' -f4)
UUID=$(cat /proc/sys/kernel/random/uuid)
SHORT_ID=$(openssl rand -hex 8 | cut -c1-8)

# Сохранение ключей
echo "PRIVATE_KEY: $PRIVATE_KEY" > /etc/xray/keys.txt
echo "PUBLIC_KEY: $PUBLIC_KEY" >> /etc/xray/keys.txt
echo "UUID: $UUID" >> /etc/xray/keys.txt
echo "SHORT_ID: $SHORT_ID" >> /etc/xray/keys.txt

# Создание конфигурационного файла XRay
echo -e "\n[6/7] Создание конфигурации XRay..."
cat > /etc/xray/config.json << EOF
{
    "log": {
        "loglevel": "info",
        "access": "/var/log/xray/access.log",
        "error": "/var/log/xray/error.log"
    },
    "api": {
        "tag": "api",
        "services": ["HandlerService", "LoggerService", "StatsService"]
    },
    "stats": {},
    "policy": {
        "levels": {
            "0": {
                "statsUserUplink": true,
                "statsUserDownlink": true,
                "bufferSize": 4
            }
        },
        "system": {
            "statsInboundUplink": true,
            "statsInboundDownlink": true,
            "statsOutboundUplink": true,
            "statsOutboundDownlink": true
        }
    },
    "inbounds": [
        {
            "listen": "0.0.0.0",
            "port": $PORT,
            "protocol": "vless",
            "settings": {
                "clients": [
                    {
                        "id": "$UUID",
                        "level": 0,
                        "email": "user@$VPN_DOMAIN"
                    }
                ],
                "decryption": "none"
            },
            "streamSettings": {
                "network": "tcp",
                "security": "reality",
                "realitySettings": {
                    "show": false,
                    "dest": "$DOMAIN_MASK:$PORT",
                    "xver": 0,
                    "serverNames": ["$DOMAIN_MASK"],
                    "privateKey": "$PRIVATE_KEY",
                    "shortIds": ["$SHORT_ID"]
                }
            },
            "tag": "vless-in"
        },
        {
            "listen": "127.0.0.1",
            "port": 8080,
            "protocol": "dokodemo-door",
            "settings": {
                "address": "127.0.0.1"
            },
            "tag": "api"
        }
    ],
    "outbounds": [
        {
            "protocol": "freedom",
            "settings": {
                "domainStrategy": "UseIP"
            },
            "tag": "direct"
        },
        {
            "protocol": "blackhole",
            "settings": {
                "response": {
                    "type": "http"
                }
            },
            "tag": "block"
        }
    ],
    "routing": {
        "rules": [
            {
                "inboundTag": ["api"],
                "outboundTag": "api",
                "type": "field"
            },
            {
                "type": "field",
                "ip": ["geoip:private"],
                "outboundTag": "block"
            },
            {
                "type": "field",
                "ip": ["geoip:cn"],
                "outboundTag": "block"
            }
        ]
    }
}
EOF

# Создание клиентского конфига
cat > /etc/xray/client-config.json << EOF
{
    "inbounds": [
        {
            "listen": "127.0.0.1",
            "port": 10808,
            "protocol": "socks",
            "settings": {
                "auth": "noauth",
                "udp": true
            }
        }
    ],
    "outbounds": [
        {
            "protocol": "vless",
            "settings": {
                "vnext": [
                    {
                        "address": "$VPN_IP",
                        "port": $PORT,
                        "users": [
                            {
                                "id": "$UUID",
                                "encryption": "none",
                                "flow": "xtls-rprx-vision",
                                "level": 0
                            }
                        ]
                    }
                ]
            },
            "streamSettings": {
                "network": "tcp",
                "security": "reality",
                "realitySettings": {
                    "fingerprint": "chrome",
                    "serverName": "$DOMAIN_MASK",
                    "publicKey": "$PUBLIC_KEY",
                    "shortId": "$SHORT_ID",
                    "spiderX": "/"
                }
            },
            "tag": "proxy"
        }
    ]
}
EOF

# Создание веб страницы для маскировки
cat > /var/www/html/index.html << EOF
<!DOCTYPE html>
<html>
<head>
    <title>Welcome to $DOMAIN_MASK</title>
</head>
<body>
    <h1>Welcome to $DOMAIN_MASK</h1>
    <p>Server is running...</p>
</body>
</html>
EOF

# Настройка systemd сервиса
echo -e "\n[7/7] Настройка и запуск XRay сервиса..."
cat > /etc/systemd/system/xray.service << EOF
[Unit]
Description=Xray Service
Documentation=https://github.com/XTLS/Xray-core
After=network.target nss-lookup.target

[Service]
Type=simple
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF

# Оптимизация системы для 1GB RAM
echo -e "\nОптимизация системы для 1GB RAM..."
# Создаем swap файл 2GB
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# Оптимизация параметров ядра
echo 'vm.swappiness=5' >> /etc/sysctl.conf
echo 'net.core.rmem_max = 33554432' >> /etc/sysctl.conf
echo 'net.core.wmem_max = 33554432' >> /etc/sysctl.conf
echo 'net.ipv4.tcp_rmem = 4096 65536 33554432' >> /etc/sysctl.conf
echo 'net.ipv4.tcp_wmem = 4096 65536 33554432' >> /etc/sysctl.conf
sysctl -p

# Настройка лимитов
echo 'root soft nofile 65536' >> /etc/security/limits.conf
echo 'root hard nofile 65536' >> /etc/security/limits.conf

# Активация и запуск сервиса
systemctl daemon-reload
systemctl enable xray
systemctl start xray

# Проверка статуса
echo -e "\nПроверка статуса XRay..."
sleep 3
if systemctl is-active --quiet xray; then
    echo "✅ XRay успешно запущен!"
else
    echo "❌ Ошибка запуска XRay!"
    systemctl status xray
fi

# Вывод информации для подключения
echo -e "\n====================================="
echo "✅ VPN сервер успешно установлен!"
echo "====================================="
echo -e "\n📋 Данные для подключения:"
echo "IP адрес: $VPN_IP"
echo "Порт: $PORT"
echo "Протокол: VLESS"
echo "Flow: xtls-rprx-vision"
echo "Security: Reality"
echo "SNI: $DOMAIN_MASK"
echo "UUID: $UUID"
echo "Public Key: $PUBLIC_KEY"
echo "Short ID: $SHORT_ID"
echo -e "\n📝 VLESS URL для Hiddify:"
echo "vless://$UUID@$VPN_IP:$PORT?encryption=none&flow=xtls-rprx-vision&security=reality&fp=chrome&sni=$DOMAIN_MASK&pbk=$PUBLIC_KEY&sid=$SHORT_ID&type=tcp#VPN-Server"
echo -e "\n📄 Файлы:"
echo "Ключи: /etc/xray/keys.txt"
echo "Конфиг клиента: /etc/xray/client-config.json"
echo "Логи: /var/log/xray/"
echo "====================================="

# Создание скрипта для мониторинга
cat > /root/check-vpn.sh << 'EOF'
#!/bin/bash
if systemctl is-active --quiet xray; then
    echo "$(date): XRay работает нормально"
else
    echo "$(date): XRay не работает, перезапуск..."
    systemctl restart xray
fi
EOF

chmod +x /root/check-vpn.sh

# Добавление в cron для проверки каждые 5 минут
(crontab -l 2>/dev/null; echo "*/5 * * * * /root/check-vpn.sh >> /var/log/vpn-check.log 2>&1") | crontab -

echo -e "\n🔄 Автоматический мониторинг настроен!"
echo "Проверка каждые 5 минут: /var/log/vpn-check.log"
