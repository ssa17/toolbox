import Combine

/// What the module detail container shows for Dock Click to Minimize besides its settings.
extension DockMinimizeModule {
    var lastErrorPublisher: AnyPublisher<String?, Never>? {
        $lastError.eraseToAnyPublisher()
    }
}
