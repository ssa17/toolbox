import AppKit
import Sparkle
import SwiftUI

// MARK: - Release Notes Parser

enum ReleaseNotesSectionKind: Equatable, Sendable {
    case added
    case changed
    case fixed
    case general
}

enum ReleaseNotesItem: Equatable, Sendable {
    case bullet(String)
    case paragraph(String)
}

struct ReleaseNotesSection: Equatable, Identifiable, Sendable {
    let id: Int
    let heading: String?
    let kind: ReleaseNotesSectionKind
    let items: [ReleaseNotesItem]
}

enum ReleaseNotesInlineToken: Equatable, Sendable {
    case text(String)
    case bold(String)
    case code(String)
}

enum ReleaseNotesParser {
    static func parse(text: String, format: String?) -> [ReleaseNotesSection] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let fmt = (format ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let looksLikeHTML = trimmed.contains("<") && trimmed.contains(">")
        let looksLikeMarkdown =
            trimmed.contains("### ")
            || trimmed.contains("## ")
            || trimmed.hasPrefix("# ")
            || trimmed.contains("\n# ")
            || trimmed.contains("\n- ")
            || trimmed.hasPrefix("- ")
            || trimmed.contains("\n* ")
            || trimmed.hasPrefix("* ")

        if fmt == "markdown" || (fmt.isEmpty && looksLikeMarkdown && !looksLikeHTML) {
            return parseMarkdown(trimmed)
        }
        if fmt == "html" || looksLikeHTML {
            return parseHTML(trimmed)
        }
        return parsePlain(trimmed)
    }

    static func parseInline(_ text: String) -> [ReleaseNotesInlineToken] {
        var tokens: [ReleaseNotesInlineToken] = []
        var cursor = text.startIndex

        while cursor < text.endIndex {
            let nextBold = text.range(of: "**", range: cursor..<text.endIndex)
            let nextCode = text.range(of: "`", range: cursor..<text.endIndex)

            let nextMarker: (isBold: Bool, range: Range<String.Index>)
            switch (nextBold, nextCode) {
            case let (b?, c?):
                nextMarker = b.lowerBound <= c.lowerBound ? (true, b) : (false, c)
            case let (b?, nil):
                nextMarker = (true, b)
            case let (nil, c?):
                nextMarker = (false, c)
            case (nil, nil):
                appendText(String(text[cursor...]), to: &tokens)
                return tokens
            }

            if nextMarker.range.lowerBound > cursor {
                appendText(String(text[cursor..<nextMarker.range.lowerBound]), to: &tokens)
            }

            let delim = nextMarker.isBold ? "**" : "`"
            if let close = text.range(of: delim, range: nextMarker.range.upperBound..<text.endIndex) {
                let inner = String(text[nextMarker.range.upperBound..<close.lowerBound])
                if !inner.isEmpty {
                    tokens.append(nextMarker.isBold ? .bold(inner) : .code(inner))
                } else {
                    appendText(delim + delim, to: &tokens)
                }
                cursor = close.upperBound
            } else {
                appendText(delim, to: &tokens)
                cursor = nextMarker.range.upperBound
            }
        }

        return tokens
    }

    private static func appendText(_ str: String, to tokens: inout [ReleaseNotesInlineToken]) {
        guard !str.isEmpty else { return }
        if case .text(let existing) = tokens.last {
            tokens[tokens.count - 1] = .text(existing + str)
        } else {
            tokens.append(.text(str))
        }
    }

    private static func parseMarkdown(_ text: String) -> [ReleaseNotesSection] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var sections: [ReleaseNotesSection] = []
        var currentHeading: String?
        var currentItems: [ReleaseNotesItem] = []

