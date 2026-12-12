import Foundation

struct UploadRecord: Codable {
    let name: String
    let link: String
    let fileID: String
    let date: Date
}

/// Últimas capturas subidas, guardadas en UserDefaults.
enum RecentUploads {
    private static let key = "recentUploads"
    private static let limit = 10

    static var all: [UploadRecord] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([UploadRecord].self, from: data)) ?? []
    }

    static func add(_ record: UploadRecord) {
        let list = Array(([record] + all).prefix(limit))
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
