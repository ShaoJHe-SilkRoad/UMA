import SwiftUI

/// Settings › Simulator: a made-up situation, played on the Desktop Assistant.
struct SimulatorPane: View {
    @ObservedObject var simulator = UsageSimulator.shared
    let language: AppLanguage
    /// Nil is the person's own look.
    var look: AUVLook? = .standard
    var chooseLook: (AUVLook?) -> Void = { _ in }

    var body: some View {
        Group {
            SettingsPaneSection(
                title: localized("Right Now", "马上试"),
                footer: localized("The buttons are for all agents at once. Click cards to choose only some of them. The look is AUV’s own and stays as you set it here.",
                                  "按钮对全部智能体一起生效。点卡片可以只选其中几个。外观改的是整个 AUV，关掉模拟后也保留。")
            ) {
                Picker(localized("Look", "外观"), selection: Binding(get: { look }, set: chooseLook).afterUpdate) {
                    Text(localized("Standard", "标准")).tag(AUVLook?.some(.standard))
                    Text(localized("Wabi-sabi", "侘寂")).tag(AUVLook?.some(.wabiSabi))
                    Text(localized("Brutalist", "粗野主义")).tag(AUVLook?.some(.brutalist))
                    Text(localized("Me", "我")).tag(AUVLook?.none)
                }
                .auvSegmentedStyle()
                .accessibilityIdentifier("uma.settings.simulator.look")
                board
                HStack(spacing: 8) {
                    Button(localized("Fill Up", "加满")) { simulator.fill() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("uma.settings.simulator.fill")
                    Button("−10") { simulator.add(-10) }.accessibilityLabel(localized("Use 10 percent", "用掉百分之十"))
                    Button("+10") { simulator.add(10) }.accessibilityLabel(localized("Give back 10 percent", "加回百分之十"))
                    Button(localized("Refresh, No Change", "刷新，数值没变")) { simulator.refreshUnchanged() }
                    Spacer(minLength: 0)
                    if !simulator.chosen.isEmpty {
                        Button(localized("Choose All", "全选")) { simulator.chosen = [] }.buttonStyle(.borderless)
                    }
                }
            }
            SettingsPaneSection(
                title: localized("Play", "播放"),
                footer: localized(
                    "Only the Desktop Assistant shows it. Your real readings go on underneath and come back when you turn this off or quit AUV. Refresh All in the assistant's right-click menu plays it too.",
                    "只在桌面助手里显示。真实读数照常进行，关掉模拟或退出 AUV 就回来。在桌面助手上右键选“全部刷新”也能播放。"
                )
            ) {
                Toggle(localized("Show Simulated Agents", "显示模拟的智能体"),
                       isOn: Binding(get: { simulator.isOn }, set: simulator.setOn))
                    .accessibilityIdentifier("uma.settings.simulator.on")
                Toggle(localized("Repeat", "循环播放"), isOn: $simulator.simulation.loops)
                    .accessibilityIdentifier("uma.settings.simulator.loops")
                HStack {
                    Button(simulator.isPlaying ? localized("Stop", "停止") : localized("Play", "播放")) {
                        simulator.isPlaying ? simulator.stop() : simulator.start()
                    }
                    .accessibilityIdentifier("uma.settings.simulator.play")
                    Spacer()
                    Button(localized("Back to the Example", "恢复示例")) { simulator.simulation = .sample }
                        .disabled(simulator.simulation == .sample)
                }
            }
            SettingsPaneSection(title: localized("Agents at the Start", "开始时的智能体")) {
                ForEach(simulator.simulation.agents) { agentRow(simulator.row(\.agents, $0)) }
                Menu(localized("Add Agent", "添加智能体")) {
                    ForEach(ProviderProductID.allCases) { provider in
                        Button(provider.displayName) { add(provider) }
                    }
                    Divider()
                    Button(localized("Made Up…", "自己起名…")) { add(nil) }
                }
                .fixedSize()
                .disabled(simulator.simulation.agents.count >= 8)
                .accessibilityIdentifier("uma.settings.simulator.add-agent")
            }
            SettingsPaneSection(title: localized("What Happens", "发生什么")) {
                ForEach(simulator.simulation.events) { eventRow(simulator.row(\.events, $0)) }
                Button(localized("Add Event", "添加一条")) {
                    let last = simulator.simulation.times.last ?? 0
                    simulator.simulation.events.append(.init(after: last + 2, amount: 50))
                }
                .disabled(simulator.simulation.events.count >= 12)
                .accessibilityIdentifier("uma.settings.simulator.add-event")
            }
        }
        .onAppear { simulator.language = language }
        .onChange(of: language) { simulator.language = language }
    }

    // MARK: Right now

    private var board: some View {
        let size = CGSize(width: 176, height: 44)
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(Array(zip(simulator.live, simulator.board)), id: \.0.id) { agent, card in
                let isChosen = simulator.chosen.isEmpty || simulator.chosen.contains(agent.id)
                Button { choose(agent.id) } label: {
                    UsageGaugeCard(reading: card.gauge ?? .make(fiveHour: nil, sevenDay: nil), providerID: agent.cardID, size: size, primaryResetText: "", secondaryText: "")
                        .opacity(isChosen ? 1 : 0.35)
                        .overlay {
                            if simulator.chosen.contains(agent.id) {
                                RoundedRectangle(cornerRadius: 14, style: .continuous).inset(by: -3).strokeBorder(Color.accentColor, lineWidth: 2)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(agent.name)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .environment(\.auvUsageMotionCue, UsageMotionCue(refreshed: simulator.refreshed))
        .padding(.vertical, 6)
    }

    /// The first click chooses one alone, the next ones add and take away.
    private func choose(_ id: UUID) {
        if simulator.chosen.remove(id) == nil { simulator.chosen.insert(id) }
        if simulator.chosen.count == simulator.live.count { simulator.chosen = [] }
    }

    // MARK: Rows

    private func agentRow(_ agent: Binding<UsageSimulation.Agent>) -> some View {
        let value = agent.wrappedValue
        return HStack(spacing: 6) {
            DesktopAgentLogo(providerID: value.cardID, tint: .primary, diameter: 18)
            if value.provider.isEmpty {
                field(localized("Name", "名字"), agent.name, width: 84)
            } else {
                Text(value.name).lineLimit(1).frame(width: 84, alignment: .leading)
            }
            Spacer(minLength: 4)
            if value.usesCredits {
                number(agent.credits, 0...9_999_999, width: 62, name: localized("Credits left", "剩余积分"))
                Text("/").foregroundStyle(.secondary)
                number(agent.fullCredits, 1...9_999_999, width: 62, name: localized("Full credits", "满额积分"))
                Text(localized("credits", "积分")).foregroundStyle(.secondary)
            } else {
                Text("5H").foregroundStyle(.secondary)
                number(agent.five, 0...100, width: 38, name: "5H")
                Text("7D").foregroundStyle(.secondary)
                number(agent.week, 0...100, width: 38, name: "7D")
                Text("%").foregroundStyle(.secondary)
            }
            if value.provider.isEmpty {
                Button { agent.wrappedValue.usesCredits.toggle() } label: { Image(systemName: "arrow.left.arrow.right") }
                    .buttonStyle(.borderless)
                    .help(localized("Switch between percent and credits", "在百分比和积分之间切换"))
            }
            remove(value.name) {
                simulator.simulation.events.removeAll { $0.agent == value.id }
                simulator.simulation.agents.removeAll { $0.id == value.id }
            }
        }
    }

    private func eventRow(_ event: Binding<UsageSimulation.Event>) -> some View {
        let value = event.wrappedValue
        let target = simulator.simulation.agents.first { $0.id == value.agent }
        return HStack(spacing: 6) {
            if language != .english { Text("第").foregroundStyle(.secondary) }
            number(event.after, 0...600, width: 34, name: localized("Seconds", "秒"))
            Text(localized("s", "秒")).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            choice([(nil, localized("All", "全部"))] + simulator.simulation.agents.map { (Optional($0.id), $0.name.isEmpty ? "?" : $0.name) },
                   Binding(get: { value.agent }, set: { chosen in
                       event.wrappedValue.agent = chosen
                       let credits = simulator.simulation.agents.first { $0.id == chosen }?.usesCredits == true
                       if !credits, value.change == .topUp { event.wrappedValue.change = .becomes; event.wrappedValue.amount = 100 }
                   }))
            choice([(.becomes, localized("goes to", "变为"))] + (target?.usesCredits == true || value.change == .topUp
                                                             ? [(.topUp, localized("tops up", "充值"))] : []),
                   Binding(get: { value.change }, set: { change in
                       event.wrappedValue.change = change
                       event.wrappedValue.amount = change == .topUp ? 2_000 : 100
                   }))
            number(event.amount, 0...(value.change == .topUp ? 9_999_999 : 100), width: 56, name: localized("Amount", "数量"))
            Text(value.change == .topUp ? localized("credits", "积分") : "%")
                .foregroundStyle(.secondary)
                .frame(width: language == .english ? 44 : 28, alignment: .leading)
            remove(localized("event", "这一条")) { simulator.simulation.events.removeAll { $0.id == value.id } }
        }
    }

    // MARK: Parts

    private func field(_ title: String, _ text: Binding<String>, width: CGFloat) -> some View {
        TextField(title, text: text)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(width: width)
    }

    private func number(_ value: Binding<Double>, _ range: ClosedRange<Double>, width: CGFloat, name: String) -> some View {
        TextField(name, value: Binding(
            get: { value.wrappedValue },
            set: { value.wrappedValue = $0.isFinite ? min(range.upperBound, max(range.lowerBound, $0)) : range.lowerBound }
        ), format: .number.grouping(.never).precision(.fractionLength(0...1)))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: width)
            .accessibilityLabel(name)
    }

    private func choice<Value: Hashable>(_ options: [(Value, String)], _ selection: Binding<Value>) -> some View {
        Menu(options.first { $0.0 == selection.wrappedValue }?.1 ?? options[0].1) {
            ForEach(options.indices, id: \.self) { index in
                Button(options[index].1) { selection.wrappedValue = options[index].0 }
            }
        }
        .fixedSize()
    }

    private func remove(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel(localized("Remove \(name)", "移除\(name)"))
    }

    private func add(_ provider: ProviderProductID?) {
        var agent = UsageSimulation.Agent()
        agent.provider = provider?.rawValue ?? ""
        agent.name = provider?.displayName ?? localized("My Agent", "我的 AI")
        agent.usesCredits = provider == .workBuddy || provider == .libTV || provider == .jimeng
        simulator.simulation.agents.append(agent)
    }

    private func localized(_ english: String, _ chinese: String) -> String {
        language == .simplifiedChinese ? chinese : english
    }
}
