import SwiftUI

@main
struct ToMP3App: App {
    @State private var model = AppModel()

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--headless") {
            let rest = Array(args[(i + 1)...])
            Task.detached {
                let code = await Headless.run(args: rest)
                exit(code)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView().environment(model)
        }
        .defaultSize(width: 620, height: 460)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Ouvrir…") { model.openPanel() }.keyboardShortcut("o")
            }
            CommandMenu("Conversion") {
                Button("Convertir") { model.convert() }.disabled(!model.canConvert)
                Button("Rechercher en ligne…") {
                    if let a = model.albums.first { model.onlineAlbumID = a.id }
                }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(model.phase != .loaded || model.albums.isEmpty)
                Button("Annuler la conversion") { model.cancel() }.keyboardShortcut(".", modifiers: .command).disabled(model.phase != .converting)
            }
        }
        Settings { SettingsView().environment(model) }
    }
}
