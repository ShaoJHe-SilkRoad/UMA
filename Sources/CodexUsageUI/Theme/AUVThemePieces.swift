import SwiftUI
import UniformTypeIdentifiers

/// Every picture of a theme in its place: click one to set it alone, drag one
/// onto another to change them round.
struct AUVThemePieces: View {
    @ObservedObject var editor: AUVThemeEditor
    let info: AUVThemeShelf.Info
    let zh: Bool
    /// The room for second pictures, where there are none yet.
    let showsSecond: Bool
    @State private var target: AUVThemeShelf.Part?

    private var theme: AUVTheme { editor.slot.theme }
    private typealias Part = AUVThemeShelf.Part
    private static let order = [0, 1, 2, 4]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Self.order, id: \.self) { state in Text(Self.state(state, zh)).frame(width: Self.wide) }
            }
            .font(AUVType.caption).foregroundStyle(.secondary)
            .padding(.leading, Self.label + 6)
            row(zh ? "待机" : "Calm", Self.order.map { .pose($0) })
            if hasSecond({ if case let .pose(place) = $0 { place > 4 && place != 8 } else { false } }) { row("", Self.order.map { .pose($0 + 5) }) }
            row(zh ? "头像" : "Face", (0..<4).map { .face($0) })
            if hasSecond({ if case let .face(index) = $0 { index > 3 } else { false } }) { row("", (4..<8).map { .face($0) }) }
            named([.pose(3), .pose(8), .body(0), .body(1)])
            // The moving ones only where something shows them.
            named((AUVThemeStore.shared.moreBoard == nil ? [] : [.phone(0), .phone(1)]) + [.photo])
        }
    }

    private static let wide: CGFloat = 66, label: CGFloat = 40

    static func state(_ state: Int, _ zh: Bool) -> String {
        (zh ? ["多", "中", "少", "加满", "无"] : ["Plenty", "Half", "Low", "Full", "None"])[state]
    }

    static func motion(_ zh: Bool) -> String { AUVThemeStore.shared.moreBoard.map { zh ? $0.motion.1 : $0.motion.0 } ?? (zh ? "动图" : "Motion") }

    static func name(_ part: AUVThemeShelf.Part, _ zh: Bool) -> String {
        func number(_ second: Bool) -> String { second ? " 2" : "" }
        switch part {
        case let .pose(place), let .strip(place):
            return (place % 5 == 3 ? state(3, zh) : (zh ? "待机·" : "Calm · ") + state(place % 5, zh)) + number(place > 4)
        case let .face(index): return (zh ? "头像·" : "Face · ") + state(index % 4 == 3 ? 4 : index % 4, zh) + number(index > 3)
        case let .body(index): return (zh ? "全身立绘" : "Whole figure") + number(index > 0)
        case let .phone(index): return motion(zh) + number(index > 0)
        case .photo: return zh ? "用量条背景" : "Bar picture"
        case .mini: return zh ? "迷你版" : "Small version"
        case .mark: return zh ? "图标" : "Icon"
        case .avatar: return zh ? "头像" : "Avatar"
        }
    }

    private func hasSecond(_ isOne: (Part) -> Bool) -> Bool { showsSecond || info.parts.contains(where: isOne) }

    private func row(_ title: String, _ parts: [Part]) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(title).font(AUVType.caption).foregroundStyle(.secondary).frame(width: Self.label, alignment: .leading)
            ForEach(parts, id: \.self) { cell($0) }
        }
    }

    /// These have their names above them.
    private func named(_ parts: [Part]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) { ForEach(parts, id: \.self) { Text(Self.short($0, zh)).frame(width: Self.wide).lineLimit(1).minimumScaleFactor(0.8) } }
                .font(AUVType.caption).foregroundStyle(.secondary)
                .padding(.leading, Self.label + 6)
            row("", parts)
        }
    }

    private static func short(_ part: Part, _ zh: Bool) -> String {
        switch part {
        case let .body(index): (zh ? "全身" : "Whole") + (index > 0 ? " 2" : "")
        case let .phone(index): motion(zh) + (index > 0 ? " 2" : "")
        case .photo: zh ? "用量条" : "Bar"
        default: name(part, zh)
        }
    }

    private func cell(_ part: Part) -> some View {
        let isThere = info.parts.contains(part), isOn = editor.chosen == part, edge = RoundedRectangle(cornerRadius: 8)
        return Button { editor.choose(part) } label: {
            Group {
                if isThere {
                    AUVThemeThumbnail(store: editor.store, art: theme.art, part: part, strip: info.phones?.first { $0 != nil } ?? nil, height: 56)
                        .scaleEffect(x: isTurned(part) ? -1 : 1)
                        .onDrag { NSItemProvider(object: part.file as NSString) }
                } else {
                    Image(systemName: "plus").foregroundStyle(.tertiary)
                }
            }
            .frame(width: Self.wide - 8, height: 56)
            .padding(4)
            .background(Color.accentColor.opacity(target == part ? 0.3 : isOn ? 0.12 : 0), in: edge)
            .overlay(edge.strokeBorder(isOn || target == part ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), lineWidth: isOn ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onDrop(of: [.text], isTargeted: Binding(get: { target == part }, set: { target = $0 ? part : target == part ? nil : target })) { providers in
            guard let one = providers.first else { return false }
            _ = one.loadObject(ofClass: NSString.self) { text, _ in
                let file = text as? String
                Task { @MainActor in
                    if let from = Part.all.first(where: { $0.file == file }), Self.isAlike(from, part) { editor.swap(from, part) }
                }
            }
            return true
        }
        .contextMenu {
            if isThere {
                Menu(zh ? "和这张对换" : "Change Round With") {
                    ForEach(Part.all.filter { Self.isAlike($0, part) && $0 != part && (showsSecond || info.parts.contains($0) || !Self.isSecond($0)) }, id: \.self) { other in
                        Button(Self.name(other, zh)) { editor.swap(part, other) }
                    }
                }
                Button(zh ? "删除" : "Delete", role: .destructive) { editor.remove(part) }
            }
        }
        .help(Self.name(part, zh))
        .accessibilityLabel(Self.name(part, zh))
        .accessibilityValue(isThere ? "" : zh ? "空" : "Empty")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("uma.theme-editor.\(part.file)")
    }

    private func isTurned(_ part: Part) -> Bool {
        switch part {
        case let .pose(place): theme.isTurned(place)
        case .face, .body, .phone: theme.isTurned(part)
        default: false
        }
    }

    private static func isSecond(_ part: Part) -> Bool {
        switch part {
        case let .pose(place): place > 4
        case let .face(index): index > 3
        case let .body(index), let .phone(index): index > 0
        default: false
        }
    }

    /// Only pictures of one kind may change places.
    static func isAlike(_ a: AUVThemeShelf.Part, _ b: AUVThemeShelf.Part) -> Bool {
        switch (a, b) {
        case (.pose, .pose), (.face, .face), (.body, .body), (.phone, .phone): true
        default: false
        }
    }
}

/// A face in its circle, or a whole figure on its line, moved by hand.
struct AUVThemeStage: View {
    @ObservedObject var editor: AUVThemeEditor
    let part: AUVThemeShelf.Part
    let zh: Bool
    @State private var image: CGImage?
    @State private var start: AUVTheme.Place?

    private var theme: AUVTheme { editor.slot.theme }
    private var place: AUVTheme.Place { theme.place(part) }
    private var isFace: Bool { if case .face = part { true } else { false } }
    private var size: CGSize { isFace ? CGSize(width: 116, height: 116) : CGSize(width: 116, height: 190) }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            stage
            VStack(alignment: .leading, spacing: 8) {
                Text(isFace ? (zh ? "拖动头像，把脸放进圆里。" : "Drag the face to the middle of the circle.")
                     : (zh ? "拖动人物，让双脚站在线上。" : "Drag the figure so that its feet stand on the line."))
                    .font(AUVType.caption).foregroundStyle(.secondary)
                slider(zh ? "大小" : "Size", \.zoom, isFace ? 40...300 : 50...150)
                slider(zh ? "左右" : "Sideways", \.x, -50...50)
                slider(zh ? "高低" : "Up or down", \.y, -50...50)
                Button(zh ? "复位" : "Reset") { set(.init(turned: place.turned)) }.controlSize(.small).disabled(place == .init(turned: place.turned))
            }
        }
        .task(id: "\(theme.art) \(part.file)") {
            guard let shelf = editor.store.shelf else { return image = nil }
            var one = shelf.image(theme.art, part)
            if case let .phone(index) = part, let strip = editor.store.info(theme.art)?.phone(index)?.strip, let whole = one { one = AUVThemeStrip(image: whole, count: strip.count, pace: strip.pace).frame(0) }
            image = one?.limited(to: 500)
        }
    }

    private var stage: some View {
        let box = image.map { frame(CGSize(width: $0.width, height: $0.height)) } ?? .zero
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.primary.opacity(0.06))
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .scaleEffect(x: theme.isTurned(part) ? -1 : 1)
                    .frame(width: box.width, height: box.height)
                    .offset(x: box.minX, y: box.minY)
            }
            if !isFace { Rectangle().fill(Color.accentColor.opacity(0.7)).frame(height: 1).offset(y: size.height - 1) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(isFace ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8)))
        .overlay { if isFace { Circle().strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 1) } else { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) } }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1).onChanged { drag in
            let from = start ?? place
            start = from
            var new = from
            new.x = (from.x + drag.translation.width / size.width * 100).rounded()
            new.y = (from.y + drag.translation.height / size.height * 100).rounded()
            set(new)
        }.onEnded { _ in start = nil })
        .accessibilityHidden(true)
    }

    /// As the lists and the main window place it.
    private func frame(_ image: CGSize) -> CGRect {
        guard isFace else { return AUVThemeWhole.stand(image, place, in: size) }
        let side = max(image.width, image.height)
        let area = AUVThemeFace.area(CGRect(x: (image.width - side) / 2, y: image.height - side, width: side, height: side), place), k = size.width / area.width
        return CGRect(x: -area.minX * k, y: -area.minY * k, width: image.width * k, height: image.height * k)
    }

    private func set(_ new: AUVTheme.Place) { editor.edit("place \(part.file)") { $0.placed[part.file] = new.isEven ? nil : new } }

    private func slider(_ title: String, _ path: WritableKeyPath<AUVTheme.Place, Double>, _ range: ClosedRange<Double>) -> some View {
        AUVNotchedSlider(title: title, value: Binding(get: { place[keyPath: path] }, set: { value in
            var new = place
            new[keyPath: path] = value.rounded()
            set(new)
        }), range: range, titleWidth: zh ? 32 : 74, keys: editor.keys)
    }
}

