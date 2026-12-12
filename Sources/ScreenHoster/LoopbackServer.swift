import Foundation
import Network

/// Servidor HTTP mínimo en 127.0.0.1 que recibe la redirección de Google
/// después de que el usuario autoriza la app en el navegador.
final class LoopbackServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "screenhoster.loopback")
    private var continuation: CheckedContinuation<URLComponents, Error>?
    private var result: Result<URLComponents, Error>?

    init() throws {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        listener = try NWListener(using: params, on: .any)
    }

    /// Arranca el servidor y devuelve el puerto asignado.
    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            var resumed = false
            listener.stateUpdateHandler = { [weak self] state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    cont.resume(returning: self?.listener.port?.rawValue ?? 0)
                case .failed(let error):
                    resumed = true
                    cont.resume(throwing: error)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            listener.start(queue: queue)
        }
    }

    /// Espera la redirección (con code o error). Falla a los 5 minutos.
    func waitForCallback() async throws -> URLComponents {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                if let result = self.result {
                    cont.resume(with: result)
                } else {
                    self.continuation = cont
                    self.queue.asyncAfter(deadline: .now() + 300) {
                        self.finish(.failure(AuthError.timedOut))
                    }
                }
            }
        }
    }

    func stop() {
        listener.cancel()
    }

    private func finish(_ result: Result<URLComponents, Error>) {
        guard self.result == nil else { return }
        self.result = result
        continuation?.resume(with: result)
        continuation = nil
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = request.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2,
                  let comps = URLComponents(string: "http://127.0.0.1" + parts[1]),
                  let items = comps.queryItems,
                  items.contains(where: { $0.name == "code" || $0.name == "error" })
            else {
                self.respond(conn, status: "404 Not Found", body: "")
                return
            }
            let ok = items.contains { $0.name == "code" }
            self.respond(conn, status: "200 OK", body: Self.page(ok: ok))
            self.finish(.success(comps))
        }
    }

    private func respond(_ conn: NWConnection, status: String, body: String) {
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
    }

    private static func page(ok: Bool) -> String {
        let message = ok
            ? "Listo, Screen Hoster quedó conectado a tu Google Drive. Ya podés cerrar esta pestaña."
            : "No se pudo autorizar Screen Hoster. Volvé a intentarlo desde el menú."
        return """
        <!doctype html><html><head><meta charset="utf-8"><title>Screen Hoster</title></head>
        <body style="font-family:-apple-system,sans-serif;display:grid;place-items:center;height:90vh;color:#222">
        <p style="font-size:18px;max-width:32em;text-align:center">\(message)</p></body></html>
        """
    }
}
