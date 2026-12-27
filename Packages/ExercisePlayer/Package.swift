// swift-tools-version: 6.0
import PackageDescription

// The 3D exercise player from talktofit-3d-exercises v2.0.1 (commit af19398), MIT, copied as it is apart from
// one `@available(iOS 18.0, *)` on each type: RealityKit's LowLevelMesh needs iOS 18 and the app still runs on
// iOS 17, so the package says iOS 17 and the app shows the player only where it can run. See NOTICE.md.
let package = Package(
    name: "ExercisePlayer",
    platforms: [.iOS(.v17)],
    products: [.library(name: "ExercisePlayer", targets: ["ExercisePlayer"])],
    targets: [
        .target(name: "ExercisePlayer", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
