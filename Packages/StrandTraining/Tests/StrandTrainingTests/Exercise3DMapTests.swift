import XCTest
@testable import StrandTraining

/// The 3D map's pairs point at exercises that exist, and the starters most people log have an animation.
final class Exercise3DMapTests: XCTestCase {
    private var everyId: Set<String> { Set(TrainingExerciseLibrary.all.map(\.id)) }

    func testEveryMappedIdIsAnExercise() {
        let known = everyId
        let unknown = Exercise3DMap.mappedIds.subtracting(known)
        XCTAssertTrue(unknown.isEmpty, "Not in any catalogue: \(unknown.sorted().prefix(20))")
    }

    func testAnimationIdsLookLikeTheDownloadsNames() {
        for id in Exercise3DMap.animationIds {
            XCTAssertFalse(id.isEmpty)
            XCTAssertTrue(id.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" }, id)
        }
        XCTAssertGreaterThan(Exercise3DMap.animationIds.count, 300)
    }

    func testCommonStartersHaveTheirOwnAnimation() {
        let expected = ["noop:deadlift": "barbell-deadlift", "noop:back-squat": "barbell-squat",
                        "noop:barbell-bench-press": "barbell-bench-press", "noop:leg-press": "machine-leg-press",
                        "noop:pull-up": "pull-ups", "noop:plank": "front-plank-on-elbows"]
        for (id, animation) in expected {
            guard let exercise = TrainingStarterCatalog.exercises.first(where: { $0.id == id }) else {
                XCTFail("No starter \(id)"); continue
            }
            XCTAssertEqual(Exercise3DMap.animationId(for: exercise), animation, id)
        }
    }

    func testTheLyingLegCurlMachineIsNotTheBodyweightOne() {
        guard let bodyweight = OpenGymExerciseCatalog.exercises.first(where: { $0.id == "og:6108" }) else { return }
        XCTAssertNotEqual(Exercise3DMap.animationId(for: bodyweight), "lying-leg-curl")
    }
}
