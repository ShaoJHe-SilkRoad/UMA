import CoreGraphics
import Foundation

/// What a person takes to a picture-making AI of their own: a fixed text
/// with a few choices in it, and one place for their own words. AUV sends
/// nothing itself.
public struct AUVThemePrompt: Codable, Equatable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable { case keep, pixel, watercolor, cel, clay, flat, own }
    public enum Mood: String, Codable, CaseIterable, Sendable { case automatic, lively, cool, proud, gentle }
    public enum Key: String, Codable, CaseIterable, Sendable { case magenta, green }

    /// 0 keeps to the picture, 5 is made for AUV's small cards.
    public var change = 3
    public var style = Style.keep
    /// A style of one's own: medium, line, colouring, texture.
    public var medium = "", line = "", colouring = "", texture = ""
    public var mood = Mood.automatic
    public var key = Key.magenta
    /// Empty asks for no background at all.
    public var scene = ""
    /// The colours wanted for the card and its page; empty takes them from the character.
    public var colours = ""
    /// Who the character is and what must stay.
    public var wishes = ""
    /// Four moments of every state, so that the character moves.
    public var moves = true
    /// A whole theme on three or four pictures, or everything on one.
    public var isWhole = true
    /// How many pictures of every state.
    public var versions = 2
    /// What it is doing, by agent; empty has AUV's own idea.
    public var actions: [String: String] = [:]
    /// The text as the person rewrote it; the choices then leave it alone.
    public var rewritten: String?

    public init() {}

    enum CodingKeys: String, CodingKey { case change, style, medium, line, colouring, texture, mood, key, scene, colours, wishes, moves, isWhole, versions, actions, rewritten }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ path: WritableKeyPath<Self, Value>) {
            if let value = try? box.decode(Value.self, forKey: key) { self[keyPath: path] = value }
        }
        read(.change, \.change); read(.style, \.style); read(.medium, \.medium); read(.line, \.line)
        read(.colouring, \.colouring); read(.texture, \.texture); read(.mood, \.mood); read(.key, \.key)
        read(.scene, \.scene); read(.colours, \.colours); read(.wishes, \.wishes)
        read(.moves, \.moves); read(.actions, \.actions); read(.isWhole, \.isWhole); read(.versions, \.versions)
        rewritten = try? box.decodeIfPresent(String.self, forKey: .rewritten)
        change = min(5, max(0, change))
        versions = min(2, max(1, versions))
    }

    public func text(_ language: AppLanguage, for agent: String? = nil) -> String { rewritten ?? standard(language, for: agent) }

    /// A photo that is only cut out cannot move.
    var isMoving: Bool { moves && change > 0 }

    func action(for agent: String?, _ zh: Bool) -> String {
        let own = (actions[agent ?? ""] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? Self.idea(for: agent, zh) : own
    }

    /// Every agent is busy with something of its own.
    public static func idea(for agent: String?, _ zh: Bool) -> String {
        switch agent {
        case "codex": zh ? "盘腿坐着，笔记本电脑放在膝盖上打字" : "sitting cross-legged, typing on a laptop on its knees"
        case "claude-code": zh ? "翻阅一本特别厚的书" : "leafing through a very thick book"
        case "gemini": zh ? "竖着拿手机，用拇指往上划" : "holding a phone upright, scrolling with a thumb"
        case "grok": zh ? "横着拿手机打游戏，两个拇指按个不停" : "playing a game on a phone held sideways, both thumbs busy"
        case "antigravity": zh ? "用指尖托着一颗悬浮的小球" : "keeping a small ball floating above a fingertip"
        case "workbuddy": zh ? "拿着笔在记事本上打勾" : "ticking off a list on a notepad"
        case "libtv": zh ? "抱着一桶爆米花看片" : "watching a film with a tub of popcorn"
        case "jimeng": zh ? "拿画笔在小画板上画画" : "painting on a small board"
        default: zh ? "捧着一杯热饮慢慢喝" : "slowly drinking something hot from a mug"
        }
    }

    // MARK: Names

    public static func changeName(_ change: Int, _ zh: Bool) -> String {
        (zh ? ["原图", "补表情", "改姿势", "平衡", "偏适配", "全适配"]
            : ["Original", "Faces only", "New poses", "Balanced", "Closer to AUV", "Made for AUV"])[min(5, max(0, change))]
    }

    public static func changeNote(_ change: Int, _ zh: Bool) -> String {
        (zh ? ["只抠图裁剪，一个像素都不改。这一级不用 AI：直接把照片放进来，AUV 自己抠。",
               "只改眼睛和嘴，其他照原图。", "画风和服装照原图，表情、头和手可以动。", "保留画风，简化细节，五官放大一些。",
               "Q 版大头，只留三个最好认的特征。", "为小卡片重新设计成极简吉祥物。"]
            : ["Cut out and cropped, not one pixel changed. No AI needed: put the photo in and AUV cuts it out.",
               "Only the eyes and mouth change.", "Style and clothes stay; face, head and hands may move.",
               "Keeps the style, simplifies detail, makes the face a little larger.",
               "A big head and the three features people know it by.", "Redesigned as a very simple mascot for small cards."])[min(5, max(0, change))]
    }

    public static func styleName(_ style: Style, _ zh: Bool) -> String {
        switch style {
        case .keep: zh ? "跟随原图" : "As in the picture"
        case .pixel: zh ? "像素" : "Pixel art"
        case .watercolor: zh ? "水彩" : "Watercolour"
        case .cel: zh ? "赛璐璐" : "Cel animation"
        case .clay: zh ? "黏土" : "Clay"
        case .flat: zh ? "极简平面" : "Flat and simple"
        case .own: zh ? "自己写" : "My own"
        }
    }

    public static func moodName(_ mood: Mood, _ zh: Bool) -> String {
        switch mood {
        case .automatic: zh ? "看原图判断" : "Judge from the picture"
        case .lively: zh ? "元气" : "Lively"
        case .cool: zh ? "冷淡" : "Cool"
        case .proud: zh ? "傲娇" : "Proud"
        case .gentle: zh ? "温柔" : "Gentle"
        }
    }

    // MARK: The fixed text

    func styleParts(_ zh: Bool) -> [String] {
        switch style {
        case .keep: []
        case .pixel: zh ? ["16 位主机时代的像素画", "一格宽的深色轮廓，没有抗锯齿", "纯色块，不超过 32 种颜色，不用渐变", "全图只用一种像素大小"]
            : ["pixel art from the 16-bit console era", "a dark outline one cell wide, no anti-aliasing", "solid blocks, no more than 32 colours, no gradients", "one pixel size throughout"]
        case .watercolor: zh ? ["儿童绘本水彩", "柔软的彩铅线", "透明叠色，主色不超过 5 种", "细纸纹"]
            : ["children's book watercolour", "soft coloured-pencil lines", "transparent washes, no more than 5 main colours", "fine paper grain"]
        case .cel: zh ? ["日系动画赛璐璐", "粗细均匀的深色线", "平涂加一层硬边阴影", "干净光滑"]
            : ["Japanese cel animation", "dark lines of even width", "flat colour with one hard-edged shadow", "clean and smooth"]
        case .clay: zh ? ["定格动画的黏土模型", "不描边", "哑光纯色，柔和顶光", "轻微指印"]
            : ["a clay model from a stop-motion film", "no outlines", "matt solid colours, soft light from above", "faint fingerprints"]
        case .flat: zh ? ["扁平矢量插画", "不描边，或只有一种粗细的线", "每个部件一种颜色，没有阴影", "没有纹理"]
            : ["flat vector illustration", "no outlines, or lines of a single width", "one colour for each part, no shadows", "no texture"]
        case .own: [medium, line, colouring, texture]
        }
    }

    private func changeRule(_ zh: Bool) -> String {
        (zh ? ["把参考图里的主角原样抠出来，四个格子都放同一个。不改画风、姿势、表情、比例和颜色，只去掉背景、文字和水印。",
               "保留原图的画风、比例、服装、姿势和视角。只改眼睛和嘴，画出四个状态。",
               "保留原图的画风、比例和服装细节。可以改表情、头的角度和手的位置，裁成半身。",
               "保留原图的画风、配色和服装的主要样式。画成半身，五官放大一些，细碎的花纹和发丝简化。",
               "保留原图的配色和 3 个最好认的特征，其余简化。改成 Q 版，头占贴纸高度的六成以上，轮廓加粗。",
               "只保留原图的配色和最好认的特征，重新设计成极简吉祥物：大头、大眼、几何形体、大色块，缩到 40 像素高也一眼认得出。"]
            : ["Cut the main character out of the reference exactly as it is and put the same one in all four places. Do not change its style, pose, expression, proportions or colours; only remove the background, any text and watermarks.",
               "Keep the reference's style, proportions, clothes, pose and angle. Change only the eyes and mouth to show the four states.",
               "Keep the reference's style, proportions and the details of the clothes. The expression, the tilt of the head and the hands may change. Crop to the upper body.",
               "Keep the reference's style, colours and the main design of the clothes. Show the upper body, make the face a little larger, and simplify fine patterns and strands of hair.",
               "Keep the reference's colours and its 3 most recognisable features; simplify the rest. Use chibi proportions, the head taking at least six tenths of the sticker's height, with a bolder outline.",
               "Keep only the reference's colours and most recognisable features and redesign it as a very simple mascot: big head, big eyes, geometric body, large blocks of colour, recognisable at a glance when 40 pixels tall."])[min(5, max(0, change))]
    }

    func moodRule(_ zh: Bool) -> String {
        switch mood {
        case .automatic: zh ? "先从参考图判断角色的性格，再用这个性格来演" : "First judge the character's personality from the reference, then act the states with it"
        case .lively: zh ? "性格元气外放，动作大" : "Lively and outgoing, with big gestures"
        case .cool: zh ? "性格冷淡慵懒，幅度小，靠眼皮和嘴角区分" : "Cool and languid, with small changes told by the eyelids and the corners of the mouth"
        case .proud: zh ? "性格傲娇，精神好时得意，没电时逞强" : "Proud: smug when full of energy, putting on a brave face when drained"
        case .gentle: zh ? "性格温柔安静，动作轻" : "Gentle and quiet, with light movements"
        }
    }

    public func standard(_ language: AppLanguage, for agent: String? = nil) -> String {
        let zh = language == .simplifiedChinese
        let ground = key == .magenta ? (zh ? "洋红 #FF00FF" : "magenta #FF00FF") : (zh ? "绿色 #00FF00" : "green #00FF00")
        let scene = scene.trimmingCharacters(in: .whitespacesAndNewlines)
        let colours = colours.trimmingCharacters(in: .whitespacesAndNewlines)
        let wishes = wishes.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = []

        parts.append(zh ? "【任务】把第一张附图里的主角，做成一张给程序自动切割的贴纸图。第二张附图是版式模板。\n参考图里如果是同一个角色的几个角度，它们只是参考，以正面为准，每个贴纸只画一个角色。"
            : "[TASK] Turn the main character of the first attached picture into a sticker sheet that a program will cut apart. The second attached picture is the layout template.\nIf the reference shows the same character from several sides, those are only for reference: go by the front view and draw one character in each sticker.")
        parts.append((zh ? "【变化程度 \(change)/5：\(Self.changeName(change, zh))】\n" : "[AMOUNT OF CHANGE \(change)/5: \(Self.changeName(change, zh))]\n") + changeRule(zh))

        if style == .keep || change == 0 {
            parts.append(zh ? "【画风】和参考图完全一样。" : "[STYLE] Exactly as in the reference.")
        } else {
            let names = zh ? ["媒介", "线条", "上色", "质感"] : ["Medium", "Line", "Colouring", "Texture"]
            let lines = zip(names, styleParts(zh).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
                .filter { !$0.1.isEmpty }.map { zh ? "- \($0)：\($1)" : "- \($0): \($1)" }
            var text = (zh ? "【画风】把参考图转换成下面的画风：\n" : "[STYLE] Convert the reference to this style:\n")
                + (lines.isEmpty ? (zh ? "- （还没有填写）" : "- (not filled in yet)") : lines.joined(separator: "\n"))
            if style == .pixel {
                text += zh ? "\n- 每个贴纸高约 60 格，每一格都是一样大的正方形。四个贴纸的格子大小必须完全相同，并对齐到同一张网格"
                    : "\n- Each sticker is about 60 cells tall and every cell is a square of the same size. The cell size must be identical in all four stickers, aligned to one grid"
            }
            parts.append(text)
        }

        if isMoving {
            let top = scene.isEmpty ? "" : zh ? "最上面先画一条占满宽度的横幅，高约图高的 12%：\(scene)。横幅里不画角色。\n" : "At the very top, a banner across the full width, about 12% of the height: \(scene). No character in it.\n"
            parts.append(zh ? "【版式】正方形，分辨率尽量高（4K 最好）。底色是纯\(ground)，平整。\n\(top)前四行是大图，每行四格，共 16 格：每一行是一个状态，从上到下①②③④；每行从左到右是同一个动作的四个瞬间 A、B、C、D。\n第五行是迷你版，矮一半，从左到右四个，对应状态①②③④。\n最下面是一排色块，见【配色】。\n所有格子互不接触，行与行、格与格之间都留出底色。除了角色手里的道具，不要画背景、场景、地面、桌椅和装饰。"
                : "[LAYOUT] Square, at the highest resolution you can (4K is best). The ground is pure \(ground), flat.\n\(top)The first four rows are large, four places in each, 16 in all: every row is one state, ①②③④ from top to bottom; from left to right each row shows four moments A, B, C, D of the same action.\nThe fifth row holds the small versions, half as tall, four from left to right for the states ①②③④.\nA row of colour squares lies at the very bottom, see [COLOURS].\nNothing touches: the ground shows between all rows and places. Apart from what the character holds, draw no background, scene, floor, furniture or ornaments.")
        } else if scene.isEmpty {
            parts.append(zh ? "【版式】正方形，分辨率尽量高。底色是纯\(ground)，平整。两行两列共四个贴纸：左上①，右上②，左下③，右下④。互不接触，头的大小一致，四周留出底色。最下面是一排色块，见【配色】。\n不要画任何背景、场景、地面、桌面、桌沿的线、道具和装饰，只有角色和色块。"
                : "[LAYOUT] Square, at the highest resolution you can. The ground is pure \(ground), flat. Four stickers in two rows and two columns: top left ①, top right ②, bottom left ③, bottom right ④. They do not touch, the heads are the same size, and the ground shows all round. A row of colour squares lies at the very bottom, see [COLOURS].\nDraw no background, scene, floor, table, table edge, props or ornaments: only the character and the squares.")
        } else {
            parts.append(zh ? "【版式】正方形，分辨率尽量高。底色是纯\(ground)，平整。从上到下三行，行与行之间留出底色：\n第一行，横幅，占满宽度，高约四分之一：\(scene)。不画角色。\n第二行，四个贴纸从左到右排开：①②③④，互不接触，头的大小一致。不要桌面和桌沿的线。\n第三行，一排色块，见【配色】。"
                : "[LAYOUT] Square, at the highest resolution you can. The ground is pure \(ground), flat. Three rows from top to bottom with ground between them:\nRow one, a banner across the full width, about a quarter of the height: \(scene). No character in it.\nRow two, four stickers from left to right: ①②③④. They do not touch and the heads are the same size. No table or table edge.\nRow three, a row of colour squares, see [COLOURS].")
        }

        if isMoving {
            let doing = action(for: agent, zh)
            parts.append((zh ? "【动作】角色一直在做一件事：\(doing)。\n【四个状态】角色的精神代表用量还剩多少。\(moodRule(zh))。\n" : "[ACTION] The character is always busy with one thing: \(doing).\n[FOUR STATES] Its energy shows how much is left. \(moodRule(zh)).\n")
                + (zh ? ["① 充足：专心做这件事，坐得直，眼睛全睁看着手里的东西，嘴巴自然闭着", "② 不到一半：还在做，但是走神了，眼睛半睁，一只手托腮，嘴巴闭着放平", "③ 快用完：东西还在手里，人已经困得趴下来，眼皮快合上，嘴巴闭着，明显比①矮", "④ 刚加满：放下手里的事，双手举高欢呼一下，开心地笑"]
                    : ["① Plenty: absorbed in it, sitting upright, eyes open and on the object, mouth closed and relaxed", "② Under half: still at it but drifting off, eyes half open, one hand holding up a cheek, mouth closed and flat", "③ Nearly out: still holding it, but slumped down half asleep, eyelids closing, mouth closed, clearly lower than ①", "④ Just filled up: has put it down and cheers for a moment, both hands raised high, laughing"]).joined(separator: "\n")
                + (zh ? "\n【四个瞬间】同一行的 A、B、C、D 要像从一段循环动画里截出来的：头、身体、衣服、道具的大小和位置完全一样，只有很小的地方在动。A 是基本姿势；B 手或道具动一点；C 再动一点，同时闭眼眨一下；D 动作快做完，接下去能回到 A。幅度要小，不要换姿势，不要改变视角。\n【取景】每一格都要看得见脸、双手和道具：坐着的画到膝盖，站着的画到腰。头放大一些，占格子高度的一半左右，道具在最下面三分之一。前面说的半身，以这里为准。\n【迷你版】同一个角色的 Q 版全身，头占一半以上，手里拿着同样的道具，线条粗，细节少，缩到 28 像素高也认得出表情。\n①②③是平时的样子：闭着嘴，表情平静自然，不要张嘴，不要咧嘴笑。只有④是一瞬间的欢呼，可以大笑。眼睛和嘴都要露出来，道具放在胸口以下，不要挡脸。道具上不要有品牌标志和文字。"
                    : "\n[FOUR MOMENTS] A, B, C and D of a row must look like frames of one looping animation: head, body, clothes and object have exactly the same size and place, and only something small moves. A is the basic pose; in B a hand or the object moves a little; in C a little more, with the eyes closed in a blink; in D the movement is nearly done and leads back to A. Keep it small. Do not change the pose or the angle.\n[FRAMING] Every place shows the face, both hands and the object: down to the knees when sitting, to the waist when standing. Make the head larger, about half of the place's height, with the object in the lowest third. This goes before any cropping asked for above.\n[SMALL VERSIONS] The same character whole, in chibi proportions, the head at least half of it, holding the same object, with bold lines and little detail: its expression must be readable at 28 pixels tall.\n①②③ are its everyday self: mouth closed, face calm and natural, no grin and no open mouth. Only ④, a moment of joy, may laugh. Eyes and mouth must stay visible; the object is held below the chest and never covers the face. No brand marks or words on the object."))
        } else if change > 0 {
            let states = change == 1
                ? (zh ? ["① 充足：眼睛全睁，嘴巴自然闭着", "② 不到一半：眼睛半睁，嘴巴放平", "③ 快用完：眼皮快合上，嘴巴闭着", "④ 刚加满：眼睛笑成弯弧，开心地笑"]
                    : ["① Plenty: eyes open, mouth closed and relaxed", "② Under half: eyes half open, mouth flat", "③ Nearly out: eyelids closing, mouth closed", "④ Just filled up: eyes curved with laughter, a happy laugh"])
                : (zh ? ["① 充足：眼睛全睁，嘴巴自然闭着，身体挺直", "② 不到一半：眼睛半睁，嘴巴放平，一只手托腮", "③ 快用完：眼皮快合上，嘴巴闭着，整个人趴下，下巴贴在手臂上，明显比①矮", "④ 刚加满：双手举高欢呼一下，开心地笑"]
                    : ["① Plenty: eyes open, mouth closed and relaxed, upright", "② Under half: eyes half open, mouth flat, one hand holding up a cheek", "③ Nearly out: eyelids closing, mouth closed, slumped right down with the chin on the arms, clearly lower than ①", "④ Just filled up: cheers for a moment, both hands raised high, laughing"])
            parts.append((zh ? "【四个状态】角色的精神代表用量还剩多少。\(moodRule(zh))。\n" : "[FOUR STATES] The character's energy shows how much is left. \(moodRule(zh)).\n")
                + states.joined(separator: "\n") + (change == 1 ? "" : zh ? "\n四个动作要明显不同，只看轮廓也分得清。" : "\nThe four poses must differ clearly, even as silhouettes.")
                + (zh ? "\n①②③是平时的样子：闭着嘴，表情平静自然，不要张嘴，不要咧嘴笑。只有④是一瞬间的欢呼，可以大笑。眼睛和嘴都要露出来，不要被手、头发或道具挡住。" : "\n①②③ are its everyday self: mouth closed, face calm and natural, no grin and no open mouth. Only ④, a moment of joy, may laugh. Eyes and mouth must stay visible, not covered by hands, hair or props."))
        }

        parts.append(change < 2 ? (zh ? "【朝向】和参考图一样。" : "[FACING] As in the reference.")
            : (zh ? "【朝向】\(isMoving ? "每一格" : "四个贴纸")的脸、视线和身体都朝画面右侧，也就是看图的人的右手边，因为数字在角色的右边。参考图朝左的，要转过来。全部朝向必须一致，②也不例外。"
                : "[FACING] In \(isMoving ? "every place" : "all four stickers") the face, gaze and body point to the right side of the picture, the viewer's right, because the figure stands to the right of the character. If the reference faces left, turn it round. All face the same way, ② included."))
        let source = zh ? (colours.isEmpty ? "从角色的头发、眼睛和衣服里选，彼此协调" : colours) : (colours.isEmpty ? "Take them from the character's hair, eyes and clothes, in harmony with each other" : colours)
        parts.append(zh ? "【配色】最下面居中一排四个一样大的正方形纯色块，边长约为图高的 \(isMoving ? 6 : 8)%，给程序取色。彼此之间、和上面的角色之间都留出底色。从左到右：\n1. 用量条：柔和的浅色，黑字放上去要清楚。不用红色和黄色，那是快用完时的警告色\n2. 卡片底色：接近白色\n3. 页面背景：很浅，带一点角色的色调\n4. 按钮和图标：同一色系里较深、较鲜明的颜色，白字放上去要清楚\n颜色：\(source)。色块里没有渐变、文字和边框。"
            : "[COLOURS] Centred at the very bottom, a row of four squares of the same size, each one solid colour, about \(isMoving ? 6 : 8)% of the picture's height, for a program to read. The ground shows between them and between them and the characters. From left to right:\n1. The usage bar: soft and light, black words must read well on it. No red or yellow: those warn that little is left\n2. The card: close to white\n3. The page behind it: very light, with a touch of the character's colour\n4. Buttons and icons: a deeper, clearer colour of the same family, white words must read well on it\nColours: \(source). No gradients, words or outlines in the squares.")
        parts.append(zh ? "【设定和要求】\(wishes.isEmpty ? "无" : wishes)" : "[CHARACTER AND WISHES] \(wishes.isEmpty ? "none" : wishes)")
        parts.append(zh ? "【必须做到】\n- 没有文字、数字、水印、边框、光晕和投影。\n- 角色身上不要出现和底色接近的颜色，边缘清楚。\n- 我的要求和前面冲突时，以我的要求为准；底色和版式不能改。\n- 之后我说哪里要改，就保持这个版式、底色和色块的位置，只改那一处，重新给出整张图。"
            : "[ALWAYS]\n- No text, numbers, watermarks, frames, glows or drop shadows.\n- Nothing on the character close to the ground colour; clean edges.\n- Where my wishes differ from the above, my wishes win; the ground colour and layout must not change.\n- When I ask for a change later, keep this layout, the ground and the place of the squares, change only that, and give me the whole picture again.")
        return parts.joined(separator: "\n\n")
    }

    /// The second attachment: white busts where the character goes,
    /// and white squares where the colours go.
    public func template() -> CGImage? {
        let side = 2048.0
        guard let c = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: side)
        c.scaleBy(x: 2, y: -2)
        c.setFillColor(key == .magenta ? CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1) : CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        func bust(_ x: Double, _ bottom: Double, _ size: Double) {
            c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            c.fillEllipse(in: CGRect(x: x - size * 0.34, y: bottom - size * 0.96, width: size * 0.68, height: size * 0.68))
            c.addPath(CGPath(roundedRect: CGRect(x: x - size * 0.42, y: bottom - size * 0.36, width: size * 0.84, height: size * 0.36),
                             cornerWidth: size * 0.17, cornerHeight: size * 0.17, transform: nil))
            c.fillPath()
            c.fill(CGRect(x: x - size * 0.42, y: bottom - size * 0.18, width: size * 0.84, height: size * 0.18))
        }
        let hasScene = !scene.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isMoving {
            let top = hasScene ? 126.0 : 0, tall = hasScene ? 168.0 : 198
            if hasScene {
                c.setFillColor(CGColor(srgbRed: 0.85, green: 0.86, blue: 0.88, alpha: 1))
                c.fill(CGRect(x: 28, y: 14, width: 968, height: 100))
            }
            for i in 0..<16 { bust(134 + Double(i % 4) * 252, top + Double(i / 4 + 1) * tall - 4, tall - 26) }
            for i in 0..<4 { bust(134 + Double(i) * 252, top + 4 * tall + 100, 82) }
        } else if !hasScene {
            for (x, bottom) in [(270.0, 440.0), (754, 440), (270, 868), (754, 868)] { bust(x, bottom, 372) }
        } else {
            c.setFillColor(CGColor(srgbRed: 0.85, green: 0.86, blue: 0.88, alpha: 1))
            c.fill(CGRect(x: 28, y: 28, width: 968, height: 256))
            for i in 0..<4 { bust(150 + Double(i) * 242, 800, 220) }
        }
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        for i in 0..<AUVThemeScheme.squares { c.fill(isMoving ? CGRect(x: 302 + Double(i) * 120, y: 942, width: 60, height: 60) : CGRect(x: 272 + Double(i) * 133, y: 916, width: 82, height: 82)) }
        return c.makeImage()
    }
}
