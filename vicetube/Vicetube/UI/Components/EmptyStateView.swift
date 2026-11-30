import SwiftUI

/// The app's empty and error state.
///
/// A hand-rolled equivalent of `ContentUnavailableView`, which only exists from
/// iOS 17 and would raise the whole app's deployment target for one screen. It
/// matches that view's visual hierarchy — icon, headline, muted explanation —
/// so the placeholders read the same everywhere they appear.
struct EmptyStateView: View {
    let title: String
    let systemImage: String
    var message: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .light))
                .foregroundColor(.secondary)
            Text(title)
                .font(.headline)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
