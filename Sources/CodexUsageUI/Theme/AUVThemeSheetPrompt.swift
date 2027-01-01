import CoreGraphics
import Foundation

/// The words and the template for each of the large pictures of a whole theme.
/// They share the choices of the one-picture prompt.
extension AUVThemePrompt {
    typealias Sheet = AUVThemeReader.Sheet

    /// One or two pictures of everything.
    var count: Int { min(AUVThemeShelf.versions, max(1, versions)) }

    static func sheetName(_ sheet: Sheet, _ zh: Bool) -> String {
        switch sheet {
        case .idle: zh ? "待机表情" : "Expressions"
        case .body: zh ? "全身立绘" : "Whole figure"
        case .extras: zh ? "加满表情和头像" : "Filled up, and faces"
        case .phone: zh ? "动图" : "Motion"
        }
    }

    func text(_ sheet: Sheet, _ language: AppLanguage, for agent: String? = nil) -> String {
        let zh = language == .simplifiedChinese
        let ground = key == .magenta ? (zh ? "洋红 #FF00FF" : "magenta #FF00FF") : (zh ? "绿色 #00FF00" : "green #00FF00")
        let doing = action(for: agent, zh), two = count == 2
        let wishes = wishes.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = []
        parts.append(zh ? "【任务】把第一张附图里的主角画成一张给程序自动切割的图。第二张附图是版式模板：白色人形的位置换成角色\(sheet == .extras ? "，白色方块的位置换成颜色" : "")。\n参考图里如果是同一个角色的几个角度，以正面为准。一套图里角色的长相、发型、服装和画风必须完全一致。"
            : "[TASK] Draw the main character of the first attached picture on a sheet that a program will cut apart. The second attached picture is the layout template: a character goes where there is a white figure\(sheet == .extras ? ", a colour where there is a white square" : "").\nIf the reference shows the same character from several sides, go by the front view. Face, hair, clothes and style must be exactly the same throughout the set.")
        parts.append((zh ? "【变化程度 \(change)/5：\(Self.changeName(change, zh))】\n" : "[AMOUNT OF CHANGE \(change)/5: \(Self.changeName(change, zh))]\n") + changeRule(for: sheet, zh))
        parts.append(styleRule(zh))

        switch sheet {
        case .idle:
            let rows = two ? (zh ? "两行，每行四格，共 8 格。每一列是一种状态，从左到右①②③④。第一行和第二行是同一种状态的两个不同动作，不要画成一样。" : "Two rows of four, 8 places. Each column is one state, ①②③④ from left to right. The two rows show two different poses of the same states; do not repeat one.")
                : (zh ? "一行四格，从左到右是四种状态①②③④。" : "One row of four, the states ①②③④ from left to right.")
            parts.append((zh ? "【版式】\(two ? "正方形" : "横图，宽是高的两倍")，分辨率尽量高（4K 最好）。底色是纯\(ground)，平整。\n\(rows)\n画到腰，每一格头的大小一致。格与格之间、行与行之间都留出底色，互不接触。" : "[LAYOUT] \(two ? "Square" : "Landscape, twice as wide as high"), at the highest resolution you can (4K is best). The ground is pure \(ground), flat.\n\(rows)\nDown to the waist, all heads the same size. The ground shows between all places and rows; nothing touches."))
            parts.append((zh ? "【四种状态】角色的精神代表用量还剩多少。\(moodRule(zh))。平时在做的事：\(doing)。\n" : "[FOUR STATES] Its energy shows how much is left. \(moodRule(zh)). What it usually does: \(doing).\n")
                + (zh ? ["① 多：精神好，坐得直，眼睛全睁，专心做事", "② 中：还在做，有点走神，眼睛半睁，一只手托腮", "③ 少：困得趴下来，眼皮快合上，明显比①矮", "④ 无：彻底没电，趴着睡着了，眼睛闭上，手里的东西放在一边，比③更低"]
                    : ["① Plenty: lively, upright, eyes open, absorbed in it", "② Half: still at it but drifting off, eyes half open, a hand holding up a cheek", "③ Low: slumped down sleepily, eyelids closing, clearly lower than ①", "④ Nothing left: out of power, fast asleep on its arms, eyes closed, the object put aside, lower still than ③"]).joined(separator: "\n")
                + (zh ? "\n四种状态都闭着嘴，表情平静自然，不要咧嘴笑，不要张嘴。只看轮廓也要分得清。眼睛和嘴都要露出来，不要被手、头发或道具挡住。" : "\nIn all four the mouth is closed and the face calm and natural: no grin, no open mouth. They must differ even as silhouettes. Eyes and mouth stay visible, not covered by hands, hair or objects."))
            parts.append(facing(zh))
        case .body:
            parts.append(zh ? "【版式】\(two ? "正方形" : "竖图，高是宽的两倍")，分辨率尽量高（4K 最好）。底色是纯\(ground)，平整。\n\(two ? "左右并排两个全身立绘，姿势不同，一样高，互不接触。" : "只有一个全身立绘，居中。")\n从头顶到鞋底完整画出来，一点都不裁切；头顶和脚下都留一点底色。人物高度占图高的九成以上。"
                : "[LAYOUT] \(two ? "Square" : "Portrait, twice as high as wide"), at the highest resolution you can (4K is best). The ground is pure \(ground), flat.\n\(two ? "Two whole figures side by side in different poses, equally tall, not touching." : "One whole figure, centred.")\nDrawn complete from the top of the head to the soles of the shoes, nothing cut off, with a little ground above and below. The figure takes more than nine tenths of the height.")
            // A figure that only stands there looks dull once it is shown large.
            parts.append(zh ? "【姿势】要像角色海报：帅气、有张力，不要呆站，不要左右对称。重心压在一条腿上，肩和胯朝相反方向倾斜，身体成一条斜线或 S 形；头发、衣摆、飘带、尾巴被风带起，朝同一个方向扬。镜头略低，微微仰视，离镜头近的手或道具画大一点。\n\(two ? "第一个：侧身站定，回头看向画面右侧，一只手伸向镜头。第二个：拿着平时用的东西，动作幅度大：\(doing)（改成站着的样子）。" : "一只手拿着平时用的东西，动作幅度大：\(doing)（改成站着的样子）。")\n双脚都看得见，站在同一条水平线上。表情冷静自信，闭着嘴。飘起来的部分也算在内，人物宽度不超过格子宽度的九成，不碰到旁边的人物和图的边缘。"
                : "[POSE] Like a character poster: cool and full of tension, neither stiff nor symmetrical. The weight is on one leg, shoulders and hips tilt opposite ways, the body makes a slanting line or an S; hair, hems, ribbons and tail are lifted by the wind, all one way. The camera is a little low, looking slightly up, and a hand or object near it is drawn larger.\n\(two ? "The first stands side-on, looks back to the right of the picture and reaches one hand towards the camera. The second is busy with what it usually does, in a large movement: \(doing) (changed to a standing pose)." : "In one hand is what it usually works with, in a large movement: \(doing) (changed to a standing pose).")\nBoth feet can be seen and stand on one level line. Calm, confident face, mouth closed. With everything that flies, a figure takes no more than nine tenths of its place's width and touches neither the other one nor the edge.")
            parts.append(facing(zh))
        case .extras:
            parts.append((zh ? "【版式】正方形，分辨率尽量高（4K 最好）。底色是纯\(ground)，平整。从上到下：\n上半部分：\(two ? "左右并排两个" : "居中一个")“加满”动作，画到腰，双手举高也不能碰到图的边缘。\n中间：\(two ? "两行头像，每行四个。每一列是一种状态，两行是两个不同的版本" : "一行四个头像")，从左到右①多②中③少④无。\n所有角色互不接触，行与行之间留出底色。" : "[LAYOUT] Square, at the highest resolution you can (4K is best). The ground is pure \(ground), flat. From top to bottom:\nUpper half: \(two ? "two “filled up” poses side by side" : "one “filled up” pose, centred"), down to the waist; raised hands must not touch the edge of the picture.\nBelow: \(two ? "two rows of four faces; each column is one state, the rows are two versions" : "one row of four faces"), ① plenty ② half ③ low ④ nothing left from left to right.\nNo characters touch and the ground shows between the rows.") + squaresPlace(zh))
            parts.append(zh ? "【加满】用量刚刚加满的一瞬间：双手举高欢呼，开心地大笑。\(two ? "两个动作要不同。" : "")"
                : "[FILLED UP] The moment everything is full again: both hands raised high, cheering and laughing.\(two ? " The two poses differ." : "")")
            parts.append(zh ? "【头像】只画头和一点肩膀，脸占格子的七成，所有头像的头一样大，下边缘对齐。缩到 28 像素高也认得出表情：①眼睛全睁②眼睛半睁③眼皮快合上④闭眼睡着。都闭着嘴，表情平静。"
                : "[FACES] Only the head and a little of the shoulders, the face taking seven tenths of its place, all heads the same size on one lower line. The expression must be readable at 28 pixels tall: ① eyes open ② half open ③ eyelids closing ④ asleep, eyes closed. All mouths closed, faces calm.")
            parts.append(facing(zh))
            parts.append(coloursRule(zh))
        case .phone:
            parts.append(zh ? "【版式】正方形，分辨率尽量高（4K 最好）。底色是纯\(ground)，平整。两行，每行四格，共 8 格，按从左到右、从上到下的顺序是同一段循环动画的 8 个瞬间。\n每一格都是从头顶到鞋底完整的全身，站在格子的同一个位置，互不接触，不裁切。"
                : "[LAYOUT] Square, at the highest resolution you can (4K is best). The ground is pure \(ground), flat. Two rows of four, 8 places: eight moments of one looping animation, left to right and top to bottom.\nEvery place shows the whole figure from the top of the head to the soles of the shoes, at the same spot in its place, not touching and not cut off.")
            parts.append(zh ? "【动作】角色站着做：\(doing)（改成站着的样子）。8 格里头、身体、衣服的大小和位置完全一样，双脚不动，只有手、道具、头发和眼睛有很小的变化；第 5 格闭眼眨一下；第 8 格能接回第 1 格。不要换姿势，不要改变视角。闭着嘴，表情平静。"
                : "[ACTION] Standing, it does this: \(doing) (changed to a standing pose). In all 8, head, body and clothes have exactly the same size and place and the feet stay put; only hands, object, hair and eyes change a little; the eyes blink in the 5th; the 8th leads back to the 1st. Do not change the pose or the angle. Mouth closed, face calm.")
            parts.append(facing(zh))
        }
        parts.append(zh ? "【设定和要求】\(wishes.isEmpty ? "无" : wishes)" : "[CHARACTER AND WISHES] \(wishes.isEmpty ? "none" : wishes)")
        parts.append(zh ? "【必须做到】\n- 只有角色\(sheet == .extras ? "和色块" : "")，不要背景、场景、地面、桌椅、文字、数字、水印、边框、光晕和投影。道具上不要有品牌标志。\n- 角色身上不要出现和底色接近的颜色，边缘清楚。\n- 我的要求和前面冲突时，以我的要求为准；底色和版式不能改。\n- 之后我说哪里要改，就保持这个版式，只改那一处，重新给出整张图。"
            : "[ALWAYS]\n- Only the character\(sheet == .extras ? " and the squares" : ""): no background, scene, floor, furniture, words, numbers, watermarks, frames, glows or drop shadows. No brand marks on objects.\n- Nothing on the character close to the ground colour; clean edges.\n- Where my wishes differ from the above, my wishes win; the ground colour and layout must not change.\n- When I ask for a change later, keep this layout, change only that, and give me the whole picture again.")
        parts.append(check(sheet, zh))
        return parts.joined(separator: "\n\n")
    }

