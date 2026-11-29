import { randomBytes, timingSafeEqual } from "node:crypto";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";
import readline from "node:readline/promises";
import { stdin, stdout } from "node:process";
import { WebSocketServer, WebSocket } from "ws";

const here = dirname(fileURLToPath(import.meta.url));
const scriptPath = resolve(here, "input.ps1");
const allowedOrigin = process.env.REMOTE_MONITOR_ALLOWED_ORIGIN;
if (!allowedOrigin) {
  console.error("Set REMOTE_MONITOR_ALLOWED_ORIGIN to the exact HTTPS origin serving Remote Monitor.");
  process.exit(1);
}

const token = process.env.REMOTE_MONITOR_AGENT_TOKEN || randomBytes(24).toString("base64url");
const rl = readline.createInterface({ input: stdin, output: stdout });
const inputWorker = spawn("powershell.exe", ["-NoLogo", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", scriptPath], {
  windowsHide: true,
  stdio: ["pipe", "ignore", "inherit"]
});
inputWorker.on("error", (error) => console.error("Could not start Windows input worker:", error.message));

const wss = new WebSocketServer({
  host: "127.0.0.1",
  port: 43821,
  verifyClient: ({ origin }, done) => done(origin === allowedOrigin, origin === allowedOrigin ? 200 : 403, "Origin not allowed")
});

let active = null;
let lastInputAt = 0;
const say = (message) => console.log(message);

function safeTokenEqual(value) {
  if (typeof value !== "string") return false;
  const a = Buffer.from(value);
  const b = Buffer.from(token);
  return a.length === b.length && timingSafeEqual(a, b);
}

function relayInput(message) {
  const now = Date.now();
  if (now - lastInputAt < 8) return;
  lastInputAt = now;
  inputWorker.stdin.write(JSON.stringify(message) + "\n");
}

async function handleControl(ws, message) {
  if (message.action === "pointer") {
    const x = Number(message.x), y = Number(message.y);
    if (!Number.isFinite(x) || !Number.isFinite(y) || !["move", "down", "up"].includes(message.phase)) return;
    relayInput({ action: "pointer", phase: message.phase, x: Math.max(0, Math.min(1, x)), y: Math.max(0, Math.min(1, y)), button: message.button === "right" ? "right" : "left" });
    return;
  }
  if (message.action === "wheel") {
    relayInput({ action: "wheel", delta: Math.sign(Number(message.delta) || 0) });
    return;
  }
  if (message.action === "key") {
    if (typeof message.code !== "string" || !/^(Key[A-Z]|Digit[0-9]|F([1-9]|1[0-2])|Enter|Escape|Backspace|Tab|Space|Arrow(Up|Down|Left|Right)|Shift(Left|Right)|Control(Left|Right)|Alt(Left|Right)|Delete|Home|End|Page(Up|Down))$/.test(message.code)) return;
    relayInput({ action: "key", code: message.code, phase: message.phase === "up" ? "up" : "down" });
    return;
  }
  if (message.action === "text") {
    if (typeof message.text === "string" && message.text.length <= 500) relayInput({ action: "text", text: message.text });
    return;
  }
  if (message.action === "system" && ["shutdown", "restart"].includes(message.command)) {
    const verb = message.command === "shutdown" ? "ปิดเครื่อง" : "เริ่มเครื่องใหม่";
    const answer = await rl.question(`\nViewer ขอ${verb}เครื่องนี้ จะอนุญาตหรือไม่? พิมพ์ YES เพื่อยืนยัน: `);
    if (answer.trim() !== "YES") {
      ws.send(JSON.stringify({ type: "system-denied", command: message.command }));
      say(`ปฏิเสธคำสั่ง ${message.command}`);
      return;
    }
    const args = message.command === "shutdown" ? ["/s", "/t", "30"] : ["/r", "/t", "30"];
    const proc = spawn("shutdown.exe", args, { windowsHide: true, stdio: "ignore" });
    proc.on("error", (error) => say(`คำสั่งระบบไม่สำเร็จ: ${error.message}`));
    say(`ส่งคำสั่ง ${message.command}; ผู้ใช้ที่หน้าเครื่องยกเลิกได้ด้วย shutdown /a`);
  }
}

wss.on("connection", (ws, request) => {
  const origin = request.headers.origin;
  say(`คำขอจับคู่จาก ${origin}`);
  let authorized = false;
  let settled = false;
  const authTimeout = setTimeout(() => ws.close(1008, "Authentication required"), 5000);

  ws.on("message", async (raw) => {
    let message;
    try { message = JSON.parse(raw.toString()); } catch { return; }

    if (!authorized) {
      if (settled || message.type !== "auth" || !safeTokenEqual(message.token) || active) {
        settled = true;
        ws.send(JSON.stringify({ type: "rejected" }));
        ws.close(1008, "Pairing rejected");
        return;
      }
      settled = true;
      clearTimeout(authTimeout);
      const answer = await rl.question("อนุญาตให้ Viewer นี้ควบคุมเมาส์/คีย์บอร์ดเครื่องนี้หรือไม่? พิมพ์ YES เพื่ออนุญาต: ");
      if (answer.trim() !== "YES" || ws.readyState !== WebSocket.OPEN) {
        ws.send(JSON.stringify({ type: "rejected" }));
        ws.close(1008, "Local consent denied");
        return;
      }
      authorized = true;
      active = ws;
      ws.send(JSON.stringify({ type: "authorized" }));
      say("ควบคุมระยะไกลเปิดอยู่ · กด Ctrl+C เพื่อหยุด Agent");
      return;
    }
    if (ws === active) await handleControl(ws, message);
  });

  ws.on("close", () => {
    clearTimeout(authTimeout);
    if (active === ws) active = null;
    say("ปิดการเชื่อมต่อควบคุม");
  });
});

wss.on("listening", () => {
  console.log("Remote Monitor Windows Host Agent is listening on 127.0.0.1:43821 only.");
  console.log(`Allowed web origin: ${allowedOrigin}`);
  console.log(`Pairing token (enter this in the Share page): ${token}`);
  console.log("Keep this console open. Pairing and shutdown/restart require local YES confirmation.");
});

process.on("SIGINT", () => {
  active?.close(1001, "Agent stopped");
  wss.close();
  inputWorker.kill();
  rl.close();
  process.exit(0);
});