        func flushSection() {
            guard currentHeading != nil || !currentItems.isEmpty else { return }
            sections.append(ReleaseNotesSection(
                id: sections.count,
                heading: currentHeading,
                kind: classifyHeading(currentHeading),
                items: currentItems
            ))
            currentHeading = nil
            currentItems = []
        }

        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if let level = markdownHeadingLevel(line) {
                flushSection()
                let heading = String(line.dropFirst(level + 1)).trimmingCharacters(in: .whitespaces)
                currentHeading = heading.isEmpty ? nil : heading
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                let body = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty {
                    currentItems.append(.bullet(body))
                }
            } else {
                currentItems.append(.paragraph(line))
            }
        }

        flushSection()
        return sections
    }

    private static func parseHTML(_ html: String) -> [ReleaseNotesSection] {
        guard let data = html.data(using: .utf8),
              let attr = try? NSAttributedString(
                  data: data,
                  options: [
                      .documentType: NSAttributedString.DocumentType.html,
                      .characterEncoding: String.Encoding.utf8.rawValue,
                  ],
                  documentAttributes: nil
              ) else {
            return parsePlain(html)
        }

        let plain = attr.string
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        var items: [ReleaseNotesItem] = []
        for rawLine in plain.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("•") || line.hasPrefix("- ") || line.hasPrefix("* ") {
                let stripped = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if !stripped.isEmpty {
                    items.append(.bullet(stripped))
                }
            } else {
                items.append(.paragraph(line))
            }
        }
        guard !items.isEmpty else { return [] }
        return [ReleaseNotesSection(id: 0, heading: nil, kind: .general, items: items)]
    }

    private static func parsePlain(_ text: String) -> [ReleaseNotesSection] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let items = normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { ReleaseNotesItem.paragraph($0) }
        guard !items.isEmpty else { return [] }
        return [ReleaseNotesSection(id: 0, heading: nil, kind: .general, items: items)]
    }

    private static func markdownHeadingLevel(_ line: String) -> Int? {
        var count = 0
        for ch in line {
            if ch == "#" { count += 1 } else { break }
        }
        guard (1...6).contains(count) else { return nil }
        guard line.dropFirst(count).first == " " else { return nil }
        return count
    }

    private static func classifyHeading(_ heading: String?) -> ReleaseNotesSectionKind {
        guard let lower = heading?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !lower.isEmpty else {
            return .general
        }
        if lower.contains("added") || lower.contains("new feature") || lower == "new" {
            return .added
        }
        if lower.contains("changed") || lower.contains("improved") || lower.contains("updated") {
            return .changed
        }
        if lower.contains("fixed") || lower.contains("bug") {
            return .fixed
        }
        return .general
    }
}

// MARK: - View Model & Palette

@MainActor
private final class UpdateDialogViewModel: ObservableObject {
    enum Mode: Equatable {
        case permission
        case updateAvailable
        case downloading
        case extracting
        case ready
        case installing
        case error
    }

    @Published var mode: Mode = .updateAvailable
    @Published var badgeText: String = ""
    @Published var badgeTint: Color = ToolboxTheme.accentBlue
    @Published var title: String = ""
    @Published var subtitle: String = ""
    @Published var versionFrom: String?
    @Published var versionTo: String?
    @Published var sizeText: String?
    @Published var sections: [ReleaseNotesSection] = []
    @Published var notesSessionID: UUID = UUID()
    @Published var releaseNotesURL: URL?
    @Published var progressFraction: Double?
    @Published var progressLabel: String = ""
    @Published var secondaryTitle: String?
    @Published var primaryTitle: String?
}

private enum UpdateDialogPalette {
    static let panelBgNS = NSColor(red: 0.071, green: 0.082, blue: 0.114, alpha: 1)    // #12151d
    static let panelBg = Color(red: 0.071, green: 0.082, blue: 0.114)
    static let cardBg = Color(red: 0.090, green: 0.106, blue: 0.145)                   // #171b25
    static let border = Color(red: 0.137, green: 0.165, blue: 0.220)                   // #232a38
    static let textPrimary = Color(red: 0.910, green: 0.925, blue: 0.957)              // #e8ecf4
    static let textBody = Color(red: 0.785, green: 0.812, blue: 0.868)
    static let textDim = Color(red: 0.545, green: 0.580, blue: 0.655)                  // #8b94a7
    static let accentBlue = Color(red: 0.231, green: 0.510, blue: 0.965)               // #3b82f6
    static let accentBlueText = Color(red: 0.45, green: 0.69, blue: 1.0)
    static let codeTint = Color(red: 0.58, green: 0.78, blue: 1.0)
}

