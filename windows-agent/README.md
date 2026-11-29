# Windows Host Agent (development scaffold)

The agent is a separate, visible process for the computer being shared. It listens only on `127.0.0.1:43821`, checks the exact web origin, requires a pairing token, and asks the local person to approve pairing in its console. Shutdown/restart require another local `YES`; they are scheduled 30 seconds ahead so the local user can cancel with `shutdown /a`.

## Run

1. Install Node.js 22+.
2. In this directory run `npm install`.
3. Set `REMOTE_MONITOR_ALLOWED_ORIGIN` to the exact HTTPS origin of the deployed Remote Monitor site, without a path (for example, `https://monitor.example.com`).
4. Optionally set `REMOTE_MONITOR_AGENT_TOKEN` to a private random token of at least 16 characters. If omitted, the agent creates an ephemeral token and prints it to the console each launch.
5. Run `npm start`; keep the visible console open.
6. On the Share page, check “Windows Host Agent”, enter the token, and start sharing. Accept the local pairing prompt in the agent console.

This scaffold is Windows-only. It does not install itself as a service or run invisibly. The mouse/keyboard mapping currently targets the primary Windows display; multi-monitor coordinate mapping and Thai text injection require additional device testing. Keep the agent and Share page on matching code versions.
