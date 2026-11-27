import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const C = window.APP_CONFIG;
export const supabase = createClient(C.SUPABASE_URL, C.SUPABASE_ANON_KEY);
export const rtcConfig = { iceServers: C.ICE_SERVERS };

// รหัสเชื่อมต่อ 9 หลัก
export function genCode() {
  const a = new Uint32Array(1);
  crypto.getRandomValues(a);
  return String(a[0] % 1e9).padStart(9, "0");
}
export const fmtCode = (c) => String(c).replace(/(\d{3})(?=\d)/g, "$1 ").trim();
export const cleanCode = (s) => (s || "").replace(/\D/g, "");

export async function requireAuth() {
  const { data } = await supabase.auth.getSession();
  if (!data.session) {
    const next = encodeURIComponent(location.pathname.split("/").pop() + location.search);
    location.href = "index.html?next=" + next;
    return null;
  }
  return data.session.user;
}

export async function logout() {
  await supabase.auth.signOut();
  location.href = "index.html";
}

export function esc(s) {
  return String(s).replace(/[&<>"']/g, (m) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
  }[m]));
}