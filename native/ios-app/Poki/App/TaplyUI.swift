import SwiftUI

// Taply UI v1 — design finalized 2026-12-13 (v13 set + approval v15 + history v14).
// Left-aligned text, no checkmark on selected chips, iOS Settings-style colored icon tiles,
// SF Symbols icons. External connection / automation live in the original pages, reached
// through the callbacks; this layer only presents status and preferences.
// Siri fast lane (settings design taply-settings-siri-ui-v1, confirmed 2026-12-13):
// simple tasks (call / message / alarm) go through the system front door in seconds,
// complex tasks stay with Taply screen taps. The toggle + routing classifier below are
// in; actually invoking Siri / Shortcuts / the on-device model from chat is NOT wired yet.
// Completion watermark (confirmed 2026-12-13): after a task finishes, a translucent
// floating watermark names what was completed (e.g. "已完成路线规划"), never blocks
// touches, and fades by itself. The component + settings toggle + home preview below
// are in; firing it from real automation-completion events is NOT wired yet, and an
// in-app overlay only shows while Taply is foreground — showing it over other apps
// needs the Live Activity path, which is a separate step.

struct TaplyTabView: View {
    var openConnection: () -> Void
    var openSettings: () -> Void
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            TaplyHomePage(openConnection: openConnection)
                .tabItem { Label("主页", systemImage: "house") }.tag(0)
            TaplyConnectionPage(openConnection: openConnection)
                .tabItem { Label("连接", systemImage: "link") }.tag(1)
            TaplyHistoryPage()
                .tabItem { Label("记录", systemImage: "clock") }.tag(2)
            TaplySettingsPage(openSettings: openSettings)
                .tabItem { Label("设置", systemImage: "gearshape") }.tag(3)
        }
        .tint(.blue)
    }
}

// MARK: - Shared pieces

private struct TaplyHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(Color.blue).frame(width: 18, height: 18)
                    .overlay(Circle().fill(Color.white).frame(width: 7, height: 7))
                Text("Taply").font(.headline)
            }
            Text(title).font(.system(size: 32, weight: .bold))
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TaplyCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 16)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct TaplyRow: View {
    let icon: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var trailingColor: Color = .secondary
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let trailing {
                Text(trailing).font(.footnote.weight(.semibold))
                    .foregroundStyle(trailingColor)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(trailingColor.opacity(0.14), in: Capsule())
            }
        }
        .padding(.vertical, 10)
    }
}

private struct TaplyPage<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
    }
}

private struct TaplyBlackButton: View {
    let title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

// MARK: - Completion watermark
//
// Translucent floating watermark shown when an operation completes. The text
// names the finished item, e.g. title "已完成路线规划", detail "点「开始导航」出发".
// allowsHitTesting(false) everywhere: it never blocks taps underneath, and the
// modifier fades it out by itself after a few seconds.

struct TaplyCompletionWatermark: View {
    let title: String
    var detail: String? = nil
    var icon: String = "checkmark.circle.fill"
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.white)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(.white.opacity(0.85))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18)
            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .padding(.horizontal, 20)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(detail.map { "\(title)，\($0)" } ?? title)
    }
}

private struct TaplyCompletionWatermarkModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    var detail: String? = nil
    var seconds: Double = 3.5
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isPresented {
                    TaplyCompletionWatermark(title: title, detail: detail)
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: isPresented)
            .task(id: isPresented) {
                guard isPresented else { return }
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                isPresented = false
            }
    }
}

extension View {
    /// Show the translucent completion watermark over this view; it names the
    /// finished item, ignores all touches, and disappears on its own.
    func taplyCompletionWatermark(isPresented: Binding<Bool>, title: String,
                                  detail: String? = nil, seconds: Double = 3.5) -> some View {
        modifier(TaplyCompletionWatermarkModifier(
            isPresented: isPresented, title: title, detail: detail, seconds: seconds))
    }
}

// MARK: - Home

