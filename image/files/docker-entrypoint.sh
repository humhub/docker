#!/bin/bash

#----------------------------------------------------------------------
# SPLASH SCREEN
#----------------------------------------------------------------------

echo
echo '        ,---__                                                         '
echo '       /      ---__                                                    '
echo '     /             --.      _    _                                     '
echo '   /                 |     | |  | |                 |    |       |     '
echo ' /              ,-,__|  ,. | |__| |_   _ _ __ ___   |    |       |     '
echo '|              (   __. (  =   __  | | | | `_ ` _ \  |----| .   . |---. '
echo ' \              `-´  |  `´ | |  | | |_| | | | | | | |    | |   | |   | '
echo '   \                 |     |_|  |_|\__,_|_| |_| |_| |    | `___| `___´ '
echo '     \           __--´                                                 '
echo '       \    __---                                                      '
echo '        `---                                                           '
echo
echo

# Default values for all HUMHUB_DOCKER__* settings are declared as ENV in the
# Dockerfile (the single source of truth). Operators override them via -e / compose.

#----------------------------------------------------------------------
# MOUNTED DATA FOLDER HANDLING
#----------------------------------------------------------------------

#--- Ensure mounted data folder structure
mkdir -p /data/{uploads,logs,config,modules,modules-custom,themes,caddy}
touch /data/logs/app.log

