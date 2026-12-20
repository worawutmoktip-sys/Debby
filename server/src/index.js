import path from "node:path";
import express from "express";
import session from "express-session";

import { config } from "./config.js";
import { JsonStore } from "./store.js";
import { checkAdminLogin, requireAdmin } from "./auth.js";
import { licenseRoutes } from "./license/routes.js";
import { adminLicenseRoutes } from "./license/admin.js";
import { patchRoutes } from "./patch/routes.js";

const store = new JsonStore(config.dbFile);
const app = express();
const views = path.join(import.meta.dirname, "admin");

app.disable("x-powered-by");
app.set("trust proxy", 1);
app.use(express.urlencoded({ extended: false }));
app.use(
  session({
    secret: config.sessionSecret,
    resave: false,
    saveUninitialized: false,
    cookie: {
      httpOnly: true,
      sameSite: "lax",
      secure: config.publicBaseURL.startsWith("https://"),
      maxAge: 1000 * 60 * 60 * 12
    }
  })
);

// ---- public API ----
app.use("/api/license", licenseRoutes(store));
app.use("/api/patch", patchRoutes(store));

// ---- login ----
app.get("/login", (req, res) => {
  if (req.session?.admin) return res.redirect("/");
  res.sendFile(path.join(views, "login.html"));
});

app.post("/login", (req, res) => {
  const { user, password } = req.body || {};
  if (checkAdminLogin(String(user || ""), String(password || ""))) {
    req.session.admin = true;
    return res.redirect("/");
  }
  res.status(401).sendFile(path.join(views, "login.html"));
});

app.post("/logout", (req, res) => {
  req.session.destroy(() => res.redirect("/login"));
});

// ---- dashboard ----
app.get("/", requireAdmin, (req, res) => res.sendFile(path.join(views, "index.html")));
app.use("/api/admin/license", requireAdmin, adminLicenseRoutes(store));
app.use("/api/admin", requireAdmin, patchRoutes(store));

app.use((req, res) => res.status(404).json({ error: "not_found" }));

app.listen(config.port, () => {
  console.log(`3105 license server listening on http://localhost:${config.port}`);
  console.log(`admin dashboard: ${config.publicBaseURL}/`);
});
