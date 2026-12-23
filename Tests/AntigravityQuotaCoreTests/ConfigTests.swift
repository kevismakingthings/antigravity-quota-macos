import Foundation
import Testing
@testable import AntigravityQuotaCore

@Suite struct ConfigTests {
    func object(_ url: URL) throws -> JSONValue { json(try String(contentsOf: url, encoding: .utf8)) }

    @Test func overageSettingPreservesOtherKeys() throws {
        try withTempDir { dir in
            let f = dir.appendingPathComponent("settings.json")
            try write(#"{"showThinking":true}"#, to: f)
            try CLISettings.setOverages(true, at: f)
            #expect(try object(f)["useG1Credits"]?.bool == true)
            #expect(try object(f)["showThinking"]?.bool == true)
            try CLISettings.setOverages(false, at: f)
            #expect(CLISettings.read(from: f, environment: [:]).overagesEnabled == false)
        }
    }

    @Test func malformedConfigIsNeverOverwritten() throws {
        try withTempDir { dir in
            let f = dir.appendingPathComponent("settings.json")
            try write("{ // hand edited", to: f)
            #expect(throws: ConfigError.self) { try CLISettings.setOverages(true, at: f) }
            #expect(throws: ConfigError.self) { try HookConfig.install(command: "/x", at: f) }
            #expect(try String(contentsOf: f, encoding: .utf8) == "{ // hand edited")
        }
    }

    @Test func hookInstallAndRemoveLeaveOtherHooksAlone() throws {
        try withTempDir { dir in
            let f = dir.appendingPathComponent("hooks.json")
            try write(#"{"mine":{"Stop":[]}}"#, to: f)
            #expect(!HookConfig.isInstalled(at: f))
            try HookConfig.install(command: "/bin/helper hook", at: f)
            #expect(HookConfig.isInstalled(at: f))
            let entry = try #require(try object(f)["antigravity-quota-monitor"])
            #expect(entry["Stop"]?.array?.first?["command"]?.string == "/bin/helper hook")
            #expect(entry["PreToolUse"]?.array?.first?["matcher"]?.string == "*")
            #expect(entry["PreToolUse"]?.array?.first?["hooks"]?.array?.first?["timeout"]?.number == 5)
            try HookConfig.uninstall(at: f)
            #expect(!HookConfig.isInstalled(at: f))
            #expect(try object(f)["mine"] != nil)
        }
    }

    @Test func statuslineInstallRefusesToReplaceSomeoneElses() throws {
        try withTempDir { dir in
            let f = dir.appendingPathComponent("settings.json")
            try write(#"{"statusLine":{"command":"my-line"}}"#, to: f)
            #expect(throws: ConfigError.self) { try StatuslineConfig.install(command: "/bin/helper statusline", at: f) }
            #expect(try object(f)["statusLine"]?["command"]?.string == "my-line")
        }
    }
}

@Suite struct AgyLocatorTests {
    @Test func findsBinaryInstalledByTheDesktopApp() throws {
        try withTempDir { home in
            #expect(AgyLocator.find(home: home, environment: [:], systemPaths: []) == nil)
            let bin = home.appendingPathComponent(".gemini/bin/agy")
            try write("#!/bin/sh\n", to: bin)
            #expect(AgyLocator.find(home: home, environment: [:], systemPaths: []) == nil, "not executable yet")
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
            #expect(AgyLocator.find(home: home, environment: [:], systemPaths: [])?.path == bin.path)
        }
    }

    @Test func explicitOverrideWins() throws {
        try withTempDir { home in
            for name in [".gemini/bin/agy", "custom/agy"] {
                let bin = home.appendingPathComponent(name)
                try write("#!/bin/sh\n", to: bin)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
            }
            let custom = home.appendingPathComponent("custom/agy").path
            #expect(AgyLocator.find(home: home, environment: ["AGY_BIN": custom], systemPaths: [])?.path == custom)
        }
    }
}
