import Foundation

enum DriveError: LocalizedError {
    case http(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .http(let status, let message): return "Google Drive respondió \(status): \(message)"
        case .badResponse: return "Respuesta inesperada de Google Drive."
        }
    }
}

/// Lo mínimo de la API de Google Drive v3 que necesita la app.
struct DriveClient {
    static let folderName = "Screen Hoster"
    private static let api = "https://www.googleapis.com/drive/v3"
    private static let folderKey = "driveFolderID"

    let auth: GoogleAuth

    /// Link que muestra solo la imagen, sin la interfaz de Drive.
    static func publicImageLink(fileID: String) -> String {
        "https://lh3.googleusercontent.com/d/\(fileID)"
    }

    static func folderLink(folderID: String) -> URL {
        URL(string: "https://drive.google.com/drive/folders/\(folderID)")!
    }

    static var cachedFolderID: String? { UserDefaults.standard.string(forKey: folderKey) }

    /// Busca la carpeta "Screen Hoster" (creada por esta app) o la crea.
    func ensureFolder() async throws -> String {
        if let id = Self.cachedFolderID, try await folderIsUsable(id) {
            return id
        }
        let query = "name = '\(Self.folderName)' and mimeType = 'application/vnd.google-apps.folder' and trashed = false"
        var search = URLComponents(string: "\(Self.api)/files")!
        search.queryItems = [
            .init(name: "q", value: query),
            .init(name: "fields", value: "files(id)"),
            .init(name: "spaces", value: "drive"),
        ]
        struct FileList: Decodable { struct F: Decodable { let id: String }; let files: [F] }
        let list: FileList = try await json(URLRequest(url: search.url!))

        let id: String
        if let existing = list.files.first?.id {
            id = existing
        } else {
            var create = URLRequest(url: URL(string: "\(Self.api)/files?fields=id")!)
            create.httpMethod = "POST"
            create.setValue("application/json", forHTTPHeaderField: "Content-Type")
            create.httpBody = try JSONSerialization.data(withJSONObject: [
                "name": Self.folderName,
                "mimeType": "application/vnd.google-apps.folder",
            ])
            struct Created: Decodable { let id: String }
            id = (try await json(create) as Created).id
        }
        UserDefaults.standard.set(id, forKey: Self.folderKey)
        return id
    }

    /// Sube un PNG a la carpeta y devuelve el ID del archivo.
    func uploadPNG(_ fileURL: URL, name: String, folderID: String) async throws -> String {
        let boundary = "screenhoster-\(UUID().uuidString)"
        let metadata = try JSONSerialization.data(withJSONObject: ["name": name, "parents": [folderID]])
        let image = try Data(contentsOf: fileURL)

        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(metadata)
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: image/png\r\n\r\n".utf8))
        body.append(image)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id")!)
        request.httpMethod = "POST"
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 120

        struct Uploaded: Decodable { let id: String }
        return (try await json(request) as Uploaded).id
    }

    /// Hace que cualquiera con el link pueda ver el archivo (solo lectura).
    func makePublic(fileID: String) async throws {
        var request = URLRequest(url: URL(string: "\(Self.api)/files/\(fileID)/permissions?fields=id")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["role": "reader", "type": "anyone"])
        _ = try await send(request)
    }

    /// Email de la cuenta conectada, para mostrarlo en el menú.
    func accountEmail() async throws -> String {
        struct About: Decodable { struct U: Decodable { let emailAddress: String? }; let user: U }
        let about: About = try await json(URLRequest(url: URL(string: "\(Self.api)/about?fields=user(emailAddress)")!))
        return about.user.emailAddress ?? "cuenta de Google"
    }

    // MARK: - HTTP

    private func folderIsUsable(_ id: String) async throws -> Bool {
        struct Meta: Decodable { let trashed: Bool? }
        do {
            let meta: Meta = try await json(URLRequest(url: URL(string: "\(Self.api)/files/\(id)?fields=trashed")!))
            return meta.trashed != true
        } catch DriveError.http(let status, _) where status == 404 {
            return false
        }
    }

    private func json<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data = try await send(request)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw DriveError.badResponse }
    }

    /// Envía el pedido con el token; si da 401 renueva el token y reintenta una vez.
    private func send(_ request: URLRequest, retried: Bool = false) async throws -> Data {
        var request = request
        let token = try await auth.validAccessToken(forceRefresh: retried)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && !retried {
            return try await send(request, retried: true)
        }
        guard (200..<300).contains(status) else {
            throw DriveError.http(status, Self.errorMessage(data))
        }
        return data
    }

    private static func errorMessage(_ data: Data) -> String {
        struct Envelope: Decodable { struct E: Decodable { let message: String? }; let error: E? }
        if let message = (try? JSONDecoder().decode(Envelope.self, from: data))?.error?.message {
            return message
        }
        return String(data: data, encoding: .utf8) ?? "sin detalle"
    }
}
