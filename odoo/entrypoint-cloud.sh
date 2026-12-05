#!/bin/sh
set -eu

HTTP_PORT="${PORT:-8069}"
DB_HOST="${PGHOST:-${DB_HOST:-db}}"
DB_PORT="${PGPORT:-${DB_PORT:-5432}}"
DB_USER="${PGUSER:-${DB_USER:-odoo}}"
DB_PASSWORD="${PGPASSWORD:-${DB_PASSWORD:-odoo}}"
MASTER_PASSWORD="${ODOO_MASTER_PASSWORD:-invhub_odoo_master_2026}"
DATA_DIR="${ODOO_DATA_DIR:-/var/lib/odoo}"
CONF_FILE="/etc/odoo/odoo-cloud.conf"

mkdir -p "$DATA_DIR" /etc/odoo
if [ "$(id -u)" = "0" ]; then
    chown -R odoo:odoo "$DATA_DIR" /etc/odoo
fi

rm -f "$CONF_FILE"
cat > "$CONF_FILE" <<EOF
[options]
addons_path = /mnt/extra-addons,/usr/lib/python3/dist-packages/odoo/addons
data_dir = ${DATA_DIR}
admin_passwd = ${MASTER_PASSWORD}
db_host = ${DB_HOST}
db_port = ${DB_PORT}
db_user = ${DB_USER}
db_password = ${DB_PASSWORD}
http_interface = 0.0.0.0
http_port = ${HTTP_PORT}
proxy_mode = True
list_db = True
without_demo = all
workers = 0
limit_memory_soft = 1073741824
limit_memory_hard = 1610612736
limit_time_cpu = 120
limit_time_real = 240
log_level = info
EOF

echo "[inventoryhub] Starting Odoo 18 on 0.0.0.0:${HTTP_PORT} (db=${DB_HOST}:${DB_PORT}, uid=$(id -u))"

if [ "$(id -u)" = "0" ]; then
    chown odoo:odoo "$CONF_FILE"
    chmod 640 "$CONF_FILE"
    exec runuser -u odoo -- /usr/bin/odoo -c "$CONF_FILE"
else
    chmod 640 "$CONF_FILE"
    exec /usr/bin/odoo -c "$CONF_FILE"
fi