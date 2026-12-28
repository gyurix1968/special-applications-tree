#!/bin/sh
# Connects Casdoor, Nextcloud, Open WebUI and Nextcloud MCP without manual steps.
# User documentation: AI-WORKSPACE.md in the root of this repository.
#
# Runs as the container "nextcloudmcp-setup" each time Nextcloud MCP is installed
# or updated, before the MCP server starts. It is safe to run again.
#
# This file is the source. The container reads the copy in setup-nextcloudmcp.json,
# because the platform only deploys *.json files. After a change run: python3 build-setup.py
#
# Never write a hash sign directly followed by a capital letter in this file: the
# platform would replace it as a form placeholder. build-setup.py checks this.

set -u

SERVICES="${SERVICES:-/etc/user/config/services}"
SECRETS="${SECRETS:-/etc/user/secret}"
SSO_DIR="${SSO_DIR:-/etc/user/data/openwebui/sso}"
LOG_FILE="${LOG_FILE:-/etc/user/data/nextcloudmcp/setup.log}"
SCHEME="${SCHEME:-https}"
WAIT_SECONDS="${WAIT_SECONDS:-600}"

CASDOOR_APP="${CASDOOR_APP:-casdoorapp-app}"
CASDOOR_DB="${CASDOOR_DB:-casdoorpostgres-db}"
NEXTCLOUD_PHP="${NEXTCLOUD_PHP:-nextcloudphp-fpm}"
OPENWEBUI_DB="${OPENWEBUI_DB:-openwebuipostgres-db}"
OPENWEBUI_APP="${OPENWEBUI_APP:-openwebuiapp}" # name prefix, the platform adds a random ending

NAME=safebox # Casdoor organization, application and client ID, Nextcloud provider
MCP_SECRET="$SECRETS/nextcloudmcp/nextcloudmcp.json"
SCOPES="openid profile email offline_access files.read files.write notes.read notes.write calendar.read calendar.write contacts.read contacts.write deck.read deck.write"

# Messages go to the log and to stderr, because many functions return a value on stdout
say() { echo "$(date '+%F %T') $*" | tee -a "$LOG_FILE" >&2; }
die() {
    say "FAILED: $*"
    exit 1
}

random_hex() { head -c 32 /dev/urandom | sha256sum | cut -d ' ' -f1; }

# wait_for <what> <command...>
wait_for() {
    what="$1"
    shift
    waited=0
    until "$@" >/dev/null 2>&1; do
        [ "$waited" -ge "$WAIT_SECONDS" ] && die "$what is not ready after $WAIT_SECONDS seconds. Wait a little, then press Update on Nextcloud MCP."
        [ "$waited" -eq 0 ] && say "Waiting for $what"
        sleep 5
        waited=$((waited + 5))
    done
}

# sql <database container>, statement on stdin. Prints plain rows.
sql() { docker exec -i "$1" sh -c 'psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -At'; }

occ() { docker exec -u 82 "$NEXTCLOUD_PHP" php occ --no-interaction "$@"; }

# A form field that was left empty, or that the form did not send at all
mcp_value() { jq -r --arg k "$1" '.nextcloudmcpapp[$k] // "" | if startswith("#") then "" else . end' "$MCP_SECRET"; }

# ---------------------------------------------------------------- 1. checks

domain_of() {
    [ -f "$SERVICES/service-$1.json" ] || die "$2 is not installed. Install it first, then press Update on Nextcloud MCP."
    d=$(jq -r '.main.DOMAIN // ""' "$SERVICES/service-$1.json")
    case "$d" in "" | null | \#*) die "$2 has no domain." ;; esac
    echo "$d"
}

find_openwebui() { docker ps --format '{{.Names}}' | grep -E "^$OPENWEBUI_APP(-|\$)" | head -n 1; }

openwebui_exists() { [ -n "$(find_openwebui)" ]; }

discover() {
    ID_DOMAIN=$(domain_of casdoor Casdoor) || exit 1
    CLOUD_DOMAIN=$(domain_of nextcloud Nextcloud) || exit 1
    AI_DOMAIN=$(domain_of openwebui 'Open WebUI') || exit 1
    MCP_DOMAIN=$(domain_of nextcloudmcp 'Nextcloud MCP') || exit 1
    ID_URL="$SCHEME://$ID_DOMAIN"
    CLOUD_URL="$SCHEME://$CLOUD_DOMAIN"
    AI_URL="$SCHEME://$AI_DOMAIN"
    MCP_URL="$SCHEME://$MCP_DOMAIN"

    # Check this before anything is changed
    wait_for "Open WebUI" openwebui_exists
    docker inspect "$(find_openwebui)" --format '{{range .Mounts}}{{.Destination}} {{end}}' | grep -qw /sso ||
        die "This Open WebUI was installed from an older template. Press Update on Open WebUI first, then on Nextcloud MCP."

    wait_for "Casdoor" docker exec "$CASDOOR_APP" curl -fsS http://localhost:8000/api/health
    CASDOOR_LOGIN=$(echo "select client_id || ':' || client_secret from application where owner = 'admin' and name = 'app-built-in';" | sql "$CASDOOR_DB")
    [ -n "$CASDOOR_LOGIN" ] || die "The built-in application of Casdoor was not found."
}

