import Foundation

/// The bundled tables, decoded once each on first use. `warm()` reads the flight detail's off the main thread
/// once the home is up, so that first decode stays out of the first flight's opening animation and out of the
/// launch.
public enum BundledTables {
    /// Starts reading the two lists the home cannot be built without, each on its own thread, while the launch
    /// opens the cache. Whoever asks for one meanwhile waits for that read instead of starting another.
    public static func prepareLaunch() {
        Task.detached(priority: .userInitiated) { _ = AirportDirectory.bundled() }
        Task.detached(priority: .userInitiated) { _ = ReferenceData.bundled() }
    }

    public static func warm() {
        Task.detached(priority: .utility) {
            _ = DestinationTable.bundled
            _ = LandmarkTable.bundled
            _ = AirlineContacts.bundled
            _ = AirportSizes.bundled
            _ = ConnectionRules.bundled
            _ = RegionNamer.bundled
        }
    }
}