private struct TaplyHomePage: View {
    var openConnection: () -> Void
    @AppStorage("taplySilentMode") private var silent = true
    @AppStorage("taplyCompletionPrompt") private var completionPrompt = true
    @State private var showMode = false
    @State private var showRecovery = false
    @State private var showWatermarkPreview = false
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "主页", subtitle: "Muse 直接控制，手机只是执行器")
            TaplyCard {
                TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                         subtitle: "中继在线不等于回环通", trailing: "在线", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                         subtitle: "自动化通道", trailing: "已通", trailingColor: .green)
            }
            TaplyCard {
                TaplyRow(icon: silent ? "moon.fill" : "eye.fill", color: .indigo,
                         title: silent ? "静默模式" : "显示模式",
                         subtitle: silent ? "后台做，聊天只报开始和完成" : "实时显示点按位置",
                         trailing: "切换", trailingColor: .blue)
                    .contentShape(Rectangle())
                    .onTapGesture { showMode = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "批准闸门",
                         subtitle: "发送和付款先经你批准", trailing: "开", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "checkmark.circle.fill", color: .teal, title: "完成提示",
                         subtitle: "半透明水印，不挡操作，写明已完成什么",
                         trailing: completionPrompt ? "预览" : "已关",
                         trailingColor: completionPrompt ? .blue : .secondary)
                    .contentShape(Rectangle())
                    .onTapGesture { if completionPrompt { showWatermarkPreview = true } }
            }
            TaplyBlackButton(title: "连接与配对") { openConnection() }
            Button { showRecovery = true } label: {
                Text("断线了？看恢复三步").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            Text("锁屏和付款须你确认 · 随时喊停")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showMode) { TaplyModePage() }
        .sheet(isPresented: $showRecovery) { TaplyRecoveryPage() }
        .taplyCompletionWatermark(isPresented: $showWatermarkPreview,
                                  title: "已完成路线规划",
                                  detail: "点「开始导航」出发")
    }
}

// MARK: - Silent / display

private struct TaplyModePage: View {
    @AppStorage("taplySilentMode") private var silent = true
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "操作模式", subtitle: "静默后台做，显示看着它做")
            Picker("模式", selection: $silent) {
                Label("静默", systemImage: "moon.fill").tag(true)
                Label("显示", systemImage: "eye.fill").tag(false)
            }
            .pickerStyle(.segmented)
            TaplyCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(silent ? "静默模式" : "显示模式").font(.headline)
                    Text(silent ? "后台操作，你不用盯屏幕\n聊天里只报开始和完成"
                                : "实时显示点按位置\n每一步都看得见")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 14)
                Divider()
                TaplyRow(icon: "fork.knife", color: .pink, title: "点外卖 · 小炒肉盖浇饭",
                         trailing: "已开始", trailingColor: .blue)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "message.fill", color: .green, title: "微信发消息",
                         trailing: "已完成", trailingColor: .green)
            }
            Button {} label: {
                Label("停止操作", systemImage: "stop.circle")
                    .font(.body.weight(.semibold)).foregroundStyle(.red)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            Text("随时可切换 · 付款和发送先经你批准")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Connection

private struct TaplyConnectionPage: View {
    var openConnection: () -> Void
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "连接配对", subtitle: "每人部署自己的中继，数据不过他人手")
            TaplyCard {
                TaplyRow(icon: "wifi", color: .blue, title: "远程连接服务",
                         subtitle: "musehand-relay.onrender.com",
                         trailing: "在线", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "sparkles", color: .purple, title: "Muse",
                         subtitle: "主智能体 · 可操作手机",
                         trailing: "已连接", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "key.fill", color: .orange, title: "配对密钥",
                         subtitle: "暴露过请撤销重新配对",
                         trailing: "已保存", trailingColor: .blue)
            }
            TaplyBlackButton(title: "打开连接设置") { openConnection() }
            TaplyCard {
                TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                         title: "一键部署中继",
                         subtitle: "免费额度 · 自己的账号自己管")
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "安全说明",
                         subtitle: "锁屏和付款须你确认")
            }
            Text("部署后生成配对地址，填回连接设置即可")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - History

