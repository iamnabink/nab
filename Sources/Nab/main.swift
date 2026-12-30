import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    if let flag = CommandLine.arguments.firstIndex(of: "--snapshot"),
       CommandLine.arguments.count > flag + 1 {
        app.setActivationPolicy(.prohibited)
        Snapshot.write(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
