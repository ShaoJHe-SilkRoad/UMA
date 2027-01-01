import SwiftUI

/// Small still pictures of the posters, to choose by. Drawn one after the
/// other, each once for a theme, and only the small picture is kept.
@MainActor
enum AUVPosterThumbs {
    private static var known: [(key: String, image: CGImage)] = []
    private static var last: Task<CGImage?, Never>?
    /// Something follows a finger: what takes long to draw waits.
    static var isBusy: () -> Bool = { false }

    /// The small pictures of an editor that is closed.
    static func forget() { known = [] }

    static func image(_ key: String, _ size: CGSize, wide: CGFloat, waits: Bool, keeps: Bool, _ content: @escaping () -> some View) async -> CGImage? {
        if let hit = known.first(where: { $0.key == key }) { return hit.image }
        // A slider being moved would have them drawn at every step.
        if waits { try? await Task.sleep(for: .milliseconds(600)) }
        guard !Task.isCancelled else { return nil }
        let before = last, task = Task { @MainActor () -> CGImage? in
            _ = await before?.value
            try? await Task.sleep(for: .milliseconds(12))
            if let hit = known.first(where: { $0.key == key }) { return hit.image }
            guard !Task.isCancelled else { return nil }
            @MainActor func drawn() -> [CGImage] { AUVPosterStore.aside {
                let maker = ImageRenderer(content: content().environment(\.auvThemeMoves, false).frame(width: size.width, height: size.height))
                maker.scale = wide / size.width
                return [maker.cgImage].compactMap { $0 }
            } }
            let name = "poster-thumb/\(key)/\(wide)"
            var image = keeps ? AUVThemeStash.load(name)?.images.first : nil
            if image == nil {
                while isBusy(), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
                guard !Task.isCancelled else { return nil }
                let made = drawn()
                if keeps { AUVThemeStash.save(name, made) }
                image = made.first
            }
            if let image {
                known.append((key, image))
                // Those on the screen hold their own.
                var bytes = known.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
                while known.count > 48 || (bytes > 12_000_000 && known.count > 1) { let old = known.removeFirst().image; bytes -= old.bytesPerRow * old.height }
            }
            return image
        }
        last = task
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}

/// `content` as it is on a page of `size`, scaled to where it is put.
struct AUVPosterThumb<Content: View>: View {
    let key: String
    let size: CGSize
    /// In pixels.
    var wide: CGFloat = 260
    /// On the disk as well: where the key tells everything that is drawn.
    var keeps = false
    @ViewBuilder let content: () -> Content
    @State private var image: CGImage?

    var body: some View {
        Color.primary.opacity(0.06)
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high) } }
            .task(id: key) {
                if let new = await AUVPosterThumbs.image(key, size, wide: wide, waits: image != nil, keeps: keeps, content) { image = new }
            }
    }
}
