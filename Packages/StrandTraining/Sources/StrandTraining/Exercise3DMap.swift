import Foundation

/// Which animation of the optional 3D exercises download shows an exercise. The download is the `data` folder of
/// talktofit-3d-exercises v2.0.1 (MIT); `exercise-3d-map.json` names, for each Aura exercise that has one, the
/// animation of the same movement on the same equipment. The pairs were matched by name and equipment, then
/// checked by hand, so an exercise without a sure match has none rather than a near one.
public enum Exercise3DMap {
    /// The animation id (`catalog.json`'s `id`) for this exercise, or nil. Its own id first; then, for one the
    /// map doesn't name, another exercise filed under the same catalogue number, since one number is one movement.
    public static func animationId(for exercise: TrainingExercise) -> String? {
        if let id = table.map[exercise.id] { return id }
        return ExerciseMediaPolicy.bundledId(for: exercise).flatMap { table.byNumber[$0] }
    }

    /// Every exercise id the map names, for tests.
    static var mappedIds: Set<String> { Set(table.map.keys) }
    /// Every animation the map uses, for tests and for building a smaller download.
    public static var animationIds: Set<String> { Set(table.map.values) }

    private struct Table: Decodable {
        let map: [String: String]
        /// The ExerciseDB and openGym entries by their catalogue number.
        var byNumber: [String: String] = [:]

        enum CodingKeys: String, CodingKey { case map }

        static let shared: Table = {
            guard let url = Bundle.module.url(forResource: "exercise-3d-map", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  var table = try? JSONDecoder().decode(Table.self, from: data) else {
                return Table(map: [:])
            }
            for (id, animation) in table.map.sorted(by: { $0.key < $1.key }) {
                for prefix in ["exdb:", "og:"] where id.hasPrefix(prefix) {
                    let number = String(id.dropFirst(prefix.count))
                    if table.byNumber[number] == nil { table.byNumber[number] = animation }
                }
            }
            return table
        }()
    }

    private static var table: Table { Table.shared }
}
