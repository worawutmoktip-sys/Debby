import crypto from "node:crypto";
import { config } from "./config.js";

/** Hash a password for ADMIN_PASSWORD_HASH (scrypt, salted). */
export function hashPassword(password) {
  const salt = crypto.randomBytes(16).toString("hex");
  const hash = crypto.scryptSync(password, salt, 64).toString("hex");
  return `scrypt$${salt}$${hash}`;
}

export function verifyPassword(password, stored) {
  const [scheme, salt, hash] = String(stored).split("$");
  if (scheme !== "scrypt" || !salt || !hash) return false;
  const candidate = crypto.scryptSync(password, salt, 64);
  const expected = Buffer.from(hash, "hex");
  return candidate.length === expected.length && crypto.timingSafeEqual(candidate, expected);
}

/** Session guard for the admin dashboard. */
export function requireAdmin(req, res, next) {
  if (req.session?.admin) return next();
  if (req.path.startsWith("/api/")) {
    return res.status(401).json({ error: "unauthorized" });
  }
  return res.redirect("/login");
}

export function checkAdminLogin(user, password) {
  if (user !== config.adminUser) return false;
  return verifyPassword(password, config.adminPasswordHash);
}
