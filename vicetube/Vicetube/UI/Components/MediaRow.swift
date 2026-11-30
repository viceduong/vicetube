import SwiftUI

/// One video row, used by every list in the app.
struct MediaRow: View {
    let item: MediaItem
    var isCurrent: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: item.thumbnailURL) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().aspectRatio(contentMode: .fill)
                default:
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: 96, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color.red : Color.primary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let channel = item.channelName {
                        Text(channel).lineLimit(1)
                        Text("•")
                    }
                    if item.isLive {
                        Text("LIVE").foregroundStyle(.red)
                    } else if let duration = item.durationText {
                        Text(duration)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}
