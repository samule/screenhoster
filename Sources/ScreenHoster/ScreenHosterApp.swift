import AppKit

@main
enum ScreenHosterMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // solo ícono en la barra de menú, sin Dock
        app.run()
        _ = delegate // mantiene vivo el delegate (NSApplication lo guarda como weak)
    }
}
