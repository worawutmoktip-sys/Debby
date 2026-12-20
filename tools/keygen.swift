// keygen.swift — creates signed .3105key bundles for the 3105 app.
//
// Build on a Mac:
//   swiftc tools/keygen.swift -o keygen
//
// Usage:
//   ./keygen --key 3105-ABCD-EFGH-JKLM [--edition pro] [--expires 2027-12-31] [--note "Jack"]
//            [--patch-id <packageID>] [--patch-name "Patch name"] [--out 3105-ABCD.key]
//
// --patch-id binds the key to one patch package (.3105pass). The app reads the
// packageID from the package and rejects the key if it belongs to another patch.
//
// The app only accepts bundles signed by the private key below.
// KEEP THIS FILE OFF PUBLIC REPOSITORIES.

import Foundation
import CryptoKit

// Ed25519 private key seed (32 bytes). Replace with your own key pair.
let privateKeySeedBase64 = "QnA/4kfaWWnteRL4PwWHtuuzmubVEWuHwJXTZt6I/Sg="

struct Args {
    var values: [String: String] = [:]

    init(_ raw: [String]) {
        var index = 1
        while index < raw.count {
            let name = raw[index].replacingOccurrences(of: "--", with: "")
            if index + 1 < raw.count, !raw[index + 1].hasPrefix("--") {
                values[name] = raw[index + 1]
                index += 2
            } else {
                values[name] = "true"
                index += 1
            }
        }
    }

    subscript(_ name: String) -> String? { values[name] }
}

func quoted(_ value: String) -> String {
    var out = "\""
    for scalar in value.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default: out.unicodeScalars.append(scalar)
        }
    }
    return out + "\""
}

/// Must match ActivationKeyVerifier.signedPayload(of:) in the app exactly.
func signedPayload(
    key: String,
    edition: String?,
    expires: String?,
    note: String?,
    patchID: String?,
    patchName: String?
) -> Data {
    var fields: [(String, String)] = [("key", key)]
    if let edition { fields.append(("edition", edition)) }
    if let expires { fields.append(("expires", expires)) }
    if let note { fields.append(("note", note)) }
    if let patchID { fields.append(("patchID", patchID)) }
    if let patchName { fields.append(("patchName", patchName)) }
    fields.sort { $0.0 < $1.0 }

    var json = "{"
    for (index, field) in fields.enumerated() {
        if index > 0 { json += "," }
        json += "\"\(field.0)\":\(quoted(field.1))"
    }
    json += "}"
    return Data(json.utf8)
}

let args = Args(CommandLine.arguments)
guard let key = args["key"], !key.isEmpty else {
    FileHandle.standardError.write(Data("usage: keygen --key 3105-XXXX-XXXX-XXXX [--edition] [--expires yyyy-MM-dd] [--note] [--out file.3105key]\n".utf8))
    exit(1)
}
guard let seed = Data(base64Encoded: privateKeySeedBase64), seed.count == 32 else {
    FileHandle.standardError.write(Data("invalid private key seed\n".utf8))
    exit(1)
}

let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
let publicKeyBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
print("public key (must match ActivationKeyVerifier.publicKeyBase64): \(publicKeyBase64)")

let edition = args["edition"]
let expires = args["expires"]
let note = args["note"]
let patchID = args["patch-id"]
let patchName = args["patch-name"]

let payload = signedPayload(
    key: key,
    edition: edition,
    expires: expires,
    note: note,
    patchID: patchID,
    patchName: patchName
)
let signature = try privateKey.signature(for: payload)

var fields: [(String, String)] = [("key", quoted(key))]
if let edition { fields.append(("edition", quoted(edition))) }
if let expires { fields.append(("expires", quoted(expires))) }
if let note { fields.append(("note", quoted(note))) }
if let patchID { fields.append(("patchID", quoted(patchID))) }
if let patchName { fields.append(("patchName", quoted(patchName))) }
fields.append(("signature", quoted(signature.base64EncodedString())))
fields.sort { $0.0 < $1.0 }

var json = "{"
for (index, field) in fields.enumerated() {
    if index > 0 { json += "," }
    json += "\"\(field.0)\":\(field.1)"
}
json += "}"

let outputPath = args["out"] ?? "\(key).3105key"
try Data(json.utf8).write(to: URL(fileURLWithPath: outputPath))
print("wrote \(outputPath)")
