import Foundation

struct MediaItem: Codable, Identifiable, Equatable {
    let id: String
    let kind: Kind
    let originalName: String
    var duration: Double?
    let addedAt: Date

    enum Kind: String, Codable {
        case photo
        case video
    }

    var fileURL: URL {
        MediaStore.mediaDirectory.appendingPathComponent(id)
    }
}
