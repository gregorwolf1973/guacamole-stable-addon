#!/usr/bin/env bash
set -e

CONFIG_PATH=/data/options.json

# Read config options (with defaults if running outside HA)
if [ -f "${CONFIG_PATH}" ]; then
    LOG_LEVEL=$(jq -r '.log_level // "info"' ${CONFIG_PATH})
    GUACADMIN_PASSWORD=$(jq -r '.guacadmin_password // "guacadmin"' ${CONFIG_PATH})
    TOTP_ENABLED=$(jq -r '.totp_enabled // "false"' ${CONFIG_PATH})
    INGRESS_AUTO=$(jq -r 'if .ingress_ohne_anmeldung == false then "false" else "true" end' ${CONFIG_PATH})
    OSK_COLLAPSED=$(jq -r 'if .bildschirmtastatur_eingeklappt == false then "false" else "true" end' ${CONFIG_PATH})
    KBD_MODE=$(jq -r 'if .tastatur_art == "guacamole" then "guacamole" else "tablet" end' ${CONFIG_PATH})
else
    LOG_LEVEL="info"
    GUACADMIN_PASSWORD="guacadmin"
    TOTP_ENABLED="false"
    INGRESS_AUTO="true"
    OSK_COLLAPSED="true"
    KBD_MODE="tablet"
fi

echo "============================================================"
echo "  Guacamole Stable - Apache Guacamole 1.6.0 + FreeRDP 2.11"
echo "============================================================"
echo "  Log level: ${LOG_LEVEL}"
echo "  TOTP (2FA): ${TOTP_ENABLED}"
echo "  Ingress ohne Anmeldung: ${INGRESS_AUTO}"
echo "  Tastatur eingeklappt: ${OSK_COLLAPSED} (Art: ${KBD_MODE})"
echo "  Architecture: $(uname -m)"
echo "============================================================"

# -----------------------------------------------------------------------------
# 1. Initialize PostgreSQL on first run
# -----------------------------------------------------------------------------
if [ ! -s "${PGDATA}/PG_VERSION" ]; then
    echo "[init] First run: initializing PostgreSQL data directory at ${PGDATA}"
    mkdir -p "${PGDATA}"
    chown -R postgres:postgres "${PGDATA}"
    chmod 700 "${PGDATA}"
    sudo -u postgres /usr/lib/postgresql/14/bin/initdb -D "${PGDATA}" \
        --auth-local=trust --auth-host=md5 --encoding=UTF8

    cat >> "${PGDATA}/postgresql.conf" <<EOF
listen_addresses = 'localhost'
port = 5432
unix_socket_directories = '/tmp'
EOF
    NEEDS_DB_SETUP=1
else
    echo "[init] Existing PostgreSQL data found at ${PGDATA}"
    # Make sure ownership/permissions are correct (e.g. after a backup restore)
    chown -R postgres:postgres "${PGDATA}"
    chmod 700 "${PGDATA}"
    NEEDS_DB_SETUP=0
fi

# -----------------------------------------------------------------------------
# 2. Start PostgreSQL
# -----------------------------------------------------------------------------
echo "[postgres] Starting PostgreSQL..."
sudo -u postgres /usr/lib/postgresql/14/bin/pg_ctl -D "${PGDATA}" \
    -l /tmp/postgres.log -w start

# Wait for PostgreSQL
for i in $(seq 1 30); do
    if sudo -u postgres psql -h /tmp -c "SELECT 1" >/dev/null 2>&1; then
        echo "[postgres] Ready"
        break
    fi
    sleep 1
done

# -----------------------------------------------------------------------------
# 3. Setup Guacamole DB on first run
# -----------------------------------------------------------------------------
if [ "${NEEDS_DB_SETUP}" = "1" ]; then
    echo "[init] Creating Guacamole database and user..."
    sudo -u postgres psql -h /tmp <<-EOSQL
        CREATE DATABASE guacamole_db;
        CREATE USER guacamole_user WITH ENCRYPTED PASSWORD 'guacamole_pass';
        GRANT ALL PRIVILEGES ON DATABASE guacamole_db TO guacamole_user;
