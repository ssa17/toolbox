import Combine

/// What the module detail container shows for Finder Enhancer besides its settings.
extension FinderEnhancerModule {
    var lastErrorPublisher: AnyPublisher<String?, Never>? {
        $lastError.eraseToAnyPublisher()
    }
}
