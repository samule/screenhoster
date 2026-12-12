import CoreGraphics
import Foundation

enum Screenshot {
    /// Carpeta local donde quedan las capturas hasta que se suben.
    static var pendingDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ScreenHoster/pending", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func fileName(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'a las' HH.mm.ss"
        return "Captura \(formatter.string(from: date)).png"
    }

    /// macOS necesita el permiso de "Grabación de pantalla" para capturar
    /// otras ventanas. Devuelve false (y abre el pedido) si todavía no está.
    static func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess()
        return false
    }

    /// Captura interactiva, como ⌘⇧4: arrastrá para elegir una zona o
    /// apretá espacio para elegir una ventana. Esc cancela (devuelve nil).
    static func captureInteractive() async throws -> URL? {
        let url = pendingDirectory.appendingPathComponent(fileName())
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", url.path]   // -x: sin sonido de cámara

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in cont.resume() }
            do { try process.run() } catch { cont.resume(throwing: error) }
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
