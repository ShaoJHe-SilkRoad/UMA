import SwiftUI

/// Always at the top of the editor: which theme this is, and Save.
struct AUVThemeHeader: View {
    @ObservedObject var editor: AUVThemeEditor
    @ObservedObject private var store: AUVThemeStore
    @State private var name = ""
    @State private var author = ""
    private let zh: Bool

    init(editor: AUVThemeEditor, zh: Bool) {
        self.editor = editor
        store = editor.store
        self.zh = zh
    }

    var body: some View {
        let worn = editor.worn, isChanged = store.themes.isChanged
        HStack(spacing: 8) {
            Text(worn?.name ?? (zh ? "还没保存的主题" : "Unsaved theme")).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            if worn != nil {
                Text(isChanged ? (zh ? "已改动" : "Changed") : (zh ? "已保存" : "Saved")).font(AUVType.caption).foregroundStyle(.secondary).fixedSize()
            }
            if let worn { AUVThemePlaceLine(editor: editor, saved: worn, place: store.places[worn.id], zh: zh) }
            Spacer(minLength: 8)
            Button(zh ? "保存" : "Save") { editor.save() }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!store.hasOwn || (worn != nil && !isChanged))
                .accessibilityIdentifier("uma.theme-editor.save")
            Menu {
                Button(zh ? "另存为…" : "Save As…") { editor.saveAs() }.disabled(!store.hasOwn)
                Button(zh ? "打开主题文件…" : "Open Theme File…") { editor.choosePicture() }
                Divider()
                Button(zh ? "这套恢复默认" : "Reset This Theme") { editor.edit { $0 = AUVTheme() } }
                    .disabled(editor.slot.mode != .own || editor.slot.theme == AUVTheme())
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(zh ? "更多" : "More")
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .onAppear { editor.isChinese = zh }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.readPlaces() }
        .onChange(of: editor.asksForName) { _, asks in
            guard asks else { return }
            name = zh ? "我的主题" : "My theme"
            author = store.themes.author
        }
        .alert(zh ? "给主题起个名字" : "Name this theme", isPresented: $editor.asksForName) {
            TextField(zh ? "名字" : "Name", text: $name)
            TextField(zh ? "作者（可以不填）" : "Made by (optional)", text: $author)
            Button(zh ? "保存" : "Save") { editor.save(as: name, author: author) }.disabled(AUVSavedTheme.clean(name).isEmpty)
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        } message: {
            Text(zh ? "全部智能体的主题会存成一套。名字和作者会写进主题文件，发给别人时能看到。"
                 : "The themes of all agents are kept as one. Name and maker go into the theme's file and are seen by whoever gets it.")
        }
    }
}

/// Where a theme is saved. A click shows it in the Finder.
private struct AUVThemePlaceLine: View {
    let editor: AUVThemeEditor
    let saved: AUVSavedTheme
    let place: URL?
    let zh: Bool

    private var words: String {
        guard let place else { return zh ? "AUV 主题库" : "AUV's theme library" }
        let folder = place.deletingLastPathComponent()
        return FileManager.default.componentsToDisplay(forPath: folder.path)?.last ?? folder.lastPathComponent
    }

    var body: some View {
        Button { editor.reveal(saved) } label: {
            HStack(spacing: 3) {
                Image(systemName: "folder")
                Text(words).lineLimit(1).truncationMode(.middle)
            }
            .font(AUVType.caption).foregroundStyle(.secondary).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(place?.path ?? (zh ? "在访达中显示" : "Show in Finder"))
        .accessibilityLabel((zh ? "在访达中显示：" : "Show in Finder: ") + words)
        .accessibilityIdentifier("uma.theme-editor.place")
    }
}

/// The kept themes. A click puts one on.
struct AUVThemeLibraryPane: View {
    @ObservedObject var editor: AUVThemeEditor
    @ObservedObject private var store: AUVThemeStore
    @State private var renamed: AUVSavedTheme?
    @State private var name = ""
    private let zh: Bool

    init(editor: AUVThemeEditor, zh: Bool) {
        self.editor = editor
        store = editor.store
        self.zh = zh
    }

