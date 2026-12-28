#!/usr/bin/env bash
#
# bootstrap-mcp.sh - idempotent automation for Open WebUI <-> Nextcloud MCP OAuth setup.
# See bootstrap-mcp.md for the full parameter reference.
#
# What it does:
#   1. Ensures the Casdoor application CASDOOR_APP_NAME exists (password sign-in,
#      authorization_code + refresh_token grants, redirect URI, client secret) via
#      the Casdoor admin API.
#   2. Ensures the Open WebUI MCP connector MCP_CONNECTION_ID exists with OAuth 2.1
#      Static authentication and a freshly resolved oauth_client_info (the discovery
#      blob Open WebUI needs; a stale blob causes "GET /authorize 404").
#   3. Runs the 7 pre-flight checks from nextcloud-openid-connect-client.md 10.7.2.
#
# Idempotent: safe to re-run after every Casdoor/Open WebUI redeployment.
# Per-user Connect (OAuth consent + Nextcloud grant) stays interactive by design.
#
# Exit code: 0 = all PASS; non-zero = at least one step failed.

set -uo pipefail

# ---------------------------------------------------------------------------
# 1. Configuration (env vars, optionally overridden by ./bootstrap-mcp.env)
# ---------------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${BOOTSTRAP_MCP_ENV:-$SCRIPT_DIR/bootstrap-mcp.env}"
if [ -f "$CONFIG_FILE" ]; then
    . "$CONFIG_FILE"
fi

# Public endpoints
IDP_URL="${IDP_URL:-https://id.test.fat.hu}"
MCP_URL="${MCP_URL:-https://mcp.test.fat.hu}"
WEBUI_URL="${WEBUI_URL:-https://openwebui.test.fat.hu}"
MCP_REDIRECT_URI="${MCP_REDIRECT_URI:-$MCP_URL/oauth/callback}"

# Casdoor application
CASDOOR_ORG="${CASDOOR_ORG:-nextcloud-users}"
CASDOOR_APP_NAME="${CASDOOR_APP_NAME:-nextcloud-mcp-server}"
CASDOOR_APP_DISPLAY_NAME="${CASDOOR_APP_DISPLAY_NAME:-Nextcloud MCP}"
CASDOOR_APP_SECRET="${CASDOOR_APP_SECRET:-}" # required: must equal NEXTCLOUD_OIDC_CLIENT_SECRET

# Open WebUI connector
MCP_CONNECTION_ID="${MCP_CONNECTION_ID:-nextcloud}"
MCP_CLIENT_ID="${MCP_CLIENT_ID:-openwebui}"
MCP_CLIENT_SECRET="${MCP_CLIENT_SECRET:-not-needed}" # public client: placeholder only
MCP_SCOPE="${MCP_SCOPE:-openid profile email offline_access files.read files.write notes.read notes.write calendar.read calendar.write contacts.read contacts.write deck.read deck.write}"
WEBUI_CALLBACK_URI="${WEBUI_CALLBACK_URI:-$WEBUI_URL/oauth/clients/mcp:$MCP_CONNECTION_ID/callback}"

# Timeouts
CURL_TIMEOUT="${CURL_TIMEOUT:-15}"

# Optional step selection
DO_CASDOOR=1
DO_WEBUI=1
DO_CHECKS=1
for arg in "$@"; do
    case "$arg" in
        --no-casdoor) DO_CASDOOR=0 ;;
        --no-webui) DO_WEBUI=0 ;;
        --checks-only) DO_CASDOOR=0; DO_WEBUI=0 ;;
        --help|-h)
            sed -n '2,32p' "$0"
            exit 0
            ;;
    esac
done


# ---------------------------------------------------------------------------
# 2. Helpers
# ---------------------------------------------------------------------------

log()  { printf '[bootstrap] %s\n' "$*"; }
pass() { printf '[PASS] %s\n' "$*"; }
fail() { printf '[FAIL] %s\n' "$*"; FAILURES=$((FAILURES + 1)); }

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || { log "missing required command: $1"; exit 2; }
}