// MARK: - SwiftUI Views

private final class UpdateSecondaryHoverState: ObservableObject {
    @Published var isHovered = false
}

private struct UpdateSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        UpdateSecondaryButtonBody(configuration: configuration)
    }
}

private struct UpdateSecondaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @StateObject private var hoverState = UpdateSecondaryHoverState()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let isPressed = configuration.isPressed
        configuration.label
            .toolboxFont(.callout.weight(.semibold))
            .foregroundStyle(UpdateDialogPalette.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6.5)
            .background {
                ZStack {
                    shape.fill(UpdateDialogPalette.cardBg)
                    if hoverState.isHovered && !isPressed {
                        shape.fill(Color.white.opacity(0.06))
                    }
                    if isPressed {
                        shape.fill(Color.black.opacity(0.18))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    hoverState.isHovered ? Color.white.opacity(0.18) : UpdateDialogPalette.border,
                    lineWidth: 1
                )
            )
            .scaleEffect(isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: hoverState.isHovered)
            .onHover { hoverState.isHovered = $0 }
    }
}

private struct UpdateDialogView: View {
    @ObservedObject var model: UpdateDialogViewModel
    let onPrimary: () -> Void
    let onSecondary: () -> Void
    let onOpenReleaseNotes: () -> Void

    private var appIcon: NSImage {
        NSApp.applicationIconImage ?? NSImage(named: NSImage.applicationIconName) ?? ToolboxIconRenderer.renderAppIcon(pixelSize: 256)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.top, 26)
                .padding(.horizontal, 22)
                .padding(.bottom, 16)

            contentSection
                .padding(.horizontal, 22)

            Spacer(minLength: 14)

