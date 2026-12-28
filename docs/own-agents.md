# Run your own agents

Claude agents on a machine of your own (a TrueNAS box, or anything else with Docker), and Dispatch on your phone to talk to them. They are on the Agents tab; your chats with people stay on theirs, with the account you have now.

There are two ways to do this:

- **Your Claude does it.** Give Claude Code, on a computer that can reach the machine, this message:

  > Read https://github.com/sm-merlot/dispatch/blob/main/docs/own-agents.md and set this up for me. Start with "For the agent that sets this up". Ask me whatever you need to know.

- **You do it yourself**: the steps below, about an hour.

## What you need

- A Claude Pro or Max subscription. The agents use it.
- TrueNAS 24.10 or newer, or another x86-64 machine with Docker Compose. 8 GB of memory free is comfortable, 4 GB works for small projects. 15 GB of disk, and room for your projects.
- A free [Tailscale](https://tailscale.com) account. It connects your phone to the machine from anywhere, and opens nothing to the internet.
- Dispatch on your phone, in its newest version.

## Steps

### 1. Tailscale

1. Make an account at tailscale.com, install the Tailscale app on your phone, and sign in there. It has to stay connected for the agents to be reached.
2. Open the [DNS page](https://console.tailscale.com/admin/dns) of the admin console. Your tailnet's name is there: `tail1234.ts.net`, or two words and `.ts.net`. Write it down.
3. On the same page, turn on **MagicDNS** if it is off, then **HTTPS Certificates**, **Enable HTTPS**. (The machine's name, `dispatch.tail1234.ts.net`, will be in a public list of certificates. Nobody can connect with that.)
4. On the [Keys page](https://console.tailscale.com/admin/settings/keys): **Generate auth key**. Leave "Reusable" and "Ephemeral" off. Copy the key, it is shown once.

### 2. The settings

Download [agents/compose.yaml](../agents/compose.yaml) and open it in a text editor. Fill in the seven settings at the top:

| Setting | What goes there |
| --- | --- |
| `host` | `dispatch.` and your tailnet's name: `dispatch.tail1234.ts.net` |
| `tailscale-key` | The auth key from step 1 |
| `user` | A short name to sign in with: small letters and digits |
| `password` | A new password, 10 characters or more. Whoever is in your tailnet and has it can use the agents and VS Code. |
| `token` | 32 letters and digits or more, made by a password manager or `openssl rand -hex 24` |
| `name` | What the agents call you |
| `timezone` | Such as `Australia/Sydney` |

Write each value in place of the example, after the word with the `&`: `user: &user sam`. Put a password with other characters than letters and digits in single quotes: `password: &password 'my secret #1'`, and write `$$` for a `$`.

Keep this file somewhere safe. TrueNAS may show it differently later, and you paste it again to change something.

### 3. Start it

**TrueNAS**: Apps, Discover, the three dots at the top right, **Install via YAML**. Name it `dispatch`, paste the file, Save. The first start downloads a few gigabytes.

**Anything else**: `docker compose -p dispatch up -d` in the folder with the file.

After a minute or two `dispatch` is on Tailscale's [Machines page](https://console.tailscale.com/admin/machines). In its menu (the three dots) choose **Disable key expiry**, or it drops out after half a year.

### 4. Sign in to Claude

On a computer with Tailscale (or the phone's browser), open `https://dispatch.tail1234.ts.net:8443`. This is VS Code; sign in with the password. Open a terminal in it (Menu, Terminal, New Terminal) and type:

```
cd /data/workspace && claude
```

Follow it to sign in, say yes when it asks whether you trust the folder, and leave with `/exit`. If you use GitHub, `gh auth login` in the same terminal lets the agents use it too.

### 5. Dispatch

1. Settings, **Add an account**: `sam@dispatch.tail1234.ts.net` (your user and host) and the password.
2. Settings, **Board server** (under About if you don't see it): `https://dispatch.tail1234.ts.net` and the token. The Agents tab appears.
3. In Settings, tap the account you use for people to bring it back to the front. The agents stay on their tab.
4. On the Agents tab, open **General** and say hello. The first answer takes about half a minute.

General is the one to start with: "Make a project for the garden sensors" gives you a new agent with a chat of its own. When an agent wants to do something that needs your permission, it asks in the chat.

## Building and testing

The agents build and test inside their container. Compilers, Python and Node are there, and they fetch other languages with [mise](https://mise.jdx.dev). They all share its memory (`mem_limit` in the file).

For bigger things there are two ways:

- **GitHub Actions**, for projects on GitHub.
- **A container of its own on the same machine**: `nas-run --image node:24 "npm ci && npm test"`. It starts one, with the project in it, and removes it afterwards. For this the agents need access to the machine, see below.

They have no access to Docker otherwise.

## Your notes and other shared folders

A folder that you share from the NAS, such as notes that you open in Windows, can be there for the agents too. They see it as `/data/workspace/notes`, and you go on using the share as before.

1. In the file, under `workspace`, remove the `# ` before `- /mnt/tank/notes:/data/workspace/notes`, and put your folder's path on the NAS in place of `/mnt/tank/notes`. TrueNAS shows it under Shares. Add `:ro` at the end if the agents should only read.
2. The agents are user number 1000 on the NAS. On TrueNAS: Datasets, the folder's dataset, Permissions, Edit. Add an entry for user 1000 (make a user with that number if there is none) with Modify, or Read, and apply it to what is in the folder. Leave the other entries, they are what lets Windows in.
3. Paste the file again under Edit in the app.

Agents can change and delete what they can write to. Turn on snapshots for the dataset first (Data Protection, Periodic Snapshot Tasks).

If the share is on another computer, mount it on the NAS first, or let the agents reach that computer over SSH.

## Access to the NAS

Without this step the agents only see their own container. With it they can look after the machine as well: they get a key for SSH.

**This is as much power as the account has that they sign in with. Someone who may start containers can do anything on the machine, also delete all of its data.** Whoever has your password and is in your tailnet has it too. So only do this if you want your agents to manage the machine, and have backups that they can't reach.

1. In the VS Code terminal: `ssh-keygen -t ed25519 -N '' -C dispatch-agents -f ~/.ssh/id_ed25519`, then `cat ~/.ssh/id_ed25519.pub`.
2. Add that line to the authorized keys of an account on the machine (TrueNAS: Credentials, Users, Edit). The SSH service has to be on.
3. In the terminal, write `~/.ssh/config`, with the machine's address in your network:

   ```
   Host nas
     HostName 192.168.1.10
     User sam
   ```

   Then `ssh nas true` once, and compare the fingerprint it shows with the machine's own.
4. For `nas-run`, write `~/.config/nas-run`. The second line is how that account calls Docker; `sudo -n` has to work without a password.

   ```
   host=nas
   docker="sudo -n docker"
   ```

To take the access away, remove the key from the account.

## Later

- **Update**: on TrueNAS, the app's menu, Update, when it offers one; or pull the images under Apps, Configuration, Manage Container Images, and restart the app. Elsewhere: `docker compose -p dispatch pull`, then `up -d`. Running agents are closed by it and continue from their notes. Claude Code updates itself.
- **Change the password or token**: change the file, and paste it again under Edit. Then sign in again in Dispatch.
- **Backups**: everything is in Docker volumes: `workspace` (your projects), `home` (Claude's settings and memory), `chat` (your messages). Projects that are on GitHub are safe there. **Removing the app together with its volumes deletes all of it.**

## When something doesn't work

Logs are on the app's page in TrueNAS, under Workloads, or `docker compose -p dispatch logs <name>`.

| What you see | Look at |
| --- | --- |
| `chat` and `door` say "waiting for the certificate" | `tailscale`'s log. The key was used already or has run out (make a new one), HTTPS certificates are off, or `host` isn't the machine's name. If the Machines page says `dispatch-1`, remove the old `dispatch` there and rename this one. |
| The phone can't connect | Is Tailscale connected on the phone, in the same tailnet? |
| "Wrong token" | Are the token in Dispatch and in the file the same, without spaces? |
| No Agents tab, or General is missing | `board` and `agents`' logs. A token under 32 characters stops them. |
| General doesn't answer | Sign in to Claude (step 4). In the VS Code terminal, `tmux attach` shows the agents at work; leave with Ctrl-B, then D. |
| No notifications | `chat`'s log. It connects to `dispatch-push.merlot.family`, port 5269, for them. What that server learns is in [own-server.md](own-server.md#notifications). |

## For the agent that sets this up

You are setting up the above for your user (the owner), on a machine of theirs. Read the whole page first, and `agents/compose.yaml`.

**Ask, don't guess.** Look things up yourself where you can. Then ask everything that is left in one numbered list, before you change anything, and ask again whenever something turns up. The owner may pass your questions on to whoever told them about Dispatch, who doesn't see your conversation. So write each one so that it can be understood by itself: what you found, what the choices are, what you would do. Don't put passwords, tokens or keys in them. Wait for the answers.

What you will need to know:

1. Which machine, how you reach it, and whether it runs TrueNAS (which version?) or something else with Docker.
2. Whether they have Tailscale, and the tailnet's name. If the machine is in the tailnet already, this still makes a second one, `dispatch`; that is fine.
3. The user name, what the agents should call them, the timezone.
4. How much memory the agents may use. Look at what is free, and suggest a `mem_limit`.
5. Whether the agents should have the access to the machine that you have now. Say plainly what that allows. If yes: which account, and do they have backups of what matters?
6. Whether they have shared folders that the agents should see (notes on a Windows share, for example): which ones, where they are, read only or not, and whether there are snapshots of them.
7. Whether they use GitHub, and where bigger builds should run: with `nas-run`, or in GitHub Actions.
8. Which of your own things should come along: skills, CLAUDE.md, MCP servers, projects. Copy only what they say, without credentials.

What only the owner can do: make the Tailscale account and key and turn on HTTPS certificates, sign in to Claude and GitHub, and the steps in the app. Give them these one at a time.

How to go about it:

1. Check the machine: `docker compose version`, free memory and disk, x86-64, and that no app is called `dispatch`. Nothing needs a free port.
2. Fill in the file on the owner's computer, readable by them only (mode 600). Make the password and the token yourself (`openssl rand -hex 24`), and tell the owner where they are instead of printing them. The auth key is best put into the file by the owner.
3. Leave everything under the settings as it is, except `mem_limit` and the shared folders. If something seems to need another change, ask.
4. Start it. On TrueNAS use the web interface with the owner, or, as an admin there, `midclt call -j app.create` with `app_name`, `custom_app: true` and `custom_compose_config_string`. Check the call in that version's API documentation first. Don't start it with plain `docker compose` on TrueNAS: it wouldn't know about the app.
5. Check, and don't go on before it is right:
   - all six containers are running, and none restarts again and again;
   - from a computer in the tailnet, `curl -s -o /dev/null -w '%{http_code}' https://<host>/v1/board` says 401, and 200 with the header `Authorization: Bearer <token>`;
   - `https://<host>:8443` shows the password page.
6. Have the owner sign in to Claude (step 4) and set up the app (step 5). General answering "hello" in Dispatch is the proof that all of it works.
7. If they said yes to access: follow "Access to the NAS". Make a **new** key inside the container; never copy yours. Use the same account as you, or the narrower one that they chose. Check `ssh nas true`, and `nas-run --image alpine:3 "echo works"`. If a password is needed for `sudo`, ask before you change that.
8. For shared folders, follow "Your notes and other shared folders". Look at the permissions that are there and write them down before you add one, never replace them, and check afterwards that the owner can still open and save a file from Windows.
9. Write `/data/workspace/CLAUDE.md`: what this machine is and what runs on it, how to reach it, where the notes are and how they are kept, where bigger builds run, and what the owner wants to be asked about first. All agents read it. No secrets in it.
10. Tell the owner what you did, what you didn't check, and where the file with the settings is.

Don't open ports on the router, don't give the containers the Docker socket or more rights, and don't change or remove other apps, datasets or volumes.
