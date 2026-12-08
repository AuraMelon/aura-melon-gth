# Running the Modded by Aura Melon multiplayer relay

The game talks to a small **relay server** over WebSockets. Everyone who connects to the same
relay and types the same room code on the in-game computer shares a world. The relay only forwards
player poses (head + hands), so it is tiny and cheap to run; a 1-player-sized VPS handles a
friends lobby easily.

## 1. Get the server program

Every build on the Releases page ships `AuraMelonServer.x86_64` next to the APK. Download it onto a
Linux machine that is reachable from the internet (a cheap VPS, a home PC with a forwarded port, a
Raspberry Pi, a free tier like Fly.io / Render / Oracle Cloud).

```
chmod +x AuraMelonServer.x86_64
./AuraMelonServer.x86_64 --server
```

It prints `relay listening on ws port 9000` and keeps running. Leave it running (use `tmux`,
`screen`, a `systemd` service, or your host's "always on" setting).

Open **port 9000 (TCP)** in the machine's firewall / security group, and forward it on your router
if it is a home PC.

## 2. Point the game at it

Edit `scripts/config.gd`:

```gdscript
const SERVER_URL := "ws://YOUR.SERVER.IP:9000"
```

Rebuild the APK (push to GitHub; the build is automatic) and install it on every headset that will
play together. They must all use the same build.

### TLS (wss) hosts

Some hosts (Fly.io, Render, Cloudflare tunnels) put an HTTPS proxy in front and give you a
`your-app.domain` name on port 443. Point the proxy at the server's port 9000 and use:

```gdscript
const SERVER_URL := "wss://your-app.domain"
```

## 3. Play

In the backyard there is an old computer with a keyboard. Poke the keys to type a room code, then
press **GO**. Everyone who types the same code is together; **DEL** rubs out a letter. The screen
shows `ONLINE  PLAYERS:n` once you are connected.

Up to about 6 players per room is comfortable. Different room codes are separate worlds on the same
server, so your friends can split into groups.

## Notes

- With `SERVER_URL` empty the game is single-player and the computer screen says `NO SERVER SET`.
- The server runs the same game program with `--server`; it builds no world and renders nothing.
- Nothing about the game logic lives on the server - it only relays. It cannot be cheated into
  giving anyone else's data beyond their avatar pose.
