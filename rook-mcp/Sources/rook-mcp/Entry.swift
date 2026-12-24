import Foundation
#if DEBUG
import AppKit
#endif

@main
struct Entry {
    static func main() {
        // Skip the stdio loop when running under XCTest: Xcode's test target
        // sets TEST_HOST to rook-mcp.app, so this binary runs first as the
        // test host. Without this guard, readLine() blocks forever and tests
        // never start. Xcode connects once an app has finished launching.
        #if DEBUG
        if NSClassFromString("XCTestCase") != nil {
            NSApplication.shared.setActivationPolicy(.prohibited)
            NSApplication.shared.run()
            return
        }
        #endif
        if ["--town-hold", "--town-event"].contains(CommandLine.arguments.dropFirst().first) {
            TownHook.run()
            return
        }
        if CommandLine.arguments.dropFirst().first == "--save-suggestion" {
            SaveSuggestionHook.run()
            return
        }
        Server.log("starting v\(Server.version)")
        Lifecycle.watchParentForExit()
        Server.runStdioLoop()
        Server.log("stdin closed; exiting")
        exit(0)
    }
}
