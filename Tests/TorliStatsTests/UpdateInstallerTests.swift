import CryptoKit
import Foundation
import SwiftUI
import XCTest
@testable import TorliStats

final class UpdateInstallerTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testPinnedUpdatesRequireAValidAndContinuousKey() throws {
        XCTAssertNil(try UpdateSigner.pinned(in: [:]))
        for malformed in ["", "not base64", "AA==", 42] as [Any] {
            XCTAssertThrowsError(try UpdateSigner.pinned(in: ["TorliUpdatePublicKey": malformed]))
        }
        let pin = ["TorliUpdatePublicKey": Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()]
        let signer = try XCTUnwrap(UpdateSigner.pinned(in: pin))
        try signer.requireSameKey(in: pin)
        XCTAssertThrowsError(try signer.requireSameKey(in: [:]))
        let different = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        XCTAssertThrowsError(try signer.requireSameKey(in: ["TorliUpdatePublicKey": different]))
    }

    func testReleaseScriptProducesInstallerCompatibleSignature() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pin = key.publicKey.rawRepresentation.base64EncodedString()
        let signer = try XCTUnwrap(UpdateSigner.pinned(in: ["TorliUpdatePublicKey": pin]))
        let script = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/update-signing.swift")
        let name = "TorliStats-2.1.1-macos-arm64.zip"
        let archive = Data("release test".utf8)
        try archive.write(to: directory.appendingPathComponent(name))
        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        process.arguments = [script.path, "sign", name]
        var environment = ProcessInfo.processInfo.environment
        environment["TORLI_UPDATE_PRIVATE_KEY"] = key.rawRepresentation.base64EncodedString()
        environment["TORLI_UPDATE_PUBLIC_KEY"] = pin
        process.environment = environment
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let sums = try Data(contentsOf: directory.appendingPathComponent("SHA256SUMS"))
        let signature = try Data(contentsOf: directory.appendingPathComponent(name + ".sig"))
        let digest = try verifyChecksum(sums: sums, archive: archive, name: name)
        try signer.verify(signature: signature, digest: digest, name: name)
    }

    func testSignatureBindsChecksumAndReleaseName() throws {
        let key = Curve25519.Signing.PrivateKey()
        let signer = try XCTUnwrap(UpdateSigner.pinned(in: [
            "TorliUpdatePublicKey": key.publicKey.rawRepresentation.base64EncodedString()
        ]))
        let name = "TorliStats-2.1.1-macos-arm64.zip"
        let archive = Data("test archive".utf8)
        let hash = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        let message = Data("\(hash)  \(name)\n".utf8)
        let signature = try key.signature(for: message)
        let digest = try verifyChecksum(sums: message, archive: archive, name: name)
        try signer.verify(signature: signature, digest: digest, name: name)
        XCTAssertThrowsError(try signer.verify(signature: Data(), digest: digest, name: name))
        XCTAssertThrowsError(try signer.verify(signature: signature, digest: digest, name: "Other-2.1.1-macos-arm64.zip"))
        XCTAssertThrowsError(try signer.verify(signature: signature, digest: digest, name: "TorliStats-2.1.2-macos-arm64.zip"))
        let other = try Curve25519.Signing.PrivateKey().signature(for: message)
        XCTAssertThrowsError(try signer.verify(signature: other, digest: digest, name: name))
        XCTAssertThrowsError(try signer.verify(signature: signature, digest: String(repeating: "0", count: 64), name: name))
    }

    func testCommandTimeoutTerminatesItsChildProcessGroup() throws {
        let marker = directory.appendingPathComponent("late-write")
        XCTAssertThrowsError(try executeUpdateCommand(
            "/bin/bash",
            ["-c", "(/bin/sleep 2; /usr/bin/touch \"$1\") & wait", "test-child", marker.path],
            timeout: 0.2
        ))
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testCommandOutputIsCaptured() throws {
        let output = try executeUpdateCommand("/usr/bin/printf", ["hello"], timeout: 5, capture: true)
        XCTAssertEqual(String(data: output, encoding: .utf8), "hello")
    }

    func testReleaseMustBeAnExactTrustedSemanticVersionTag() throws {
        func release(_ version: String, _ url: String) -> AppUpdateRelease {
            AppUpdateRelease(version: version, downloadURL: URL(string: url)!, publishedAt: nil)
        }
        let root = "https://github.com/JamesLi-dev/torli-stats/releases/tag/"
        XCTAssertEqual(try validatedVersion(release("1.2.3", root + "v1.2.3")), "1.2.3")
        XCTAssertThrowsError(try validatedVersion(release("1.2", root + "v1.2")))
        XCTAssertThrowsError(try validatedVersion(release("01.2.3", root + "v01.2.3")))
        XCTAssertThrowsError(try validatedVersion(release("1.2.3", root + "v1.2.4")))
        XCTAssertThrowsError(try validatedVersion(release("1.2.3", "https://github.com.evil.example/JamesLi-dev/torli-stats/releases/tag/v1.2.3")))
        XCTAssertThrowsError(try validatedVersion(release("1.2.3", "http://github.com/JamesLi-dev/torli-stats/releases/tag/v1.2.3")))
        XCTAssertThrowsError(try validatedVersion(release("1.2.3", root + "v1.2.3?other=1")))
    }

    func testChecksumRequiresOneMatchingArchiveAndCorrectDigest() throws {
        let archive = Data("archive".utf8)
        let digest = SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined()
        let line = "\(digest)  TorliStats-1.2.3-macos-arm64.zip\n"
        XCTAssertNoThrow(try verifyChecksum(sums: Data(line.utf8), archive: archive, name: "TorliStats-1.2.3-macos-arm64.zip"))
        XCTAssertThrowsError(try verifyChecksum(sums: Data((line + line).utf8), archive: archive, name: "TorliStats-1.2.3-macos-arm64.zip"))
        XCTAssertThrowsError(try verifyChecksum(sums: Data(line.utf8), archive: Data("different".utf8), name: "TorliStats-1.2.3-macos-arm64.zip"))
        XCTAssertThrowsError(try verifyChecksum(sums: Data(line.utf8), archive: archive, name: "another.zip"))
    }

    func testReleaseArchiveOmitsMacMetadataAndKeepsAppRoot() throws {
        for root in ["TorliStats.app", "ExampleEdition.app"] {
            let app = directory.appendingPathComponent(root)
            let contents = app.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let file = contents.appendingPathComponent("Info.plist")
            try Data("fixture".utf8).write(to: file)
            // Force ditto to encounter metadata even on a clean CI runner.
            _ = try executeUpdateCommand("/usr/bin/xattr", ["-w", "test.torli.metadata", "value", file.path], timeout: 10)
            let archive = directory.appendingPathComponent(root + ".zip")
            _ = try executeUpdateCommand("/usr/bin/ditto", [
                "-c", "-k", "--norsrc", "--keepParent", app.path, archive.path
            ], timeout: 10)
            let data = try Data(contentsOf: archive)
            try validateArchive(data, expectedRoot: root)
            let listing = try executeUpdateCommand("/usr/bin/zipinfo", ["-1", archive.path], timeout: 10, capture: true)
            let names = String(decoding: listing, as: UTF8.self).split(separator: "\n")
            XCTAssertTrue(names.contains(Substring(root + "/Contents/Info.plist")))
            XCTAssertTrue(names.allSatisfy { $0.hasPrefix(root + "/") })
        }
    }

    func testZipRejectsTraversalLinksDuplicatesAndOversize() throws {
        XCTAssertNoThrow(try validateArchive(zip([Entry("TorliStats.app/Contents/Info.plist")])))
        XCTAssertThrowsError(try validateArchive(zip([Entry("TorliStats.app/../../escape")])))
        XCTAssertThrowsError(try validateArchive(zip([Entry("TorliStats.app/link", mode: 0o120777)])))
        XCTAssertThrowsError(try validateArchive(zip([Entry("TorliStats.app/a"), Entry("TorliStats.app/A")])))
        XCTAssertThrowsError(try validateArchive(zip([Entry("TorliStats.app/big", expanded: 300 * 1024 * 1024)])))
        XCTAssertThrowsError(try validateArchive(zip([Entry("/TorliStats.app/evil")])))
        XCTAssertThrowsError(try validateArchive(zip([Entry("TorliStats.app/Contents\\evil")])))
    }

    func testPrivateEditionRejectsCommunityBundlesAndArchivesInBothDirections() throws {
        let privateChannel = PrivateUpdateChannel(origin: URL(string: "https://updates.example.test")!,
                                                 product: "TorliStatsPro", credential: { "tester" },
                                                 credentialSettings: { AnyView(EmptyView()) })
        let proArchive = zip([Entry("TorliStatsPro.app/Contents/Info.plist")])
        let communityArchive = zip([Entry("TorliStats.app/Contents/Info.plist")])
        XCTAssertNoThrow(try validateArchive(proArchive, expectedRoot: "TorliStatsPro.app"))
        XCTAssertThrowsError(try validateArchive(proArchive))
        XCTAssertThrowsError(try validateArchive(communityArchive, expectedRoot: "TorliStatsPro.app"))
        let contents = directory.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: false)
        for executable in ["TorliStats", "TorliStatsPro"] {
            let info = ["CFBundleIdentifier": "local.torli.stats", "CFBundleExecutable": executable,
                        "CFBundleShortVersionString": "2.0.0"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            XCTAssertEqual(try? bundleVersion(at: directory, channel: nil), executable == "TorliStats" ? "2.0.0" : nil)
            XCTAssertEqual(try? bundleVersion(at: directory, channel: privateChannel), executable == "TorliStatsPro" ? "2.0.0" : nil)
        }
    }

    func testPrivateChannelChecksOriginAndReleaseVersionBeforeUsingCredentials() throws {
        let channel = PrivateUpdateChannel(origin: URL(string: "https://updates.example.test")!,
                                           product: "TorliStatsPro", credential: { "tester" },
                                           credentialSettings: { AnyView(EmptyView()) })
        var request = URLRequest(url: channel.latest)
        try channel.authorize(&request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tester")
        for address in ["https://other.example.test/v1/pro/latest", "https://updates.example.test:8080/v1/pro/latest",
                        "http://updates.example.test/v1/pro/latest", "https://updates.example.test/private"] {
            var other = URLRequest(url: URL(string: address)!)
            XCTAssertThrowsError(try channel.authorize(&other))
            XCTAssertNil(other.value(forHTTPHeaderField: "Authorization"))
        }
        for version in ["1.2.3", "01.0.1", "2.0", "../release"] {
            let response = HTTPURLResponse(url: channel.latest, statusCode: 200, httpVersion: nil,
                                           headerFields: ["X-Torli-Version": version])!
            XCTAssertEqual(channel.release(from: response)?.version, version == "1.2.3" ? version : nil)
        }
    }

    func testZipRejectsMismatchedLocalNameAndTruncation() throws {
        var data = zip([Entry("TorliStats.app/file")])
        data[30] = 0x58
        XCTAssertThrowsError(try validateArchive(data))
        XCTAssertThrowsError(try validateArchive(Data(data.dropLast())))
    }

    func testSwapSucceedsAndRollbackRestoresOriginal() throws {
        let target = directory.appendingPathComponent("installed.app")
        let replacement = directory.appendingPathComponent("staged.app")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: false)
        try Data("old".utf8).write(to: target.appendingPathComponent("version"))
        try Data("new".utf8).write(to: replacement.appendingPathComponent("version"))
        let failure = NSError(domain: "LaunchTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "Launch was blocked"])
        XCTAssertThrowsError(try swapAndLaunch(target: target, replacement: replacement) { throw failure }) {
            XCTAssertTrue($0.localizedDescription.contains("Launch was blocked"))
        }
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("version"), encoding: .utf8), "old")
        XCTAssertEqual(try String(contentsOf: replacement.appendingPathComponent("version"), encoding: .utf8), "new")
        try swapAndLaunch(target: target, replacement: replacement) {}
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("version"), encoding: .utf8), "new")
        XCTAssertEqual(try String(contentsOf: replacement.appendingPathComponent("version"), encoding: .utf8), "old")
    }

    func testSuccessiveTranslocationsResolveOnlyToSupportedInstallations() throws {
        let pro = PrivateUpdateChannel(origin: URL(string: "https://updates.example.test")!,
                                       product: "TorliStatsPro", credential: { "test" },
                                       credentialSettings: { AnyView(EmptyView()) })
        for (name, channel) in [("TorliStats", nil), ("TorliStatsPro", pro), ("TorliStats", pro)] {
            let source = "/Applications/" + name + ".app"
            for _ in 0..<2 {
                let mount = "/private/var/folders/test/T/AppTranslocation/" + UUID().uuidString
                let running = URL(fileURLWithPath: mount + "/d/" + name + ".app")
                let view = UpdateTranslocation(type: "nullfs", readOnly: true, mount: mount, source: source)
                XCTAssertEqual(view.installation(for: running, channel: channel)?.path, source)
                if name == "TorliStatsPro" {
                    XCTAssertNil(view.installation(for: running, channel: nil))
                }
                XCTAssertNil(view.installation(for: running.appendingPathComponent("Other.app"), channel: channel))
            }
        }
    }

    func testTranslocationRejectsSpoofedPathsAndUnsupportedSources() throws {
        let mount = "/private/var/folders/test/T/AppTranslocation/" + UUID().uuidString
        let source = "/Applications/TorliStats.app"
        func reject(_ type: String, _ readOnly: Bool, _ root: String, _ target: String) {
            let view = UpdateTranslocation(type: type, readOnly: readOnly, mount: root, source: target)
            let running = URL(fileURLWithPath: root + "/d/" + URL(fileURLWithPath: target).lastPathComponent)
            XCTAssertNil(view.installation(for: running))
        }
        reject("apfs", true, mount, source)
        reject("nullfs", false, mount, source)
        reject("nullfs", true, mount + "-fake", source)
        reject("nullfs", true, "/tmp/" + UUID().uuidString, source)
        reject("nullfs", true, mount, "/Users/test/Downloads/TorliStats.app")
        reject("nullfs", true, mount, "/Applications/TorliStats 2.app")
        reject("nullfs", true, mount, "/Applications/sub/../TorliStats.app")
        let fake = directory.appendingPathComponent("AppTranslocation/").appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("d/TorliStats.app")
        try FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        XCTAssertNil(UpdateTranslocation.read(at: fake)?.installation(for: fake))
    }

    func testLaunchIdentityMatchesRelocatedBundlesButRejectsDifferentApps() throws {
        let pro = PrivateUpdateChannel(origin: URL(string: "https://updates.example.test")!,
                                       product: "TorliStatsPro", credential: { "test" },
                                       credentialSettings: { AnyView(EmptyView()) })
        for channel in [nil, pro] as [PrivateUpdateChannel?] {
            let product = channel?.product ?? "TorliStats"
            let installed = directory.appendingPathComponent("installed-\(product).app")
            let relocated = directory.appendingPathComponent("translocated-\(product).app")
            func fixture(_ url: URL, version: String, binary: String) throws {
                let contents = url.appendingPathComponent("Contents")
                try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
                let info = ["CFBundleIdentifier": "local.torli.stats", "CFBundleExecutable": product, "CFBundleShortVersionString": version]
                try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
                try Data(binary.utf8).write(to: contents.appendingPathComponent("MacOS/\(product)"))
            }
            try fixture(installed, version: "1.14.7", binary: "new")
            try fixture(relocated, version: "1.14.7", binary: "new")
            let identity = try UpdateLaunchIdentity(target: installed, channel: channel)
            let executable = relocated.appendingPathComponent("Contents/MacOS/\(product)")
            XCTAssertTrue(identity.matches(bundle: relocated, processExecutable: executable))
            // Matching bytes are enough for launch confirmation, never for replacing another copy.
            if channel == nil {
                XCTAssertThrowsError(try verifyTranslocatedInstallation(installed, running: relocated))
            }
            XCTAssertFalse(identity.matches(bundle: relocated, processExecutable: installed.appendingPathComponent("Contents/MacOS/\(product)")))
            try fixture(relocated, version: "1.14.6", binary: "new")
            XCTAssertFalse(identity.matches(bundle: relocated, processExecutable: executable))
            try fixture(relocated, version: "1.14.7", binary: "different")
            XCTAssertFalse(identity.matches(bundle: relocated, processExecutable: executable))
        }
    }

    func testHomebrewRecoveryRestoresOldAppWithoutTouchingPro() throws {
        let target = directory.appendingPathComponent("installed.app")
        let backup = directory.appendingPathComponent("backup.app")
        func makeApp(_ url: URL, version: String, executable: String = "TorliStats") throws {
            let contents = url.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: [String: Any] = ["CFBundleIdentifier": "local.torli.stats", "CFBundleExecutable": executable, "CFBundleShortVersionString": version]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))
        }
        func version(_ url: URL) throws -> String {
            let data = try Data(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
            let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            return try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
        }
        try makeApp(backup, version: "1.0.0")
        try makeApp(target, version: "2.0.0")
        XCTAssertTrue(try recoverHomebrewApp(target: target, backup: backup, newVersion: "2.0.0", oldVersion: "1.0.0"))
        XCTAssertEqual(try version(target), "1.0.0")
        XCTAssertEqual(try version(backup), "1.0.0")
        try FileManager.default.removeItem(at: target)
        XCTAssertTrue(try recoverHomebrewApp(target: target, backup: backup, newVersion: "2.0.0", oldVersion: "1.0.0"))
        XCTAssertEqual(try version(target), "1.0.0")
        try FileManager.default.removeItem(at: target)
        try makeApp(target, version: "2.0.0", executable: "TorliStatsPro")
        XCTAssertThrowsError(try recoverHomebrewApp(target: target, backup: backup, newVersion: "2.0.0", oldVersion: "1.0.0"))
        XCTAssertEqual(try version(target), "2.0.0")
        XCTAssertEqual(try version(backup), "1.0.0")
    }

    func testHomebrewRecoveryAllowsSymlinkedParentButNotSymlinkedApp() throws {
        let realParent = directory.appendingPathComponent("real", isDirectory: true)
        let aliasParent = directory.appendingPathComponent("alias", isDirectory: true)
        let backup = directory.appendingPathComponent("backup.app")
        try FileManager.default.createDirectory(at: realParent, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: aliasParent, withDestinationURL: realParent)
        func makeApp(_ url: URL, version: String) throws {
            let contents = url.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info: [String: Any] = ["CFBundleIdentifier": "local.torli.stats", "CFBundleExecutable": "TorliStats", "CFBundleShortVersionString": version]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
        }
        let realTarget = realParent.appendingPathComponent("installed.app")
        let targetThroughAlias = aliasParent.appendingPathComponent("installed.app")
        try makeApp(backup, version: "1.0.0")
        try makeApp(realTarget, version: "2.0.0")
        XCTAssertTrue(try recoverHomebrewApp(target: targetThroughAlias, backup: backup, newVersion: "2.0.0", oldVersion: "1.0.0"))
        let restored = try Data(contentsOf: realTarget.appendingPathComponent("Contents/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: restored, format: nil) as? [String: Any])
        XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "1.0.0")
        try FileManager.default.removeItem(at: realTarget)
        try FileManager.default.createSymbolicLink(at: realTarget, withDestinationURL: backup)
        XCTAssertFalse(try recoverHomebrewApp(target: targetThroughAlias, backup: backup, newVersion: "2.0.0", oldVersion: "1.0.0"))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: realTarget.path), backup.path)
    }

    private struct Entry {
        let name: String
        let mode: UInt32
        let expanded: UInt32
        init(_ name: String, mode: UInt32 = 0o100644, expanded: UInt32 = 0) {
            self.name = name
            self.mode = mode
            self.expanded = expanded
        }
    }

    // Minimal stored ZIP records let each adversarial header be exercised
    // without invoking an archive tool or writing outside the test directory.
    private func zip(_ entries: [Entry]) -> Data {
        var result = Data()
        var central = Data()
        func word(_ value: UInt16, into data: inout Data) {
            data.append(UInt8(truncatingIfNeeded: value))
            data.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        func dword(_ value: UInt32, into data: inout Data) {
            word(UInt16(truncatingIfNeeded: value), into: &data)
            word(UInt16(truncatingIfNeeded: value >> 16), into: &data)
        }
        for entry in entries {
            let name = Data(entry.name.utf8)
            let offset = UInt32(result.count)
            dword(0x04034b50, into: &result)
            word(20, into: &result); word(0, into: &result); word(0, into: &result)
            word(0, into: &result); word(0, into: &result); dword(0, into: &result)
            dword(0, into: &result); dword(entry.expanded, into: &result)
            word(UInt16(name.count), into: &result); word(0, into: &result); result.append(name)
            dword(0x02014b50, into: &central)
            word(0x0314, into: &central); word(20, into: &central)
            word(0, into: &central); word(0, into: &central); word(0, into: &central); word(0, into: &central)
            dword(0, into: &central); dword(0, into: &central); dword(entry.expanded, into: &central)
            word(UInt16(name.count), into: &central); word(0, into: &central); word(0, into: &central)
            word(0, into: &central); word(0, into: &central); dword(entry.mode << 16, into: &central)
            dword(offset, into: &central); central.append(name)
        }
        let start = UInt32(result.count)
        result.append(central)
        dword(0x06054b50, into: &result)
        word(0, into: &result); word(0, into: &result)
        word(UInt16(entries.count), into: &result); word(UInt16(entries.count), into: &result)
        dword(UInt32(central.count), into: &result); dword(start, into: &result); word(0, into: &result)
        return result
    }
}
