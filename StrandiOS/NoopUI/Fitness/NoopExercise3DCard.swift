#if os(iOS)
import ExercisePlayer
import StrandTraining
import SwiftUI

// MARK: - The guide's 3D model
//
// An exercise the 3D map names (`Exercise3DMap`) gets a moving model in its guide, from the optional 3D exercises
// download: drag to turn, pinch to zoom, tap a muscle to show only that one. The common mistakes play the wrong
// form where it goes wrong, with the right form a tap away. The player is talktofit's (Packages/ExercisePlayer),
// which needs iOS 18; on iOS 17 and for exercises without a sure match the card is not there at all.

/// The 3D card for one exercise, or nothing.
struct NoopExercise3DCard: View {
    let exercise: TrainingExercise?

    var body: some View {
        if #available(iOS 18.0, *), let exercise, let animation = Exercise3DMap.animationId(for: exercise) {
            NoopExercise3DContent(animationId: animation)
        }
    }
}

@available(iOS 18.0, *)
private struct NoopExercise3DContent: View {
    let animationId: String
    @AppStorage("noop.exercise3D.body") private var bodyRaw = ExerciseSex.male.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @State private var entry: Exercise?
    @State private var missing = false
    @State private var visible = false
    @State private var paused = false
    @State private var mistake: Exercise.Mistake?
    /// With a mistake picked: true plays the wrong form, false the right one at the same place.
    @State private var wrong = true

    private var download: AuraPackDownload { AuraDownloads.shared.exercise3D }
    private var sex: ExerciseSex { ExerciseSex(rawValue: bodyRaw) ?? .male }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.headerToCard) {
            NoopSectionLabel("3D model")
            if download.phase == .ready, let folder = AuraDownloads.shared.exercise3DFolder {
                ready(ExerciseLibrary(folder: folder))
            } else {
                offer
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }

    // MARK: Ready

    @ViewBuilder
    private func ready(_ library: ExerciseLibrary) -> some View {
        Group {
            if let entry {
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    ExercisePlayer(entry, sex: sex, library: library, playing: visible && !paused && scenePhase == .active,
                                   mistake: mistake, wrong: wrong, theme: .dark, accent: NoopHTMLColor.volt)
                        .frame(height: 340)
                        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                        .accessibilityLabel(Text("3D model of \(entry.name)"))
                        .accessibilityHint("Drag to turn, pinch to zoom, tap a muscle to show only that one")
                    controls
                    if !entry.muscles.isEmpty { muscles(entry) }
                    if !entry.mistakes.isEmpty { mistakes(entry) }
                }
            } else if missing {
                note("This exercise isn't in the 3D download on this phone. Delete it in Settings › Your data › Storage and download it again.")
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task(id: animationId) {
            entry = await NoopExercise3DCatalog.entry(animationId, in: library)
            missing = entry == nil
        }
    }

    private var controls: some View {
        HStack(spacing: NoopSpace.xs) {
            NoopChip(title: "Male", isOn: sex == .male) { bodyRaw = ExerciseSex.male.rawValue }
            NoopChip(title: "Female", isOn: sex == .female) { bodyRaw = ExerciseSex.female.rawValue }
            Spacer(minLength: 8)
            NoopChip(title: paused ? "Play" : "Pause", systemImage: paused ? "play.fill" : "pause.fill", isOn: false) {
                paused.toggle()
            }
        }
    }

    /// The muscles the movement works, hardest working first, with how hard each works next to the first.
    private func muscles(_ entry: Exercise) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xxs) {
            Text("Muscles worked").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
            Text(entry.muscles.sorted { $0.share > $1.share }.prefix(6).map(\.name).joined(separator: " · "))
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
        }
    }

    /// The common mistakes: a tap plays the wrong form where it goes wrong; Right form shows it done well there.
    private func mistakes(_ entry: Exercise) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text("Common mistakes").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NoopSpace.xs) {
                    ForEach(entry.mistakes) { item in
                        NoopChip(title: item.label, isOn: mistake == item) {
                            if mistake == item { mistake = nil } else { mistake = item; wrong = true }
                        }
                    }
                }
            }
            if mistake != nil {
                HStack(spacing: NoopSpace.xs) {
                    NoopChip(title: "Wrong form", isOn: wrong) { wrong = true }
                    NoopChip(title: "Right form", isOn: !wrong) { wrong = false }
                }
            }
        }
    }

    // MARK: Not downloaded yet

    private var offer: some View {
        HStack(spacing: NoopSpace.s) {
            Image(systemName: AuraPack.exercise3D.symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text("See it in 3D").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(download.problem ?? String(localized: "One \(AuraPack.exercise3D.sizeText) download for every exercise with a 3D model."))
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(download.problem == nil ? NoopHTMLColor.copy : NoopHTMLColor.red)
            }
            Spacer(minLength: 8)
            AuraPackStatus(download: download)
        }
        .padding(.horizontal, NoopSpace.cardPadding).frame(minHeight: 64)
        .modifier(NoopStackSurface(radius: NoopRadius.card))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            .padding(NoopSpace.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
            .modifier(NoopStackSurface(radius: NoopRadius.card))
    }
}

/// The download's `catalog.json`, read once off the main thread and kept by animation id.
@available(iOS 18.0, *)
@MainActor
private enum NoopExercise3DCatalog {
    private static var entries: [String: Exercise]?
    private static var folder: URL?

    static func entry(_ id: String, in library: ExerciseLibrary) async -> Exercise? {
        if folder != library.folder { entries = nil; folder = library.folder }
        if entries == nil {
            let read = await Task.detached(priority: .userInitiated) { (try? library.exercises()) ?? [] }.value
            entries = Dictionary(read.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return entries?[id]
    }
}
#endif
