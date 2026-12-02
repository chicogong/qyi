#!/usr/bin/env swift
import AppKit

struct InstallError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func run(_ executable: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw InstallError(message: "\(process.executableURL!.lastPathComponent) 退出码为 \(process.terminationStatus)。")
    }
}

func install() throws {
    let files = FileManager.default
    let id = "io.github.chicogong.qyi"
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let build = repo.appendingPathComponent(".build/轻译.app")
    guard Bundle(url: build)?.bundleIdentifier == id else { throw InstallError(message: "请先运行 ./scripts/build.sh。") }
    try run("/usr/bin/codesign", ["--verify", "--strict", build.path])

    let folder = files.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let destination = folder.appendingPathComponent("轻译.app")
    let exists = files.fileExists(atPath: destination.path)
    if exists, Bundle(url: destination)?.bundleIdentifier != id {
        throw InstallError(message: "安装位置已有其他应用，请检查 \(destination.path)。")
    }
    let stage = folder.appendingPathComponent(".qyi-install-\(UUID().uuidString)")
    try files.createDirectory(at: stage, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: stage) }
    let copy = stage.appendingPathComponent("轻译.app")
    try files.copyItem(at: build, to: copy)

    let preferences = UserDefaults(suiteName: id)!
    let key = "localCodeSigningIdentity"
    let override = ProcessInfo.processInfo.environment["QYI_LOCAL_SIGN_IDENTITY"]
    let identity = override ?? preferences.string(forKey: key)
    if let identity, !identity.isEmpty, identity != "-" {
        try run("/usr/bin/codesign", ["--force", "--timestamp=none", "--sign", identity, copy.path])
    }
    try run("/usr/bin/codesign", ["--verify", "--strict", copy.path])

    let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .filter { $0.bundleURL?.standardizedFileURL.path == destination.standardizedFileURL.path }
    for app in running {
        guard app.terminate() else { throw InstallError(message: "请退出正在运行的轻译后重试。") }
    }
    let deadline = Date().addingTimeInterval(6)
    while running.contains(where: { !$0.isTerminated }), Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }
    guard running.allSatisfy(\.isTerminated) else { throw InstallError(message: "轻译仍在运行，请退出后重试。") }

    if exists {
        _ = try files.replaceItemAt(destination, withItemAt: copy, options: .usingNewMetadataOnly)
    } else {
        try files.moveItem(at: copy, to: destination)
    }
    if let override {
        if override.isEmpty || override == "-" { preferences.removeObject(forKey: key) }
        else { preferences.set(override, forKey: key) }
    }
    try run("/usr/bin/open", [destination.path])
    print("已安装 \(destination.path)")
}

do { try install() }
catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
