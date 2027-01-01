import CoreGraphics

/// What a large picture was asked to hold, and what came: the words for the
/// AI that drew it. Whatever could be read is put in all the same.
struct AUVThemeShortfall: Equatable, Sendable {
    let sheet: AUVThemeReader.Sheet
    /// Figures found in each row from top to bottom; nil without a plain ground.
    let rows: [Int]?
    /// Colour squares found, where there should be four.
    let squares: Int

    /// Nil where everything is there. One version is as good as two.
    static func of(_ picture: CGImage, as sheet: AUVThemeReader.Sheet, read: AUVThemeReader.Pieces?) -> Self? {
        let picture = picture.limited(to: 2048)
        guard let key = AUVThemeReader.ground(picture), let grid = AUVThemeReader.Grid(picture, key) else { return .init(sheet: sheet, rows: nil, squares: 0) }
        let rows = grid.rows.map { grid.columns($0).count }, squares = grid.squares.count
        let isWhole = switch sheet {
        // Two rows that touch are parted by the reader.
        case .idle: [[4], [4, 4], [2, 2]].contains(rows)
        case .phone: rows == [4, 4] || rows == [8] || rows == [4] && picture.width < picture.height * 7 / 5
        // Two that overlap are told apart by the reader.
        case .body: rows == [1] || rows == [2]
        case .extras: [[1, 4], [2, 4], [1, 4, 4], [2, 4, 4]].contains(rows) && squares == AUVThemeScheme.squares
        }
        return isWhole && read != nil ? nil : .init(sheet: sheet, rows: rows, squares: squares)
    }

    /// Asked for, found, to do: nothing else, and the layout stays.
    func text(_ ask: AUVThemePrompt, _ language: AppLanguage) -> String {
        let zh = language == .simplifiedChinese
        let ground = ask.key == .magenta ? (zh ? "洋红 #FF00FF" : "magenta #FF00FF") : (zh ? "绿色 #00FF00" : "green #00FF00")
        var out = [zh ? "这张图的版式不对，请按下面的要求改，重新给出整张图。角色的长相、服装和画风不变。" : "The layout of this picture is not right. Please correct it as follows and give me the whole picture again. Face, clothes and style stay the same."]
        out.append((zh ? "【要求】" : "[ASKED FOR] ") + ask.layout(sheet, zh))
        if let rows {
            let list = rows.map(String.init).joined(separator: zh ? "、" : ", ")
            var found = rows.isEmpty ? (zh ? "没有分得开的角色" : "no figures that can be told apart")
                : zh ? "\(rows.count) 行，从上到下每行 \(list) 个" : "\(rows.count) row\(rows.count == 1 ? "" : "s"), from top to bottom \(list) in a row"
            if sheet == .extras { found += zh ? "；色块 \(squares) 个" : "; \(squares) colour squares" }
            out.append((zh ? "【现在】" : "[NOW] ") + found + (zh ? "。" : "."))
        } else {
            out.append(zh ? "【现在】底色不是平整的纯\(ground)，程序没法把角色分出来。" : "[NOW] The ground is not one flat \(ground), so the program can't cut the figures out.")
        }
        out.append(zh ? "【改法】整张图的底色都是纯\(ground)，没有渐变和纹理。角色之间、行与行之间都要露出底色，头发、手和道具也不能碰到旁边的格子。一格只画一个角色。"
            : "[HOW] The whole ground is pure \(ground), without gradient or texture. It shows between all figures and all rows: hair, hands and objects must not reach the next place. One character in each place.")
        return out.joined(separator: "\n")
    }
}

extension AUVThemePrompt {
    /// The layout as things that can be counted.
    func layout(_ sheet: AUVThemeReader.Sheet, _ zh: Bool) -> String {
        let two = count == 2
        return switch sheet {
        case .idle: zh ? "\(two ? "2 行，每行 4 个" : "1 行 4 个")，共 \(count * 4) 个角色。" : "\(two ? "2 rows of 4" : "1 row of 4"), \(count * 4) figures in all."
        case .body: zh ? "\(two ? "左右并排 2 个" : "1 个")全身，从头顶到鞋底都在图里。" : "\(two ? "2 whole figures side by side" : "1 whole figure"), from the top of the head to the soles of the shoes."
        case .extras: zh ? "最上面 \(count) 个加满动作；下面头像 \(count) 行，每行 4 个；最下面 1 行 \(AUVThemeScheme.squares) 个纯色方块。"
            : "\(count) cheering at the top; below, \(count) row\(two ? "s" : "") of 4 faces; at the very bottom 1 row of \(AUVThemeScheme.squares) squares in solid colours."
        case .phone: zh ? "2 行，每行 4 个，共 8 个全身。" : "2 rows of 4, 8 whole figures in all."
        }
    }

    /// The last words: what the AI can count before it hands the picture over.
    func check(_ sheet: AUVThemeReader.Sheet, _ zh: Bool) -> String {
        zh ? "【交图前检查】\(layout(sheet, zh))角色之间、行与行之间都露出底色。不符合就先改好再给我。"
            : "[BEFORE YOU HAND IT OVER] Count: \(layout(sheet, zh)) The ground shows between all figures and all rows. If anything differs, correct it first."
    }
}
