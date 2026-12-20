import express from "express";
import crypto from "node:crypto";
import { generateKey, MAX_DEVICES_CAP, nowISO } from "./keys.js";

/** Admin-only key management API (session protected). */
export function adminLicenseRoutes(store) {
  const router = express.Router();
  router.use(express.json({ limit: "32kb" }));

  const find = (db, id) => db.keys.find((entry) => entry.id === id);

  router.get("/keys", (req, res) => {
    const keys = [...store.data.keys]
      .sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1))
      .map(({ id, key, note, createdAt, expiresAt, maxDevices, revoked, devices }) => ({
        id, key, note, createdAt, expiresAt, maxDevices, revoked,
        deviceCount: devices.length
      }));
    res.json({ keys });
  });

  router.post("/keys", async (req, res) => {
    const { note = "", expiresAt = null, maxDevices = 1 } = req.body || {};
    const limit = Math.min(Math.max(parseInt(maxDevices, 10) || 1, 1), MAX_DEVICES_CAP);
    if (expiresAt && isNaN(Date.parse(expiresAt))) {
      return res.status(400).json({ error: "bad_expiry" });
    }
    const entry = {
      id: crypto.randomUUID(),
      key: generateKey(),
      note: String(note).slice(0, 200),
      createdAt: nowISO(),
      expiresAt: expiresAt || null,
      maxDevices: limit,
      revoked: false,
      devices: []
    };
    await store.update((db) => db.keys.push(entry));
    res.status(201).json({ key: entry });
  });

  router.get("/keys/:id", (req, res) => {
    const entry = find(store.data, req.params.id);
    if (!entry) return res.status(404).json({ error: "not_found" });
    res.json({ key: entry });
  });

  // Change expiry / device limit / revocation
  router.patch("/keys/:id", async (req, res) => {
    const { expiresAt, maxDevices, revoked, note } = req.body || {};
    let updated;
    await store.update((db) => {
      const entry = find(db, req.params.id);
      if (!entry) return;
      if (expiresAt !== undefined) entry.expiresAt = expiresAt;
      if (maxDevices !== undefined) {
        entry.maxDevices = Math.min(Math.max(parseInt(maxDevices, 10) || 1, 1), MAX_DEVICES_CAP);
      }
      if (revoked !== undefined) entry.revoked = Boolean(revoked);
      if (note !== undefined) entry.note = String(note).slice(0, 200);
      updated = entry;
    });
    if (!updated) return res.status(404).json({ error: "not_found" });
    res.json({ key: updated });
  });

  // Reset one device or all devices (frees the slot)
  router.delete("/keys/:id/devices/:deviceID", async (req, res) => {
    let found = false;
    await store.update((db) => {
      const entry = find(db, req.params.id);
      if (!entry) return;
      const before = entry.devices.length;
      entry.devices = entry.devices.filter((d) => d.id !== req.params.deviceID);
      found = entry.devices.length !== before;
    });
    if (!found) return res.status(404).json({ error: "not_found" });
    res.json({ ok: true });
  });

  router.delete("/keys/:id/devices", async (req, res) => {
    await store.update((db) => {
      const entry = find(db, req.params.id);
      if (entry) entry.devices = [];
    });
    res.json({ ok: true });
  });

  router.delete("/keys/:id", async (req, res) => {
    await store.update((db) => {
      db.keys = db.keys.filter((entry) => entry.id !== req.params.id);
    });
    res.json({ ok: true });
  });

  return router;
}