    var body: some View {
        SettingsPaneSection(title: zh ? "我的主题" : "My Themes", footer: zh
            ? "点一下就整套换上，⌘Z 撤回。朋友发来的 .auvtheme 文件，双击或拖进来就能用；把自己的主题拖出去就能发给别人。"
            : "A click puts the whole theme on; ⌘Z takes it back. Double-click a friend's .auvtheme file or drag it in here. Drag one of yours out to send it.") {
            if let note = editor.note, note == .opened || note == .notATheme || note == .notSaved || note == .fileNotSaved {
                if note.isProblem {
                    Label(note.text(zh), systemImage: "exclamationmark.triangle.fill").font(AUVType.caption).foregroundStyle(.orange)
                } else {
                    Text(note.text(zh)).font(AUVType.caption).foregroundStyle(.secondary)
                }
            }
            if store.kept.isEmpty {
                Text(zh ? "还没有保存的主题。做好一套后点上面的“保存”。" : "Nothing kept yet. Make a theme, then press Save above.").foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 14) {
                    ForEach(store.kept) { tile($0) }
                }
                .padding(.vertical, 4)
            }
            HStack(spacing: 8) {
                Button(zh ? "打开主题文件…" : "Open Theme File…") { editor.choosePicture() }
                Button(zh ? "做一套新的" : "Make a New One") { editor.tab = .make }
                Spacer(minLength: 0)
            }
        }
        .alert(zh ? "改名" : "Rename", isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }), presenting: renamed) { saved in
            TextField(zh ? "名字" : "Name", text: $name)
            Button(zh ? "改名" : "Rename") { editor.rename(saved, to: name) }.disabled(AUVSavedTheme.clean(name).isEmpty)
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
        }
    }

    private func title(_ saved: AUVSavedTheme) -> String {
        saved.isPrevious ? (zh ? "换之前的样子" : "What you had before") : saved.name.isEmpty ? (zh ? "没有名字" : "No name") : saved.name
    }

    private func tile(_ saved: AUVSavedTheme) -> some View {
        let isOn = store.isWorn && store.themes.saved?.id == saved.id
        return VStack(alignment: .leading, spacing: 5) {
            Button { editor.apply(saved) } label: {
                AUVSavedThemePicture(library: store.library, saved: saved)
                    .overlay {
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.12)), lineWidth: isOn ? 2.5 : 0.5)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onDrag { editor.dragged(saved) }
            .accessibilityLabel((zh ? "换上：" : "Put on ") + title(saved))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title(saved)).font(.system(size: 12.5, weight: isOn ? .semibold : .regular)).lineLimit(1)
                    if !saved.isPrevious { AUVThemePlaceLine(editor: editor, saved: saved, place: store.places[saved.id], zh: zh) }
                    if !saved.author.isEmpty { Text(saved.author).font(AUVType.caption).foregroundStyle(.secondary).lineLimit(1) }
                    ForEach(saved.credits ?? [], id: \.self) { credit in
                        let name = AUVThemeCredit(artist: credit.artist).line(zh)
                        if let link = credit.link { Link(name, destination: link).font(AUVType.caption).lineLimit(1).help(link.absoluteString) }
                        else if !credit.artist.isEmpty { Text(name).font(AUVType.caption).foregroundStyle(.secondary).lineLimit(1) }
                        if !credit.terms.isEmpty { Text(credit.terms).font(AUVType.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }
                }
                Spacer(minLength: 0)
                Menu { actions(saved) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel((zh ? "更多：" : "More: ") + title(saved))
            }
        }
        .contextMenu { actions(saved) }
    }

    @ViewBuilder private func actions(_ saved: AUVSavedTheme) -> some View {
        Button(zh ? "整套换上" : "Put On") { editor.apply(saved) }
        Menu(zh ? "只给一个智能体" : "For One Agent Only") {
            ForEach(AUVThemeBoard.agents, id: \.self) { agent in
                Button(ProviderProductID.allCases.first { AUVThemeSet.key($0.rawValue) == agent }?.displayName(in: zh ? .simplifiedChinese : .english) ?? agent) {
                    editor.apply(saved, to: agent)
                }
            }
        }
        if !saved.isPrevious {
            Divider()
            Button(zh ? "改名…" : "Rename…") {
                name = saved.name
                renamed = saved
            }
            Button(zh ? "存为文件…" : "Save as File…") { editor.export(saved) }
            Button(zh ? "在访达中显示" : "Show in Finder") { editor.reveal(saved) }
        }
        Divider()
        Button(zh ? "移到废纸篓" : "Move to Trash", role: .destructive) { editor.remove(saved) }
    }
}

private struct AUVSavedThemePicture: View {
    let library: AUVThemeLibrary?
    let saved: AUVSavedTheme
    @State private var image: CGImage?

    var body: some View {
        Color.primary.opacity(0.06)
            // Not by its width: see the test board's.
            .frame(height: 102)
            .overlay { if let image { Image(decorative: image, scale: 2).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .task(id: "\(saved.id) \(saved.date.timeIntervalSince1970)") { image = library?.preview(saved.id) }
    }
}