    private func changeRule(for sheet: Sheet, _ zh: Bool) -> String {
        // The one-picture words speak of four stickers and of the upper body.
        (zh ? ["保留原图的画风、比例、服装和颜色，一点都不改，只换动作和表情。", "保留原图的画风、比例、服装和颜色，只换动作和表情。", "保留原图的画风、比例和服装细节，动作和表情按下面的要求画。",
               "保留原图的画风、配色和服装的主要样式，五官放大一些，细碎的花纹和发丝简化。", "保留原图的配色和 3 个最好认的特征，其余简化。改成 Q 版大头，轮廓加粗。", "只保留原图的配色和最好认的特征，重新设计成极简吉祥物：大头、大眼、几何形体、大色块。"]
            : ["Keep the reference's style, proportions, clothes and colours untouched; only pose and expression change.", "Keep the reference's style, proportions, clothes and colours; only pose and expression change.", "Keep the reference's style, proportions and the details of the clothes; pose and expression follow the words below.",
               "Keep the reference's style, colours and the main design of the clothes; make the face a little larger and simplify fine patterns and strands of hair.", "Keep the reference's colours and its 3 most recognisable features; simplify the rest, with a big chibi head and a bolder outline.", "Keep only the reference's colours and most recognisable features and redesign it as a very simple mascot: big head, big eyes, geometric body, large blocks of colour."])[min(5, max(0, change))]
    }