/// One of the pictures, small, read from disk once.
struct AUVThemeThumbnail: View {
    let store: AUVThemeStore
    let art: String
    let part: AUVThemeShelf.Part
    /// How many moments a moving picture has.
    var strip: AUVThemeShelf.Info.Strip?
    var height: CGFloat = 64
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 2).resizable().scaledToFit() } else { Color.clear }
        }
        .frame(height: height)
        .task(id: "\(art)/\(part.file)") {
            image = AUVThemeStash.images("thumb/\(art)/\(part.file)/\(strip?.count ?? 0)/\(height)") {
                autoreleasepool {
                    var one = store.shelf?.image(art, part)
                    if part.isPhone, let strip, let whole = one { one = AUVThemeStrip(image: whole, count: strip.count, pace: strip.pace).frame(0) }
                    return [one?.limited(to: Int(height * 2.2))].compactMap { $0 }
                }
            }.first
        }
    }
}

/// One large picture: what to give the AI, and where to put what it draws.
struct AUVThemeSheetRow: View {
    @ObservedObject var editor: AUVThemeEditor
    let sheet: AUVThemeReader.Sheet
    let number: Int
    let language: AppLanguage
    let isDone: Bool
    @State private var image: CGImage?

    private var zh: Bool { language == .simplifiedChinese }
    private var ask: AUVThemePrompt { editor.store.themes.prompt }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let image { Image(decorative: image, scale: 2).resizable().scaledToFit() } else { Color.clear }
            }
            .frame(width: 44, height: 44)
            .onDrag { editor.templateFile(named: name, ask.template(sheet)) }
            .help(zh ? "模板图，可以直接拖进 AI 的窗口" : "The template. Drag it into the AI's window")
            .accessibilityLabel(zh ? "模板图" : "Template")
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text("\(zh ? "图" : "Picture") \(number)　\(sheet == .phone ? AUVThemePieces.motion(zh) + (zh ? "（可选）" : " (optional)") : AUVThemePrompt.sheetName(sheet, zh))")
                    if isDone { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.green).accessibilityLabel(zh ? "已放入" : "Put in") }
                }
                HStack(spacing: 6) {
                    Button(zh ? "复制提示词" : "Copy Prompt") { editor.copy(ask.text(sheet, language, for: editor.agent)) }
                        .accessibilityIdentifier("uma.settings.themes.copy-\(sheet.rawValue)")
                    Button(zh ? "复制模板图" : "Copy Template") { editor.copy(ask.template(sheet)) }
                    Button(zh ? "放入…" : "Put In…") { editor.choosePicture(sheet) }.disabled(editor.isReading)
                }
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .task(id: "\(ask.key) \(ask.count)") { image = ask.template(sheet)?.limited(to: 100) }
    }

    private var name: String { (zh ? "AUV 模板图 " : "AUV template ") + "\(number)" }
}
