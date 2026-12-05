#!/bin/sh
set -eu

HTTP_PORT="${PORT:-8069}"
DB_HOST="${PGHOST:-${DB_HOST:-db}}"
DB_PORT="${PGPORT:-${DB_PORT:-5432}}"
ADMIN_DB_USER="${PGUSER:-${DB_USER:-odoo}}"
DB_PASSWORD="${PGPASSWORD:-${DB_PASSWORD:-odoo}}"
DATA_DIR="${ODOO_DATA_DIR:-/var/lib/odoo}"
CONF_FILE="/etc/odoo/odoo-cloud.conf"

# Security defaults: lock DB manager and pin to the single production database.
# Can be temporarily overridden via Railway Variables (ODOO_LIST_DB=True) if needed.
LIST_DB="${ODOO_LIST_DB:-False}"
DB_FILTER="${ODOO_DBFILTER:-^inventoryhub_erp$}"

if [ -n "${ODOO_MASTER_PASSWORD:-}" ]; then
    MASTER_PASSWORD="$ODOO_MASTER_PASSWORD"
else
    MASTER_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
    echo "[inventoryhub] Notice: ODOO_MASTER_PASSWORD not set; using ephemeral runtime password."
fi

ODOO_DB_USER="$ADMIN_DB_USER"

if [ "$ADMIN_DB_USER" = "postgres" ]; then
    ODOO_DB_USER="odoo"
    echo "[inventoryhub] Switching away from restricted 'postgres' user to '${ODOO_DB_USER}'..."
    DB_HOST="$DB_HOST" \
    DB_PORT="$DB_PORT" \
    ADMIN_DB_USER="$ADMIN_DB_USER" \
    DB_PASSWORD="$DB_PASSWORD" \
    ODOO_DB_USER="$ODOO_DB_USER" \
    python3 - <<'PYEOF'
import os
import sys
import time
import psycopg2
from psycopg2 import sql

host = os.environ["DB_HOST"]
port = int(os.environ["DB_PORT"])
admin_user = os.environ["ADMIN_DB_USER"]
password = os.environ["DB_PASSWORD"]
app_user = os.environ["ODOO_DB_USER"]

for attempt in range(1, 16):
    try:
        conn = psycopg2.connect(
            host=host,
            port=port,
            user=admin_user,
            password=password,
            dbname="postgres",
            connect_timeout=5,
        )
        conn.autocommit = True
        with conn.cursor() as cur:
            cur.execute("SELECT 1 FROM pg_roles WHERE rolname = %s", (app_user,))
            if cur.fetchone():
                cur.execute(
                    sql.SQL("ALTER ROLE {} WITH LOGIN CREATEDB PASSWORD %s").format(
                        sql.Identifier(app_user)
                    ),
                    (password,),
                )
            else:
                cur.execute(
                    sql.SQL("CREATE ROLE {} WITH LOGIN CREATEDB PASSWORD %s").format(
                        sql.Identifier(app_user)
                    ),
                    (password,),
                )
        conn.close()
        print(f"[inventoryhub] Ready: PostgreSQL role '{app_user}' configured.", flush=True)
        sys.exit(0)
    except Exception as exc:
        print(f"[inventoryhub] Waiting for PostgreSQL ({attempt}/15): {exc}", file=sys.stderr, flush=True)
        time.sleep(2)

print("[inventoryhub] Failed to configure PostgreSQL role.", file=sys.stderr, flush=True)
sys.exit(1)
PYEOF
fi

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
db_user = ${ODOO_DB_USER}
db_password = ${DB_PASSWORD}
dbfilter = ${DB_FILTER}
http_interface = 0.0.0.0
http_port = ${HTTP_PORT}
proxy_mode = True
list_db = ${LIST_DB}
without_demo = all
workers = 0
limit_memory_soft = 1073741824
limit_memory_hard = 1610612736
limit_time_cpu = 120
limit_time_real = 240
log_level = info
EOF

echo "[inventoryhub] Starting Odoo 18 on 0.0.0.0:${HTTP_PORT} (db=${DB_HOST}:${DB_PORT}, user=${ODOO_DB_USER}, list_db=${LIST_DB}, dbfilter=${DB_FILTER})"

unset PGUSER PGPASSWORD PGHOST PGPORT PGDATABASE DATABASE_URL ODOO_MASTER_PASSWORD

if [ "$(id -u)" = "0" ]; then
    chown odoo:odoo "$CONF_FILE"
    chmod 640 "$CONF_FILE"
    exec runuser -u odoo -- /usr/bin/odoo -c "$CONF_FILE"
else
    chmod 640 "$CONF_FILE"
    exec /usr/bin/odoo -c "$CONF_FILE"
fi