private struct TaplyHistoryPage: View {
    private let rows: [(String, Color, String, String, String, Color)] = [
        ("message.fill", .green, "微信发消息", "约 30 秒", "已完成", .green),
        ("fork.knife", .pink, "美团点小炒肉盖浇饭", "未付款", "停付款页", .orange),
        ("car.fill", .blue, "高德打车到菊华苑", "已查价未叫车", "已查价", .blue),
        ("play.fill", .red, "抖音点赞", "红心已确认", "已完成", .green),
        ("cart.fill", .orange, "拼多多买抓绒衣", "未下单", "停确认页", .orange),
        ("magnifyingglass", .gray, "微信搜小程序", "已打开", "已完成", .green),
    ]
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "操作记录", subtitle: "做过什么，一眼看清")
            HStack {
                stat("6", "今天"); Spacer(); stat("3", "已完成"); Spacer(); stat("2", "待确认")
            }
            .padding(.horizontal, 28).padding(.vertical, 14)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 20))
            TaplyCard {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().padding(.leading, 42) }
                    TaplyRow(icon: row.0, color: row.1, title: row.2, subtitle: row.3,
                             trailing: row.4, trailingColor: row.5)
                }
            }
        }
    }
    private func stat(_ number: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(number).font(.system(size: 28, weight: .bold)).monospacedDigit()
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Recovery

private struct TaplyRecoveryPage: View {
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "断线恢复", subtitle: "远程在线，不等于回环通")
            TaplyCard {
                TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                         trailing: "在线", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                         trailing: "看状态", trailingColor: .orange)
            }
            Text("恢复三步").font(.headline)
            TaplyCard {
                step(1, "会话关掉再打开", "清掉密码超时标记")
                Divider().padding(.leading, 42)
                step(2, "密码框出来马上输", "锁屏密码，别等它消失")
                Divider().padding(.leading, 42)
                step(3, "稳住网络", "Wi-Fi 和蜂窝别来回切")
            }
            TaplyCard {
                TaplyRow(icon: "stethoscope", color: .gray, title: "连接检查",
                         subtitle: "设置 → 此 App → 高级 → 调试")
            }
            Text("恢复不了就杀掉重开 Taply 再试")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
    private func step(_ n: Int, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            Text("\(n)").font(.body.weight(.bold)).foregroundStyle(.blue)
                .frame(width: 30, height: 30)
                .background(Color.blue.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Siri fast-lane routing
//
// Decision only: which lane a request should take. Execution is not wired yet —
// the agent layer still has to call Siri / Shortcuts (or the on-device model for
// understanding) for .siri, and the existing screen-tap automation for .taply.
// Payment / send always stay behind the approval gate in both lanes.

enum TaplyRoute {
    case siri   // simple task, system front door, seconds
    case taply  // complex task, screen taps
}

enum TaplyTaskRouter {
    private static let siriKeywords = [
        "打电话", "拨打", "呼叫", "发消息", "发短信", "发微信",
        "闹钟", "提醒我", "定时提醒", "查天气", "天气怎么样",
    ]
    private static let taplyKeywords = [
        "外卖", "比价", "打车", "选车型", "发小说", "发章节",
        "团购", "买", "下单", "付款", "评论", "点赞",
    ]

    /// Classify one user request. When the fast lane is off, everything is Taply.
    /// Complex keywords win over simple ones (e.g. "打车" contains no simple match,
    /// but "发消息问外卖到了吗" still needs the screen).
    static func route(for text: String, siriFastLaneEnabled: Bool) -> TaplyRoute {
        guard siriFastLaneEnabled else { return .taply }
        if taplyKeywords.contains(where: { text.contains($0) }) { return .taply }
        if siriKeywords.contains(where: { text.contains($0) }) { return .siri }
        return .taply
    }
}

// MARK: - Settings + preferred apps

private struct TaplySettingsPage: View {
    var openSettings: () -> Void
    @AppStorage("taplySilentMode") private var silent = true
    @AppStorage("taplySiriFastLane") private var siriFastLane = true
    @AppStorage("taplyCompletionPrompt") private var completionPrompt = true
    @State private var showPreferred = false
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "设置", subtitle: "简单事走正门，复杂事 Taply 点屏幕")
            // Siri fast lane — per taply-settings-siri-ui-v1.
            TaplyCard {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.purple.gradient, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Siri 快速通道").font(.body.weight(.semibold))
                        Text("简单事走系统正门").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $siriFastLane).labelsHidden()
                }
                .padding(.vertical, 10)
                Divider().padding(.leading, 42)
                Text("不点屏幕，不等读屏，几秒办完")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            }
            Text("简单事 · 走 Siri").font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            TaplyCard {
                TaplyRow(icon: "phone.fill", color: .green, title: "打电话",
                         trailing: "几秒", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "message.fill", color: .green, title: "发消息",
                         trailing: "几秒", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "alarm.fill", color: .orange, title: "闹钟和提醒",
                         trailing: "几秒", trailingColor: .green)
            }
            Text("复杂事 · 走 Taply").font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            TaplyCard {
                TaplyRow(icon: "fork.knife", color: .pink, title: "点外卖比价",
                         trailing: "点屏幕", trailingColor: .blue)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "car.fill", color: .blue, title: "打车选车型",
                         trailing: "点屏幕", trailingColor: .blue)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "doc.text.fill", color: .blue, title: "发小说章节",
                         trailing: "点屏幕", trailingColor: .blue)
            }
            TaplyCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("怎么分流").font(.headline)
                    Text("你说一句，简单事 Siri 秒办；\n复杂事 Taply 做，付款发送先批准。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 14)
            }
            TaplyCard {
                HStack(spacing: 12) {
                    Image(systemName: "moon.fill").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 8))
                    Text("静默模式").font(.body)
                    Spacer()
                    Toggle("", isOn: $silent).labelsHidden()
                }
                .padding(.vertical, 10)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "star.fill", color: .orange, title: "常用软件优选",
                         subtitle: "购物拼多多 · 打车高德 · 外卖美团",
                         trailing: "选择", trailingColor: .blue)
                    .contentShape(Rectangle())
                    .onTapGesture { showPreferred = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "批准闸门",
                         subtitle: "发送和付款先确认", trailing: "开", trailingColor: .green)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "bell.fill", color: .red, title: "签名到期提醒",
                         subtitle: "7 天续签，提前提醒", trailing: "开", trailingColor: .green)
                Divider().padding(.leading, 42)
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.teal.gradient, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("完成提示").font(.body)
                        Text("半透明水印，如「已完成路线规划」，不挡操作")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $completionPrompt).labelsHidden()
                }
                .padding(.vertical, 10)
            }
            TaplyBlackButton(title: "高级设置") { openSettings() }
            Text("没装或打不开，先问你，不默默换别的")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showPreferred) { TaplyPreferredPage() }
    }
}

