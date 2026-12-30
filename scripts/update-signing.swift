// Run with Swift on macOS. Keep the private key out of arguments, logs and build products.
import CryptoKit
import Darwin
import Foundation

typealias Signing = Curve25519.Signing

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func privateKey() -> Signing.PrivateKey {
    guard let value = ProcessInfo.processInfo.environment["TORLI_UPDATE_PRIVATE_KEY"],
          let raw = Data(base64Encoded: value), raw.count == 32,
          let key = try? Signing.PrivateKey(rawRepresentation: raw) else {
        fail("Missing or invalid TORLI_UPDATE_PRIVATE_KEY. Expected a Base64 Ed25519 seed.")
    }
    return key
}

func generate(_ path: String) {
    let fd = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard fd >= 0 else { fail("Cannot create key file. Use a new path in a private directory outside the repository.") }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
        try handle.write(contentsOf: Signing.PrivateKey().rawRepresentation.base64EncodedData())
        try handle.close()
    } catch {
        fail("Failed to write the new key file.")
    }
}

func processArchive(_ name: String, sign: Bool) throws {
    guard name.range(of: #"\A[A-Za-z0-9]+-[0-9]+\.[0-9]+\.[0-9]+-macos-arm64\.zip\z"#,
                     options: .regularExpression) != nil else { fail("Expected a release ZIP basename.") }
    guard let pin = ProcessInfo.processInfo.environment["TORLI_UPDATE_PUBLIC_KEY"],
          let raw = Data(base64Encoded: pin), let key = try? Signing.PublicKey(rawRepresentation: raw) else {
        fail("Missing or invalid TORLI_UPDATE_PUBLIC_KEY.")
    }
    let archive = URL(fileURLWithPath: name)
    let signature = archive.appendingPathExtension("sig")
    let bytes = try Data(contentsOf: archive, options: .mappedIfSafe)
    guard !bytes.isEmpty, bytes.count <= 128 * 1024 * 1024 else { fail("Invalid release ZIP size.") }
    let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    // UpdateSigner verifies exactly one lowercase SHA256SUMS line, including LF.
    let message = Data("\(digest)  \(name)\n".utf8)
    if sign {
        let signer = privateKey()
        guard signer.publicKey.rawRepresentation == raw else { fail("The signing key does not match the build.") }
        try message.write(to: URL(fileURLWithPath: "SHA256SUMS"), options: .atomic)
        try signer.signature(for: message).write(to: signature, options: .atomic)
    }
    let signed = try Data(contentsOf: signature)
    guard signed.count == 64, key.isValidSignature(signed, for: message) else {
        fail("Release signature mismatch. Check the archive and restore the signing key used for this edition.")
    }
}

let args = Array(CommandLine.arguments.dropFirst())
switch (args.first, args.count) {
case ("generate", 2): generate(args[1])
case ("public-key", 1): print(privateKey().publicKey.rawRepresentation.base64EncodedString())
case ("sign", 2), ("verify", 2):
    do { try processArchive(args[1], sign: args[0] == "sign") }
    catch { fail("Cannot read or write update signing files for \(args[1]).") }
default: fail("Usage: swift scripts/update-signing.swift generate KEY_PATH | public-key | sign ZIP | verify ZIP")
}
