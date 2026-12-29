import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) { SelfTest.runGameIfRequested(TriviaApp.game) }
}

struct TriviaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    static let game = SelfTest.makeGame() ?? Game(
        decksFolder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Trivia Night/Decks"))

    var body: some Scene {
        Window("Trivia Night", id: "main") { RootView(game: Self.game) }
            .defaultSize(width: 1000, height: 720)
    }
}

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--test-parser") { SelfTest.parser() }
        TriviaApp.main()
    }
}
