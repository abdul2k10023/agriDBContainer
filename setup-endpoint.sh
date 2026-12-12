#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
ip=${1:?Supply PC LAN IPv4 address}
[[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
mkdir -p .endpoint/socket .endpoint/body .endpoint/proxy
if ! grep -q '^GATEWAY_PASSWORD=' .env; then
    printf 'GATEWAY_PASSWORD=%s\nHOST_UID=%s\nHOST_GID=%s\n' "$(openssl rand -hex 32)" "$(id -u)" "$(id -g)" >> .env
fi
if [[ ! -f .endpoint/server.crt ]]; then
    openssl req -x509 -newkey rsa:3072 -nodes -days 730 -subj "/CN=$ip" -addext "subjectAltName=IP:$ip" -keyout .endpoint/server.key -out .endpoint/server.crt
fi
test -f .endpoint/token || openssl rand -hex 32 > .endpoint/token
token=$(cat .endpoint/token)
cat > .endpoint/nginx.conf <<CONF
pid nginx.pid;
error_log stderr warn;
events { worker_connections 64; }
http {
 map \$http_upgrade \$connection_upgrade { default upgrade; '' close; }
 server {
   listen $ip:3101 ssl;
   ssl_certificate server.crt;
   ssl_certificate_key server.key;
   ssl_protocols TLSv1.2 TLSv1.3;
   allow 192.168.178.0/24;
   deny all;
   error_page 497 =301 https://$ip:3101\$request_uri;
   location / {
     proxy_set_header Host \$http_host;
     proxy_set_header X-Forwarded-Proto https;
     proxy_http_version 1.1;
     proxy_set_header Upgrade \$http_upgrade;
     proxy_set_header Connection \$connection_upgrade;
     proxy_pass http://127.0.0.1:3101;
   }
 }
 access_log off;
 client_body_temp_path body;
 proxy_temp_path proxy;
 fastcgi_temp_path fastcgi;
 scgi_temp_path scgi;
 uwsgi_temp_path uwsgi;
 server {
   listen $ip:8443 ssl;
   ssl_certificate server.crt;
   ssl_certificate_key server.key;
   ssl_protocols TLSv1.2 TLSv1.3;
   client_max_body_size 128k;
   location = /rpc/submit_batches {
     if (\$request_method != POST) { return 405; }
     if (\$http_authorization != "Bearer $token") { return 401; }
     proxy_set_header Authorization "";
     proxy_pass http://unix:$PWD/.endpoint/socket/postgrest.sock:;
   }
   location / { return 404; }
 }
}
CONF
source .env
docker-compose exec -T -e "GATEWAY_PASSWORD=$GATEWAY_PASSWORD" postgres sh -c 'psql -X -U agri -d moisture -v password="$GATEWAY_PASSWORD"' < endpoint.sql
docker-compose -f docker-compose.yml -f endpoint-compose.yml up -d --no-deps gateway
systemctl --user link "$PWD/moisture-endpoint.service"
systemctl --user daemon-reload
systemctl --user enable moisture-endpoint.service
systemctl --user restart moisture-endpoint.service
