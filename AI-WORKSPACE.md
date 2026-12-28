# AI chat with your own files: Casdoor + Nextcloud + Open WebUI

With these four apps, everyone in your family or company gets:

- **one account** for the AI chat and for the files
- an **AI chat** that can read and write their files, notes, calendar, contacts and boards
- **privacy between people**: the chat reaches only the data of the person who is asking

You install four apps. Safebox connects them to each other.

| App | What it is for | Example address |
|---|---|---|
| Casdoor | The accounts and the login page | `id.example.com` |
| Nextcloud | Files, notes, calendar, contacts, boards | `cloud.example.com` |
| Open WebUI | The AI chat | `ai.example.com` |
| Nextcloud MCP | The link between chat and files | `mcp.example.com` |

## Before you start

- Four addresses (domains) that lead to your Safebox, like the examples above
- The special applications are in your app list. If you do not see Casdoor there, add this repository in the settings: `https://github.com/gyurix1968/special-applications-tree`
- Access to an AI model: an address and a key from your AI provider. The model must support **tools** (also called function calling).
- About 25 GB of free disk space and 12 GB of memory

## Install

Install the apps **in this order**. Wait for "Install has finished" each time. Use only letters and digits in passwords, at least 8 characters.

| | App | Fill in |
|---|---|---|
| 1 | **Casdoor** | Domain, administrator password |
| 2 | **Nextcloud** | Domain, administrator name, password |
| 3 | **Open WebUI** | Domain, **your own** email, name and password. Under `>`: address and key of your AI provider. |
| 4 | **Nextcloud MCP** | **Only the domain.** Leave everything under `>` as it is. |

Step 4 connects all four apps. It can take several minutes.

