import Combine
import SwiftUI

// MARK: - Module detail notices (feature pages upgrade, S2)

/// Follows a module's `lastErrorPublisher` for the module detail container.
@MainActor
final class ModuleLastErrorState: ObservableObject {
    @Published private(set) var message: String?

    private(set) var boundModuleID: String?
    private var cancellable: AnyCancellable?

    /// Subscribes to `module`'s errors. Calling it again for the same module does nothing,
    /// so it is safe from `onAppear`.
    func bind(to module: any ToolboxModule) {
        guard boundModuleID != module.id else { return }
        boundModuleID = module.id
        message = nil
        cancellable = module.lastErrorPublisher?
            .removeDuplicates()
            .sink { [weak self] message in
                self?.message = Self.normalized(message)
            }
    }

    /// Blank errors show nothing.
    static func normalized(_ message: String?) -> String? {
        guard let message else { return nil }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// One neutral line for a module's runtime error (red warning icon, secondary text).
/// Not orange, so it never reads as a permission prompt; the container hides it while a
/// required permission is missing, because the permission banner already explains why.
struct ModuleErrorNotice: View {
    let message: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .toolboxFont(.callout)
                .foregroundStyle(ToolboxTheme.readableAccentText(for: .red))
            Text(message)
                .toolboxFont(.callout)
                .foregroundStyle(Color.primary.opacity(0.82))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(message)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Error: \(message)"))
    }
}
