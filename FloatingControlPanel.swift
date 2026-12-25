import SwiftUI

/// Floating control panel: activate, deactivate, prev, next,
/// play/pause, loop, and display-mode switching. It floats inside
/// LoopCam's own window and cannot overlay other apps - iOS does
/// not allow third-party apps to draw over other applications.
struct FloatingControlPanel: View {
    @ObservedObject var engine: MediaEngine
    var onToggleCamera: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                sourcePicker
                displayModePicker
            }
            HStack(spacing: 16) {
                panelButton(icon: "backward.end.fill", label: "Previous") { engine.previous() }
                panelButton(icon: engine.isPlaying ? "pause.fill" : "play.fill", label: engine.isPlaying ? "Pause" : "Play") {
                    engine.togglePlayPause()
                }
                panelButton(icon: "forward.end.fill", label: "Next") { engine.next() }
                panelButton(icon: "arrow.triangle.2.circlepath", label: "Loop", active: engine.loopEnabled) {
                    engine.loopEnabled.toggle()
                }
            }
            HStack(spacing: 16) {
                panelButton(icon: "power", label: engine.isPlaying ? "Deactivate" : "Activate", prominent: !engine.isPlaying) {
                    if engine.isPlaying {
                        engine.deactivate()
                    } else {
                        engine.activate()
                    }
                }
                panelButton(icon: "camera.fill", label: engine.isCameraLive ? "Stop camera" : "Camera", active: engine.isCameraLive) {
                    onToggleCamera()
                }
            }
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.15))
        )
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .padding(.horizontal)
    }

    private var sourcePicker: some View {
        Picker("Source", selection: Binding(
            get: { engine.currentSource },
            set: { engine.setSource($0) }
        )) {
            ForEach(MediaStore.Source.allCases) { source in
                Text(source.label).tag(source)
            }
        }
        .pickerStyle(.segmented)
    }

    private var displayModePicker: some View {
        Picker("Display mode", selection: $engine.displayMode) {
            ForEach(MediaEngine.DisplayMode.allCases) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    private func panelButton(icon: String, label: String, active: Bool = false, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(prominent ? Color.white : (active ? Color.green : Color.primary))
            .frame(width: 64, height: 52)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(prominent ? Color.blue : Color.primary.opacity(active ? 0.14 : 0.06))
            )
        }
        .buttonStyle(.plain)
    }
}
