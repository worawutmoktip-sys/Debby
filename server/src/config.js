import "dotenv/config";

function required(name) {
  const value = process.env[name];
  if (!value) {
    console.error(`Missing required env var ${name}. Copy .env.example to .env and fill it in.`);
    process.exit(1);
  }
  return value;
}

export const config = {
  port: Number(process.env.PORT || 8787),
  sessionSecret: required("SESSION_SECRET"),
  adminUser: process.env.ADMIN_USER || "admin",
  adminPasswordHash: required("ADMIN_PASSWORD_HASH"),
  publicBaseURL: (process.env.PUBLIC_BASE_URL || `http://localhost:${process.env.PORT || 8787}`).replace(/\/$/, ""),
  dataDir: process.env.DATA_DIR || "./data",
  patchDir: process.env.PATCH_DIR || "./data/patches",
  patchMaxBytes: Number(process.env.PATCH_MAX_BYTES || 50 * 1024 * 1024),
  dbFile: process.env.DB_FILE || "./data/db.json"
};
