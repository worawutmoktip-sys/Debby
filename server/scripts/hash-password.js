#!/usr/bin/env node
// Usage: node scripts/hash-password.js "my-password"
// Prints a value to paste into ADMIN_PASSWORD_HASH in .env
import crypto from "node:crypto";

const password = process.argv[2];
if (!password) {
  console.error('usage: node scripts/hash-password.js "password"');
  process.exit(1);
}
const salt = crypto.randomBytes(16).toString("hex");
const hash = crypto.scryptSync(password, salt, 64).toString("hex");
console.log(`scrypt$${salt}$${hash}`);
