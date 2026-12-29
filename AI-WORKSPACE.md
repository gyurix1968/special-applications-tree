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

You can also add the AI provider later: in the chat, open **Admin Panel** → **Settings** → **Connections**. Until you do, you can log in, but the chat cannot answer.

**Check:** open the AI chat. The login page now has the button **Continue with Safebox**. If it is missing, see [Problems](#if-something-does-not-work).

### Settings of Nextcloud MCP

You do not have to change anything. To change a setting later, press **Update** on Nextcloud MCP.

| Setting | Standard | Meaning |
|---|---|---|
| Everyone may use all AI models | `true` | `false`: you give access to each model in the admin settings of the chat |
| Name on the login button (under `>`) | `Safebox` | The chat shows **Continue with** this name. One word, without spaces. |
| Nextcloud apps to install (under `>`) | `notes,calendar,contacts,deck` | Separated by commas, without spaces. Removing a name does not uninstall the app. |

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

## Using Nextcloud or the chat on its own

Nextcloud and Open WebUI also work without Casdoor and without Nextcloud MCP. Install only what you need; each app then has its own accounts and passwords.

You can add single sign-on later: install Casdoor, then Nextcloud MCP, and add each person in Casdoor **with the same email as in the chat**.

- **In the chat**, people keep their account and chats.
- **In Nextcloud**, the old account keeps its files and its password, but single sign-on starts a **new, empty** account. Your support can move the files; the commands are in the README of `nextcloudmcp-setup`.

## Good to know

- **The AI can change and delete things,** not only read them. Check what it wants to do before you agree. Deleted files are in the Nextcloud trash.
- **Your AI provider sees what the chat reads.** If the AI model runs at another company, the content of the files you ask about is sent there.
- **The chat administrator is an ordinary user in Nextcloud.** To manage Nextcloud, log in there with the name and password of the Nextcloud administrator from step 2, not with **safebox**.
- **Switch Nextcloud on only when you need it.** It makes every message longer, and so more expensive.
- **To take access away,** open Nextcloud → Settings → Security and remove the entry of the MCP server.
- **Keep the administrator password of Casdoor safe.** Whoever has it can open every account.

### Update, Reinstall, Uninstall

| Button | Is it safe? |
|---|---|
| **Update** on Casdoor, Nextcloud MCP or Open WebUI | Yes. Accounts and data stay. |
| **Update** on Nextcloud | Only if you first check `VERSION` under `>`. The form shows the standard version, which may not be yours. A version older than yours stops Nextcloud from starting. |
| **Reinstall**, **Uninstall** | **No. They delete the data of the app.** With Casdoor, all accounts are lost, and people can no longer reach their old files. Never use them to repair a login. |

After you reinstalled one of the apps, press **Update** on Nextcloud MCP. This connects everything again.

## If something does not work

**First try this: wait five minutes, then press Update on Nextcloud MCP.** It checks and repairs all connections, and you can do it as often as you like.

| What you see | What to do |
|---|---|
| No button "Continue with Safebox" | Press Update on Open WebUI, wait until it is finished, then press Update on Nextcloud MCP |
| **502 Bad Gateway** right after logging in, or "The sign-in has expired or was already used" | Press Update on Nextcloud MCP. An older version of the setup caused this. |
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

The service of Nextcloud MCP contains a container `nextcloudmcp-setup`. It runs before the database and the MCP server at every Install and Update. It creates the app's data folders, and then does this:

| Where | What |
|---|---|
| Casdoor | Creates the organization `safebox`, **one** application `safebox` for all three apps, and the first user (from the administrator fields of Open WebUI). Switches off registration in `app-built-in`. |
| Nextcloud | Installs `user_oidc` and the apps from the settings (Notes, Calendar, Contacts, Deck). Creates the login provider `safebox`. |
| Open WebUI | Writes the login settings to `USER_DATA/openwebui/sso/env`, adds the connector `nextcloud`, matches existing accounts by email, links the administrator with the first user, sets the default role to `user`, and makes all models visible to all users (if the setting says so) |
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

The settings are fields in `template.json`. They are stored in the section `nextcloudmcp` of the app's secret file, and the platform passes them to the setup container as variables. The container runs the image `safebox/nextcloudmcp-setup`, built from the folder `nextcloudmcp-setup`.

Two decisions make this simpler than a connection by hand:

- **One shared client.** Tokens carry the audience `safebox`, which all three apps accept. The audience check in Nextcloud can stay on. The price: the three apps share one client secret and trust each other.
- **`system_oauth` as connector type.** Open WebUI passes on the login that the user already has. There is no "Connect" step per user and no OAuth client for the connector.

Open WebUI runs with `ENABLE_OAUTH_ID_TOKEN_COOKIE=false`. A Casdoor token is about 3,000 characters long. As a cookie it makes the answer to the login too large for the Safebox proxy, which then shows **502 Bad Gateway**.

The one remaining step per person, **Grant access**, creates the Nextcloud app password. It is a deliberate consent and is not automated.

### Files

| File | Purpose |
|---|---|
| `nextcloudmcp-setup/setup.sh` | The setup script. |
| `nextcloudmcp-setup/Dockerfile` | Builds the image `safebox/nextcloudmcp-setup` with the script, the Docker client and `jq`. |
| `nextcloudmcp/service-nextcloudmcp.json` | Runs that image. `--detach=false` makes the platform wait for it. |
| `openwebui/service-openwebui.json` in `default-applications-tree` | Mounts `/sso` and loads `/sso/env` at start. This is why the login survives an Update. |

**Publish in this order:** first the image, then the two app repositories. Without the image on Docker Hub, Nextcloud MCP cannot be installed or updated. With an older Open WebUI template, the setup stops before it changes anything and asks for an Update.

### What Update does not keep

**Update** fills the form again from the installed files, and sends every field back. A value that it cannot find there is sent empty or as the standard value.

| App | Field | Cause | Effect |
|---|---|---|---|
| Open WebUI | `CRAWL4AI_SECRET` | stored as `SECRET_KEY` | The internal key of the web page reader is emptied. The effect was not tested. |
| Nextcloud | `VERSION` | used only in the image name | The form shows the standard version |

A field is only kept if its name in `template.json` is also a name in the secret file or in the environment of a service. Casdoor broke this rule with `DB_NAME`, `DB_USER` and `DB_PASSWORD`, so an Update cut it off from its database. They are now called `POSTGRES_DB`, `POSTGRES_USER` and `POSTGRES_PASSWORD`, which also repairs existing installations.

### Connections made by hand

Nextcloud MCP's form has no login settings. Open WebUI keeps its own OIDC fields, so it works without Nextcloud MCP. If they are filled in, that login stays: Nextcloud MCP's setup stops and changes nothing.

> **An installation that was connected by hand** is switched to this setup at its next **Update**. Its people get new accounts in the organization `safebox`, with a new, empty Nextcloud account. Move their files first.

### Tested

On 2026-12-28 on the test server, with Casdoor `latest`, Open WebUI 0.14.3 and Nextcloud MCP 0.278.1:

- **Separate installation** next to the running one, with Nextcloud 35.0.4: the detailed checks. Logins were simulated with a script.
- **New installation of the four apps through the platform**, with Nextcloud 35.0.2 (the standard version of the form): the same tasks that the web page sends, and logins in a real browser without a screen.

| Tested | Result |
|---|---|
| Login of an administrator and a normal user in Open WebUI and Nextcloud, through the Safebox proxy | works in the real browser |
| Open WebUI offers the Nextcloud tools with the login of the user | works, about 100 tools |
| Grant access, then files, notes, calendar, boards and contacts | works |
| Two users | each sees only their own notes and files (separate installation) |
| Token renewal, refusal of requests without a token, no public registration | works (separate installation) |
| Repeated run, missing app, app not ready, old template | correct message, nothing broken (separate installation) |
| **Update** on Casdoor, sent as the web page sends it | all fields kept, accounts stay, login works afterwards |
| **Update** on Nextcloud MCP with changed settings (2026-12-29) | settings take effect and are kept by the next Update, connection unchanged |
| The setup as its own image, built on the test server (2026-12-29) | Update works with one setup container; on an empty volume it creates the data folders |
| **Update** on Open WebUI without its own login fields, then on Nextcloud MCP (2026-12-29) | login settings come only from the setup, sign-in and tools work |
| Chat without single sign-on, then switched on again, with a local user created in between (2026-12-29) | password login without it; afterwards the same chat account; Nextcloud files stay with the old account and can be moved |

**Not tested:** a new installation with the image, filling in the forms on the Safebox web page, **Update** on Nextcloud, and a conversation with a real AI model. The tools were called directly.

**Risk:** Casdoor and Open WebUI are not pinned to a version. The script writes two tables of Open WebUI (`config`, `user`). If a new version changes them, the setup can stop with an error; the apps themselves keep running.
