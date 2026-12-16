import Foundation

/// The `app` field Planet reads to tell which app wrote a document (Planet, myPlanet,
/// myPlanet Lite or myPlanet Lite iOS). Planet's reports group and filter activity by it.
enum PlanetAppIdentity {
    static let fieldName = "app"
    static let appId = "myplanet-lite-ios"
}