curl_get() {
    local url="$1"; shift
    curl -fsS --max-time "$CURL_TIMEOUT" --retry 2 --retry-delay 1 "$@" "$url"
}

curl_post_json() {
    local url="$1" body="$2"; shift 2
    curl -fsS --max-time "$CURL_TIMEOUT" -H 'Content-Type: application/json' \
        --data "$body" "$@" "$url"
}

json_field() {
    jq -r "$2" <<<"$1"
}

require_value() {
    if [ -z "$2" ]; then
        log "missing required parameter: $1 (see bootstrap-mcp.md)"
        exit 2
    fi
}

# ---------------------------------------------------------------------------
# 3. Casdoor: authenticate and ensure the application
# ---------------------------------------------------------------------------

CASDOOR_TOKEN=""
CASDOOR_COOKIE_JAR="$(mktemp -t bootstrap-casdoor-cookies.XXXXXX)"
trap 'rm -f "$CASDOOR_COOKIE_JAR" "${TMP_CONN:-}" 2>/dev/null' EXIT

casdoor_auth() {
    if [ -n "${CASDOOR_ADMIN_CLIENT_ID:-}" ] && [ -n "${CASDOOR_ADMIN_CLIENT_SECRET:-}" ]; then
        local resp
        resp=$(curl -fsS --max-time "$CURL_TIMEOUT" \
            -d "grant_type=client_credentials" \
            -d "client_id=$CASDOOR_ADMIN_CLIENT_ID" \
            -d "client_secret=$CASDOOR_ADMIN_CLIENT_SECRET" \
            "$IDP_URL/api/login/oauth/access_token" 2>/dev/null) || true
        CASDOOR_TOKEN=$(jq -r '.access_token // empty' <<<"$resp" 2>/dev/null || true)
        if [ -n "$CASDOOR_TOKEN" ]; then
            log "Casdoor: authenticated via client_credentials"
            return 0
        fi
        log "Casdoor: client_credentials failed (${resp:-no response})"
    fi
    if [ -n "${CASDOOR_ADMIN_USER:-}" ] && [ -n "${CASDOOR_ADMIN_PASSWORD:-}" ]; then
        local resp
        resp=$(curl -fsS --max-time "$CURL_TIMEOUT" -c "$CASDOOR_COOKIE_JAR" \
            -d "type=login" \
            -d "organization=$CASDOOR_ORG" \
            --data-urlencode "username=$CASDOOR_ADMIN_USER" \
            --data-urlencode "password=$CASDOOR_ADMIN_PASSWORD" \
            "$IDP_URL/api/login" 2>/dev/null) || true
        if [ "$(jq -r '.status' <<<"$resp" 2>/dev/null || true)" = "ok" ]; then
            log "Casdoor: authenticated as $CASDOOR_ADMIN_USER (session cookie)"
            return 0
        fi
        log "Casdoor: password login failed (${resp:-no response})"
    fi
    log "Casdoor: no usable admin credentials (set CASDOOR_ADMIN_CLIENT_ID/SECRET or CASDOOR_ADMIN_USER/PASSWORD)"
    exit 2
}

casdoor_admin_get() {
    if [ -n "$CASDOOR_TOKEN" ]; then
        curl_get "$1" -H "Authorization: Bearer $CASDOOR_TOKEN"
    else
        curl_get "$1" -b "$CASDOOR_COOKIE_JAR"
    fi
}

casdoor_admin_post() {
    if [ -n "$CASDOOR_TOKEN" ]; then
        curl_post_json "$1" "$2" -H "Authorization: Bearer $CASDOOR_TOKEN"
    else
        curl_post_json "$1" "$2" -b "$CASDOOR_COOKIE_JAR"
    fi
}