EOSQL

    echo "[init] Applying Guacamole schema..."
    cat /opt/guacamole-schema/*.sql | sudo -u postgres psql -h /tmp -d guacamole_db
    sudo -u postgres psql -h /tmp -d guacamole_db -c \
        "GRANT ALL ON ALL TABLES IN SCHEMA public TO guacamole_user;"
    sudo -u postgres psql -h /tmp -d guacamole_db -c \
        "GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO guacamole_user;"

    if [ "${GUACADMIN_PASSWORD}" != "guacadmin" ]; then
        echo "[init] Setting custom guacadmin password..."
        SALT_HEX=$(openssl rand -hex 32 | tr '[:lower:]' '[:upper:]')
        HASH_HEX=$(printf '%s' "${GUACADMIN_PASSWORD}${SALT_HEX}" \
            | sha256sum | awk '{print $1}' | tr '[:lower:]' '[:upper:]')

        sudo -u postgres psql -h /tmp -d guacamole_db <<-EOSQL
            UPDATE guacamole_user 
            SET password_hash = decode('${HASH_HEX}', 'hex'),
                password_salt = decode('${SALT_HEX}', 'hex'),
                password_date = CURRENT_TIMESTAMP
            WHERE entity_id = (
                SELECT entity_id FROM guacamole_entity 
                WHERE name = 'guacadmin' AND type = 'USER'
            );
EOSQL
    fi
    echo "[init] Database setup complete."
fi

# -----------------------------------------------------------------------------
# 3b. Schema upgrade for databases created by Guacamole 1.5.x
#     1.6.0 only adds the AUDIT system permission. Back up once, then apply
#     idempotently (IF NOT EXISTS) on every start.
# -----------------------------------------------------------------------------
if [ "${NEEDS_DB_SETUP}" != "1" ]; then
    HAS_AUDIT=$(sudo -u postgres psql -h /tmp -d guacamole_db -tAc \
        "SELECT 1 FROM pg_enum e JOIN pg_type t ON t.oid = e.enumtypid
         WHERE t.typname = 'guacamole_system_permission_type' AND e.enumlabel = 'AUDIT';" 2>/dev/null || true)
    if [ "${HAS_AUDIT}" != "1" ]; then
        BACKUP_FILE="/data/guacamole_db-vor-1.6.0-$(date +%Y%m%d-%H%M%S).sql"
        echo "[upgrade] Backing up database to ${BACKUP_FILE}..."
        # shellcheck disable=SC2024  # root writes the file on purpose
        sudo -u postgres pg_dump -h /tmp guacamole_db > "${BACKUP_FILE}"
        chmod 600 "${BACKUP_FILE}"
        echo "[upgrade] Upgrading database schema to Guacamole 1.6.0..."
        sudo -u postgres psql -h /tmp -d guacamole_db -v ON_ERROR_STOP=1 -c \
            "ALTER TYPE guacamole_system_permission_type ADD VALUE IF NOT EXISTS 'AUDIT' BEFORE 'ADMINISTER';"
        echo "[upgrade] Schema upgrade complete."
    fi
fi

# -----------------------------------------------------------------------------
# 4. Manage TOTP extension based on config
# -----------------------------------------------------------------------------
TOTP_JAR_BUNDLED="/opt/guacamole-bundled/guacamole-auth-totp-1.6.0.jar"
TOTP_JAR_ACTIVE="/etc/guacamole/extensions/guacamole-auth-totp-1.6.0.jar"

if [ "${TOTP_ENABLED}" = "true" ]; then
    if [ ! -f "${TOTP_JAR_ACTIVE}" ] && [ -f "${TOTP_JAR_BUNDLED}" ]; then
        echo "[config] Activating TOTP extension..."
        cp "${TOTP_JAR_BUNDLED}" "${TOTP_JAR_ACTIVE}"
    fi
    
    # Clean up TOTP enrollment data if user wants a fresh start
    # (not done automatically - user must enable totp_reset option if needed)
else
    if [ -f "${TOTP_JAR_ACTIVE}" ]; then
        echo "[config] Deactivating TOTP extension..."
        rm -f "${TOTP_JAR_ACTIVE}"
        # Clean up TOTP enrollment data so users can login with password only
        sudo -u postgres psql -h /tmp -d guacamole_db -c \
            "DELETE FROM guacamole_user_attribute WHERE attribute_name LIKE 'guac-totp-%';" \
            >/dev/null 2>&1 || true
    fi
fi

# -----------------------------------------------------------------------------
# 4b. Header auth extension (auto login for ingress only)
# -----------------------------------------------------------------------------
HEADER_JAR_BUNDLED="/opt/guacamole-bundled/guacamole-auth-header-1.6.0.jar"
HEADER_JAR_ACTIVE="/etc/guacamole/extensions/guacamole-auth-header-1.6.0.jar"
INGRESS_HEADER="X-Guac-Ingress-User"

if [ "${INGRESS_AUTO}" = "true" ]; then
    if [ ! -f "${HEADER_JAR_ACTIVE}" ] && [ -f "${HEADER_JAR_BUNDLED}" ]; then
        echo "[config] Activating header auth extension (ingress auto login)..."
        cp "${HEADER_JAR_BUNDLED}" "${HEADER_JAR_ACTIVE}"
    fi
    # Only the ingress server (port 8099, restricted to the HA supervisor) sets the header
    echo "proxy_set_header ${INGRESS_HEADER} guacadmin;" > /etc/guacamole-nginx/ingress-auth.conf
else
    if [ -f "${HEADER_JAR_ACTIVE}" ]; then
        echo "[config] Deactivating header auth extension..."
        rm -f "${HEADER_JAR_ACTIVE}"
    fi
    echo "proxy_set_header ${INGRESS_HEADER} \"\";" > /etc/guacamole-nginx/ingress-auth.conf
fi

# -----------------------------------------------------------------------------
# 4c. Keyboard extension (keyboard on by default, starts collapsed)
#     tablet = device keyboard via text input, guacamole = on-screen keyboard
# -----------------------------------------------------------------------------
rm -f /etc/guacamole/extensions/guacamole-stable-tastatur*.jar
if [ "${OSK_COLLAPSED}" = "true" ]; then
    KBD_JAR="/opt/guacamole-bundled/guacamole-stable-tastatur-${KBD_MODE}.jar"
    if [ -f "${KBD_JAR}" ]; then
        echo "[config] Activating keyboard extension (${KBD_MODE})..."
        cp "${KBD_JAR}" /etc/guacamole/extensions/
    fi
else
    echo "[config] Keyboard extension disabled"
fi

# -----------------------------------------------------------------------------
# 4d. Connection guard (never connect the same client twice), always active
# -----------------------------------------------------------------------------
cp /opt/guacamole-bundled/guacamole-stable-verbindung.jar /etc/guacamole/extensions/

# -----------------------------------------------------------------------------
# 5. Generate guacamole.properties
# -----------------------------------------------------------------------------
echo "[config] Writing guacamole.properties..."
cat > /etc/guacamole/guacamole.properties <<EOF
# guacd
guacd-hostname: localhost
guacd-port: 4822

# PostgreSQL JDBC
postgresql-hostname: localhost
postgresql-port: 5432
postgresql-database: guacamole_db
postgresql-username: guacamole_user
postgresql-password: guacamole_pass
postgresql-auto-create-accounts: false
EOF

# Header auth (ingress auto login) - direct access still shows the login form,
# because nginx strips this header on port 8080
if [ "${INGRESS_AUTO}" = "true" ]; then
    cat >> /etc/guacamole/guacamole.properties <<EOF

# Header authentication (ingress only)
http-auth-header: ${INGRESS_HEADER}
EOF
fi

# Add TOTP config if enabled
if [ "${TOTP_ENABLED}" = "true" ]; then
    echo "[config] TOTP (2FA) enabled"
    cat >> /etc/guacamole/guacamole.properties <<EOF

# TOTP 2FA
totp-issuer: Guacamole
totp-digits: 6
totp-period: 30
totp-mode: sha1
EOF
fi

# -----------------------------------------------------------------------------
# 6. Start guacd in background
# -----------------------------------------------------------------------------
echo "[guacd] Starting guacd 1.6.0 with FreeRDP 2.11..."
LD_LIBRARY_PATH=/opt/freerdp/lib:/opt/guacamole/lib \
    /opt/guacamole/sbin/guacd -b 127.0.0.1 -L "${LOG_LEVEL}" -f &
GUACD_PID=$!

# Wait for guacd
for i in $(seq 1 15); do
    if nc -z 127.0.0.1 4822 2>/dev/null; then
        echo "[guacd] Ready on port 4822 (PID ${GUACD_PID})"
        break
    fi
    sleep 1
done

# -----------------------------------------------------------------------------
# 7. Graceful shutdown handler
# -----------------------------------------------------------------------------
TOMCAT_PID=""
NGINX_PID=""
shutdown_handler() {
    echo "[shutdown] Stopping services..."
    trap - SIGTERM SIGINT
    if [ -n "${NGINX_PID}" ]; then
        kill -TERM "${NGINX_PID}" 2>/dev/null || true
        wait "${NGINX_PID}" 2>/dev/null || true
    fi
    if [ -n "${TOMCAT_PID}" ]; then
        kill -TERM "${TOMCAT_PID}" 2>/dev/null || true
        wait "${TOMCAT_PID}" 2>/dev/null || true
    fi
    kill -TERM "${GUACD_PID}" 2>/dev/null || true
    wait "${GUACD_PID}" 2>/dev/null || true
    sudo -u postgres /usr/lib/postgresql/14/bin/pg_ctl -D "${PGDATA}" -m fast -w stop || true
    echo "[shutdown] Done."
    exit 0
}
trap shutdown_handler SIGTERM SIGINT

# -----------------------------------------------------------------------------
# 8. Start Tomcat
# -----------------------------------------------------------------------------
# Tomcat is started in the background and waited for (instead of exec) so the
# shutdown handler above actually runs on SIGTERM and can stop guacd and
# PostgreSQL cleanly.
echo "[tomcat] Starting Tomcat with Guacamole webapp..."
export JAVA_OPTS="-Xms256m -Xmx512m"
export GUACAMOLE_HOME=/etc/guacamole

"${CATALINA_HOME}/bin/catalina.sh" run &
TOMCAT_PID=$!

# -----------------------------------------------------------------------------
# 9. Start nginx (8080 direct, 8099 ingress) in front of Tomcat (127.0.0.1:8081)
# -----------------------------------------------------------------------------
echo "[nginx] Testing configuration..."
nginx -t -c /etc/guacamole-nginx/nginx.conf
echo "[nginx] Starting nginx on 8080 (direct) and 8099 (ingress)..."
nginx -c /etc/guacamole-nginx/nginx.conf &
NGINX_PID=$!

# Wait for Tomcat; if it exits on its own, shut the other services down too.
set +e
wait "${TOMCAT_PID}"
TOMCAT_EXIT=$?
set -e
echo "[tomcat] Tomcat exited with code ${TOMCAT_EXIT}"
TOMCAT_PID=""
shutdown_handler
