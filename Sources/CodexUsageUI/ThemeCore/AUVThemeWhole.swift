import CoreGraphics

/// The whole figure where there is room for one: which picture, how much of
/// it, and where it stands.
enum AUVThemeWhole {
    /// Lower than this its face would be too small; it is shown to the waist then.
    static let least: CGFloat = 260

    /// `shape` is its width to its height.
    static func isWhole(_ shape: CGFloat, in room: CGSize) -> Bool { min(room.height, room.width / max(0.01, shape)) >= least }

    static func upper(_ image: CGImage) -> CGImage { image.part(0, 0, image.width, max(1, image.height / 2)) ?? image }

    /// It grows a little as it breathes, and nothing of it is to be cut off.
    static let breath: CGFloat = 1.016

    /// On the lower edge, as large as there is room, then as its person set it.
    static func stand(_ figure: CGSize, _ place: AUVTheme.Place, in room: CGSize) -> CGRect {
        let share = figure.width / max(1, figure.height), tall = min(room.height, room.width / share) / breath * CGFloat(place.zoom) / 100, wide = tall * share
        return CGRect(x: (room.width - wide) / 2 + room.width * CGFloat(place.x) / 100, y: room.height - tall + room.height * CGFloat(place.y) / 100, width: wide, height: tall)
    }
}

extension AUVThemeShelf.Info {
    /// The picture for a poster. Close up, it lies down when nearly nothing is
    /// left; the style that shows it from head to sole keeps it standing.
    func poster(_ pick: Pick, body version: Int, style: AUVPosterStyle) -> AUVThemeShelf.Part? {
        let isDown = pick.state == 2 || pick.state == 4, first = pick.state == 4 && !has(4) && !has(9) ? 2 : pick.state
        if pick.state == 3 || (isDown && style != .double), has(first) || has(first + AUVThemeShelf.states), let place = pose(first, pick.version) { return .pose(place) }
        return body(version).map { .body($0) } ?? pose(pick.state, pick.version).map { .pose($0) }
    }

    /// The picture to the waist: the one of its state, or the upper half of
    /// the whole figure where a theme has nothing else.
    func half(_ pick: Pick, body version: Int, moves: Bool) -> AUVThemeShelf.Part? {
        pose(pick.state, pick.version).map { .pose($0) } ?? large(pick, body: version, onPhone: true, moves: moves)
    }

    /// The picture for a large place. It cheers in the one made for that; else
    /// the moving one, where that is wanted, or the whole figure.
    func large(_ pick: Pick, body version: Int, onPhone: Bool, moves: Bool) -> AUVThemeShelf.Part? {
        if pick.state == 3, has(3) || has(3 + AUVThemeShelf.states), let place = pose(3, pick.version) { return .pose(place) }
        if onPhone, moves, let film = phone(version) { return .phone(film.index) }
        if let body = body(version) { return .body(body) }
        if onPhone, let film = phone(version) { return .phone(film.index) }
        return pose(pick.state, pick.version).map { .pose($0) }
    }
}