**Check:** open the AI chat. The login page now has the button **Continue with Safebox**. If it is missing, see [Problems](#if-something-does-not-work).

## First use

**1. Log in.** Open the AI chat and press **Continue with Safebox**. Use the email and password that you chose for Open WebUI in step 3. The same account works in Nextcloud, with the button for **safebox** on its login page.

**2. Switch on Nextcloud in the chat.** Start a new chat, press **+**, then **Tools**, and switch on **Nextcloud**.

**3. Allow access, once per person.** Write:

> Connect to my Nextcloud

The chat answers with a link. Open it, log in with **safebox** if you are asked, and press **Grant access**. Go back to the chat and write "done".

**4. Try it:**

> Which files do I have?

> Write a note with a shopping list: milk, bread, apples.

> What is in my calendar this week?

## Add more people

1. Open the Casdoor address. Log in as `admin` with the password from step 1 of the installation.
2. Go to **Users** and press **Add**.
3. Set **Organization** to `safebox`. This is important: people in `built-in` can administer everything.
4. Fill in name, email and a password, and save.

The person can now log in to the chat and to Nextcloud, and does the steps under [First use](#first-use) once. Nobody can register on their own.

**When a person leaves,** disable their account in Casdoor **and** in Nextcloud.

## Good to know

- **The AI can change and delete things,** not only read them. Check what it wants to do before you agree. Deleted files are in the Nextcloud trash.
- **Your AI provider sees what the chat reads.** If the AI model runs at another company, the content of the files you ask about is sent there.
- **Switch Nextcloud on only when you need it.** It makes every message longer, and so more expensive.
- **To take access away,** open Nextcloud → Settings → Security and remove the entry of the MCP server.
- **Keep the administrator password of Casdoor safe.** Whoever has it can open every account.

### Update, Reinstall, Uninstall

| Button | Is it safe? |
|---|---|
| **Update** | Yes. Accounts and data stay. |
| **Reinstall**, **Uninstall** | **No. They delete the data of the app.** With Casdoor, all accounts are lost, and people can no longer reach their old files. Never use them to repair a login. |

After you reinstalled one of the apps, press **Update** on Nextcloud MCP. This connects everything again.

## If something does not work

**First try this: wait five minutes, then press Update on Nextcloud MCP.** It checks and repairs all connections, and you can do it as often as you like.

| What you see | What to do |
|---|---|
| No button "Continue with Safebox" | Press Update on Open WebUI, wait until it is finished, then press Update on Nextcloud MCP |
| Login works, but **Nextcloud** is missing under Tools | Log out, then log in with **Continue with Safebox**. It does not work with the normal password form. |
| The chat says that access is missing | Repeat step 3 of [First use](#first-use) |
| The chat does not use Nextcloud | Check that Nextcloud is switched on under **+** → **Tools**. If it is, your AI model may not support tools. |
| "Continue with Safebox" shows an error page | Check that the Casdoor address opens in your browser |
| The Nextcloud MCP address shows "Not Found" | This is normal. The address is only for the chat, not for the browser. |
| Update did not help | Send the log file below to your support |

**For your support:** the last run is recorded on the server in
`/var/lib/docker/volumes/USER_DATA/_data/nextcloudmcp/setup.log`. It contains no passwords.

---

## For technicians

### How it works

The service of Nextcloud MCP contains a container `nextcloudmcp-setup`. It runs before the MCP server at every Install and Update, and does this:

| Where | What |
|---|---|
| Casdoor | Creates the organization `safebox`, **one** application `safebox` for all three apps, and the first user (from the administrator fields of Open WebUI). Switches off registration in `app-built-in`. |
| Nextcloud | Installs `user_oidc`, Notes, Calendar, Contacts and Deck. Creates the login provider `safebox`. |
| Open WebUI | Writes the login settings to `USER_DATA/openwebui/sso/env`, adds the connector `nextcloud`, links the administrator with the first user, sets the default role to `user`, and makes all models visible to all users |
| Nextcloud MCP | Fills in its own settings |

```mermaid
flowchart LR
    u(["Browser"]) -->|"login"| c["Casdoor<br/>application safebox"]
    u -->|"chat"| o["Open WebUI"]
    o -->|"token of the user"| m["Nextcloud MCP"]
    m -->|"app password of the user"| n["Nextcloud"]
    m -.->|"whose token is this?"| n
    n -.->|"login"| c
```

Two decisions make this simpler than a connection by hand:

- **One shared client.** Tokens carry the audience `safebox`, which all three apps accept. The audience check in Nextcloud can stay on. The price: the three apps share one client secret and trust each other.
- **`system_oauth` as connector type.** Open WebUI passes on the login that the user already has. There is no "Connect" step per user and no OAuth client for the connector.

The one remaining step per person, **Grant access**, creates the Nextcloud app password. It is a deliberate consent and is not automated.

### Files

| File | Purpose |
|---|---|
| `nextcloudmcp/setup.sh` | The script. Edit this one. |
| `nextcloudmcp/setup-nextcloudmcp.json` | Generated copy that is deployed. Run `python3 build-setup.py` after each change; `--check` tests whether it is current. |
| `nextcloudmcp/service-nextcloudmcp.json` | `--detach=false` makes the platform wait for the setup container. If it fails, the MCP server is not started. |
| `openwebui/service-openwebui.json` in `default-applications-tree` | Mounts `/sso` and loads `/sso/env` at start. This is why the login survives an Update. |

**Both repositories must be published together.** With an older Open WebUI template, the setup stops before it changes anything and asks for an Update.

### Existing connections made by hand

If the form contains another client ID than `safebox`, the setup changes nothing. To switch to the automatic connection, empty the fields **OIDC client ID** and **OIDC client secret** and press Update.

> **People then get new accounts** in the organization `safebox`, with a new, empty Nextcloud account. Move their files first. For existing users it is usually better to stay with the manual connection.

### Tested

On 2026-12-28 with a separate, new installation of the four apps on the test server: Casdoor `latest`, Nextcloud 35.0.4, Open WebUI 0.14.3, Nextcloud MCP 0.278.1.

| Tested | Result |
|---|---|
| Login of an administrator and a normal user in Open WebUI and Nextcloud, second app without typing the password again | works |
| Open WebUI reaches the MCP server with the login of the user | works, about 100 tools |
| Grant access, then files, notes, calendar, boards and contacts | works |
| Two users | each sees only their own notes and files |
| Token renewal, refusal of requests without a token, no public registration | works |
| Repeated run, missing app, app not ready, old template, manual connection | correct message, nothing broken |
| Start through the real `service-exec` | works |

**Not tested:** the complete installation through the Safebox web page, a real browser, and a conversation with a real AI model. The logins were simulated with a script, and the tools were called directly.

**Risk:** Casdoor and Open WebUI are not pinned to a version. The script writes two tables of Open WebUI (`config`, `user`). If a new version changes them, the setup can stop with an error; the apps themselves keep running.
