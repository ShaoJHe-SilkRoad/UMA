import Foundation

/// What a picture is, by the name of its file: the names AUV writes, and the
/// same said in Chinese or a little differently.
enum AUVThemeNames {
    /// One picture of a theme, or one moment of a moving one.
    enum Found: Equatable { case part(AUVThemeShelf.Part), moment(version: Int, index: Int) }

    static let states = ["plenty", "half", "low", "full", "none"]

    /// Without its ending.
    static func name(_ part: AUVThemeShelf.Part) -> String {
        func state(_ place: Int) -> String {
            let state = place % AUVThemeShelf.states, version = place / AUVThemeShelf.states + 1
            return state == 3 ? "full-\(version)" : "idle-\(states[state])-\(version)"
        }
        switch part {
        case let .pose(place): return state(place)
        case let .strip(place): return state(place) + "-moving"
        case let .mini(index): return "small-\(states[index])"
        case .photo: return "bar"
        case .mark: return "icon"
        case .avatar: return "own-avatar"
        case let .face(index): return "avatar-\(states[index % 4 == 3 ? 4 : index % 4])-\(index / 4 + 1)"
        case let .body(index): return "portrait-\(index + 1)"
        case let .phone(index): return "phone-\(index + 1)-moving"
        }
    }

    static func part(_ file: String) -> Found? {
        let name = (file as NSString).deletingPathExtension.lowercased()
        // Words and numbers, whatever stands between them.
        var words: [String] = [], numbers: [Int] = [], word = ""
        func finish() {
            if let number = Int(word) { numbers.append(number) } else if !word.isEmpty { words.append(word) }
            word = ""
        }
        for c in name {
            let isDigit = c.isASCII && c.isNumber
            guard c.isLetter || isDigit else { finish(); continue }
            if let last = word.last, (last.isASCII && last.isNumber) != isDigit { finish() }
            word.append(c)
        }
        finish()
        /// Short Chinese words have to stand alone: 无 is in many others.
        func has(_ list: String...) -> Bool { list.contains { wanted in wanted.count > 1 && !wanted.first!.isASCII ? name.contains(wanted) : words.contains(wanted) } }
        let version = min(AUVThemeShelf.versions, max(1, numbers.first ?? 1)) - 1, moves = has("moving", "strip")

        if name.contains("phone") || has("dial", "motion", "手机", "表盘", "动图") {
            if moves || numbers.count < 2 && !has("frame") && (numbers.first ?? 1) <= 2 { return .part(.phone(version)) }
            return numbers.count > 1 ? .moment(version: version, index: numbers[1] - 1) : .moment(version: 0, index: (numbers.first ?? 1) - 1)
        }
        if has("portrait", "body", "fullbody", "standing", "立绘", "全身") { return .part(.body(version)) }
        if has("own"), has("avatar") { return .part(.avatar) }
        let state: Int? = has("none", "empty", "zero", "out", "无", "用完了", "没有了") ? 4
            : has("low", "tired", "sleepy", "少", "快用完") ? 2
            : has("half", "medium", "mid", "middle", "中", "一半") ? 1
            : has("plenty", "high", "much", "多", "充足") ? 0
            : has("full", "filled", "fill", "fillup", "cheer", "加满", "回满", "欢呼") ? 3 : nil
        if has("avatar", "face", "head", "头像") {
            guard let state else { return .part(.face(version * 4)) }
            return .part(.face((state == 4 ? 3 : state == 3 ? 0 : state) + version * 4))
        }
        if has("small", "mini", "迷你") { return state.map { .part(.mini($0 == 4 ? 2 : $0)) } }
        if has("bar", "level", "用量条") { return .part(.photo) }
        if has("icon", "图标") { return .part(.mark) }
        guard let state else { return nil }
        let place = state + version * AUVThemeShelf.states
        return .part(moves ? .strip(place) : .pose(place))
    }

    /// The agent a folder is for: "" is everyone's, nil is none AUV knows.
    static func agent(_ folder: String) -> String? {
        let name = folder.lowercased().filter { $0.isLetter || $0.isNumber }
        switch name {
        case "all", "everyone", "default", "全部", "所有": return ""
        case "claude", "claudecode": return "claude-code"
        case "codex", "chatgpt", "openai", "gpt": return "codex"
        case "gemini", "google": return "gemini"
        case "grok", "xai": return "grok"
        case "antigravity": return "antigravity"
        case "workbuddy": return "workbuddy"
        case "libtv": return "libtv"
        case "jimeng", "即梦": return "jimeng"
        default: return nil
        }
    }

    static func folder(_ agent: String) -> String { agent.isEmpty ? "all" : agent == "claude-code" ? "claude" : agent }
}