            footerSection
                .padding(.horizontal, 22)
                .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(UpdateDialogPalette.panelBg)
        .toolboxDarkAppearance()
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(model.badgeText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ToolboxTheme.readableAccentText(for: model.badgeTint))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(model.badgeTint.opacity(0.16))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(model.badgeTint.opacity(0.38), lineWidth: 0.75)
                        )
                }

                Text(model.title)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(UpdateDialogPalette.textPrimary)
                    .lineLimit(1)

                if model.mode == .updateAvailable,
                   let from = model.versionFrom,
                   let to = model.versionTo {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Text(from)
                                .foregroundStyle(UpdateDialogPalette.textDim)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(UpdateDialogPalette.textDim)
                            Text(to)
                                .fontWeight(.semibold)
                                .foregroundStyle(UpdateDialogPalette.accentBlueText)
                        }
                        .font(.system(size: 11.5, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(UpdateDialogPalette.border, lineWidth: 0.75)
                        )

                        if let size = model.sizeText {
                            Text(size)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(UpdateDialogPalette.textDim)
                        }
                    }
                    .padding(.top, 1)
                } else {
                    Text(model.subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(UpdateDialogPalette.textDim)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var contentSection: some View {
        switch model.mode {
        case .updateAvailable, .permission, .error:
            notesCard
        case .downloading, .extracting, .ready, .installing:
            progressSection
        }
    }

    private var notesCard: some View {
        ZStack(alignment: .bottom) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        Color.clear
                            .frame(height: 0)
                            .id("notes-top")

                        if model.sections.isEmpty {
                            Text("A new signed release of Toolbox is ready to download and install.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(UpdateDialogPalette.textBody)
                        } else {
                            ForEach(model.sections) { section in
                                sectionView(section)
                            }
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: model.notesSessionID) { _, _ in
                    proxy.scrollTo("notes-top", anchor: .top)
                }
            }

            if model.mode == .updateAvailable {
                LinearGradient(
                    colors: [UpdateDialogPalette.cardBg.opacity(0), UpdateDialogPalette.cardBg.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 18)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(UpdateDialogPalette.cardBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(UpdateDialogPalette.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    @ViewBuilder
    private func sectionView(_ section: ReleaseNotesSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let heading = section.heading {
                sectionHeaderView(heading: heading, kind: section.kind)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                    switch item {
                    case .bullet(let raw):
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Circle()
                                .fill(sectionBulletColor(section.kind))
                                .frame(width: 5, height: 5)
                                .offset(y: -1.5)
                            styledInlineText(raw)
                                .font(.system(size: 12.5))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    case .paragraph(let raw):
                        styledInlineText(raw)
                            .font(.system(size: 12.5))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sectionHeaderView(heading: String, kind: ReleaseNotesSectionKind) -> some View {
        switch kind {
        case .added, .changed, .fixed:
            let tint = sectionAccentColor(kind)
            HStack(spacing: 5) {
                Image(systemName: sectionSymbol(kind))
                    .font(.system(size: 10, weight: .semibold))
                Text(heading.uppercased())
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.5)
            }
            .foregroundStyle(ToolboxTheme.readableAccentText(for: tint))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint.opacity(0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(tint.opacity(0.28), lineWidth: 0.75)
            )
        case .general:
            Text(heading)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(UpdateDialogPalette.textPrimary)
        }
    }

    private func sectionAccentColor(_ kind: ReleaseNotesSectionKind) -> Color {
        switch kind {
        case .added: return .green
        case .changed: return .blue
        case .fixed: return .teal
        case .general: return .blue
        }
    }

    private func sectionBulletColor(_ kind: ReleaseNotesSectionKind) -> Color {
        switch kind {
        case .added: return ToolboxTheme.readableAccentText(for: .green).opacity(0.85)
        case .changed: return ToolboxTheme.readableAccentText(for: .blue).opacity(0.85)
        case .fixed: return ToolboxTheme.readableAccentText(for: .teal).opacity(0.85)
        case .general: return UpdateDialogPalette.textDim
        }
    }

    private func sectionSymbol(_ kind: ReleaseNotesSectionKind) -> String {
        switch kind {
        case .added: return "plus.circle.fill"
        case .changed: return "sparkles"
        case .fixed: return "wrench.and.screwdriver.fill"
        case .general: return "doc.text"
        }
    }

    private func styledInlineText(_ raw: String) -> Text {
        let tokens = ReleaseNotesParser.parseInline(raw)
        return tokens.reduce(Text("")) { acc, token in
            switch token {
            case .text(let s):
                return acc + Text(s)
                    .foregroundColor(UpdateDialogPalette.textBody)
            case .bold(let s):
                return acc + Text(s)
                    .fontWeight(.semibold)
                    .foregroundColor(UpdateDialogPalette.textPrimary)
            case .code(let s):
                return acc + Text(s)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundColor(UpdateDialogPalette.codeTint)
            }
        }
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { geo in
                let fraction = min(1.0, max(0.03, model.progressFraction ?? 0.04))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(UpdateDialogPalette.cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(UpdateDialogPalette.border, lineWidth: 1)
                        )
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(UpdateDialogPalette.accentBlue)
                        .frame(width: max(8, geo.size.width * fraction))
                        .animation(.easeOut(duration: 0.18), value: fraction)
                }
            }
            .frame(height: 8)

            Text(model.progressLabel)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(UpdateDialogPalette.textDim)
        }
        .padding(.top, 4)
    }

    private var footerSection: some View {
        HStack(spacing: 10) {
            if model.releaseNotesURL != nil {
                Button(action: onOpenReleaseNotes) {
                    HStack(spacing: 4) {
                        Text("Full release notes on GitHub")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(UpdateDialogPalette.accentBlueText)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .pointerCursor()
            }

            Spacer(minLength: 8)

            if let secondaryTitle = model.secondaryTitle {
                Button(secondaryTitle, action: onSecondary)
                    .buttonStyle(UpdateSecondaryButtonStyle())
                    .controlSize(.large)
                    .focusEffectDisabled()
                    .frame(minWidth: 86)
                    .pointerCursor()
            }

            if let primaryTitle = model.primaryTitle {
                Button(primaryTitle, action: onPrimary)
                    .buttonStyle(.toolboxProminent)
                    .controlSize(.large)
                    .focusEffectDisabled()
                    .frame(minWidth: 136)
                    .pointerCursor()
            }
        }
    }
}

// MARK: - Custom Dark Update Window

/// Custom dark update dialog shown only when a newer Toolbox version is available or actively installing.
@MainActor
final class ToolboxUpdateWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let model = UpdateDialogViewModel()

    private var downloadCancel: (() -> Void)?
    private var updateReply: ((SPUUserUpdateChoice) -> Void)?
    private var readyReply: ((SPUUserUpdateChoice) -> Void)?
    private var errorAck: (() -> Void)?
    private var permReply: ((SUUpdatePermissionResponse) -> Void)?
    private var verifyingCancel: (() -> Void)?

    private var expectedBytes: UInt64 = 0
    private var receivedBytes: UInt64 = 0
    private var isProgrammaticClose = false
    private var focusOrigin: DashboardStackGuard.FocusOrigin?
    var onWindowClosed: (() -> Void)?

    internal var currentTitleForTesting: String { model.title }
    internal var currentSubtitleForTesting: String { model.subtitle }
    internal var currentPrimaryTitleForTesting: String? { model.primaryTitle }
    internal var currentSecondaryTitleForTesting: String? { model.secondaryTitle }

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        ToolboxTheme.applyDarkAppearance(to: window)
        window.backgroundColor = UpdateDialogPalette.panelBgNS
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self

        let rootView = UpdateDialogView(
            model: model,
            onPrimary: { [weak self] in self?.onPrimary() },
            onSecondary: { [weak self] in self?.onSecondary() },
            onOpenReleaseNotes: { [weak self] in self?.onReleaseNotesLinkClicked() }
        )
        let hostingView = PointerCursorHostingView(rootView: rootView)
        hostingView.frame = window.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 580, height: 480)
        hostingView.autoresizingMask = [.width, .height]
        ToolboxTheme.applyDarkAppearance(to: window)
        hostingView.appearance = ToolboxTheme.darkAppearance
        window.contentView = hostingView
        centerOverAppOrScreen()
    }

    private func onReleaseNotesLinkClicked() {
        guard let url = model.releaseNotesURL else { return }
        NSWorkspace.shared.open(url)
    }

    /// Computes a window origin centered relative to `parentFrame` (or `visibleFrame` when nil),
    /// clamped within `visibleFrame` so the window never clips off-screen.
    static func centeredOrigin(
        for windowSize: NSSize,
        relativeTo parentFrame: NSRect?,
        within visibleFrame: NSRect
    ) -> NSPoint {
        let anchor = parentFrame ?? visibleFrame
        let rawX = anchor.midX - (windowSize.width / 2)
        let rawY = anchor.midY - (windowSize.height / 2)

        let minX = visibleFrame.minX
        let maxX = max(minX, visibleFrame.maxX - windowSize.width)
        let minY = visibleFrame.minY
        let maxY = max(minY, visibleFrame.maxY - windowSize.height)

        return NSPoint(
            x: round(min(max(rawX, minX), maxX)),
            y: round(min(max(rawY, minY), maxY))
        )
    }

    private func anchorWindowForCentering() -> NSWindow? {
        if let mainWindow = MainWindowController.shared.currentWindow,
           mainWindow.isVisible,
           !mainWindow.isMiniaturized {
            return mainWindow
        }
        return nil
    }

    private func centerOverAppOrScreen() {
        let anchorWindow = anchorWindowForCentering()
        let screen = anchorWindow?.screen ?? window.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = Self.centeredOrigin(
            for: window.frame.size,
            relativeTo: anchorWindow?.frame,
            within: visibleFrame
        )
        window.setFrameOrigin(origin)
    }

    private func resize(width: CGFloat = 540, height: CGFloat, resizable: Bool = false) {
        let targetSize = NSSize(width: width, height: height)
        if resizable {
            window.styleMask.insert(.resizable)
            window.minSize = NSSize(width: 520, height: 380)
            window.maxSize = NSSize(width: 820, height: 760)
        } else {
            window.styleMask.remove(.resizable)
            window.minSize = targetSize
            window.maxSize = targetSize
        }
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // Preserve the dialog's center point across height changes rather than jumping toward top/bottom.
        let origin = Self.centeredOrigin(for: targetSize, relativeTo: window.frame, within: visibleFrame)
        window.setFrame(NSRect(origin: origin, size: targetSize), display: true, animate: false)
    }

    private func present() {
        NotificationCenter.default.post(name: .toolboxWillPresentUpdateWindow, object: nil)
        if !window.isVisible {
            // Background checks can pop this up while you're in another app; remember where to go back.
            focusOrigin = MainWindowController.shared.stackGuard.captureFocusOrigin()
            centerOverAppOrScreen()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Hands focus back to where the dialog was opened from instead of letting AppKit raise the Dashboard.
    private func handOffFocusBeforeClosing() {
        guard let origin = focusOrigin else { return }
        focusOrigin = nil
        MainWindowController.shared.stackGuard.handOffFocus(hiding: window, origin: origin)
    }

    private func clearCallbacks() {
        downloadCancel = nil
        updateReply = nil
        readyReply = nil
        errorAck = nil
        permReply = nil
        verifyingCancel = nil
    }

    // MARK: - States

    func showPermission(reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        clearCallbacks()
        permReply = reply
        model.mode = .permission
        model.badgeText = "Automatic Updates"
        model.badgeTint = .blue
        model.title = "Check for Updates Automatically?"
        model.subtitle = "Keeps Toolbox up to date in the background"
        model.versionFrom = nil
        model.versionTo = nil
        model.sizeText = nil
        model.releaseNotesURL = nil
        model.sections = ReleaseNotesParser.parse(
            text: "Toolbox can check GitHub Releases automatically in the background and show a badge when a newer version is available.",
            format: "plain-text"
        )
        model.notesSessionID = UUID()
        model.secondaryTitle = "Not Now"
        model.primaryTitle = "Enable Checks"
        resize(width: 540, height: 256, resizable: false)
        present()
    }

    func showUpdateFound(
        item: SUAppcastItem,
        currentVersion: String,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        clearCallbacks()
        updateReply = reply
        let newVer = item.displayVersionString
        let sizeText = item.contentLength > 0
            ? ByteCountFormatter.string(fromByteCount: Int64(item.contentLength), countStyle: .file)
            : nil
        let sizeSuffix = sizeText.map { " · \($0)" } ?? ""

        model.mode = .updateAvailable
        model.badgeText = "New Update Available"
        model.badgeTint = .blue
        model.title = "Toolbox v\(newVer) Available"
        model.subtitle = "Current version: v\(currentVersion)\(sizeSuffix)"
        model.versionFrom = "v\(currentVersion)"
        model.versionTo = "v\(newVer)"
        model.sizeText = sizeText
        model.releaseNotesURL = SupportLinks.githubReleaseNotesURL(version: newVer)

        if let desc = item.itemDescription, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.sections = ReleaseNotesParser.parse(text: desc, format: item.itemDescriptionFormat)
        } else {
            model.sections = ReleaseNotesParser.parse(
                text: "A new signed release of Toolbox is ready to download and install.",
                format: "plain-text"
            )
        }
        model.notesSessionID = UUID()
        model.secondaryTitle = "Later"
        model.primaryTitle = state.stage == .downloaded ? "Install & Relaunch" : "Update & Relaunch"
        resize(width: 580, height: 480, resizable: true)
        present()
    }

    /// Shown while Toolbox confirms a long-waiting prompt still names the newest release before
    /// installing it. Cancel or closing the window calls `onCancel`, which must withdraw the install.
    func showVerifyingLatestRelease(onCancel: @escaping () -> Void) {
        guard model.mode == .updateAvailable else { return }
        clearCallbacks()
        verifyingCancel = onCancel
        model.primaryTitle = "Checking for Newer Version…"
        model.secondaryTitle = "Cancel"
    }

    func populatePreviewAvailable(version: String, currentVersion: String, sizeBytes: Int64, notes: String) {
        clearCallbacks()
        let sizeText = sizeBytes > 0
            ? ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
            : nil
        let sizeSuffix = sizeText.map { " · \($0)" } ?? ""

        model.mode = .updateAvailable
        model.badgeText = "New Update Available"
        model.badgeTint = .blue
        model.title = "Toolbox v\(version) Available"
        model.subtitle = "Current version: v\(currentVersion)\(sizeSuffix)"
        model.versionFrom = "v\(currentVersion)"
        model.versionTo = "v\(version)"
        model.sizeText = sizeText
        model.releaseNotesURL = SupportLinks.githubReleaseNotesURL(version: version)
        model.sections = ReleaseNotesParser.parse(text: notes, format: nil)
        model.notesSessionID = UUID()
        model.secondaryTitle = "Later"
        model.primaryTitle = "Update & Relaunch"
        updateReply = { [weak self] _ in self?.dismiss() }
        resize(width: 580, height: 480, resizable: true)
    }

    func showPreviewAvailable(
        version: String,
        currentVersion: String,
        sizeBytes: Int64,
        notes: String,
        onInstall: @escaping () -> Void
    ) {
        populatePreviewAvailable(
            version: version,
            currentVersion: currentVersion,
            sizeBytes: sizeBytes,
            notes: notes
        )
        updateReply = { [weak self] choice in
            if choice == .install {
                onInstall()
            } else {
                self?.dismiss()
            }
        }
        present()
    }

    func showReleaseNotes(_ data: SPUDownloadData) {
        guard let html = String(data: data.data, encoding: .utf8) else { return }
        model.sections = ReleaseNotesParser.parse(text: html, format: "html")
        model.notesSessionID = UUID()
    }

    func showDownloadStarted(cancellation: @escaping () -> Void) {
        clearCallbacks()
        downloadCancel = cancellation
        expectedBytes = 0
        receivedBytes = 0
        model.mode = .downloading
        model.badgeText = "Downloading"
        model.badgeTint = .blue
        model.title = "Downloading Update…"
        model.subtitle = "Signature will be verified before installation"
        model.versionFrom = nil
        model.versionTo = nil
        model.sizeText = nil
        model.releaseNotesURL = nil
        model.progressFraction = 0.04
        model.progressLabel = "Starting download…"
        model.primaryTitle = nil
        model.secondaryTitle = "Cancel"
        resize(width: 540, height: 210, resizable: false)
        present()
    }

    func setExpectedLength(_ len: UInt64) {
        expectedBytes = len
        updateDownloadProgress()
    }

    func addReceivedBytes(_ len: UInt64) {
        receivedBytes += len
        updateDownloadProgress()
    }

    private func updateDownloadProgress() {
        if expectedBytes > 0 {
            let frac = min(1.0, Double(receivedBytes) / Double(expectedBytes))
            model.progressFraction = max(0.03, frac)
            let got = ByteCountFormatter.string(fromByteCount: Int64(receivedBytes), countStyle: .file)
            let tot = ByteCountFormatter.string(fromByteCount: Int64(expectedBytes), countStyle: .file)
            model.progressLabel = "\(got) of \(tot) (\(Int(frac * 100))%)"
        } else {
            let got = ByteCountFormatter.string(fromByteCount: Int64(receivedBytes), countStyle: .file)
            model.progressLabel = "Downloaded \(got)…"
        }
    }

    func showExtracting() {
        clearCallbacks()
        model.mode = .extracting
        model.badgeText = "Verifying"
        model.badgeTint = .blue
        model.title = "Preparing Update…"
        model.subtitle = "Extracting archive and verifying signature"
        model.versionFrom = nil
        model.versionTo = nil
        model.sizeText = nil
        model.releaseNotesURL = nil
        model.progressFraction = 0.03
        model.progressLabel = "Extracting…"
        model.secondaryTitle = nil
        model.primaryTitle = nil
        resize(width: 540, height: 210, resizable: false)
        present()
    }

    func setExtractionProgress(_ progress: Double) {
        let clamped = min(1.0, max(0.0, progress))
        model.progressFraction = max(0.03, clamped)
        model.progressLabel = "Extracting… \(Int(clamped * 100))%"
    }

    func showReady(reply: @escaping (SPUUserUpdateChoice) -> Void) {
        clearCallbacks()
        readyReply = reply
        model.mode = .ready
        model.badgeText = "Ready"
        model.badgeTint = .green
        model.title = "Ready to Install"
        model.subtitle = "Toolbox will relaunch automatically to complete installation"
        model.versionFrom = nil
        model.versionTo = nil
        model.sizeText = nil
        model.releaseNotesURL = nil
        model.progressFraction = 1.0
        model.progressLabel = "Download verified ✓"
        model.secondaryTitle = "Later"
        model.primaryTitle = "Restart & Update"
        resize(width: 540, height: 210, resizable: false)
        present()
    }

    func showInstalling() {
        clearCallbacks()
        model.mode = .installing
        model.badgeText = "Installing"
        model.badgeTint = .blue
        model.title = "Installing Update…"
        model.subtitle = "Toolbox will reopen in a moment"
        model.versionFrom = nil
        model.versionTo = nil
        model.sizeText = nil
        model.releaseNotesURL = nil
        model.progressFraction = 1.0
        model.progressLabel = "Applying update…"
        model.secondaryTitle = nil
        model.primaryTitle = nil
        resize(width: 540, height: 210, resizable: false)
        present()
    }

    func showError(_ message: String, acknowledgement: @escaping () -> Void) {
        clearCallbacks()
        errorAck = acknowledgement
        model.mode = .error
        model.badgeText = "Update Error"
        model.badgeTint = .red
        model.title = "Update Couldn't Complete"
        model.subtitle = "Your current version is unchanged"
        model.versionFrom = nil
        model.versionTo = nil
        model.sizeText = nil
        model.releaseNotesURL = nil
        model.sections = ReleaseNotesParser.parse(text: message, format: "plain-text")
        model.notesSessionID = UUID()
        model.secondaryTitle = nil
        model.primaryTitle = "OK"
        resize(width: 540, height: 256, resizable: false)
        present()
    }

    func dismiss() {
        clearCallbacks()
        handOffFocusBeforeClosing()
        isProgrammaticClose = true
        window.orderOut(nil)
        isProgrammaticClose = false
    }

    private func onPrimary() {
        if let cb = updateReply {
            clearCallbacks()
            cb(.install)
        } else if let cb = readyReply {
            clearCallbacks()
            cb(.install)
        } else if let cb = permReply {
            clearCallbacks()
            cb(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
            dismiss()
        } else if let cb = errorAck {
            clearCallbacks()
            cb()
            dismiss()
        }
    }

    private func onSecondary() {
        if let cb = verifyingCancel {
            clearCallbacks()
            cb()
            dismiss()
        } else if let cb = downloadCancel {
            clearCallbacks()
            cb()
            dismiss()
        } else if let cb = updateReply {
            clearCallbacks()
            cb(.dismiss)
            dismiss()
        } else if let cb = readyReply {
            clearCallbacks()
            cb(.dismiss)
            dismiss()
        } else if let cb = permReply {
            clearCallbacks()
            cb(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
            dismiss()
        }
    }

    func windowWillClose(_ notification: Notification) {
        if isProgrammaticClose { return }
        handOffFocusBeforeClosing()
        if let cb = downloadCancel { clearCallbacks(); cb() }
        else if let cb = updateReply { clearCallbacks(); cb(.dismiss) }
        else if let cb = readyReply { clearCallbacks(); cb(.dismiss) }
        else if let cb = permReply { clearCallbacks(); cb(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false)) }
        else if let cb = errorAck { clearCallbacks(); cb() }
        else if let cb = verifyingCancel { clearCallbacks(); cb() }
        onWindowClosed?()
    }
}
