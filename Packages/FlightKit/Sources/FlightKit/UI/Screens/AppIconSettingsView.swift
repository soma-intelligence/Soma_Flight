import SwiftUI

/// Settings > App Icon, opened from its one row in the list: the title, then every icon by plane
/// (`AppIconPicker`) on one card. Keeps the big grid out of the Settings list.
struct AppIconSettingsView: View {
    var model: AppIconModel
    var scrolls = true

    var body: some View {
        ScreenScroll(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle("App Icon")
                    .scaledPadding(.horizontal, Theme.gutter)
                    .scaledPadding(.top, 22)
                SettingsSection(footer: "The icon on your Home Screen. Auto follows Light and Dark Mode.") {
                    AppIconPicker(model: model, scrolls: scrolls)
                }
            }
            .scaledPadding(.bottom, 32)
        }
        .background(Theme.background)
    }
}

/// The App Icon row of Settings: the icon in use, small, before the chevron.
struct AppIconRow: View {
    var model: AppIconModel
    var last = false
    var action: () -> Void

    var body: some View {
        SettingsRow(icon: "app.badge.fill", title: "App Icon",
                    subtitle: UIText.localized(model.current.plane.title) + " \u{00B7} " + UIText.localized(model.current.label),
                    tint: SettingsStyle.indigo, last: last, action: action) {
            HStack(spacing: 10) {
                AppIconThumbnail(choice: model.current, side: 28)
                RowChevron()
            }
        }
    }
}
