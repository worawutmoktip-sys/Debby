import crypto from "node:crypto";

const KEY_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

/** 3105-XXXX-XXXX-XXXX */
export function generateKey() {
  const groups = [];
  for (let g = 0; g < 3; g++) {
    let part = "";
    for (let i = 0; i < 4; i++) {
      part += KEY_ALPHABET[crypto.randomInt(KEY_ALPHABET.length)];
    }
    groups.push(part);
  }
  return `3105-${groups.join("-")}`;
}

export function generateToken() {
  return crypto.randomBytes(32).toString("base64url");
}

export function sha256(data) {
  return crypto.createHash("sha256").update(data).digest("hex");
}

/** Compare two hex digests without leaking timing information. */
export function safeEqualHex(a, b) {
  const left = Buffer.from(String(a), "hex");
  const right = Buffer.from(String(b), "hex");
  return left.length === right.length && crypto.timingSafeEqual(left, right);
}

export function nowISO() {
  return new Date().toISOString();
}
