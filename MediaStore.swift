import AVFoundation
import Foundation
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Owns all imported media: keeps files in app-local storage,
/// persists the library as JSON so it survives restarts,
/// and imports from the user's photo library on request.
final class MediaStore: ObservableObject {
    static let shared = MediaStore()

    static let mediaDirectory: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let indexURL = mediaDirectory.appendingPathComponent("library.json")

    @Published private(set) var items: [MediaItem] = []
    /// Remembers the last chosen source (`.library`, `.camera`, `.document`) and restores it on launch.
    @Published var lastSelectedSource: Source {
        didSet { UserDefaults.standard.set(lastSelectedSource.rawValue, forKey: "lastSelectedSource") }
    }

    enum Source: String, Codable, CaseIterable, Identifiable {
        case library
        case camera
        case document
        var id: String { rawValue }
        var label: String {
            switch self {
            case .library: return "Photo Library"
            case .camera: return "Camera"
            case .document: return "Files"
            }
        }
    }

    private init() {
        if let data = try? Data(contentsOf: Self.indexURL),
           let decoded = try? JSONDecoder().decode([MediaItem].self, from: data) {
            items = decoded.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
        }
        lastSelectedSource = Source(rawValue: UserDefaults.standard.string(forKey: "lastSelectedSource") ?? "") ?? .library
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: Self.indexURL, options: .atomic)
        }
    }

    // MARK: - Import from Photo Library

    func importFromPhotoLibrary(completion: ((Int) -> Void)? = nil) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
                DispatchQueue.main.async {
                    let again = PHPhotoLibrary.authorizationStatus(for: .readWrite)
                    if again == .authorized || again == .limited {
                        self?.openLibraryPicker(completion: completion)
                    } else {
                        completion?(0)
                    }
                }
            }
            return
        }
        openLibraryPicker(completion: completion)
    }

    private func openLibraryPicker(completion: ((Int) -> Void)?) {
        guard let controller = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController })
            .first else {
            completion?(0)
            return
        }
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = PHPickerFilter.any(of: [.images, .videos])
        config.selectionLimit = 0
        let picker = PHPickerViewController(configuration: config)
        var results: [PHPickerResult] = []
        picker.delegate = LibraryPickerDelegate { [weak self] result in
            results.append(result)
            let provider = result.itemProvider
            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                self?.ingest(provider: provider, typeIdentifier: UTType.movie.identifier, kind: .video, name: "Imported video")
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                self?.ingest(provider: provider, typeIdentifier: UTType.image.identifier, kind: .photo, name: "Imported photo")
            }
        }
        controller.present(picker, animated: true) {
            completion?(results.count)
        }
    }

    private func ingest(provider: NSItemProvider, typeIdentifier: String, kind: MediaItem.Kind, name: String) {
        provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, _ in
            guard let url else { return }
            let id = UUID().uuidString
            let dest = Self.mediaDirectory.appendingPathComponent(id)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
            } catch {
                return
            }
            var item = MediaItem(id: id, kind: kind, originalName: name, duration: nil, addedAt: Date())
            if kind == .video {
                let asset = AVURLAsset(url: dest)
                item.duration = CMTimeGetSeconds(asset.duration)
            }
            DispatchQueue.main.async {
                self?.items.append(item)
                self?.persist()
            }
        }
    }

    // MARK: - Import from Files app

    func importFromDocuments() {
        guard let controller = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController })
            .first else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.movie, UTType.image], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = DocumentPickerDelegate { [weak self] urls in
            for url in urls {
                self?.importFile(at: url)
            }
        }
        controller.present(picker, animated: true)
    }

    func importFile(at url: URL) {
        let id = UUID().uuidString
        let dest = Self.mediaDirectory.appendingPathComponent(id)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            return
        }
        let isVideo = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) ?? false
        var item = MediaItem(id: id, kind: isVideo ? .video : .photo, originalName: url.lastPathComponent, duration: nil, addedAt: Date())
        if isVideo {
            let asset = AVURLAsset(url: dest)
            item.duration = CMTimeGetSeconds(asset.duration)
        }
        items.append(item)
        persist()
    }

    func delete(_ item: MediaItem) {
        try? FileManager.default.removeItem(at: item.fileURL)
        items.removeAll { $0.id == item.id }
        persist()
    }
}

// MARK: - Picker delegates (kept alive via static storage so delegates do not deallocate)

final class LibraryPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    private static var live: LibraryPickerDelegate?
    private let handler: (PHPickerResult) -> Void

    init(handler: @escaping (PHPickerResult) -> Void) {
        self.handler = handler
        super.init()
        LibraryPickerDelegate.live = self
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        results.forEach(handler)
        picker.dismiss(animated: true)
        LibraryPickerDelegate.live = nil
    }
}

final class DocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
    private static var live: DocumentPickerDelegate?
    private let handler: ([URL]) -> Void

    init(handler: @escaping ([URL]) -> Void) {
        self.handler = handler
        super.init()
        DocumentPickerDelegate.live = self
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        handler(urls)
        DocumentPickerDelegate.live = nil
    }
}
