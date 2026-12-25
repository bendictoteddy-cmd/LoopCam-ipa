import SwiftUI
import AVFoundation
import Photos

struct ContentView: View {
    @StateObject private var engine = MediaEngine.shared
    @StateObject private var store = MediaStore.shared
    @State private var serverRunning = false
    @State private var cameraStatus: CameraStatus = .idle
    @State private var showLibrary = false
    @State private var showPermissionInfo = false

    enum CameraStatus { case idle, requesting, granted, denied }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                MediaDisplayView(engine: engine)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                streamFooter
            }

            VStack {
                Spacer()
                FloatingControlPanel(engine: engine, onToggleCamera: toggleCamera)
            }
        }
        .sheet(isPresented: $showLibrary) {
            LibraryView()
        }
        .alert("Camera permission", isPresented: $showPermissionInfo) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("LoopCam needs standard camera permission to show the camera inside this app. Granting it only affects LoopCam - it does not change how the camera works in other apps or replace any system camera feature.")
        }
    }

    private var header: some View {
        HStack {
            Text("LoopCam")
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
            Button {
                showLibrary = true
            } label: {
                Label("Library (\(store.items.count))", systemImage: "photo.on.rectangle.angled")
                    .foregroundStyle(.white)
            }
        }
        .padding()
    }

    private var streamFooter: some View {
        VStack(spacing: 6) {
            Button {
                if serverRunning {
                    StreamEngine.shared.stopPublishing()
                    LocalServer.shared.stop()
                    serverRunning = false
                } else {
                    StreamEngine.shared.startPublishing()
                    LocalServer.shared.start()
                    serverRunning = true
                }
            } label: {
                Label(serverRunning ? "Stop browser stream" : "Share to browser on Wi-Fi",
                      systemImage: "wifi")
            }
            .buttonStyle(.borderedProminent)

            if serverRunning {
                Text("Open \(LocalServer.shared.localURLString) in Safari or Chrome on the same Wi-Fi")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.bottom, 130)
    }

    private func toggleCamera() {
        switch cameraStatus {
        case .granted:
            if engine.isCameraLive {
                StreamEngine.shared.stopCamera()
                engine.isCameraLive = false
            } else {
                StreamEngine.shared.requestCameraAndStart { granted in
                    engine.isCameraLive = granted
                }
            }
        case .denied:
            showPermissionInfo = true
        default:
            cameraStatus = .requesting
            StreamEngine.shared.requestCameraAndStart { granted in
                cameraStatus = granted ? .granted : .denied
                engine.isCameraLive = granted
                if !granted { showPermissionInfo = true }
            }
        }
    }
}

/// In-app media library: import from Photo Library or Files,
/// browse imported items, delete them.
struct LibraryView: View {
    @ObservedObject private var store = MediaStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Import") {
                    Button {
                        store.importFromPhotoLibrary()
                    } label: {
                        Label("Import from Photo Library", systemImage: "photo.stack")
                    }
                    Button {
                        store.importFromDocuments()
                    } label: {
                        Label("Import from Files", systemImage: "folder")
                    }
                }
                Section("Media (\(store.items.count))") {
                    if store.items.isEmpty {
                        Text("Nothing imported yet. Everything stays on this device - nothing is uploaded.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.items) { item in
                        HStack {
                            Image(systemName: item.kind == .video ? "video.fill" : "photo")
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading) {
                                Text(item.originalName)
                                if let d = item.duration {
                                    Text(String(format: "%.1f sec", d))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.delete(item)
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
                Section {
                    Text("Media is stored locally in the app container. There are no automatic cloud uploads and no third-party media hosting.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
