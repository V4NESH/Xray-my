#!/bin/bash
echo "Будет установлен Vless с транспортом TCP (MTS FIX)"
sleep 2

apt update
apt install qrencode curl jq -y

# BBR
bbr=$(sysctl -a | grep net.ipv4.tcp_congestion_control)
if [ "$bbr" = "net.ipv4.tcp_congestion_control = bbr" ]; then
echo "bbr уже включен"
else
echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf
echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf
sysctl -p
echo "bbr включен"
fi

# Установка Xray
bash -c "$(curl -4 -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install

rm -f /usr/local/etc/xray/.keys

UUID=$(xray uuid)
KEYS=$(xray x25519)
PRIVATE=$(echo "$KEYS" | grep PrivateKey | awk '{print $2}')
PUBLIC=$(echo "$KEYS" | grep PublicKey | awk '{print $2}')
SID=$(openssl rand -hex 8)

cat << EOF > /usr/local/etc/xray/.keys
uuid: $UUID
PrivateKey: $PRIVATE
PublicKey: $PUBLIC
shortsid: $SID
EOF

# CONFIG
cat << EOF > /usr/local/etc/xray/config.json
{
"log":{"loglevel":"warning"},
"inbounds":[
{
"listen":"0.0.0.0",
"port":443,
"protocol":"vless",
"settings":{
"clients":[{"email":"main","id":"$UUID","flow":"xtls-rprx-vision"}],
"decryption":"none"
},
"streamSettings":{
"network":"tcp",
"security":"reality",
"realitySettings":{
"show":false,
"dest":"www.microsoft.com:443",
"serverNames":["www.microsoft.com"],
"privateKey":"$PRIVATE",
"shortIds":["$SID"]
}
}
}
],
"outbounds":[{"protocol":"freedom"}]
}
EOF

# MAINUSER
cat << 'EOF' > /usr/local/bin/mainuser
#!/bin/bash
protocol=$(jq -r '.inbounds[0].protocol' /usr/local/etc/xray/config.json)
port=$(jq -r '.inbounds[0].port' /usr/local/etc/xray/config.json)
uuid=$(cat /usr/local/etc/xray/.keys | awk -F': ' '/uuid/ {print $2}')
pbk=$(cat /usr/local/etc/xray/.keys | awk -F': ' '/PublicKey/ {print $2}')
sid=$(cat /usr/local/etc/xray/.keys | awk -F': ' '/shortsid/ {print $2}')
ip=$(curl -4 -s icanhazip.com)

link="$protocol://$uuid@$ip:$port?security=reality&sni=www.microsoft.com&fp=chrome&pbk=$pbk&sid=$sid&type=tcp&flow=xtls-rprx-vision#main"

echo ""
echo "Ссылка для подключения:"
echo "$link"
echo ""
echo "QR-код:"
echo "$link" | qrencode -t ansiutf8
EOF
chmod +x /usr/local/bin/mainuser

# NEWUSER
cat << 'EOF' > /usr/local/bin/newuser
#!/bin/bash
read -p "Введите имя пользователя: " email

if [[ -z "$email" || "$email" == *" "* ]]; then
echo "Ошибка имени"
exit 1
fi

uuid=$(xray uuid)

jq --arg email "$email" --arg uuid "$uuid" \
'.inbounds[0].settings.clients += [{"email":$email,"id":$uuid,"flow":"xtls-rprx-vision"}]' \
/usr/local/etc/xray/config.json > tmp && mv tmp /usr/local/etc/xray/config.json

systemctl restart xray

pbk=$(cat /usr/local/etc/xray/.keys | awk -F': ' '/PublicKey/ {print $2}')
sid=$(cat /usr/local/etc/xray/.keys | awk -F': ' '/shortsid/ {print $2}')
ip=$(curl -4 -s icanhazip.com)

link="vless://$uuid@$ip:443?security=reality&sni=www.microsoft.com&fp=chrome&pbk=$pbk&sid=$sid&type=tcp&flow=xtls-rprx-vision#$email"

echo ""
echo "Ссылка:"
echo "$link"
echo ""
echo "QR-код:"
echo "$link" | qrencode -t ansiutf8
EOF
chmod +x /usr/local/bin/newuser

# USERLIST
cat << 'EOF' > /usr/local/bin/userlist
#!/bin/bash
echo "Список пользователей:"
jq -r '.inbounds[0].settings.clients[].email' /usr/local/etc/xray/config.json
EOF
chmod +x /usr/local/bin/userlist

systemctl restart xray

echo "Xray установлен"
mainuser