    private func styleRule(_ zh: Bool) -> String {
        guard style != .keep else { return zh ? "【画风】和参考图完全一样。" : "[STYLE] Exactly as in the reference." }
        let names = zh ? ["媒介", "线条", "上色", "质感"] : ["Medium", "Line", "Colouring", "Texture"]
        let lines = zip(names, styleParts(zh).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }).filter { !$0.1.isEmpty }.map { zh ? "- \($0)：\($1)" : "- \($0): \($1)" }
        return (zh ? "【画风】把参考图转换成下面的画风：\n" : "[STYLE] Convert the reference to this style:\n") + (lines.isEmpty ? (zh ? "- （还没有填写）" : "- (not filled in yet)") : lines.joined(separator: "\n"))
    }

    private func facing(_ zh: Bool) -> String {
        zh ? "【朝向】脸、视线和身体都微微朝画面右侧，也就是看图的人的右手边。参考图朝左的，要转过来。检查方法：下巴和鼻尖偏向画面右侧；只露出一只耳朵时，那只耳朵在画面左侧。模板图里头上的小尖角就是鼻尖的方向。每一格都一样，头像和加满也一样。"
            : "[FACING] Face, gaze and body turn slightly to the right side of the picture, the viewer's right. If the reference faces left, turn it round. To check: chin and nose are nearer the right side; where only one ear shows, it is on the left side of the picture. The small point on each head in the template is the nose. Every place is the same, faces and cheering ones included."
    }

    private func squaresPlace(_ zh: Bool) -> String { zh ? "\n最下面是一排色块，见【配色】。" : "\nA row of colour squares lies at the very bottom, see [COLOURS]." }

    private func coloursRule(_ zh: Bool) -> String {
        let colours = colours.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = colours.isEmpty ? (zh ? "从角色的头发、眼睛和衣服里选，彼此协调" : "Take them from the character's hair, eyes and clothes, in harmony with each other") : colours
        return zh ? "【配色】最下面居中一排四个一样大的正方形纯色块，边长约为图高的 6%，给程序取色。彼此之间、和上面的角色之间都留出底色。从左到右：1. 用量条：角色最有代表性的颜色，调浅调柔（橙发就用杏橙色，蓝发就用天蓝色），一眼看得出是这个角色，不要灰色，黑字放上去要清楚；2. 卡片底色：接近白色；3. 页面背景：很浅，带一点角色的色调；4. 按钮和图标：同一色系里较深、较鲜明的颜色，白字放上去要清楚。\n颜色：\(source)。色块里没有渐变、文字和边框。"
            : "[COLOURS] Centred at the very bottom, a row of four squares of the same size, each one solid colour, about 6% of the picture's height, for a program to read, with ground between them and above them. From left to right: 1. the usage bar: the character's most typical colour, made lighter and softer (apricot for orange hair, sky blue for blue hair), so that it is recognised at once; no grey, and black words must read well on it; 2. the card: close to white; 3. the page behind it: very light, with a touch of the character's colour; 4. buttons and icons: a deeper, clearer colour of the same family, white words must read well on it.\nColours: \(source). No gradients, words or outlines in the squares."
    }

    /// White figures where the character goes, white squares where the colours go.
    func template(_ sheet: Sheet) -> CGImage? {
        let two = count == 2, size: (w: Double, h: Double) = switch sheet {
        case .idle: two ? (2048, 2048) : (2048, 1024)
        case .body: two ? (2048, 2048) : (1024, 2048)
        case .extras, .phone: (2048, 2048)
        }
        guard let p = AUVThemePixels(Int(size.w), Int(size.h)) else { return nil }
        let c = p.context
        c.translateBy(x: 0, y: size.h)
        c.scaleBy(x: 1, y: -1)
        c.setFillColor(key == .magenta ? CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1) : CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: size.w, height: size.h))
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        func rounded(_ box: CGRect, _ radius: Double) {
            let r = min(radius, box.width / 2, box.height / 2)
            c.addPath(CGPath(roundedRect: box, cornerWidth: r, cornerHeight: r, transform: nil)); c.fillPath()
        }
        /// Head and shoulders, `tall` high above `foot`; lower ones lie down.
        func bust(_ x: Double, _ foot: Double, _ tall: Double, head: Double, arms: Bool = false) {
            c.fillEllipse(in: CGRect(x: x - head / 2, y: foot - tall, width: head, height: head))
            let top = foot - tall + head * 0.9
            rounded(CGRect(x: x - head * 0.68, y: top, width: head * 1.36, height: foot - top), head * 0.3)
            c.fill(CGRect(x: x - head * 0.68, y: foot - (foot - top) / 2, width: head * 1.36, height: (foot - top) / 2))
            nose(x + head / 2, foot - tall + head * 0.55, head)
            if arms { for side in [-1.0, 1] { rounded(CGRect(x: x + side * head * 0.72 - head * 0.11, y: foot - tall, width: head * 0.22, height: head * 1.4), head * 0.11) } }
        }
        /// Shows which way they look.
        func nose(_ x: Double, _ y: Double, _ head: Double) {
            c.beginPath()
            c.move(to: CGPoint(x: x - head * 0.06, y: y - head * 0.16)); c.addLine(to: CGPoint(x: x + head * 0.13, y: y)); c.addLine(to: CGPoint(x: x - head * 0.06, y: y + head * 0.1))
            c.closePath(); c.fillPath()
        }
        func whole(_ x: Double, _ foot: Double, _ tall: Double) {
            let head = tall * 0.17
            c.fillEllipse(in: CGRect(x: x - head / 2, y: foot - tall, width: head, height: head))
            nose(x + head / 2, foot - tall + head * 0.55, head)
            rounded(CGRect(x: x - tall * 0.13, y: foot - tall * 0.85, width: tall * 0.26, height: tall * 0.45), tall * 0.06)
            for side in [-1.0, 1] { rounded(CGRect(x: x + side * tall * 0.062 - tall * 0.05, y: foot - tall * 0.46, width: tall * 0.1, height: tall * 0.46), tall * 0.03) }
        }
        func squares(_ y: Double, _ side: Double) {
            let step = side * 1.9, from = size.w / 2 - step * 1.5 - side / 2
            for i in 0..<AUVThemeScheme.squares { c.fill(CGRect(x: from + Double(i) * step, y: y, width: side, height: side)) }
        }
        switch sheet {
        case .idle:
            let rows = two ? 2 : 1, tall = [800.0, 730, 550, 460]
            for row in 0..<rows { for i in 0..<4 { bust(256 + Double(i) * 512, two ? 940 + Double(row) * 1000 : 940, tall[i], head: 320) } }
        case .body:
            for i in 0..<count { whole(two ? 512 + Double(i) * 1024 : 512, 2000, 1920) }
        case .extras:
            for i in 0..<count { bust(two ? 512 + Double(i) * 1024 : 1024, 900, 820, head: 380, arms: true) }
            for row in 0..<count { for i in 0..<4 { bust(256 + Double(i) * 512, two ? 1360 + Double(row) * 440 : 1560, two ? 380 : 520, head: two ? 270 : 370) } }
            squares(two ? 1880 : 1780, two ? 100 : 120)
        case .phone:
            for i in 0..<8 { whole(256 + Double(i % 4) * 512, 1000 + Double(i / 4) * 1016, 940) }
        }
        return p.image
    }
}