#--- Provide the example configuration files of this HumHub version next to the own ones
cp /app/config/*.example.php /data/config/

# Since HumHub v1.19, the default theme is no longer located in the themes folder.
# The themes folder is now reserved for custom themes only.
# Remove the default theme if it still exists (e.g. after an upgrade from an older version).
rm -rf /data/themes/HumHub

#--- Check Permissions (ownership + owner access only; group/other bits are set by HumHub or the host admin)
# Single pass; only touches entries that need fixing (no metadata writes / ctime changes on correct entries)
find /app/protected/runtime /app/public/assets /data/* \
  \( ! -user www-data -o ! -group www-data \) -exec chown -h www-data:www-data {} + , \
  \( \( -type d ! -perm -u=rwx \) -o \( -type f ! -perm -u=rw \) \) -exec chmod u+rwX {} +
# Let www-data traverse /data without taking ownership of a bind-mounted host directory
chmod o+x /data

#----------------------------------------------------------------------
# HUMHUB INIT
#----------------------------------------------------------------------

#--- Ensure migrations and module updates are only executed in frankenphp context
if [ "$HUMHUB_DOCKER__AUTOSTART_FRANKENPHP" = "true" ]; then
  su www-data -s /bin/bash -c '/app/bin/humhub-startup.sh'
fi

if [ -n "$HUMHUB_CONFIG__COMPONENTS__DB__DSN" ] && [ -n "$HUMHUB_CONFIG__COMPONENTS__DB__USERNAME" ]; then
  AUTO_SETUP=true
fi
export HUMHUB_CONFIG__MODULES__INSTALLER__ENABLE_AUTO_SETUP="$AUTO_SETUP"

#----------------------------------------------------------------------
# Caddy: Configuration
#----------------------------------------------------------------------
export CADDY_SERVER_EXTRA_DIRECTIVES+="$(cat <<'EOF'
  # FrankenPHP omits Host from getallheaders(), so Yii builds URLs from SERVER_NAME and SERVER_PORT
  # (e.g. https://host:80 behind a TLS-terminating proxy). Pass Host as X-Forwarded-Host if the proxy
  # did not send one. Yii only uses it from trusted hosts.
  @noForwardedHost header !X-Forwarded-Host
  request_header @noForwardedHost X-Forwarded-Host {http.request.hostport}
EOF
)"

#--- Logging: server runtime/error log (Caddy default logger), see docs/logging.md
if [ "$HUMHUB_DOCKER__SERVER_LOG" != "true" ]; then
  _server_log_output="output discard"
elif [ "$HUMHUB_DOCKER__SERVER_LOG_TARGET" = "file" ]; then
  _server_log_output="output file ${HUMHUB_DOCKER__SERVER_LOG_FILE}"
else
  _server_log_output="output ${HUMHUB_DOCKER__SERVER_LOG_TARGET}"
fi
export CADDY_GLOBAL_OPTIONS+="$(cat <<EOF

  log {
    ${_server_log_output}
    level ${HUMHUB_DOCKER__SERVER_LOG_LEVEL}
    format ${HUMHUB_DOCKER__SERVER_LOG_FORMAT}
  }
EOF
)"

#--- Logging: HTTP access log (site-scoped, opt-out via ACCESS_LOG=false)
if [ "$HUMHUB_DOCKER__ACCESS_LOG" = "true" ]; then
  if [ "$HUMHUB_DOCKER__ACCESS_LOG_TARGET" = "file" ]; then
    _access_log_output="output file ${HUMHUB_DOCKER__ACCESS_LOG_FILE} {
      roll_size ${HUMHUB_DOCKER__ACCESS_LOG_ROLL_SIZE}
      roll_keep ${HUMHUB_DOCKER__ACCESS_LOG_ROLL_KEEP}
    }"
  else
    _access_log_output="output ${HUMHUB_DOCKER__ACCESS_LOG_TARGET}"
  fi
  export CADDY_SERVER_EXTRA_DIRECTIVES+="$(cat <<EOF

  # HTTP access log
  log {
    ${_access_log_output}
    format ${HUMHUB_DOCKER__ACCESS_LOG_FORMAT}
  }
EOF
)"
fi

#--- Caddy: Enable SendFile
export HUMHUB_FIXED_SETTINGS__FILE__USE_X_SENDFILE=1
export CADDY_SERVER_EXTRA_DIRECTIVES+="$(cat <<'EOF'
    # Enable Sendfile
    intercept {
        # Uploads are outside the document root, so HumHub hands out their absolute path
        @accel header X-Accel-Redirect /data/uploads/*
        handle_response @accel {
            root /
            rewrite * {resp.header.X-Accel-Redirect}
            method * GET
            header -X-Accel-Redirect
            file_server
        }
    }

EOF
)"

#----------------------------------------------------------------------
# Enable Mercure
#----------------------------------------------------------------------
if [ "${HUMHUB_DOCKER__MERCURE_ENABLE}" = "true" ]; then
  export MERCURE_SECRET_PUB="$(head -c 32 /dev/urandom | base64)"
  export MERCURE_SECRET_SUB="$(head -c 32 /dev/urandom | base64)"
  # Stable token identifiers for both listeners, including behind a TLS-terminating proxy.
  : "${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__ISSUER:=https://humhub.invalid}"
  export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__ISSUER
  : "${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__RESOURCE_IDENTIFIER:=https://humhub.invalid/.well-known/mercure}"
  export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__RESOURCE_IDENTIFIER
  : "${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__GROUP_SUBSCRIBER_TOPICS:=true}"
  export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__GROUP_SUBSCRIBER_TOPICS
  export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__CLASS='humhub\modules\live\driver\MercurePushDriver'
  export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__JWT_KEY_SUBSCRIBER="${MERCURE_SECRET_SUB}"
  export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__JWT_KEY_PUBLISHER="${MERCURE_SECRET_PUB}"

  # The hub is embedded in this container. The browser subscribes over the public
  # SERVER_NAME address (usually HTTPS), but the server also has to publish to the hub
  # from inside the container. Publishing over the public HTTPS address via loopback is
  # fragile: it relies on Caddy's short-lived internal-CA certificate for the loopback
  # host, and during container (re)start and certificate rotation the TLS handshake
  # intermittently fails with "tlsv1 alert internal error", dropping live updates.
  #
  # Instead, publish over a plaintext HTTP listener bound to a loopback-only,
  # unpublished port. Caddy's "local" Mercure transport is process-global, so a publish
  # on this listener reaches subscribers connected via the public address - without TLS,
  # certificate lifecycle or HTTPS redirects. Honors an explicit internalHubUrl override
  # (in which case no extra listener is added).
  #
  # IPv4 loopback only: on hosts with IPv6 disabled the container has no ::1, and a
  # listener bound to it would make Caddy fail to start. 127.0.0.1 exists everywhere.
  if [ -z "${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__INTERNAL_HUB_URL}" ]; then
    _mercure_internal_port="${HUMHUB_DOCKER__MERCURE_INTERNAL_PORT:-9080}"
    export HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__INTERNAL_HUB_URL="http://127.0.0.1:${_mercure_internal_port}/.well-known/mercure"
    export CADDY_EXTRA_CONFIG+="$(cat <<EOF

# Internal Mercure publish endpoint: plaintext HTTP, bound to IPv4 loopback only on an
# unpublished port. Shares the process-global "local" transport with the public hub
# so server-side publishing avoids the fragile loopback TLS handshake.
http://127.0.0.1:${_mercure_internal_port} {
      bind 127.0.0.1
      mercure {
            name humhub
            transport local
            resource_identifier ${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__RESOURCE_IDENTIFIER}
            issuer ${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__ISSUER} {
                  publisher {
                        jwt {env.MERCURE_SECRET_PUB} HS256
                  }
                  subscriber {
                        jwt {env.MERCURE_SECRET_SUB} HS256
                  }
            }
      }
}
EOF
)"
  fi

  mkdir -p /data/caddy; chown www-data:www-data /data/caddy
  export CADDY_SERVER_EXTRA_DIRECTIVES+="$(cat <<EOF
      # Share the named local transport and token identifiers with the loopback listener.
      mercure {
            name humhub
            transport local
            resource_identifier ${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__RESOURCE_IDENTIFIER}
            issuer ${HUMHUB_CONFIG__COMPONENTS__LIVE__DRIVER__ISSUER} {
                  publisher {
                        jwt {env.MERCURE_SECRET_PUB} HS256
                  }
                  subscriber {
                        jwt {env.MERCURE_SECRET_SUB} HS256
                  }
            }
      }
EOF
)"
fi


#----------------------------------------------------------------------
# STARTUP
#----------------------------------------------------------------------

if [ -z "$@" ]; then
  exec /usr/bin/supervisord -c /etc/supervisor/supervisord.conf --nodaemon
else
  exec PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin $@
fi
