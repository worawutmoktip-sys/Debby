# LICENSE_SERVER_SETUP

คู่มือตั้งค่าเซิร์ฟเวอร์ license + patch distribution และการเชื่อมกับแอป iOS

## 1. โครงสร้างโปรเจกต์

```
3105-src/
├── ThreeOneOSFive/
│   ├── Licensing/                 ← โมดูลใหม่: ล็อกอิน/ลิขสิทธิ์ผ่านเซิร์ฟเวอร์
│   │   ├── LicenseModels.swift
│   │   ├── LicenseConfig.swift
│   │   ├── LicenseKeychain.swift
│   │   ├── LicenseAPIClient.swift
│   │   ├── LicenseManager.swift
│   │   └── LicenseActivationView.swift
│   ├── PatchClient/               ← โมดูลใหม่: อัปเดตแพตช์อัตโนมัติ
│   │   ├── PatchManifestClient.swift
│   │   ├── PatchUpdater.swift
│   │   └── PatchUpdateRow.swift
│   ├── App.swift                  ← hook น้อยที่สุด (3 บรรทัด)
│   ├── views/SettingsView.swift   ← เพิ่มแถว "Patch update"
│   └── Info.plist                 ← LicenseAPIBaseURL
├── server/                        ← เซิร์ฟเวอร์ (Node.js)
│   ├── .env.example
│   ├── package.json
│   ├── scripts/hash-password.js
│   ├── src/index.js               ← Express app
│   ├── src/config.js              ← อ่านค่าจาก .env เท่านั้น
│   ├── src/auth.js                ← แอดมิน login (scrypt) + session
│   ├── src/store.js               ← JSON store แบบ atomic
│   ├── src/license/routes.js      ← API สำหรับแอป
│   ├── src/license/admin.js       ← API จัดการคีย์
│   ├── src/license/keys.js
│   ├── src/patch/routes.js        ← อัปโหลด/ดาวน์โหลด/manifest/rollback
│   └── src/admin/index.html, login.html
└── .github/workflows/build-ipa.yml ← บิลด์ unsigned IPA
```

## 2. ตั้งค่าเซิร์ฟเวอร์

ต้องใช้ Node.js 20+ และเครื่องที่มี network (เครื่อง iPhone นี้รันเซิร์ฟเวอร์ไม่ได้)

```bash
cd server
cp .env.example .env
node scripts/hash-password.js "รหัสผ่านแอดมิน"   # คัดลอกค่า scrypt$... ไปใส่ ADMIN_PASSWORD_HASH
npm install
npm start        # http://localhost:8787
```

`.env` (ตัวอย่าง):

```
PORT=8787
SESSION_SECRET=<rand ยาว ๆ>
ADMIN_USER=admin
ADMIN_PASSWORD_HASH=scrypt$...
PUBLIC_BASE_URL=https://license.example.com
PATCH_MAX_BYTES=52428800
```

เปิด `https://your-domain/` → เข้า Login → Dashboard จัดการคีย์และแพตช์

## 3. API

### License (แอป iOS เรียก)

`POST /api/license/activate`
```json
{ "key": "3105-ABCD-EFGH-JKLM", "device_id": "UUID", "device_name": "iPhone · iOS 26" }
```
→ `200 { "token": "...", "key": "...", "expiresAt": "...", "maxDevices": 1, "deviceID": "..." }`
ผิด: `404 invalid_key`, `403 expired|revoked|device_limit`

`POST /api/license/validate`
```json
{ "token": "...", "device_id": "UUID" }
```
→ `200 { "valid": true, "key": "...", "expiresAt": "..." }` หรือ `403`

### Patch (สาธารณะ)

`GET /api/patch/manifest.json` → `manifest.json`
`GET /api/patch/download/:version` → ไฟล์แพตช์

ถ้า manifest มี `require_license: true` ต้องส่ง header `Authorization: Bearer <license token>`

ตัวอย่าง `manifest.json`:
```json
{
  "version": "1.2.0",
  "filename": "AIM BODY FM.3105",
  "sha256": "b82f90d6...64 hex...",
  "size": 48549,
  "updated_at": "2026-12-21T00:00:00.000Z",
  "min_app_version": "1.0.0",
  "url": "https://license.example.com/api/patch/download/1.2.0",
  "notes": "fix ...",
  "require_license": false
}
```

### Admin (session)

- `GET/POST/PATCH/DELETE /api/admin/license/keys[...]`
- `DELETE /api/admin/license/keys/:id/devices` (รีเซ็ตทุกเครื่อง)
- `GET /api/admin/patch/manifest`
- `POST /api/admin/patch/upload` (multipart: `file`, `version`, `minAppVersion`, `requireLicense`)
- `POST /api/admin/patch/rollback` `{ "version": "1.1.0" }`

## 4. การทำงานฝั่งแอป

1. `LicenseManager` ตรวจ session ใน Keychain ตอนเปิดแอป → ถ้ามี token จะเรียก `/validate` ซ้ำ (ไม่เกินทุก 12 ชม. หรือครั้งละ 1 ต่อการเปิดแอป)
2. ถ้าเซิร์ฟเวอร์ตอบ `revoked`/`expired` → ล็อกหน้าใส่คีย์ ถ้า network ล่ม → ใช้ session เดิมต่อ (ไม่ล็อกคนออก)
3. หลังล็อกอิน `PatchUpdater` เรียก manifest → เทียบ version กับ `Application Support/3105Patch/version.json`
4. ดาวน์โหลดลง temp → ตรวจ sha256 → เก็บ backup 1 เวอร์ชัน → แทนที่ไฟล์จริง
5. ถ้าโหลด/hash/ติดตั้งพลาด → `rollbackIfNeeded()` ใช้ไฟล์เดิม ไม่แอปเด้ง

`LicenseAPIBaseURL` ใน Info.plist ว่าง = ปิด gate (ใช้ใน simulator/ทดสอบ)

## 5. บิลด์เป็น Unsigned IPA บน GitHub Actions

Workflow อยู่ที่ `.github/workflows/build-ipa.yml`:
- `runs-on: macos-latest`, `CODE_SIGNING_ALLOWED=NO`
- บิลด์ `ThreeOneOSFive.xcodeproj` scheme `3105`
- แพ็ก `Payload/3105.app` → `3105-unsigned.ipa`
- ลบ `_CodeSignature` และ `*.mobileprovision`
- อัปโหลด artifact ชื่อ `unsigned-ipa` เก็บ 7 วัน

ขั้นตอน:
1. push repo ขึ้น GitHub (branch `main`)
2. เปิด Actions → Build Unsigned IPA → Run workflow
3. ดาวน์โหลด artifact `unsigned-ipa`
4. เอา `.ipa` ไปเซ็นใน GBox/ESign แล้วติดตั้ง

`.gitignore` ถูกตั้งเพิ่มให้ไม่หลุด `.p12`, `.mobileprovision`, `.env`, build cache, `server/data/`, `*.3105key` และยัง track `.github/workflows/` ได้

## 6. หมายเหตุ

- ไฟล์ต้นแบบแพตช์ (`AIM BODY FM.3105`) ไม่ได้ส่งถึงเซสชันนี้ จึงยังไม่ได้อ่าน format ข้างใน ระบบอัปเดตตอนนี้ treats patch file as an opaque file (version + sha256 เท่านั้น) เมื่อได้ไฟล์สามารถเพิ่มตัว decode (`PatchPackageCodec`) ได้
- Swift ที่แก้ยังไม่คอมไพล์ในเครื่อง iOS นี้ ต้องบิลด์บน Mac/GitHub Actions
