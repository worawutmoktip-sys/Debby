import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import express from "express";
import multer from "multer";
import { config } from "../config.js";
import { sha256, nowISO } from "../license/keys.js";

const ALLOWED_EXTENSIONS = [".3105", ".3105pass", ".zip", ".json"];
const SAFE_NAME = /^[A-Za-z0-9][A-Za-z0-9._ -]{0,120}$/;
const VERSION = /^\d+\.\d+\.\d+(?:[-+][A-Za-z0-9.]+)?$/;

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: config.patchMaxBytes, files: 1 }
});

/**
 * Patch distribution.
 *   GET  /api/patch/manifest.json          public (or with Bearer license token)
 *   GET  /api/patch/download/:version     file bytes
 * Admin:
 *   GET  /api/admin/patch/manifest
 *   POST /api/admin/patch/upload         multipart: file, version, minAppVersion, notes
 *   POST /api/admin/patch/rollback       { version }
 */
export function patchRoutes(store) {
  const router = express.Router();
  const patchDir = path.resolve(config.patchDir);
  const manifestPath = path.join(patchDir, "manifest.json");
  fs.mkdirSync(patchDir, { recursive: true });

  function readManifest() {
    try {
      return JSON.parse(fs.readFileSync(manifestPath, "utf8"));
    } catch {
      return { version: "0.0.0", filename: null, sha256: null, updated_at: null, min_app_version: "0.0.0", url: null };
    }
  }

  function writeManifest(manifest) {
    const tmp = `${manifestPath}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(manifest, null, 2));
    fs.renameSync(tmp, manifestPath);
  }

  function hasValidLicenseToken(req) {
    const header = req.get("authorization") || "";
    const token = header.startsWith("Bearer ") ? header.slice(7) : null;
    if (!token) return false;
    for (const entry of store.data.keys) {
      if (entry.revoked) continue;
      if (entry.expiresAt && new Date(entry.expiresAt) < new Date()) continue;
      if (entry.devices.some((device) => device.token === token)) return true;
    }
    return false;
  }

  // ---- public ----
  router.get("/manifest.json", (req, res) => {
    const manifest = readManifest();
    const requireLicense = Boolean(manifest.require_license);
    if (requireLicense && !hasValidLicenseToken(req)) {
      return res.status(401).json({ error: "unauthorized" });
    }
    res.set("Cache-Control", "no-store");
    res.json(manifest);
  });

  router.get("/download/:file", (req, res) => {
    const manifest = readManifest();
    if (manifest.require_license && !hasValidLicenseToken(req)) {
      return res.status(401).json({ error: "unauthorized" });
    }
    const version = req.params.file;
    if (!VERSION.test(version)) return res.status(400).json({ error: "bad_version" });
    const file = path.join(patchDir, version, manifest.filename || "");
    if (!manifest.filename || path.dirname(file) !== path.join(patchDir, version) || !fs.existsSync(file)) {
      return res.status(404).json({ error: "not_found" });
    }
    res.download(file);
  });

  // ---- admin ----
  router.get("/admin/patch/manifest", (req, res) => {
    res.json({ manifest: readManifest(), history: listHistory() });
  });

  function listHistory() {
    return fs.readdirSync(patchDir)
      .filter((name) => VERSION.test(name) && fs.statSync(path.join(patchDir, name)).isDirectory())
      .sort()
      .reverse()
      .slice(0, 50)
      .map((version) => {
        const dir = path.join(patchDir, version);
        const file = fs.readdirSync(dir)[0];
        return { version, filename: file || null, size: file ? fs.statSync(path.join(dir, file)).size : 0 };
      });
  }

  router.post("/admin/patch/upload", upload.single("file"), (req, res) => {
    const version = String(req.body.version || "").trim();
    const minAppVersion = String(req.body.minAppVersion || "0.0.0").trim();
    const notes = String(req.body.notes || "").slice(0, 500);
    const requireLicense = String(req.body.requireLicense || "") === "on" || String(req.body.requireLicense) === "true";

    if (!req.file) return res.status(400).json({ error: "missing_file" });
    if (!VERSION.test(version)) return res.status(400).json({ error: "bad_version" });
    if (!VERSION.test(minAppVersion)) return res.status(400).json({ error: "bad_min_app_version" });
    const ext = path.extname(req.file.originalname).toLowerCase();
    if (!ALLOWED_EXTENSIONS.includes(ext)) return res.status(400).json({ error: "bad_extension" });
    const baseName = path.basename(req.file.originalname);
    if (!SAFE_NAME.test(baseName)) return res.status(400).json({ error: "bad_filename" });

    const versionDir = path.join(patchDir, version);
    fs.mkdirSync(versionDir, { recursive: true });
    const target = path.join(versionDir, baseName);
    fs.writeFileSync(target, req.file.buffer);

    const manifest = {
      version,
      filename: baseName,
      sha256: sha256(req.file.buffer),
      size: req.file.buffer.length,
      updated_at: nowISO(),
      min_app_version: minAppVersion,
      url: `${config.publicBaseURL}/api/patch/download/${version}`,
      notes,
      require_license: requireLicense
    };
    writeManifest(manifest);
    res.status(201).json({ manifest });
  });

  router.post("/admin/patch/rollback", (req, res) => {
    const version = String(req.body?.version || "").trim();
    if (!VERSION.test(version)) return res.status(400).json({ error: "bad_version" });
    const versionDir = path.join(patchDir, version);
    if (!fs.existsSync(versionDir)) return res.status(404).json({ error: "not_found" });
    const previous = readManifest();
    const baseName = fs.readdirSync(versionDir)[0];
    const data = fs.readFileSync(path.join(versionDir, baseName));
    const manifest = {
      version,
      filename: baseName,
      sha256: sha256(data),
      size: data.length,
      updated_at: nowISO(),
      min_app_version: previous.min_app_version || "0.0.0",
      url: `${config.publicBaseURL}/api/patch/download/${version}`,
      notes: previous.notes || "",
      require_license: Boolean(previous.require_license)
    };
    writeManifest(manifest);
    res.json({ manifest });
  });

  return router;
}
