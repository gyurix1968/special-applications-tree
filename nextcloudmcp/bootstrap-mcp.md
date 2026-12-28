# bootstrap-mcp.sh — Automated Open WebUI ↔ Nextcloud MCP OAuth Setup

`bootstrap-mcp.sh` automates the server-side parts of connecting Open WebUI to the
Nextcloud MCP server through Casdoor. It is idempotent: safe to re-run after every
Casdoor or Open WebUI redeployment.

It does **not** automate the per-user interactive "Connect" step (OAuth consent +
Nextcloud "Grant access") — that remains one manual click per user by design, because
it is what creates the per-user Nextcloud app password.

## What the script does

1. **Casdoor application** — Ensures the application `CASDOOR_APP_NAME`
   (default `nextcloud-mcp-server`) exists with:
   - Organization `CASDOOR_ORG` (default `nextcloud-users` – do **not** use
     `built-in`, every user there is a global Casdoor administrator)
   - Client ID = `CASDOOR_APP_NAME` (the **Client ID** field on the OIDC/OAuth
     tab – Casdoor's Name and Client ID are separate fields)
   - Enable password sign-in + Password signin method (the platform fork pre-fills
     new apps with Face ID only, which blocks password login)
   - Grant types: Authorization Code **and** Refresh Token (needed for the
     `offline_access` scope)
   - Redirect URI: `MCP_REDIRECT_URI`
   - Token format: JWT
   - Client secret: `CASDOOR_APP_SECRET`

2. **Open WebUI MCP connector** — Ensures connector `MCP_CONNECTION_ID`
   (default `nextcloud`) exists under Settings → Integrations → Tools → Connectors,
   with:
   - URL: `MCP_URL/mcp`
   - Authentication: OAuth 2.1 Static
   - Client ID: `MCP_CLIENT_ID` (default `openwebui`)
   - Scope: the full tool scope list (every Nextcloud tool needs its app scope;
     tools the requested scope does not cover are filtered out of the tool list)
   - A freshly resolved `oauth_client_info` blob (from the MCP server's OAuth
     discovery endpoints). Without a fresh blob Open WebUI falls back to origin-level
     endpoint guesses — the classic "GET /authorize 404".

3. **Pre-flight checks** (7 checks from
   `nextcloud-openid-connect-client.md` §10.7.2): `/mcp` 401 challenge, protected
   resource metadata, authorization server metadata, IdP OIDC discovery, `/oauth/authorize`
   302 to Casdoor, token endpoint rejection, Casdoor app lookup with password sign-in.

## Usage

```bash
# 1. Copy the example env file
cp bootstrap-mcp.env.example bootstrap-mcp.env

# 2. Edit bootstrap-mcp.env with your values (at minimum CASDOOR_APP_SECRET,
#    plus one Casdoor admin auth method and one Open WebUI admin auth method)

# 3. Run
./bootstrap-mcp.sh

# 4. Run only the pre-flight checks
./bootstrap-mcp.sh --checks-only

# 5. Skip Casdoor (e.g. you manage it manually)
./bootstrap-mcp.sh --no-casdoor

# 6. Skip Open WebUI
./bootstrap-mcp.sh --no-webui

# 7. Use a different env file
BOOTSTRAP_MCP_ENV=/path/to/my.env ./bootstrap-mcp.sh
```

## Required parameters

| Variable | Default | Required? | Description |
|---|---|---|---|
| `IDP_URL` | `https://id.test.fat.hu` | No | Casdoor base URL |
| `MCP_URL` | `https://mcp.test.fat.hu` | No | MCP server base URL |
| `WEBUI_URL` | `https://openwebui.test.fat.hu` | No | Open WebUI base URL |
| `MCP_REDIRECT_URI` | `$MCP_URL/oauth/callback` | No | Casdoor Redirect URI |
| `WEBUI_CALLBACK_URI` | `$WEBUI_URL/oauth/clients/mcp:$MCP_CONNECTION_ID/callback` | No | Open WebUI OAuth callback |
| `CASDOOR_ORG` | `nextcloud-users` | No | Casdoor organization (not `built-in` – its users are global admins) |
| `CASDOOR_APP_NAME` | `nextcloud-mcp-server` | No | Casdoor application Name and OAuth **Client ID** (set the Client ID field explicitly to this value) |
| `CASDOOR_APP_DISPLAY_NAME` | `Nextcloud MCP` | No | Casdoor display name |
| `CASDOOR_APP_SECRET` | *(empty)* | **Yes** | Casdoor client secret — must equal `NEXTCLOUD_OIDC_CLIENT_SECRET` in the MCP deployment |
| `MCP_CONNECTION_ID` | `nextcloud` | No | Open WebUI connector ID |
| `MCP_CLIENT_ID` | `openwebui` | No | OAuth client ID used by Open WebUI |
| `MCP_CLIENT_SECRET` | `not-needed` | No | Placeholder (MCP server treats this as public client) |
| `MCP_SCOPE` | `openid profile email offline_access files.read files.write notes.read notes.write calendar.read calendar.write contacts.read contacts.write deck.read deck.write` | No | OAuth scope – must cover every tool; missing scopes filter tools out of the list |
| `CURL_TIMEOUT` | `15` | No | curl timeout in seconds |

## Authentication methods

### Casdoor admin access (choose one)

**A) Client credentials (recommended):**
```bash
CASDOOR_ADMIN_CLIENT_ID=<your-casdoor-client-id>
CASDOOR_ADMIN_CLIENT_SECRET=<your-casdoor-client-secret>
```
The Casdoor application used for these credentials must have the `client_credentials`
grant type enabled.

**B) Admin username/password:**
```bash
CASDOOR_ADMIN_USER=admin
CASDOOR_ADMIN_PASSWORD=<password>
```
Uses session-cookie authentication against `/api/login`.

### Open WebUI admin access (choose one)

**A) API key (recommended):**
```bash
OPENWEBUI_API_KEY=<your-openwebui-api-key>
```
Create the key in Open WebUI under Settings → Account → API Keys.

**B) Admin email/password:**
```bash
OPENWEBUI_ADMIN_EMAIL=admin@example.com
OPENWEBUI_ADMIN_PASSWORD=<password>
```
Only works for local (non-SSO) admin accounts.

## Environment prerequisites

- `curl`, `jq`, `openssl`, `python3` must be installed on the host running the script
- The host must reach `https://id.test.fat.hu`, `https://mcp.test.fat.hu`,
  `https://openwebui.test.fat.hu`
- If the MCP server uses platform certificates not trusted by the Open WebUI container,
  set `AIOHTTP_CLIENT_SESSION_SSL=false` in the Open WebUI app env (the script logs a
  hint if discovery fails)

## Files

| File | Purpose |
|---|---|
| `bootstrap-mcp.sh` | The automation script |
| `bootstrap-mcp.env` | Your configuration (create from `.example`) |
| `bootstrap-mcp.env.example` | Example configuration file |
| `nextcloud-openid-connect-client.md` | Full deployment guide (§10.7.2 pre-flight checks) |

## What remains manual

- **Per-user Connect:** Each user opens `+ → Tools` in Open WebUI, switches the
  `nextcloud` server on, clicks **Connect**, signs in to Casdoor, and grants access
  on the Nextcloud Login Flow page. This creates their per-user app password.
- **App password persistence:** Ensure `TOKEN_STORAGE_DB`/`DATABASE_URL` point at the
  Postgres on the persistent volume and `TOKEN_ENCRYPTION_KEY` never changes, so app
  passwords survive restarts.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | All steps PASS |
| 1 | At least one step failed |
| 2 | Missing required parameter or command |
