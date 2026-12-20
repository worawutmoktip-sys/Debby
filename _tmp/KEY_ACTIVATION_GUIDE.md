# 3105 Key Activation & IPA Build

## What was added

- Activation page shown before anything else: `ThreeOneOSFive/views/ActivationView.swift`
- App gate: `App.swift` (`isActivated` state → `ActivationView` or the normal UI)
- Settings section with key info and "Deactivate": `views/SettingsView.swift`
- Key generator for your computer: `tools/keygen.swift`
- Sample key bundle: `tools/sample.3105key`
- Xcode project entry for the new file: `ThreeOneOSFive.xcodeproj/project.pbxproj`
- Strings in English, Vietnamese, Simplified Chinese

## How the key works

A key bundle is a signed JSON file (`.3105key`):

```json
{
  "key": "3105-DEMO-DEMO-DEMO",
  "edition": "demo",
  "expires": "2027-12-31",
  "note": "sample key for Jack",
  "signature": "base64 Ed25519 signature"
}
```

- The app verifies the signature offline with an embedded Ed25519 public key
  (`ActivationKeyVerifier.publicKeyBase64` in `ActivationView.swift`).
- Only the matching private key can create valid bundles. Keep `tools/keygen.swift` private.
- Expired keys are rejected. After unlocking, the bundle is stored in `UserDefaults`.
- Import in the app with the `.3105key` file picker, or paste the JSON text into the field.
- Optional fields `patchID` / `patchName` bind a key to one patch package: import the `.3105pass` file on the activation page and a key for a different patch is rejected.
- The web page `3105-activation.html` can verify a key against a patch file and create keys when you paste your private seed.

## Create a key on your computer

On macOS with Swift:

```bash
cd 3105-src
swiftc tools/keygen.swift -o keygen
./keygen --key 3105-ABCD-EFGH-JKLM --edition pro --expires 2027-12-31 --note "Jack" --out 3105-ABCD.key
```

The tool prints the public key; it must match `ActivationKeyVerifier.publicKeyBase64`
(`KNSVn9onzNn8rKGMrvSPRLjVbe9KfMOYkRxVlXepdZY=`).

To use your own key pair instead, generate one (for example with `openssl genpkey -algorithm ed25519`)
and replace both the seed in `keygen.swift` and the public key in `ActivationView.swift`.

## Build the IPA

This iPhone cannot compile an IPA (no Xcode, no compiler). Build it on a Mac:

1. Open `ThreeOneOSFive.xcodeproj` in Xcode.
2. Select the `3105` target → Signing & Capabilities → set your Team and a unique Bundle Identifier.
3. Set the destination to "Any iOS Device (arm64)".
4. Product → Archive.
5. In the Organizer choose Distribute App:
   - **Development / Ad Hoc** → Export → get a signed `.ipa` for your registered devices.
   - **Release Testing (TestFlight)** → upload.
   - **Enterprise** → if your team type supports it.

Unsigned IPA (for TrollStore or a sideload tool):

```bash
xcodebuild -project ThreeOneOSFive.xcodeproj -scheme 3105 \
  -sdk iphoneos -configuration Release CODE_SIGNING_ALLOWED=NO build

mkdir -p Payload
cp -R build/Release-iphoneos/3105.app Payload/
zip -qr 3105.ipa Payload
```

Install the unsigned IPA with TrollStore, or with a sideload tool (Sideloadly, AltStore, etc.) that signs it.

## Notes

- The Swift changes could not be compiled on this iPhone, so expect to fix small compiler issues on the Mac.
- To lock the app again: Settings → Activation → Deactivate, then restart the app.
