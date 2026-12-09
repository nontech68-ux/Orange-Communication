// Vercel serverless endpoint: create a staff login using Supabase Admin API.
// Required Vercel environment variables: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.
module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  if (req.method !== "POST") return res.status(405).json({ error: "শুধু POST অনুরোধ গ্রহণযোগ্য।" });
  const origin = req.headers.origin;
  if (origin) {
    try {
      const host = new URL(origin).host;
      if (host !== req.headers.host) return res.status(403).json({ error: "অনুমোদিত ওয়েবসাইট নয়।" });
    } catch (_) { return res.status(403).json({ error: "অনুরোধের উৎস যাচাই করা যায়নি।" }); }
  }
  const url = process.env.SUPABASE_URL || "https://kkktzplxalvgruvdyell.supabase.co";
  const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !serviceKey) return res.status(500).json({ error: "সার্ভারের Supabase Admin সেটিংস এখনো যুক্ত করা হয়নি।" });
  const authHeader = req.headers.authorization || "";
  const accessToken = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
  if (!accessToken) return res.status(401).json({ error: "অ্যাডমিন লগইন সেশন পাওয়া যায়নি।" });
  const headers = { apikey: serviceKey, Authorization: "Bearer " + serviceKey, "Content-Type": "application/json" };
  try {
    const who = await fetch(url + "/auth/v1/user", { headers: { apikey: serviceKey, Authorization: "Bearer " + accessToken } });
    if (!who.ok) return res.status(401).json({ error: "আপনার লগইন সেশন বৈধ নয়। আবার লগইন করুন।" });
    const user = await who.json();
    const profileRes = await fetch(url + "/rest/v1/profiles?id=eq." + encodeURIComponent(user.id) + "&select=role,is_active", { headers });
    if (!profileRes.ok) return res.status(500).json({ error: "অ্যাডমিন অনুমতি যাচাই করা যায়নি।" });
    const profiles = await profileRes.json();
    if (!profiles[0] || profiles[0].role !== "admin" || profiles[0].is_active === false) return res.status(403).json({ error: "শুধু সক্রিয় Admin নতুন অ্যাকাউন্ট তৈরি করতে পারবেন।" });
    const body = req.body || {};
    const fullName = String(body.full_name || "").trim();
    const email = String(body.email || "").trim().toLowerCase();
    const password = String(body.password || "");
    if (fullName.length < 2 || fullName.length > 100) return res.status(400).json({ error: "সঠিক পূর্ণ নাম লিখুন।" });
    if (!/^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email) || email.length > 254) return res.status(400).json({ error: "সঠিক ইমেইল / লগইন আইডি লিখুন।" });
    if (password.length < 8 || password.length > 72) return res.status(400).json({ error: "পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।" });
    const created = await fetch(url + "/auth/v1/admin/users", { method: "POST", headers, body: JSON.stringify({ email, password, email_confirm: true, user_metadata: { full_name: fullName } }) });
    const result = await created.json().catch(() => ({}));
    if (!created.ok) {
      const message = result.msg || result.message || result.error_description || result.error || "অ্যাকাউন্ট তৈরি করা যায়নি।";
      return res.status(created.status === 422 ? 409 : 400).json({ error: String(message) });
    }
    return res.status(201).json({ success: true, user: { id: result.id, email: result.email, full_name: fullName, role: "staff" } });
  } catch (error) {
    return res.status(500).json({ error: "সার্ভার সমস্যা: " + (error && error.message ? error.message : "অজানা ত্রুটি") });
  }
};