app_json() {
    local base="${1:-{}}"
    jq -n --argjson base "$base" \
        --arg owner "$CASDOOR_ORG" \
        --arg name "$CASDOOR_APP_NAME" \
        --arg display "$CASDOOR_APP_DISPLAY_NAME" \
        --arg org "$CASDOOR_ORG" \
        --arg secret "$CASDOOR_APP_SECRET" \
        --arg redirect "$MCP_REDIRECT_URI" \
        '$base
         | .owner = $owner
         | .name = $name
         | .displayName = $display
         | .organization = $org
         | .clientId = $name
         | .clientSecret = $secret
         | .enablePassword = true
         | .enableSignUp = false
         | .enableCodeSignin = false
         | .redirectUris = [$redirect]
         | .grantTypes = ["authorization_code", "refresh_token"]
         | .tokenFormat = "JWT"
         | .tokenEndpointAuthMethod = "client_secret_post"
         | .signinMethods = [{"name": "Password", "displayName": "Password", "rule": "All"}]'
}
ensure_casdoor_app() {
    require_value "CASDOOR_APP_SECRET" "$CASDOOR_APP_SECRET"
    local login_resp
    login_resp=$(curl_get "$IDP_URL/api/get-app-login?clientId=$CASDOOR_APP_NAME&type=code&responseType=code&redirectUri=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=""))' "$MCP_REDIRECT_URI")&scope=openid&state=selftest&nonce=selftest") \
        || { fail "Casdoor: get-app-login request failed"; return 1; }

    if [ "$(jq -r '.status' <<<"$login_resp" 2>/dev/null)" = "ok" ]; then
        log "Casdoor: application $CASDOOR_APP_NAME exists"
    else
        log "Casdoor: application $CASDOOR_APP_NAME not found ($(jq -r '.msg' <<<"$login_resp" 2>/dev/null)) - creating"
        casdoor_auth
        local add_resp
        add_resp=$(casdoor_admin_post "$IDP_URL/api/add-application" "$(app_json)") \
            || { fail "Casdoor: add-application request failed"; return 1; }
        if [ "$(jq -r '.status' <<<"$add_resp" 2>/dev/null)" != "ok" ]; then
            fail "Casdoor: add-application rejected: $(jq -r '.msg' <<<"$add_resp" 2>/dev/null)"
            return 1
        fi
        pass "Casdoor: application created"
        return 0
    fi

    local data
    data=$(jq -r '.data' <<<"$login_resp" 2>/dev/null)
    local pw_ok method_ok
    pw_ok=$(jq -r '.enablePassword' <<<"$data" 2>/dev/null)
    method_ok=$(jq -r '[.signinMethods[]?.name] | index("Password") != null' <<<"$data" 2>/dev/null)

    if [ "$pw_ok" = "true" ] && [ "$method_ok" = "true" ]; then
        pass "Casdoor: password sign-in enabled with Password signin method"
    else
        log "Casdoor: fixing sign-in configuration (enablePassword=$pw_ok, Password method=$method_ok)"
        casdoor_auth
        local get_resp base
        get_resp=$(casdoor_admin_get "$IDP_URL/api/get-application?id=$CASDOOR_ORG/$CASDOOR_APP_NAME") \
            || { fail "Casdoor: get-application request failed"; return 1; }
        if [ "$(jq -r '.status' <<<"$get_resp" 2>/dev/null)" != "ok" ]; then
            fail "Casdoor: get-application rejected: $(jq -r '.msg' <<<"$get_resp" 2>/dev/null)"
            return 1
        fi
        base=$(jq -r '.data' <<<"$get_resp" 2>/dev/null)
        local upd_resp
        upd_resp=$(casdoor_admin_post "$IDP_URL/api/update-application?id=$CASDOOR_ORG/$CASDOOR_APP_NAME" "$(app_json "$base")") \
            || { fail "Casdoor: update-application request failed"; return 1; }
        if [ "$(jq -r '.status' <<<"$upd_resp" 2>/dev/null)" != "ok" ]; then
            fail "Casdoor: update-application rejected: $(jq -r '.msg' <<<"$upd_resp" 2>/dev/null)"
            return 1
        fi
        pass "Casdoor: application updated (password sign-in fixed)"
    fi
}

