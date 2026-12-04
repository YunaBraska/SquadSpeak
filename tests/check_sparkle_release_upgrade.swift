import AppKit
import ApplicationServices

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
}

func buttons(_ element: AXUIElement, depth: Int = 0) -> [(AXUIElement, String)] {
    guard depth < 16 else { return [] }
    let pressable = ["AXButton", "AXRadioButton", "AXTab"].contains(attribute(element, kAXRoleAttribute) as? String ?? "")
    let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute].compactMap {
        attribute(element, $0) as? String
    }.first { !$0.isEmpty }
    let own = pressable ? label.map { [(element, $0)] } ?? [] : []
    let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    return own + children.flatMap { buttons($0, depth: depth + 1) }
}

func wait<T>(_ seconds: TimeInterval, _ find: () -> T?) -> T? {
    let deadline = ProcessInfo.processInfo.systemUptime + seconds
    repeat {
        if let result = find() { return result }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
    } while ProcessInfo.processInfo.systemUptime < deadline
    return nil
}

func press(_ application: AXUIElement, _ labels: Set<String>) {
    let windows = { attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? [] }
    guard let button = wait(15, { windows().flatMap { buttons($0) }.first { labels.contains($0.1) } }) else {
        fail("Missing button \(labels.sorted()). Present: \(windows().flatMap { buttons($0) }.map(\.1))")
    }
    let result = AXUIElementPerformAction(button.0, kAXPressAction as CFString)
    guard result == .success else { fail("Couldn't press \(button.1): \(result.rawValue)") }
    print("Pressed \(button.1)")
}

guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true",
      ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
      CommandLine.arguments.count == 4 else { fail("This check requires a disposable GitHub runner") }
guard AXIsProcessTrusted() else { fail("The runner doesn't grant Accessibility to the test process") }
let path = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL.resolvingSymlinksInPath()
let identifier = CommandLine.arguments[2]
let version = CommandLine.arguments[3]
let openApp = Process()
openApp.executableURL = URL(fileURLWithPath: "/usr/bin/open")
openApp.arguments = ["-n", path.path]
try openApp.run()
openApp.waitUntilExit()
guard openApp.terminationStatus == 0 else { fail("LaunchServices couldn't open the signed app") }

func running() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
        $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path == path.path
    }
}

guard let original = wait(15, running) else { fail("The signed baseline didn't start") }
let application = AXUIElementCreateApplication(original.processIdentifier)
// A clean preference domain schedules the first check at startup. The old
// release does not need a product-specific settings or menu automation path.
press(application, ["Install Update", "Installieren"])

let replaced = wait(75) { () -> Bool? in
    let info = path.appendingPathComponent("Contents/Info.plist")
    guard let bytes = try? Data(contentsOf: info),
          let metadata = (try? PropertyListSerialization.propertyList(from: bytes, format: nil)) as? [String: Any],
          metadata["CFBundleVersion"] as? String == version else { return nil }
    return true
}
guard replaced == true else { fail("Sparkle didn't replace the installed bundle") }
if let relaunched = wait(10, running) {
    _ = relaunched.terminate()
    guard wait(10, { running() == nil ? true : nil }) == true else { fail("Updated app didn't quit") }
}
print("Sparkle installed \(version) using the signed app's own updater")
