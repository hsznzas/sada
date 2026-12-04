import AppKit
import SwiftUI

@main
struct Entry {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "snapshot", args.count >= 2 {
            exit(MainActor.assumeIsolated { Snapshot.run(to: args[1]) })
        }
        if args.first == "update" {
            exit(UpdateCLI.run(install: args.dropFirst().first == "install"))
        }
        if args.first == "selftest" {
            exit(MainActor.assumeIsolated { SelfTest.run(input: args.dropFirst().first, output: args.dropFirst(2).first) })
        }
        SadaApp.main()
    }
}

/// Debug aid: runs the live audio path muted for 3 seconds and prints what happened.
/// Usage: Sada selftest ["mic name"] ["output name"]
@MainActor
enum SelfTest {
    static func run(input: String?, output: String?) -> Int32 {
        let audio = AudioController()
        audio.isMuted = true
        if let input, let device = audio.inputs.first(where: { $0.name == input }) { audio.inputUID = device.uid }
        if let output, let device = audio.outputs.first(where: { $0.name == output }) { audio.outputUID = device.uid }
        let mic = audio.inputs.first { $0.uid == audio.inputUID }?.name ?? "?"
        let out = audio.outputs.first { $0.uid == audio.outputUID }?.name ?? "?"
        var peakMic = -90.0, peakOut = -90.0
        Task { await audio.start() }
        let end = Date().addingTimeInterval(3.5)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            peakMic = max(peakMic, audio.micLevel)
            peakOut = max(peakOut, audio.outLevel)
        }
        print("mic: \(mic) | out: \(out)")
        print("running: \(audio.isRunning) | latency: \(audio.latencyMs.map { String(format: "%.1f ms", $0) } ?? "-")")
        print(String(format: "peak mic: %.1f dB | peak out: %.1f dB", peakMic, peakOut))
        if let problem = audio.problem { print("problem: \(problem)") }
        audio.stop()
        return audio.problem == nil && peakMic > -90 ? 0 : 1
    }
}

struct SadaApp: App {
    @StateObject private var audio = AudioController()
    @StateObject private var updater = Updater.shared
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Sada", id: "main") {
            ContentView()
                .environmentObject(audio)
                .environmentObject(updater)
                .frame(minWidth: 880, minHeight: 620)
                .onAppear {
                    delegate.audio = audio
                    updater.beforeInstall = { [weak audio] in audio?.stop() }
                    updater.start()
                }
        }
        .defaultSize(width: 1040, height: 820)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Task { await updater.check() } }
            }
            CommandMenu("Audio") {
                Button(audio.isRunning ? "Stop" : "Start") { audio.toggle() }
                    .keyboardShortcut(.return, modifiers: .command)
                Button(audio.isMuted ? "Unmute" : "Mute") { audio.isMuted.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var audio: AudioController?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        audio?.stop()
    }
}

/// Debug aid: renders the window to a PNG without showing it or touching the mic.
/// Usage: Sada snapshot <out.png>
@MainActor
enum Snapshot {
    static func run(to path: String) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let audio = AudioController()
        let host = NSHostingView(rootView: ContentView().environmentObject(audio).environmentObject(Updater.shared))
        let height = Double(ProcessInfo.processInfo.environment["SADA_SNAPSHOT_HEIGHT"] ?? "") ?? 820
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1040, height: height),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        RunLoop.main.run(until: Date().addingTimeInterval(3))
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 1 }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { return 1 }
        return 0
    }
}

/// Debug aid: `Sada update` checks GitHub; `Sada update install` installs over this copy.
enum UpdateCLI {
    static func run(install: Bool) -> Int32 {
        let done = DispatchSemaphore(value: 0)
        var code: Int32 = 0
        Task.detached {
            do {
                let release = try await UpdateEngine.latestRelease()
                print("this copy: \(UpdateEngine.currentVersion) | latest: \(release.version)")
                if install {
                    let installed = try await UpdateEngine.install(release) { print($0) }
                    print("installed \(installed)")
                }
            } catch {
                print("error: \(error.localizedDescription)")
                code = 1
            }
            done.signal()
        }
        done.wait()
        return code
    }
}