# ---------------------------------------------------------------------------
# 4. Open WebUI: authenticate and ensure the MCP connector
# ---------------------------------------------------------------------------

WEBUI_TOKEN=""

webui_auth() {
    if [ -n "${OPENWEBUI_API_KEY:-}" ]; then
        WEBUI_TOKEN="$OPENWEBUI_API_KEY"
        log "Open WebUI: using OPENWEBUI_API_KEY"
        return 0
    fi
    if [ -n "${OPENWEBUI_ADMIN_EMAIL:-}" ] && [ -n "${OPENWEBUI_ADMIN_PASSWORD:-}" ]; then
        local resp
        resp=$(curl_post_json "$WEBUI_URL/api/v1/auths/signin" \
            "$(jq -n --arg e "$OPENWEBUI_ADMIN_EMAIL" --arg p "$OPENWEBUI_ADMIN_PASSWORD" '{email:$e,password:$p}')" 2>/dev/null) || true
        WEBUI_TOKEN=$(jq -r '.token // empty' <<<"$resp" 2>/dev/null || true)
        if [ -n "$WEBUI_TOKEN" ]; then
            log "Open WebUI: signed in as $OPENWEBUI_ADMIN_EMAIL"
            return 0
        fi
        log "Open WebUI: signin failed (${resp:-no response}) - SSO-only accounts have no local password, create an API key instead"
    fi
    log "Open WebUI: no usable admin credentials (set OPENWEBUI_API_KEY or OPENWEBUI_ADMIN_EMAIL/PASSWORD)"
    exit 2
}

webui_curl_get() {
    curl_get "$1" -H "Authorization: Bearer $WEBUI_TOKEN"
}

webui_curl_post() {
    curl_post_json "$1" "$2" -H "Authorization: Bearer $WEBUI_TOKEN"
}

ensure_webui_connector() {
    webui_auth

    local reg_resp
    reg_resp=$(webui_curl_post "$WEBUI_URL/api/v1/configs/oauth/clients/register?type=mcp" \
        "$(jq -n \
            --arg url "$MCP_URL/mcp" \
            --arg cid "$MCP_CONNECTION_ID" \
            --arg secret "$MCP_CLIENT_SECRET" \
            --arg auth "oauth_2.1_static" \
            --arg server "$MCP_URL/mcp" \
            --arg scope "$MCP_SCOPE" \
            '{url:$url, client_id:$cid, client_secret:$secret, auth_type:$auth,
              oauth_server_url:$server, oauth_scope:$scope}')") \
        || { fail "Open WebUI: OAuth client register failed - can the backend reach $MCP_URL? (TLS? set AIOHTTP_CLIENT_SESSION_SSL=false)"; return 1; }

    local oauth_blob
    oauth_blob=$(jq -r '.oauth_client_info // empty' <<<"$reg_resp" 2>/dev/null || true)
    if [ -z "$oauth_blob" ]; then
        fail "Open WebUI: register response has no oauth_client_info: ${reg_resp:0:300}"
        return 1
    fi
    log "Open WebUI: oauth_client_info resolved (static, client $MCP_CLIENT_ID)"

    local cur_resp
    cur_resp=$(webui_curl_get "$WEBUI_URL/api/v1/configs/connectors") \
        || { fail "Open WebUI: GET connectors failed"; return 1; }

    local connection
    connection=$(jq -n \
        --arg url "$MCP_URL/mcp" \
        --arg cid "$MCP_CONNECTION_ID" \
        --arg auth "oauth_2.1_static" \
        --arg client "$MCP_CLIENT_ID" \
        --arg secret "$MCP_CLIENT_SECRET" \
        --arg scope "$MCP_SCOPE" \
        --arg server "$MCP_URL/mcp" \
        --arg blob "$oauth_blob" \
        '{type:"mcp",
          url:$url,
          path:"",
          spec_type:"url",
          spec:"",
          auth_type:$auth,
          key:"",
          config:{enable:true, function_name_filter_list:[], access_grants:[]},
          info:{id:$cid,
                name:$cid,
                description:"",
                oauth_client_id:$client,
                oauth_client_secret:$secret,
                oauth_scope:$scope,
                oauth_resource_parameter:"auto",
                oauth_server_url:$server,
                oauth_client_info:$blob}}')

    TMP_CONN="$(mktemp -t bootstrap-webui-conn.XXXXXX)"
    jq -n --argjson conn "$connection" --arg id "$MCP_CONNECTION_ID" \
        --argjson cur "$(jq -r '.TOOL_SERVER_CONNECTIONS // []' <<<"$cur_resp" 2>/dev/null || echo '[]')" \
        '[$cur[] | select((.info.id // "") != $id)] + [$conn] | {TOOL_SERVER_CONNECTIONS: .}' \
        > "$TMP_CONN"

    local save_resp
    save_resp=$(webui_curl_post "$WEBUI_URL/api/v1/configs/connectors" "$(cat "$TMP_CONN")") \
        || { fail "Open WebUI: POST connectors failed"; return 1; }
    if [ "$(jq -r '.TOOL_SERVER_CONNECTIONS | length' <<<"$save_resp" 2>/dev/null || echo 0)" -lt 1 ]; then
        fail "Open WebUI: POST connectors returned an unexpected payload: ${save_resp:0:300}"
        return 1
    fi
    pass "Open WebUI: connector $MCP_CONNECTION_ID upserted (url $MCP_URL/mcp, OAuth 2.1 Static, client $MCP_CLIENT_ID)"
}

