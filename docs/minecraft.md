# Minecraft server (mc.marthy.xyz)

A private Minecraft **Java Edition** server running on the `nas` cluster (sm4).
Part 1 is the guide for players; part 2 is for the admin.

---

## Part 1: Player guide

### What you need

| | |
|---|---|
| Game | **Minecraft: Java & Bedrock Edition for PC** (Windows, macOS or Linux). Phone, tablet, console and the Windows Store "Bedrock" app **cannot** join: this is a Java server. |
| Account | A Microsoft account that owns the game. Use the same e-mail address the invitation was sent to. |
| Server address | `mc.marthy.xyz` (port 25565, the default, so you don't need to type it) |
| Game version | The newest release. The launcher's default "Latest release" is correct. |

### Step 1: Buy and install Minecraft

1. Go to <https://www.minecraft.net> and choose **Get Minecraft → Computer**. Buy **Minecraft: Java & Bedrock Edition for PC**.
2. Sign in with your Microsoft account when asked (the same e-mail address the invitation went to). If you don't have a Microsoft account for that address yet, create one at <https://account.microsoft.com>; it's free.
3. Download and install the **Minecraft Launcher** from the same site (on Windows it's also in the Microsoft Store).
4. Open the launcher and sign in with the same Microsoft account.

> Already own Minecraft? Just make sure you sign in with the account that owns **Java** Edition.

### Step 2: Choose your username and send it to the admin

The server only lets in players on its **whitelist**, and the whitelist works with in-game usernames, not e-mail addresses.

1. In the Minecraft Launcher, select **Minecraft: Java Edition** on the left.
2. The first time, the launcher asks you to pick a **profile name**. This is your in-game username (3–16 characters: letters, digits, `_`). Choose carefully; you can only change it once every 30 days.
3. To find your username later, it's shown in the top-left corner of the launcher, or under **Profile** at <https://www.minecraft.net/msaprofile>.
4. **Send that exact username to the admin** (it's case-insensitive, but spelling matters). You can't join until it's been added to the whitelist.

### Step 3: Start the game once

1. In the launcher, make sure the version drop-down next to **PLAY** shows **Latest release**.
2. Click **PLAY**. The first start downloads the game; wait for the main menu.

### Step 4: Add the server

1. In the main menu click **Multiplayer**. (The first time, a warning about online play appears: tick "Do not show this screen again" and click **Proceed**.)
2. Click **Add Server**.
3. Fill in:
   - **Server Name**: anything, e.g. `Marthy`
   - **Server Address**: `mc.marthy.xyz`
4. Click **Done**. The server appears in the list with a green signal-bar icon and the message "marthy.xyz Minecraft".
5. Double-click it (or select it and click **Join Server**).

### Step 5: Playing

- Difficulty is **Normal**, up to 10 players at once.
- The world is saved on the server: you continue where you left off every time you join.
- Press `T` to chat, `Esc` for the menu, and **Disconnect** to leave.
- Press `F3` + `Q` in game to see the key bindings for debugging.

### Troubleshooting

| What you see | What it means / what to do |
|---|---|
| **"You are not white-listed on this server!"** | Your username hasn't been added yet, or there's a typo. Send the admin your exact username (Step 2). |
| **"Can't connect to server"** / red X / "Unknown host" | Check the address is exactly `mc.marthy.xyz`. Check your own internet connection. If it still fails, tell the admin: the server may be down or restarting (a restart takes 1–2 minutes). |
| **"Outdated client!"** / **"Outdated server!"** | Your game version doesn't match the server's. Set the launcher to **Latest release** and restart. If you're already on the latest version, the server is updating; wait a few minutes. |
| **"Failed to log in: Invalid session"** | Restart the launcher and sign in again. |
| **"Multiplayer is disabled"** | The Microsoft account has family/parental settings. In the Xbox / Microsoft family settings, allow "You can join multiplayer games" for this account. |
| Only Bedrock (no Java) shows in the launcher | You signed in with an account that doesn't own Java Edition, or you're using the Store "Minecraft for Windows" app. Use the **Minecraft Launcher** and pick **Java Edition**. |
| Lag or rubber-banding | Close other downloads/streams. If everyone lags, tell the admin. |

When asking the admin for help, include: your username, the exact error message (a screenshot is best), and what time it happened.

---

## Part 2: Admin notes

### Where things are

| What | Where |
|---|---|
| ApplicationSet | `argocd/applicationsets/games/minecraft.yaml` (`games-minecraft`, nas only, Source Hydrator → `rendered/nas/games/minecraft`) |
| Values | `argocd/apps/games/minecraft/values-nas.yaml` (itzg `minecraft` chart, version in `overlays/nas/kustomization.yaml`) |
| Namespace | `minecraft` (Deployment `minecraft`, PVC 20Gi on `openebs-zfspv`) |
| LAN endpoint | `192.168.20.25:25565` (MetalLB, `externalTrafficPolicy: Local`) |
| DNS | external-dns: `mc.marthy.xyz` alias of `pecs.marthy.xyz` (WAN) |
| Internet | hAP (192.168.0.1) dst-nat WAN tcp/25565 → 192.168.20.25, comment `minecraft (homelab PR 2177)`. Router config, **not in git**. |

### Adding a player

1. Get the player's in-game username (Part 1, Step 2).
2. Add it to `minecraftServer.whitelist` (comma-separated) in `values-nas.yaml`; add it to `minecraftServer.ops` too for admin rights.
3. Open a PR and merge. ArgoCD recreates the pod (Recreate strategy, ~1–2 min downtime) and the image writes `whitelist.json` / `ops.json` on start.

For an immediate change without a restart (it's lost on the next restart unless it's also in git):

```bash
kubectl --context sm4 -n minecraft exec deploy/minecraft -- rcon-cli whitelist add <username>
```

### Day-to-day

```bash
kubectl --context sm4 -n minecraft logs deploy/minecraft -f          # server log, joins, errors
kubectl --context sm4 -n minecraft exec deploy/minecraft -- rcon-cli list   # who is online
kubectl --context sm4 -n minecraft exec -it deploy/minecraft -- rcon-cli    # interactive console
```

- `VERSION: LATEST` follows the newest Minecraft release on every pod start; players must update their client to match. Pin `minecraftServer.version` if that's a problem.
- RCON uses a generated password and a ClusterIP Service only; it's not reachable from outside the cluster.

### Removing internet access

```
/ip firewall nat remove [find comment~"minecraft"]
```

(on the hAP), and/or delete the external-dns annotations in `values-nas.yaml`.
