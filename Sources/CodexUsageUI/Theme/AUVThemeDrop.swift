import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A picture or theme file on a pasteboard, in the ways apps and browsers
/// hand one over: as a file, as the picture itself, as a file they still have
/// to write, or inside a piece of web page.
@MainActor
struct AUVDraggedPicture {
    enum Failure: Error { case nothing, onlyALink }

    /// The picture itself, or the file it is in.
    enum Piece: Equatable, Sendable { case data(Data), file(URL) }

    private var files: [URL] = []
    private var data: [Data] = []
    private var promises: [NSFilePromiseReceiver] = []
    private var hasLink = false

    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff, .html, .URL]
        + [UTType.jpeg, .heic, .webP, .gif, .image].map { .init($0.identifier) }
        + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }

    init(_ board: NSPasteboard) {
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let wanted = files.filter(Self.isWanted)
        self.files = wanted.isEmpty ? Array(files.prefix(1)) : wanted
        promises = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        let types = board.types ?? [], items = board.pasteboardItems ?? []
        // Several pictures lie there one by one; the board itself has only the first.
        if items.count > 1 { data = items.compactMap { item in Self.best(item.types).flatMap(item.data) } }
        if data.count < 2 { data = (Self.best(types).flatMap(board.data) ?? board.string(forType: .html).flatMap(Self.inside)).map { [$0] } ?? data }
        hasLink = types.contains(.URL) || types.contains(.html)
    }

    /// PNG before the rest: it alone surely keeps a clear ground.
    private static func best(_ types: [NSPasteboard.PasteboardType]) -> NSPasteboard.PasteboardType? {
        types.first { $0.rawValue == UTType.gif.identifier } ?? types.first { $0 == .png } ?? types.first { UTType($0.rawValue)?.conforms(to: .image) == true }
    }

    /// Something that could be a picture; the last word is had on reading it.
    var isPromising: Bool { files.first.map(Self.isWanted) ?? (!data.isEmpty || !promises.isEmpty || hasLink) }

    private static func isWanted(_ url: URL) -> Bool {
        [AUVThemeEditor.fileExtension, "zip"].contains(url.pathExtension.lowercased()) || isFolder(url) || UTType(filenameExtension: url.pathExtension).map { $0.conforms(to: .image) || $0.conforms(to: .movie) } == true
    }

    static func isFolder(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }

    /// All that came along, one at least.
    func read() async throws -> [Piece] {
        if !files.isEmpty { return files.map { .file($0) } }
        var received: [Piece] = []
        for promise in promises.prefix(8) { if let file = await Self.receive(promise) { received.append(.file(file)) } }
        if !received.isEmpty { return received }
        if !data.isEmpty { return data.map { .data($0) } }
        // AUV fetches nothing from the web, so a link alone is not enough.
        throw hasLink ? Failure.onlyALink : Failure.nothing
    }

    private static func receive(_ promise: NSFilePromiseReceiver) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("auv-drop-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        let once = Once()
        return await withCheckedContinuation { answer in
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: OperationQueue()) { url, error in
                once.run { answer.resume(returning: error == nil ? url : nil) }
            }
            // An app that never writes it must not leave the editor waiting.
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) { once.run { answer.resume(returning: nil) } }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var isDone = false
        func run(_ body: () -> Void) {
            lock.lock()
            defer { lock.unlock() }
            if !isDone { isDone = true; body() }
        }
    }

    /// `<img src="data:image/png;base64,…">`
    static func inside(_ html: String) -> Data? {
        guard html.utf8.count < 60_000_000, let start = html.range(of: "data:image/"),
              let comma = html[start.upperBound...].firstIndex(of: ","), html[start.upperBound..<comma].hasSuffix(";base64") else { return nil }
        let words = html[html.index(after: comma)...].prefix { !"\"')> ".contains($0) }
        return Data(base64Encoded: String(words), options: .ignoreUnknownCharacters)
    }
}

