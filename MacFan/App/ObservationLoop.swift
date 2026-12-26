import Foundation
import Observation

/// Runs a closure now, then again each time something it read has changed.
/// Changes made in one turn of the main actor count as one. The loop ends when
/// its owner releases it.
///
/// SwiftUI does this for its views. The status item, the alerts and the haptics
/// are not views, and `Observations` needs macOS 26.
@MainActor
final class ObservationLoop {
    private let update: @MainActor () -> Void

    init(_ update: @escaping @MainActor () -> Void) {
        self.update = update
        run()
    }

    private func run() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            // Called just before the new value lands, hence the next turn.
            Task { @MainActor [weak self] in self?.run() }
        }
    }
}