private struct TaplyPreferredPage: View {
    private let groups: [(String, String, Color, [String], String)] = [
        ("购物", "cart.fill", .orange, ["拼多多", "淘宝", "京东", "闲鱼"], "拼多多"),
        ("打车出行", "car.fill", .blue, ["高德打车", "滴滴", "哈啰"], "高德打车"),
        ("地图导航", "map.fill", .green, ["高德地图", "苹果地图"], "高德地图"),
        ("外卖美食", "fork.knife", .pink, ["美团外卖", "大众点评", "淘宝闪购"], "美团外卖"),
        ("旅行酒店", "airplane", .teal, ["携程", "飞猪", "12306"], ""),
        ("视频", "play.fill", .red, ["抖音", "哔哩哔哩", "快手"], ""),
        ("音乐", "music.note", .purple, ["Spotify", "网易云音乐", "QQ音乐"], ""),
        ("社交聊天", "message.fill", .green, ["微信", "QQ"], "微信"),
        ("支付", "creditcard.fill", .blue, ["支付宝", "微信支付"], ""),
        ("快递物流", "shippingbox.fill", .brown, ["菜鸟", "顺丰"], ""),
    ]
    @State private var chosen: [String: String] = [:]
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "常用软件优选", subtitle: "同类默认按喜好选，不用每次问")
            ForEach(groups, id: \.0) { group in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: group.1).foregroundStyle(group.2)
                        Text(group.0).font(.headline)
                        if selected(group).isEmpty {
                            Text("未选").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    FlowChips(options: group.3, selected: selected(group)) {
                        chosen[group.0] = $0
                    }
                }
            }
            Text("没装或打不开，先问我，不默默换别的")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
    private func selected(_ group: (String, String, Color, [String], String)) -> String {
        chosen[group.0] ?? group.4
    }
}

private struct FlowChips: View {
    let options: [String]
    let selected: String
    var pick: (String) -> Void
    var body: some View {
        // Simple wrapping rows of three; selected = light blue fill, blue bold text, no checkmark.
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(stride(from: 0, to: options.count, by: 3)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(options[start..<min(start + 3, options.count)], id: \.self) { option in
                        Button { pick(option) } label: {
                            Text(option)
                                .font(.subheadline.weight(option == selected ? .bold : .regular))
                                .foregroundStyle(option == selected ? Color.blue : Color.primary)
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(option == selected ? Color.blue.opacity(0.14)
                                                               : Color(.systemBackground),
                                            in: Capsule())
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Approval (centered, shield-check)

struct TaplyApprovalView: View {
    let title: String
    let subtitle: String
    let amount: String
    var approve: () -> Void
    var reject: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 34)).foregroundStyle(.blue)
                .frame(width: 72, height: 72)
                .background(Color.blue.opacity(0.12), in: Circle())
            Text(title).font(.title2.weight(.bold))
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            Text(amount).font(.system(size: 40, weight: .bold)).monospacedDigit()
            TaplyBlackButton(title: "批准付款", action: approve)
            Button(action: reject) {
                Text("拒绝").font(.body.weight(.semibold)).foregroundStyle(.red)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            Text("未批准零执行 · 发送和付款都走这道闸门")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .background(Color(.systemGroupedBackground))
    }
}
