import crypto from "node:crypto";
import { generateKey, nowISO } from "../src/license/keys.js";

// Prints the hash for ADMIN_PASSWORD_HASH in .env
const password = process.argv[2];
if (!password) {
  console.error('usage: node scripts/seed.js "admin-password"');
  process.exit(1);
}
const salt = crypto.randomBytes(16).toString("hex");
const hash = crypto.scryptSync(password, salt, 64).toString("hex");
console.log(`ADMIN_PASSWORD_HASH=scrypt$${salt}$${hash}`);
console.log(`example key: ${generateKey()}  (${nowISO()})`);
