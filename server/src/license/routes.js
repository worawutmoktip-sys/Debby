import express from "express";
import { generateKey, generateToken, nowISO } from "./keys.js";

const MAX_DEVICES_CAP = 10;

/**
 * Public API used by the iOS app.
 *   POST /api/license/activate  { key, device_id, device_name }
 *   POST /api/license/validate  { token, device_id }
 */
export function licenseRoutes(store) {
  const router = express.Router();
  router.use(express.json({ limit: "32kb" }));

  function findKey(db, key) {
    const normalized = String(key || "").trim().toUpperCase();
    return db.keys.find((entry) => entry.key === normalized);
  }

  function statusError(entry) {
    if (entry.revoked) return { status: 403, error: "revoked" };
    if (entry.expiresAt && new Date(entry.expiresAt) < new Date()) return { status: 403, error: "expired" };
    return null;
  }

  router.post("/activate", async (req, res) => {
    const { key, device_id: deviceID, device_name: deviceName } = req.body || {};
    if (!key || !deviceID) return res.status(400).json({ error: "bad_request" });

    let outcome;
    await store.update((db) => {
      const entry = findKey(db, key);
      if (!entry) return (outcome = { status: 404, error: "invalid_key" });
      const problem = statusError(entry);
      if (problem) return (outcome = problem);

      const existing = entry.devices.find((d) => d.id === deviceID);
      if (!existing) {
        if (entry.devices.length >= entry.maxDevices) {
          return (outcome = { status: 403, error: "device_limit" });
        }
        entry.devices.push({
          id: deviceID,
          name: String(deviceName || "").slice(0, 120),
          activatedAt: nowISO(),
          lastSeenAt: nowISO(),
          token: generateToken()
        });
      } else {
        existing.lastSeenAt = nowISO();
        if (deviceName) existing.name = String(deviceName).slice(0, 120);
        existing.token = generateToken();
      }
      const device = entry.devices.find((d) => d.id === deviceID);
      outcome = {
        status: 200,
        body: {
          token: device.token,
          key: entry.key,
          expiresAt: entry.expiresAt,
          maxDevices: entry.maxDevices,
          deviceID
        }
      };
    });
    res.status(outcome.status).json(outcome.body ?? { error: outcome.error });
  });

  router.post("/validate", async (req, res) => {
    const { token, device_id: deviceID } = req.body || {};
    if (!token || !deviceID) return res.status(400).json({ error: "bad_request" });

    const db = store.data;
    let found = null;
    for (const entry of db.keys) {
      const device = entry.devices.find((d) => d.id === deviceID && d.token === token);
      if (device) {
        found = { entry, device };
        break;
      }
    }
    if (!found) return res.status(403).json({ error: "revoked" });

    const problem = statusError(found.entry);
    if (problem) return res.status(problem.status).json({ error: problem.error });

    await store.update(() => {
      found.device.lastSeenAt = nowISO();
    });
    res.json({
      valid: true,
      key: found.entry.key,
      expiresAt: found.entry.expiresAt,
      revoked: false
    });
  });

  return router;
}

export { generateKey, MAX_DEVICES_CAP };
