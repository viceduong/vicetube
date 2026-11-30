import SwiftUI

/// Video playback on the phone.
///
/// Playback prefers server-muxed HLS, so this is a real video player rather than
/// a thumbnail with audio behind it. The same `AVPlayerLayer` is shared with the
/// CarPlay video window — whichever screen attached last owns the picture.
struct VideoView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var engine: PlaybackEngine

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                PlayerSurfaceView(surface: engine.renderLayer)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .background(.black)
                    .overlay {
                        if engine.currentItem == nil {
                            EmptyStateView(
                                title: "No video",
                                systemImage: "rectangle.on.rectangle.slash",
                                message: "Start playback from Search or Library."
                            )
                            .background(.black.opacity(0.6))
                        } else if !engine.preferVideo {
                            Label("Audio only", systemImage: "speaker.wave.2")
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(.black.opacity(0.55), in: Capsule())
                        }
                    }

                List {
                    Section {
                        Toggle("Audio only", isOn: $environment.prefersAudioOnly)
                            .onChange(of: environment.prefersAudioOnly) { _ in
                                environment.reconcileVideoPreference()
                            }
                    } footer: {
                        Text(
                            "Audio-only saves bandwidth and is what plays in the car. "
                            + "Video requires a CarPlay display entitlement to appear on a head unit."
                        )
                        .font(.caption)
                    }

                    if let item = engine.currentItem {
                        Section("Playing") {
                            MediaRow(item: item, isCurrent: true)
                            if let source = engine.source {
                                detailRow("Delivery", deliveryLabel(source))
                                if source.isLive {
                                    detailRow("Live", "Audio only — YouTube serves no HLS for live")
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Video")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .onAppear { environment.reconcileVideoPreference() }
    }

    /// `LabeledContent` only exists from iOS 16, so the row is spelled out.
    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func deliveryLabel(_ source: PlaybackSource) -> String {
        switch source.kind {
        case .hls: return "HLS (video + audio)"
        case .audio: return "Progressive AAC"
        }
    }
}
