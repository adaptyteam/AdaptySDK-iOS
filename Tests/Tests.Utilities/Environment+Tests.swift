@testable import Adapty

extension Environment {
    // A second async initialization could overwrite EnvironmentMetaTests' temporary snapshot.
    static let initialTestEnvironment = Task { await Environment.instance }
}
