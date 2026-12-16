import AppKit

/// The standard About panel, with a link to the app's web page under the version.
enum About {
    /// The app's page. This is the only place the address is written.
    static let website = URL(string: "https://cguldogan.github.io/amberjack-player/")!

    /// The address as the panel shows it: without the scheme or the last slash.
    static var websiteLabel: String {
        let host = website.host() ?? ""
        let path = website.path().hasSuffix("/") ? String(website.path().dropLast()) : website.path()
        return host + path
    }

    /// The credits text of the panel: the address, centred, as a clickable link.
    static var credits: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        return NSAttributedString(string: websiteLabel, attributes: [
            .link: website,
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ])
    }

    @MainActor
    static func show() {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }
}