# ---------------------------------------------------------------------------
# 5. Pre-flight checks (doc section 10.7.2, checks 1-7)
# ---------------------------------------------------------------------------

preflight_checks() {
    log "Pre-flight checks against $MCP_URL and $IDP_URL"

    local code wwa
    code=$(curl -sS --max-time "$CURL_TIMEOUT" -D /tmp/bootstrap-h1.$$ -o /dev/null -w '%{http_code}' "$MCP_URL/mcp" 2>/dev/null || true)
    wwa=$(grep -i '^www-authenticate:' /tmp/bootstrap-h1.$$ 2>/dev/null | head -1 || true)
    rm -f /tmp/bootstrap-h1.$$
    if [ "$code" = "401" ] && printf '%s' "$wwa" | grep -qi 'Bearer'; then
        pass "check 1: /mcp answers 401 with Bearer challenge"
    else
        fail "check 1: /mcp -> $code, www-authenticate: ${wwa:-none}"
    fi

    local prm
    prm=$(curl_get "$MCP_URL/.well-known/oauth-protected-resource" 2>/dev/null || true)
    if printf '%s' "$prm" | jq -e '.resource' >/dev/null 2>&1; then
        pass "check 2: oauth-protected-resource OK ($(printf '%s' "$prm" | jq -r '.resource'))"
    else
        fail "check 2: oauth-protected-resource missing/invalid: ${prm:0:200}"
    fi

    local asm
    asm=$(curl_get "$MCP_URL/.well-known/oauth-authorization-server" 2>/dev/null || true)
    if printf '%s' "$asm" | jq -e '.authorization_endpoint and .token_endpoint' >/dev/null 2>&1; then
        pass "check 3: oauth-authorization-server OK ($(printf '%s' "$asm" | jq -r '.authorization_endpoint'))"
    else
        fail "check 3: oauth-authorization-server missing/invalid: ${asm:0:200}"
    fi

    local oidc
    oidc=$(curl_get "$IDP_URL/.well-known/openid-configuration" 2>/dev/null || true)
    if printf '%s' "$oidc" | jq -e --arg i "$IDP_URL" '.issuer == $i' >/dev/null 2>&1; then
        pass "check 4: IdP discovery OK, issuer=$IDP_URL"
    else
        fail "check 4: IdP discovery missing/invalid issuer: ${oidc:0:200}"
    fi

    local verifier challenge loc
    verifier=01234567890123456789012345678901234567890123
    challenge=$(printf '%s' "$verifier" | openssl dgst -sha256 -binary | base64 | tr '+/' '-_' | tr -d '=')
    loc=$(curl -sS --max-time "$CURL_TIMEOUT" -o /dev/null -w '%{redirect_url}' \
        "$MCP_URL/oauth/authorize?response_type=code&client_id=$MCP_CLIENT_ID&redirect_uri=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=""))' "$WEBUI_CALLBACK_URI")&scope=openid%20profile%20email%20offline_access&state=test123&code_challenge=$challenge&code_challenge_method=S256" 2>/dev/null || true)
    if printf '%s' "$loc" | grep -q "$IDP_URL/login/oauth/authorize?client_id=$CASDOOR_APP_NAME"; then
        pass "check 5: /oauth/authorize redirects to Casdoor with client_id=$CASDOOR_APP_NAME"
    else
        fail "check 5: /oauth/authorize redirect: ${loc:-none}"
    fi

    local tok
    tok=$(curl -sS --max-time "$CURL_TIMEOUT" -X POST "$MCP_URL/oauth/token" \
        -d 'grant_type=authorization_code&code=bogus&client_id=openwebui' 2>/dev/null || true)
    if printf '%s' "$tok" | grep -q 'invalid_grant'; then
        pass "check 6: token endpoint rejects bogus code with invalid_grant"
    else
        fail "check 6: token endpoint unexpected answer: ${tok:0:200}"
    fi

    local app
    app=$(curl_get "$IDP_URL/api/get-app-login?clientId=$CASDOOR_APP_NAME&type=code&responseType=code&redirectUri=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=""))' "$MCP_REDIRECT_URI")&scope=openid&state=selftest&nonce=selftest" 2>/dev/null || true)
    # Mirrors Casdoor's IsPasswordEnabled(): with a non-empty signinMethods list
    # the "Password" entry decides; enablePassword only counts when the list is empty.
    local has_pw pw_enabled ok
    has_pw=$(jq -r '[.data.signinMethods[]?.name] | index("Password") != null' <<<"$app" 2>/dev/null || true)
    pw_enabled=$(jq -r '.data.enablePassword' <<<"$app" 2>/dev/null || true)
    ok=false
    if [ "$(jq -r '.status' <<<"$app" 2>/dev/null || true)" = "ok" ]; then
        if [ "$has_pw" = "true" ] || [ "$pw_enabled" = "true" ]; then
            ok=true
        fi
    fi
    if [ "$ok" = "true" ]; then
        pass "check 7: Casdoor app $CASDOOR_APP_NAME found, password sign-in enabled"
    else
        fail "check 7: Casdoor app not usable: $(jq -r '.msg' <<<"$app" 2>/dev/null || echo '?') (enablePassword=$pw_enabled, Password method=$has_pw)"
    fi
}

# ---------------------------------------------------------------------------
# 6. Main
# ---------------------------------------------------------------------------

main() {
    require_cmd curl
    require_cmd jq
    require_cmd openssl
    require_cmd python3

    FAILURES=0

    [ "$DO_CASDOOR" = 1 ] && ensure_casdoor_app
    [ "$DO_WEBUI" = 1 ] && ensure_webui_connector
    [ "$DO_CHECKS" = 1 ] && preflight_checks

    echo
    if [ "$FAILURES" -eq 0 ]; then
        log "All steps passed. Each user still has to click Connect once in Open WebUI (interactive OAuth + Nextcloud grant)."
        exit 0
    fi
    log "$FAILURES step(s) failed - see [FAIL] lines above."
    exit 1
}

main "$@"