/// Catches what is dragged over a view; clicks go through to what is beneath.
struct AUVPictureCatcher: NSViewRepresentable {
    @Binding var isOver: Bool
    let take: (AUVDraggedPicture) -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) {
        view.isOver = { isOver = $0 }
        view.take = take
    }

    final class Catcher: NSView {
        var isOver: (Bool) -> Void = { _ in }
        var take: (AUVDraggedPicture) -> Void = { _ in }

        override init(frame: NSRect) {
            super.init(frame: frame)
            registerForDraggedTypes(AUVDraggedPicture.types)
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
            // The template dragged out of the editor is not meant for it.
            guard sender.draggingSource == nil, AUVDraggedPicture(sender.draggingPasteboard).isPromising else { return [] }
            isOver(true)
            return .copy
        }
        override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { sender.draggingSource == nil ? .copy : [] }
        override func draggingExited(_ sender: (any NSDraggingInfo)?) { isOver(false) }
        override func draggingEnded(_ sender: any NSDraggingInfo) { isOver(false) }
        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            isOver(false)
            let picture = AUVDraggedPicture(sender.draggingPasteboard)
            guard picture.isPromising else { return false }
            take(picture)
            return true
        }
    }
}

/// An agent's page takes a picture too: dropped there, it becomes that
/// agent's theme at once.
public struct AUVAgentPictureDrop: ViewModifier {
    let agent, name: String
    let isOn: Bool
    let language: AppLanguage
    @StateObject private var editor = AUVThemeEditor()
    @State private var isOver = false
    @State private var isShown = false
    /// Whose page it was dropped on.
    @State private var dropped: (agent: String, name: String) = ("", "")

    public init(agent: String, name: String, isOn: Bool, language: AppLanguage) {
        self.agent = AUVThemeSet.key(agent)
        self.name = name
        self.isOn = isOn
        self.language = language
    }

    private var zh: Bool { language == .simplifiedChinese }

    public func body(content: Content) -> some View {
        content
            .overlay { if isOn { AUVPictureCatcher(isOver: $isOver, take: take) } }
            .overlay { if isOver { AUVDropTarget(text: zh ? "松手，给 \(name) 换上新主题" : "Drop to give \(name) a new theme") } }
            .overlay(alignment: .bottom) { if editor.isReading || isShown { answer.padding(.bottom, 44) } }
            .onChange(of: agent) { isShown = false }
            .task(id: isShown) {
                guard isShown else { return }
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { isShown = false }
            }
    }

    private func take(_ picture: AUVDraggedPicture) {
        // Not while another one is read: that one's answer would go astray.
        guard !editor.isReading else { return }
        editor.agent = agent
        dropped = (agent, name)
        isShown = false
        let aim = editor.aim
        Task {
            await editor.take(picture, for: aim)
            isShown = true
        }
    }

    private var answer: some View {
        HStack(spacing: 10) {
            if editor.isReading {
                ProgressView().controlSize(.small)
                Text(zh ? "正在切图…" : "Cutting it up…")
            } else if let note = editor.note {
                Text(note.isAnswer ? (zh ? "已给 \(dropped.name) 换上" : "\(dropped.name) wears it now") : note.text(zh))
                if note.isAnswer {
                    Button(zh ? "撤销" : "Undo") {
                        editor.store.undo()
                        isShown = false
                    }
                    Button(zh ? "调整…" : "Adjust…") {
                        isShown = false
                        editor.store.showEditorFor(dropped.agent)
                    }
                } else {
                    Button(zh ? "好" : "OK") { isShown = false }
                }
            }
        }
        .font(.system(size: 13))
        .controlSize(.small)
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uma.agent.picture-drop")
    }
}

struct AUVDropTarget: View {
    let text: String

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Color.accentColor, lineWidth: 3)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                Text(text).font(.system(size: 17, weight: .semibold))
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
            }
            .padding(6)
            .allowsHitTesting(false)
    }
}