# The advanced fields of the form allow a connection that was set up by hand
# (another client in Casdoor, or another login provider). Leave that one alone.
is_manual() {
    [ -n "$(mcp_value NEXTCLOUD_OIDC_CLIENT_ID)" ] && [ "$(mcp_value NEXTCLOUD_OIDC_CLIENT_ID)" != "$NAME" ]
}

# --------------------------------------------------------------- 2. Casdoor

# casdoor <path> [json body]
casdoor() {
    if [ $# -gt 1 ]; then
        reply=$(printf '%s' "$2" | docker exec -i "$CASDOOR_APP" curl -sS --max-time 30 -u "$CASDOOR_LOGIN" \
            -H 'Content-Type: application/json' --data-binary @- "http://localhost:8000/api/$1")
    else
        reply=$(docker exec "$CASDOOR_APP" curl -sS --max-time 30 -u "$CASDOOR_LOGIN" "http://localhost:8000/api/$1")
    fi
    [ "$(printf '%s' "$reply" | jq -r '.status' 2>/dev/null)" = "ok" ] ||
        die "Casdoor refused ${1%%\?*}: $(printf '%s' "$reply" | jq -r '.msg' 2>/dev/null)"
    printf '%s' "$reply" | jq -c '.data'
}

setup_casdoor() {
    # Every user of the organization "built-in" is a global administrator.
    # Nobody may register there.
    app=$(casdoor "get-application?id=admin/app-built-in") || exit 1
    if [ "$(printf '%s' "$app" | jq -r '.enableSignUp')" = "true" ]; then
        out=$(casdoor "update-application?id=admin/app-built-in" "$(printf '%s' "$app" | jq -c '.enableSignUp = false')") || exit 1
        say "Casdoor: public registration of administrators switched off"
    fi

    org=$(casdoor "get-organization?id=admin/$NAME") || exit 1
    if [ "$org" = "null" ]; then
        builtin=$(casdoor "get-organization?id=admin/built-in") || exit 1
        out=$(casdoor add-organization "$(printf '%s' "$builtin" | jq -c --arg n "$NAME" --arg u "$AI_URL" '
            .name = $n | .displayName = "Safebox" | .websiteUrl = $u | .createdTime = (now | todate)
            | .hasPrivilegeConsent = false | .enableTour = false | .isProfilePublic = false
            | .masterPassword = "" | .defaultPassword = "" | .defaultApplication = $n')") || exit 1
        say "Casdoor: organization $NAME created"
    fi

    # One application for all three apps. Its tokens are accepted by all three,
    # so nobody has to connect the apps by hand.
    app=$(casdoor "get-application?id=admin/$NAME") || exit 1
    CLIENT_SECRET=$(echo "select client_secret from application where owner = 'admin' and name = '$NAME';" | sql "$CASDOOR_DB")
    [ -n "$CLIENT_SECRET" ] || CLIENT_SECRET=$(random_hex)
    action="update-application?id=admin/$NAME"
    if [ "$app" = "null" ]; then
        action=add-application
        app='{}'
    fi
    app=$(printf '%s' "$app" | jq -c --arg n "$NAME" --arg s "$CLIENT_SECRET" --arg ai "$AI_URL" --arg cloud "$CLOUD_URL" --arg mcp "$MCP_URL" '
        .owner = "admin" | .name = $n | .organization = $n | .displayName = "Safebox"
        | .createdTime = (.createdTime // (now | todate))
        | .homepageUrl = $ai | .cert = "cert-built-in" | .clientId = $n | .clientSecret = $s
        | .enablePassword = true | .enableSignUp = false
        | .enableSigninSession = true | .enableAutoSignin = true
        | .signinMethods = [{name: "Password", displayName: "Password", rule: "All"}]
        | .grantTypes = ["authorization_code", "refresh_token"]
        | .tokenFormat = "JWT" | .scopes = []
        | .expireInHours = (if (.expireInHours // 0) > 0 then .expireInHours else 24 end)
        | .refreshExpireInHours = (if (.refreshExpireInHours // 0) > 0 then .refreshExpireInHours else 720 end)
        | .redirectUris = [
            $cloud + "/apps/user_oidc/code", $cloud + "/login",
            $ai + "/oauth/oidc/callback", $ai + "/auth", $ai + "/",
            $mcp + "/oauth/callback"]')
    out=$(casdoor "$action" "$app") || exit 1
    say "Casdoor: application $NAME is ready"

    # The first person: same name, email and password as the Open WebUI administrator
    owui="$SECRETS/openwebui/openwebui.json"
    ADMIN_EMAIL=$(jq -r '.openwebuiapp.WEBUI_ADMIN_EMAIL // "" | ascii_downcase' "$owui")
    # Casdoor allows letters and digits, separated by single hyphens
    USER_NAME=$(printf '%s' "$ADMIN_EMAIL" | cut -d @ -f1 | sed 's/[^a-z0-9][^a-z0-9]*/-/g; s/^-//; s/-$//')
    USER_ID=""
    [ -n "$USER_NAME" ] || return 0
    user=$(casdoor "get-user?id=$NAME/$USER_NAME") || exit 1
    if [ "$user" = "null" ]; then
        body=$(jq -c --arg o "$NAME" --arg u "$USER_NAME" --arg e "$ADMIN_EMAIL" '.openwebuiapp | {
            owner: $o, name: $u, email: $e, type: "normal-user", signupApplication: $o,
            createdTime: (now | todate), displayName: .WEBUI_ADMIN_NAME, password: .WEBUI_ADMIN_PASSWORD}' "$owui")
        if ! out=$(casdoor add-user "$body"); then
            say "Casdoor: the first user could not be created. Add your users in Casdoor, organization Safebox."
            return 0
        fi
        user=$(casdoor "get-user?id=$NAME/$USER_NAME") || exit 1
        say "Casdoor: first user created for the Open WebUI administrator"
    fi
    USER_ID=$(printf '%s' "$user" | jq -r '.id // ""')
}

# ------------------------------------------------------------- 3. Nextcloud

nextcloud_ready() { occ status --output=json | jq -e '.installed == true and .maintenance == false'; }

install_nextcloud_app() {
    occ app:list --enabled --output=json 2>/dev/null | jq -e --arg a "$1" '.enabled | has($a)' >/dev/null && return 0
    occ app:install "$1" >/dev/null 2>&1 || occ app:enable "$1" >/dev/null 2>&1
}

setup_nextcloud() {
    wait_for "Nextcloud" nextcloud_ready
    install_nextcloud_app user_oidc || die "Nextcloud could not install its login app (user_oidc). Check its internet connection."

    # The secret goes through the environment, so it does not show up in the process list.
    # unique-uid and mapping-uid decide the Nextcloud user name: never change them later.
    out=$(CS="$CLIENT_SECRET" docker exec -u 82 -e CS "$NEXTCLOUD_PHP" php occ --no-interaction user_oidc:provider "$NAME" \
        --clientid="$NAME" --clientsecret-env=CS \
        --discoveryuri="$ID_URL/.well-known/openid-configuration" \
        --endsessionendpointuri="$ID_URL/api/logout" --postlogouturi="$CLOUD_URL/login" \
        --scope='openid profile email' --unique-uid=0 --mapping-uid=sub \
        --mapping-display-name=displayName --mapping-email=email \
        --check-bearer=1 --bearer-provisioning=1 --send-id-token-hint=1 2>&1) || die "Nextcloud: $out"
    say "Nextcloud: login with Safebox is ready"

    for a in notes calendar contacts deck; do
        install_nextcloud_app "$a" || say "Nextcloud: the app $a could not be installed. Everything else still works."
    done
}

# ------------------------------------------------------------ 4. Open WebUI

setup_openwebui() {
    wait_for "Open WebUI" find_openwebui_ready
    webui=$(find_openwebui)

    secure=false
    [ "$SCHEME" = "https" ] && secure=true
    mkdir -p "$SSO_DIR"
    cat >"$SSO_DIR/env.new" <<EOF
WEBUI_URL='$AI_URL'
ENABLE_OAUTH_PERSISTENT_CONFIG='false'
ENABLE_OAUTH_SIGNUP='true'
ENABLE_OAUTH_ID_TOKEN_COOKIE='false'
OAUTH_PROVIDER_NAME='Safebox'
OAUTH_CLIENT_ID='$NAME'
OAUTH_CLIENT_SECRET='$CLIENT_SECRET'
OPENID_PROVIDER_URL='$ID_URL/.well-known/openid-configuration'
OPENID_REDIRECT_URI='$AI_URL/oauth/oidc/callback'
OAUTH_SCOPES='$SCOPES'
OAUTH_TOKEN_ENDPOINT_AUTH_METHOD='client_secret_post'
BYPASS_MODEL_ACCESS_CONTROL='true'
WEBUI_SESSION_COOKIE_SAME_SITE='lax'
WEBUI_AUTH_COOKIE_SAME_SITE='lax'
WEBUI_SESSION_COOKIE_SECURE='$secure'
WEBUI_AUTH_COOKIE_SECURE='$secure'
EOF
    changed=1
    cmp -s "$SSO_DIR/env.new" "$SSO_DIR/env" && changed=0
    cat "$SSO_DIR/env.new" >"$SSO_DIR/env"
    rm -f "$SSO_DIR/env.new"
    chmod 600 "$SSO_DIR/env"

    # system_oauth: Open WebUI passes the login of the user on to the MCP server
    connection=$(jq -nc --arg url "$MCP_URL/mcp" '{
        type: "mcp", url: $url, path: "", auth_type: "system_oauth", key: "",
        config: {enable: true, access_grants: [{principal_type: "user", principal_id: "*", permission: "read"}]},
        info: {id: "nextcloud", name: "Nextcloud", description: "Files, notes, calendar, contacts and boards"}}')
    old=$(echo "select value from config where key = 'tool_server.connections';" | sql "$OPENWEBUI_DB")
    connections=$(printf '%s' "${old:-[]}" | jq -c --argjson c "$connection" '[(. // [])[] | select((.info.id // "") != "nextcloud")] + [$c]') ||
        die "The connector list of Open WebUI is not readable."

    {
        store_setting tool_server.connections "$connections"
        store_setting webui.url "\"$AI_URL\""
        store_setting ui.default_user_role '"user"'
        # Link the administrator of Open WebUI with the first user in Casdoor
        [ -z "$USER_ID" ] || echo "update \"user\" set oauth = '{\"oidc\": {\"sub\": \"$USER_ID\"}}'
            where lower(email) = '$(quote "$ADMIN_EMAIL")' and (oauth is null or oauth::text in ('null', '{}'));"
    } | sql "$OPENWEBUI_DB" || die "The settings of Open WebUI could not be saved."

    if [ "$changed" = 1 ]; then
        docker restart "$webui" >/dev/null || die "Open WebUI did not restart."
    fi
    say "Open WebUI: login with Safebox and the Nextcloud tools are ready"
}

find_openwebui_ready() {
    [ -n "$(find_openwebui)" ] &&
        [ "$(echo "select count(*) from \"user\" where role = 'admin';" | sql "$OPENWEBUI_DB")" -gt 0 ]
}

quote() { printf '%s' "$1" | sed "s/'/''/g"; }

# store_setting <key> <json value>: prints the SQL statement
store_setting() {
    v=$(quote "$2")
    echo "insert into config (key, value, updated_at) values ('$1', '$v', extract(epoch from now())::bigint)
        on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;"
}

# --------------------------------------------------------- 5. Nextcloud MCP

# The MCP server container starts after this script and reads the finished file.
setup_mcp() {
    new=$(jq --arg n "$NAME" --arg s "$CLIENT_SECRET" --arg id "$ID_URL" --arg cloud "$CLOUD_URL" --arg ai "$AI_URL" '
        def empty_value: . == null or . == "" or (type == "string" and startswith("#"));
        .nextcloudmcpapp |= (
            .NEXTCLOUD_OIDC_CLIENT_ID = $n | .NEXTCLOUD_OIDC_CLIENT_SECRET = $s
            | .NEXTCLOUD_PUBLIC_ISSUER_URL = $id
            | .OIDC_DISCOVERY_URL = $id + "/.well-known/openid-configuration"
            | .NEXTCLOUD_PUBLIC_URL = $cloud | .OPENWEBUI_URL = $ai
            | .ALLOWED_MCP_CLIENTS = "openwebui|" + $ai + "/oauth/clients/mcp:nextcloud/callback"
            | (if .NEXTCLOUD_HOST | empty_value then .NEXTCLOUD_HOST = $cloud else . end)
            | with_entries(select(.value | empty_value | not)))' "$MCP_SECRET") || die "The settings of Nextcloud MCP are not readable."
    # Write into the existing file: the platform has it mounted
    printf '%s\n' "$new" >"$MCP_SECRET"
    say "Nextcloud MCP: settings are ready"
}

# --------------------------------------------------------------------- main

mkdir -p "$(dirname "$LOG_FILE")"
: >"$LOG_FILE"
[ -f "$MCP_SECRET" ] || die "$MCP_SECRET is missing."

if is_manual; then
    say "This connection was set up by hand (client $(mcp_value NEXTCLOUD_OIDC_CLIENT_ID)). Nothing was changed."
    exit 0
fi

discover
setup_casdoor
setup_nextcloud
setup_openwebui
setup_mcp
say "DONE. Open $AI_URL and choose: Continue with Safebox"
