import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import UniformTypeIdentifiers
import Security

// Taply UI v1 — design finalized 2026-12-13 (v13 set + approval v15 + history v14).
// Left-aligned text, no checkmark on selected chips, iOS Settings-style colored icon tiles,
// SF Symbols icons. External connection / automation live in the original pages, reached
// through the callbacks; this layer only presents status and preferences.
// Siri fast lane (settings design taply-settings-siri-ui-v1, confirmed 2026-12-13):
// simple tasks (call / message / alarm) go through the system front door in seconds,
// complex tasks stay with Taply screen taps. TaplyFastLane below is the execution
// layer: tel:/sms: URLs and named Shortcuts (shortcuts://run-shortcut). iOS gives no
// API to speak to Siri for the user or to send a WeChat message, so those still need
// a user-made Shortcut or screen taps; chat-side triggering is NOT wired yet.
// Completion watermark (confirmed 2026-12-13, 30 s stay): after a task finishes, a
// translucent floating watermark names what was completed (e.g. "已完成路线规划"),
// never blocks touches, and fades by itself after 30 seconds. In-app overlay only
// shows while Taply is foreground; over other apps the Live Activity path carries
// the finished state (ActivityController foldAfter is already 30 s).
// Silent/display mode removed 2026-12-13 by user decision: iOS cannot hide
// the Automation Running banner or background screen switches, so no silent
// toggle is offered. Rules are fixed: user says start, approval gate, chat report.
// Real status: home/connection/recovery rows read AppModel (relayStatus, loopback,
// relayAddress, sessionOn, runner) from the environment — no placeholder text.
// Life tasks page (user request 2026-12-13): a personal task summary the user can
// add to (shift photo, novel updates, flight price checks, travel lists, chores).
// Honest scope: local notifications ARE wired (date+time picker, two types:
// remind me / ask Muse to operate). Background automatic execution is NOT:
// iOS cannot tap other apps from lock screen, so operate-type tasks notify at
// the set time and still need unlock + user confirmation in chat.

struct TaplyTabView: View {
    var openConnection: () -> Void
    var openSettings: () -> Void
    @State private var tab = 0
    var body: some View {
        // Home merged into Settings (user 2026-12-14): three tabs only.
        TabView(selection: $tab) {
            TaplyCommandPage(isTab: true)
                .tabItem { Image(systemName: "message.fill").accessibilityLabel("聊天") }.tag(0)
            TaplyTasksPage()
                .tabItem { Image(systemName: "list.bullet").accessibilityLabel("任务") }.tag(1)
            TaplySettingsPage(openConnection: openConnection, openSettings: openSettings)
                .tabItem { Image(systemName: "gearshape").accessibilityLabel("设置") }.tag(2)
        }
        .tint(.blue)
    }
}

// MARK: - Shared pieces

private struct TaplyHeader: View {
    let title: String
    let subtitle: String
    // Sub-pages only. Home/tasks/settings headers were removed whole
    // (user circled all three 2026-12-14); mascot lives only on command page.
    @AppStorage("taplyAppName") private var appName = "Taply"

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(Color.blue).frame(width: 8, height: 8)
                Text(appName).font(.headline).foregroundStyle(.blue)
            }
            Text(title).font(.system(size: 34, weight: .bold))
                .tracking(-0.5)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

private struct TaplyMascotPage: View {
    @AppStorage("taplyAppName") private var appName = "Taply"
    @AppStorage("taplyAvatarData") private var avatarData = ""
    @State private var pickerItem: PhotosPickerItem? = nil
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        TaplyPage {
            HStack {
                Text("小狗").font(.headline).foregroundStyle(.blue)
                Spacer()
                Button("完成") { dismiss() }
            }
            Text("改名字和头像").font(.system(size: 32, weight: .bold))
            TaplyCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("名字").font(.body.weight(.semibold))
                    TextField("Taply", text: $appName)
                        .textFieldStyle(.roundedBorder)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("换头像照片", systemImage: "photo.fill")
                            .font(.body.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Color.blue,
                                        in: RoundedRectangle(cornerRadius: 16))
                    }
                    if !avatarData.isEmpty {
                        Button("恢复小狗头像") { avatarData = "" }
                            .foregroundStyle(.red)
                    }
                    Text("名字和头像只改 App 里显示，桌面图标不变。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 14)
            }
        }
        .onChange(of: pickerItem) {
            guard let pickerItem else { return }
            Task {
                if let data = try? await pickerItem.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let small = image.jpegData(compressionQuality: 0.7) {
                    await MainActor.run { avatarData = small.base64EncodedString() }
                }
            }
        }
    }
}

private struct TaplyCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 16)
            .background(Color(.systemBackground),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.04), lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 10, y: 3)
    }
}

private struct TaplyRow: View {
    let icon: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil
    var trailingColor: Color = .secondary
    var action: (() -> Void)? = nil
    var body: some View {
        if let action {
            Button(action: action) { rowContent }
                .buttonStyle(.plain)
        } else {
            rowContent
        }
    }
    private var rowContent: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color.gradient,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: color.opacity(0.25), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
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
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

// Detail sheet for rows that explain instead of executing. No fake buttons:
// every tappable row either executes, opens a real page, or opens this sheet
// saying plainly what is and is not wired.
private struct TaplyDetail: Identifiable {
    let title: String
    let body: String
    var actionTitle: String? = nil
    var urlString: String? = nil
    var shortcutName: String? = nil
    var id: String { title }
}

private struct TaplyDetailSheet: View {
    let detail: TaplyDetail
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        TaplyPage {
            TaplyHeader(title: detail.title, subtitle: "Taply")
            TaplyCard {
                Text(detail.body).font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14)
            }
            if let actionTitle = detail.actionTitle {
                TaplyBlackButton(title: actionTitle) {
                    if let shortcutName = detail.shortcutName {
                        TaplyFastLane.runShortcut(named: shortcutName)
                    } else if let urlString = detail.urlString,
                              let url = URL(string: urlString) {
                        TaplyFastLane.open(url)
                    }
                    dismiss()
                }
            }
            Button { dismiss() } label: {
                Text("知道了").font(.body.weight(.semibold)).foregroundStyle(.blue)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}

fileprivate extension View {
    func taplyDetailSheet(item: Binding<TaplyDetail?>) -> some View {
        sheet(item: item) { TaplyDetailSheet(detail: $0) }
    }
}

private struct TaplyPage<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 32)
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
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(Color.black,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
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
    var seconds: Double = 30
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if isPresented {
                    TaplyCompletionWatermark(title: title, detail: detail)
                        .padding(.bottom, 90)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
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
                                  detail: String? = nil, seconds: Double = 30) -> some View {
        modifier(TaplyCompletionWatermarkModifier(
            isPresented: isPresented, title: title, detail: detail, seconds: seconds))
    }
}


// MARK: - Real status (AppModel)

/// Chinese label + color for the relay, from AppModel.relayStatus.
@MainActor
private func taplyRelayLabel(_ model: AppModel) -> (String, Color) {
    if model.relayAddress == nil { return ("未设置", .orange) }
    if !model.relayEnabled { return ("已关闭", .secondary) }
    switch model.relayStatus {
    case .ready: return ("在线", .green)
    case .connecting: return ("连接中", .orange)
    case .off: return ("未连接", .secondary)
    case .offline: return ("离线", .red)
    }
}

/// Chinese label + color for the loopback, from AppModel.loopback.state.
@MainActor
private func taplyLoopbackLabel(_ model: AppModel) -> (String, Color) {
    switch model.loopback.state {
    case .working: return ("已通", .green)
    case .checking: return ("检查中", .orange)
    case .noAnswer: return ("无响应", .red)
    case .off: return ("未开", .secondary)
    }
}

/// Subtitle consistent with the loopback label: never "未开" next to "会话开着".
@MainActor
private func taplyLoopbackSubtitle(_ model: AppModel) -> String {
    switch model.loopback.state {
    case .working: return "自动化会话开着，回环通"
    case .checking: return "正在检查回环"
    case .noAnswer: return model.sessionOn ? "会话开着，但回环无响应" : "自动化会话没开"
    case .off: return "自动化会话没开"
    }
}

@MainActor
private func taplyRelayHost(_ model: AppModel) -> String {
    model.relayAddress.map { $0.origin.host() ?? $0.origin.absoluteString } ?? "还没设置中继地址"
}

// MARK: - Siri fast-lane execution
//
// What iOS actually allows an app to execute through the system front door:
// - tel://<number> opens the dialer with the number filled (user taps call, or
//   the system prompts); there is no silent-dial API for third-party apps.
// - sms:<number>&body=<text> opens Messages prefilled; sending stays manual.
// - shortcuts://run-shortcut?name=<name> runs a Shortcut the user already made
//   (e.g. "打电话给黄英" built from the Call action — that one dials in seconds,
//   same channel Siri uses). Taply cannot create the Shortcut for the user.
// There is no API to talk to Siri on the user's behalf, and WeChat exposes no
// send action to Shortcuts, so WeChat messages stay on the screen-tap lane.

enum TaplyFastLane {
    /// Open a URL through the system; returns false when nothing can handle it.
    @MainActor
    @discardableResult
    static func open(_ url: URL) -> Bool {
        guard UIApplication.shared.canOpenURL(url) else { return false }
        UIApplication.shared.open(url)
        return true
    }

    /// Dial through the system dialer. Digits and + only; anything else is refused
    /// rather than guessed (a name alone cannot dial — use a named Shortcut).
    @MainActor
    @discardableResult
    static func call(number: String) -> Bool {
        let cleaned = number.filter { $0.isNumber || $0 == "+" }
        guard cleaned.count >= 3, let url = URL(string: "tel://\(cleaned)") else { return false }
        return open(url)
    }

    /// Open Messages prefilled. Sending is always the user's tap.
    @MainActor
    @discardableResult
    static func message(number: String, body: String) -> Bool {
        let cleaned = number.filter { $0.isNumber || $0 == "+" }
        guard cleaned.count >= 3 else { return false }
        var parts = URLComponents()
        parts.scheme = "sms"
        parts.path = cleaned
        if !body.isEmpty { parts.queryItems = [URLQueryItem(name: "body", value: body)] }
        guard let url = parts.url else { return false }
        return open(url)
    }

    /// Run a Shortcut the user already created, by its exact name.
    @MainActor
    @discardableResult
    static func runShortcut(named name: String) -> Bool {
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "run-shortcut"
        parts.queryItems = [URLQueryItem(name: "name", value: name)]
        guard let url = parts.url else { return false }
        return open(url)
    }

    /// Route one request: .siri tries the front door, .taply is left to the
    /// screen-tap automation (returns false = "not handled here").
    /// A bare name with no number falls back to a Shortcut named 打电话给<name>.
    @MainActor
    @discardableResult
    static func execute(_ text: String, siriFastLaneEnabled: Bool) -> Bool {
        guard TaplyTaskRouter.route(for: text, siriFastLaneEnabled: siriFastLaneEnabled) == .siri
        else { return false }
        let digits = text.filter { $0.isNumber }
        if text.contains("打电话") || text.contains("拨打") || text.contains("呼叫") {
            if digits.count >= 3 { return call(number: digits) }
            if let name = taplyNameAfterCallVerb(text) {
                return runShortcut(named: "打电话给\(name)")
            }
            return false
        }
        if text.contains("发短信") || text.contains("发消息") {
            return digits.count >= 3 ? message(number: digits, body: "") : false
        }
        // 闹钟/提醒/天气 have no URL front door; a same-named Shortcut is the path.
        return runShortcut(named: text)
    }

    private static func taplyNameAfterCallVerb(_ text: String) -> String? {
        for verb in ["打电话给", "拨打给", "呼叫", "打给"] {
            if let range = text.range(of: verb) {
                let rest = text[range.upperBound...]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let name = String(rest.prefix(while: { !$0.isWhitespace && $0 != "，" && $0 != "。" }))
                if !name.isEmpty { return name }
            }
        }
        return nil
    }
}

// MARK: - Former home, merged into Settings top (user 2026-12-14)

private struct TaplyHomeSection: View {
    @Environment(AppModel.self) private var model
    var openConnection: () -> Void
    @AppStorage("taplyCompletionPrompt") private var completionPrompt = true
    @State private var showExpiry = false
    @State private var showRecovery = false
    @State private var showWatermarkPreview = false
    @State private var detail: TaplyDetail? = nil
    @State private var showHistory = false
    @State private var showDeploy = false
    @AppStorage("taplyExecutor") private var executor = "当前模型"
    var body: some View {
        Group {
            TaplyCard {
                let connected = taplyRelayLabel(model).0 == "正常"
                    && taplyLoopbackLabel(model).0 == "正常"
                TaplyRow(icon: "checkmark.circle.fill",
                         color: connected ? .green : .orange,
                         title: connected ? "已连接" : "还没连上",
                         subtitle: connected ? "远程与回环都正常" : "点开看连接状态",
                         trailing: connected ? "在线" : "检查",
                         trailingColor: connected ? .green : .orange) { openConnection() }
            }
            TaplyCard {
                let relay = taplyRelayLabel(model)
                let loop = taplyLoopbackLabel(model)
                TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                         subtitle: taplyRelayHost(model),
                         trailing: relay.0, trailingColor: relay.1) { openConnection() }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                         subtitle: taplyLoopbackSubtitle(model),
                         trailing: loop.0, trailingColor: loop.1) { openConnection() }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "bell.fill", color: .red, title: "签名剩余",
                         subtitle: "到期前提前提醒", trailing: "设置",
                         trailingColor: .blue) { showExpiry = true }
            }
            TaplyCard {
                TaplyRow(icon: "shield.fill", color: .green, title: "批准闸门",
                         subtitle: "发送和付款先经你批准", trailing: "开", trailingColor: .green) {
                    detail = TaplyDetail(title: "批准闸门",
                        body: "发送消息、付款这类动作，执行前先在聊天里等你批准，没批准不执行。这个闸门不能关。")
                }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "checkmark.circle.fill", color: .teal, title: "完成提示",
                         subtitle: "半透明水印，不挡操作，写明已完成什么",
                         trailing: completionPrompt ? "预览" : "已关",
                         trailingColor: completionPrompt ? .blue : .secondary)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if completionPrompt { showWatermarkPreview = true } else {
                            detail = TaplyDetail(title: "完成提示",
                                body: "完成提示现在是关的。往下拉打开「完成提示」开关，这里就能点预览。")
                        }
                    }
            }
            TaplyCard {
                TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                         title: "部署自己的中继",
                         subtitle: "一步一步引导你完成") { showDeploy = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "安全说明",
                         subtitle: "锁屏和付款须你确认") {
                    detail = TaplyDetail(title: "安全说明",
                        body: "锁屏和付款须你确认；发送和付款先经你批准；你在聊天界面时不操作手机，你说开始才动。")
                }
            }
            TaplyCard {
                TaplyRow(icon: "arrow.uturn.backward.circle.fill", color: .orange,
                         title: "断线了？看恢复三步",
                         subtitle: "关开会话 · 输密码 · 查回环") { showRecovery = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "clock.fill", color: .gray, title: "操作记录",
                         subtitle: "看最近做过什么") { showHistory = true }
            }
        }
        .sheet(isPresented: $showExpiry) { TaplyExpiryPage() }
        .sheet(isPresented: $showRecovery) { TaplyRecoveryPage() }
        .sheet(isPresented: $showHistory) { TaplyHistoryPage() }
        .sheet(isPresented: $showDeploy) {
            TaplyDeployGuidePage(openConnection: openConnection)
        }
        .taplyDetailSheet(item: $detail)
        .taplyCompletionWatermark(isPresented: $showWatermarkPreview,
                                  title: "已完成路线规划",
                                  detail: "点「开始导航」出发")
    }
}



private enum TaplyKeychain {
    private static let account = "taply-model-key"
    static func save(_ value: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty, let data = value.data(using: .utf8) else { return }
        var add = query
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }
    static func read() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }
}

// MARK: - Command page (say one sentence)
//
// Honest scope: commands typed here are saved on-device only. Execution still
// happens through Muse in chat; other-app integration from this page is NOT
// wired yet, and the page says so. Voice entry focuses the field so the user
// can use the keyboard microphone for dictation.

private struct TaplyCommandPage: View {
    var isTab: Bool = false
    @AppStorage("taplyCommands") private var stored = ""
    @AppStorage("taplyExecutor") private var executor = "当前模型"
    @AppStorage("taplyAvatarData") private var avatarData = ""
    @State private var draft = ""
    @State private var showMascot = false
    @State private var pendingApproval = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var thumbnails: [UIImage] = []
    @State private var videoCount = 0
    @FocusState private var inputFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var commands: [String] {
        stored.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }
    private var sensitive: Bool {
        ["发送", "付款", "下单", "支付", "转账"].contains { draft.contains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Dog on top, tap to rename / change avatar (v2 concise design).
            VStack(spacing: 6) {
                Button { showMascot = true } label: {
                    ZStack {
                        Circle().fill(Color.blue.gradient).frame(width: 64, height: 64)
                            .shadow(color: .blue.opacity(0.25), radius: 8, y: 3)
                        if let data = Data(base64Encoded: avatarData),
                           let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 64, height: 64).clipShape(Circle())
                        } else {
                            Image(systemName: "dog.fill")
                                .font(.system(size: 32, weight: .semibold)).foregroundStyle(.white)
                            Image(systemName: "pawprint.fill")
                                .font(.system(size: 13, weight: .bold)).foregroundStyle(.pink)
                                .offset(x: 21, y: 21)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("改名字和头像")
                Text("当前模型 · \(executor)")
                    .font(.footnote).foregroundStyle(.secondary)
                if !isTab { Button("取消") { dismiss() } }
            }
            .padding(.top, 12).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if commands.isEmpty {
                        Text("说一句话交代它，聊天会记在这里。")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 24)
                    }
                    ForEach(Array(commands.enumerated().reversed()), id: \.offset) { index, command in
                        HStack {
                            Spacer(minLength: 60)
                            Text(command).font(.body).foregroundStyle(.white)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Color.blue, in: RoundedRectangle(cornerRadius: 18))
                                .contextMenu {
                                    Button(role: .destructive) { remove(at: index) } label: {
                                        Label("删除这条", systemImage: "trash")
                                    }
                                }
                        }
                        HStack {
                            Text("已记下。执行时发送和付款先等你批准。")
                                .font(.body)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Color(.systemGroupedBackground),
                                            in: RoundedRectangle(cornerRadius: 18))
                            Spacer(minLength: 60)
                        }
                    }
                    if pendingApproval {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.shield.fill").foregroundStyle(.orange)
                                Text("需要你批准").font(.headline)
                            }
                            Text("这条消息涉及发送或付款：\(draft)")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                Button { pendingApproval = false } label: {
                                    Text("拒绝").font(.body.weight(.semibold)).foregroundStyle(.red)
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .background(Color(.systemBackground), in: Capsule())
                                }
                                Button { pendingApproval = false; save() } label: {
                                    Text("批准").font(.body.weight(.semibold)).foregroundStyle(.white)
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .background(Color.blue, in: Capsule())
                                }
                            }
                        }
                        .padding(16)
                        .background(Color.yellow.opacity(0.18),
                                    in: RoundedRectangle(cornerRadius: 18))
                    }
                    if !thumbnails.isEmpty || videoCount > 0 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, image in
                                    Image(uiImage: image).resizable().scaledToFill()
                                        .frame(width: 72, height: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                ForEach(0..<videoCount, id: \.self) { _ in
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(Color.black.opacity(0.8)).frame(width: 72, height: 72)
                                        Image(systemName: "play.fill").foregroundStyle(.white)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }

            // Bottom bar: + photos/videos, input, voice, send.
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItems, maxSelectionCount: 9,
                             matching: .any(of: [.images, .videos])) {
                    Image(systemName: "plus").font(.body.weight(.semibold))
                        .foregroundStyle(.primary).frame(width: 44, height: 44)
                        .background(Color(.systemGroupedBackground), in: Circle())
                }
                TextField("说要干什么…", text: $draft, axis: .vertical)
                    .lineLimit(1...3).focused($inputFocused)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Color(.systemGroupedBackground), in: Capsule())
                Button { inputFocused = true } label: {
                    Image(systemName: "mic.fill").font(.body.weight(.semibold))
                        .foregroundStyle(.white).frame(width: 44, height: 44)
                        .background(Color.blue, in: Circle())
                }
                .accessibilityLabel("语音输入，点键盘麦克风说话")
                Button {
                    if sensitive { pendingApproval = true } else { save() }
                } label: {
                    Image(systemName: "arrow.up").font(.body.weight(.bold))
                        .foregroundStyle(.white).frame(width: 44, height: 44)
                        .background(draft.isEmpty ? Color.gray : Color.blue, in: Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("发送消息")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Color(.systemBackground))
        .sheet(isPresented: $showMascot) { TaplyMascotPage() }
        .onChange(of: pickerItems) { loadAttachments() }
    }

    private func loadAttachments() {
        thumbnails = []
        videoCount = 0
        for item in pickerItems {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                videoCount += 1
            } else {
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await MainActor.run { thumbnails.append(image) }
                    }
                }
            }
        }
    }

    private func save() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var clean = text.replacingOccurrences(of: "\n", with: " ")
        if !pickerItems.isEmpty {
            clean += " [附件 \(pickerItems.count) 个：照片 \(thumbnails.count) / 视频 \(videoCount)]"
        }
        stored = stored.isEmpty ? clean : clean + "\n" + stored
        draft = ""
        pickerItems = []
        thumbnails = []
        videoCount = 0
    }

    private func remove(at index: Int) {
        var lines = commands
        guard lines.indices.contains(index) else { return }
        lines.remove(at: index)
        stored = lines.joined(separator: "\n")
    }
}

// MARK: - Life tasks
//
// Personal task summary with real add/edit/delete and local notifications.
// Storage: @AppStorage lines "id|title|category|whenText|mode|dateISO".
// Presets seed once, then are fully user-editable and deletable.
// Types: 到点提醒我 (notification only) / 到点自动操作 (notification at
// the set time; iOS cannot tap other apps from lock screen/background, so the
// user unlocks and confirms in chat before anything operates).

private enum TaplyTaskNotifications {
    // Deep-fix 2026-12-14 (1-minute test still did not pop on device):
    // 1. interruptionLevel .timeSensitive needs the time-sensitive
    //    entitlement, which a free-account sideload does not carry; the
    //    system can silently drop/downgrade such requests. Use .active.
    // 2. removePending + add with the SAME identifier races: removal is
    //    async and can cancel the just-added request. Every schedule now
    //    uses a unique identifier, and old ones are removed first, with
    //    the add happening only after the pending list is read back.
    // 3. Delegate registration was fire-and-forget async, so a foreground
    //    banner could arrive before willPresent existed. Register
    //    synchronously on the main thread before scheduling.
    // 4. Diagnostics surface authorization, alert/lock/sound settings,
    //    pending count and the real add error on the tasks page.
    static func schedule(id: String, title: String, mode: String, date: Date,
                         completion: ((Bool, String) -> Void)? = nil) {
        schedule(id: id, title: title, mode: mode,
                 interval: date.timeIntervalSinceNow, completion: completion)
    }

    static func schedule(id: String, title: String, mode: String, interval rawInterval: TimeInterval,
                         completion: ((Bool, String) -> Void)? = nil) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { ApprovalNotice.registerActions() }
        } else {
            DispatchQueue.main.sync { MainActor.assumeIsolated { ApprovalNotice.registerActions() } }
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else {
                if status == .notDetermined {
                    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                        if granted {
                            schedule(id: id, title: title, mode: mode, interval: rawInterval, completion: completion)
                        } else {
                            DispatchQueue.main.async {
                                completion?(false, "通知权限没开：\(error?.localizedDescription ?? "用户未允许")")
                            }
                        }
                    }
                } else {
                    DispatchQueue.main.async { completion?(false, "通知权限状态：\(statusText(status))，请在系统设置打开") }
                }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = mode == "到点自动操作"
                ? "到点了。请解锁手机确认后，再由你在聊天页选的模型操作；锁屏后台不能自动点。"
                : "到点了，这是你交代的提醒。"
            content.sound = .default
            content.badge = 1
            content.interruptionLevel = .active
            content.threadIdentifier = "taply-tasks"
            content.relevanceScore = 1
            let interval = max(5, rawInterval)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let identifier = "taply-task-\(id)-\(Int(Date().timeIntervalSince1970 * 1000))"
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            // Remove older requests for this task first, then add, so the
            // async removal can never cancel the new request.
            center.getPendingNotificationRequests { pending in
                let old = pending.map(\.identifier).filter {
                    $0 == "taply-task-\(id)" || $0.hasPrefix("taply-task-\(id)-")
                }
                if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }
                center.add(request) { addError in
                    center.getPendingNotificationRequests { after in
                        let mine = after.filter { $0.identifier.hasPrefix("taply-task-") }
                        let ok = addError == nil && after.contains { $0.identifier == identifier }
                        DispatchQueue.main.async {
                            if ok {
                                completion?(true, "已排上，\(Int(interval))秒后响（待发\(mine.count)条）")
                            } else {
                                completion?(false, "排通知失败：\(addError?.localizedDescription ?? "回查不到这条")（待发\(mine.count)条）")
                            }
                        }
                    }
                }
            }
        }
    }

    static func scheduleTest(completion: @escaping (Bool, String) -> Void) {
        schedule(id: "test-1min", title: "Taply 测试提醒", mode: "到点提醒我",
                 interval: 60, completion: completion)
    }

    static func cancel(id: String) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier).filter {
                $0 == "taply-task-\(id)" || $0.hasPrefix("taply-task-\(id)-")
            }
            if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
        }
    }

    static func statusText(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "已授权"
        case .denied: return "已拒绝"
        case .notDetermined: return "未询问"
        case .provisional: return "临时授权(静默)"
        case .ephemeral: return "临时授权"
        @unknown default: return "未知(\(status.rawValue))"
        }
    }

    private static func settingText(_ setting: UNNotificationSetting) -> String {
        switch setting {
        case .enabled: return "开"
        case .disabled: return "关"
        case .notSupported: return "不支持"
        @unknown default: return "未知"
        }
    }

    static func diagnostics(completion: @escaping (String) -> Void) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            center.getPendingNotificationRequests { pending in
                center.getDeliveredNotifications { delivered in
                    let mine = pending.filter { $0.identifier.hasPrefix("taply-task-") }
                    let next = mine.compactMap { ($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval }
                        .min().map { "，最近一条约\(Int($0))秒后" } ?? ""
                    let text = "诊断：授权\(statusText(settings.authorizationStatus))"
                        + " · 横幅\(settingText(settings.alertSetting))"
                        + " · 锁屏\(settingText(settings.lockScreenSetting))"
                        + " · 通知中心\(settingText(settings.notificationCenterSetting))"
                        + " · 声音\(settingText(settings.soundSetting))"
                        + " · 待发\(pending.count)条(Taply \(mine.count)条\(next))"
                        + " · 已送达\(delivered.count)条"
                    DispatchQueue.main.async { completion(text) }
                }
            }
        }
    }
}

private struct TaplyTasksPage: View {
    @AppStorage("taplyLifeTasks") private var stored = ""
    @AppStorage("taplyLifeTasksSeeded") private var seeded = false
    @State private var detail: TaplyDetail? = nil
    @State private var editingIndex: Int? = nil
    @State private var showForm = false
    @State private var formTitle = ""
    @State private var formCategory = "生活琐事"
    @State private var formMode = "到点提醒我"
    @State private var formNote = ""
    @State private var formDate = Date().addingTimeInterval(3600)
    @State private var testNote = ""
    @State private var diagNote = ""

    private let categories = ["拍P地块", "小说更新", "订机票查价", "旅游清单", "生活琐事"]
    private let modes = ["到点提醒我", "到点自动操作"]
    private let presetLines = [
        "拍P地块照片|拍P地块|班次日 白班13:50 / 夜班20:00|到点提醒我||",
        "小说更新|小说更新|每天每本2章|到点自动操作||",
        "订机票查价|订机票查价|时间未定|到点提醒我||",
        "旅游清单|旅游清单|出发前|到点提醒我||",
        "生活琐事|生活琐事|时间未定|到点提醒我||",
    ]

    private var items: [[String]] {
        stored.split(separator: "\n").map {
            $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        }.filter { $0.count == 7 }
    }

    private func dateText(_ iso: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return "未设定时间" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 HH:mm"
        return f.string(from: date)
    }

    var body: some View {
        TaplyPage {
            TaplyCard {
                TaplyRow(icon: "bell.fill", color: .red, title: "到点提醒",
                         subtitle: "本地通知已接通 · 设定日期时分后到点响",
                         trailing: "已接通", trailingColor: .green) {
                    detail = TaplyDetail(title: "到点提醒",
                        body: "本地通知已接通：新增或编辑任务时选好日期和时分，到点手机会弹通知。第一次保存会请求通知权限，请点允许；没允许就不会响，可在系统设置里打开 Taply 通知。")
                }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "hand.tap.fill", color: .blue, title: "到点自动操作",
                         subtitle: "到点先通知 · 解锁确认后才操作",
                         trailing: "需确认", trailingColor: .orange) {
                    detail = TaplyDetail(title: "到点自动操作",
                        body: "锁屏和后台不能自动点别的App，这是苹果的限制。到点先叫你确认再动手，执行方由你选的模型决定；发送和付款先批准。")
                }
            }
            TaplyBlackButton(title: "+ 交代一件事") {
                editingIndex = nil
                formTitle = ""; formCategory = "生活琐事"
                formMode = "到点提醒我"; formNote = ""
                formDate = Date().addingTimeInterval(3600)
                showForm = true
            }
            Button {
                testNote = "正在排测试提醒…"
                TaplyTaskNotifications.scheduleTest { ok, note in
                    testNote = ok ? "测试提醒已排上，60秒后弹。锁屏等它。\(note)" : note
                    TaplyTaskNotifications.diagnostics { diagNote = $0 }
                }
            } label: {
                Text("一分钟后测试提醒").font(.body.weight(.semibold)).foregroundStyle(.blue)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }
            if !testNote.isEmpty {
                Text(testNote).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text(diagNote.isEmpty ? "诊断：点右边刷新" : diagNote)
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("刷新诊断") {
                    TaplyTaskNotifications.diagnostics { diagNote = $0 }
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.blue)
            }
            .onAppear { TaplyTaskNotifications.diagnostics { diagNote = $0 } }
            if items.isEmpty {
                TaplyCard {
                    Text("清单是空的。点上面「+ 交代一件事」加第一条。")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                }
            } else {
                TaplyCard {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        if index > 0 { Divider().padding(.leading, 42) }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item[1]).font(.body)
                                Text("\(item[2]) · \(item[5].isEmpty ? item[3] : dateText(item[5])) · \(item[4])")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { remove(at: index) } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .onTapGesture { openEdit(index) }
                        .contextMenu {
                            Button { openEdit(index) } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            Button(role: .destructive) { remove(at: index) } label: {
                                Label("删除这条", systemImage: "trash")
                            }
                        }
                    }
                }
                Text("点一行编辑日期时分和类型 · 长按或点垃圾桶删除 · 预置的也能删")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onAppear { migrateAndSeed() }
        .taplyDetailSheet(item: $detail)
        .sheet(isPresented: $showForm) {
            TaplyPage {
                HStack {
                    Text("Taply").font(.headline).foregroundStyle(.blue)
                    Spacer()
                    Button("取消") { showForm = false }
                }
                Text(editingIndex == nil ? "交代一件事" : "编辑任务")
                    .font(.system(size: 32, weight: .bold))
                Text("任务名称").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("要做什么", text: $formTitle)
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                Text("时间").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TaplyCard {
                    DatePicker("日期", selection: $formDate, displayedComponents: [.date])
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .padding(.vertical, 10)
                    Divider()
                    DatePicker("", selection: $formDate, displayedComponents: [.hourAndMinute])
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .frame(maxWidth: .infinity)
                }
                if formDate <= Date() {
                    Text("这个时间已经过了，通知不会响，请选以后的时间。")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                }
                Text("到点怎么办").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                modeCard("到点提醒我", "手机弹通知提醒你")
                modeCard("到点自动操作", "到点先叫你确认，再动手")
                Text("备注").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("备注（可不填）", text: $formNote)
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                Button { save() } label: {
                    Text("保存").font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(Color.blue, in: Capsule())
                }
                if let index = editingIndex {
                    Button {
                        remove(at: index)
                        showForm = false
                    } label: {
                        Text("删除任务").font(.body.weight(.semibold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).frame(height: 52)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }

    private func modeCard(_ mode: String, _ subtitle: String) -> some View {
        Button { formMode = mode } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(mode).font(.body.weight(.semibold))
                    .foregroundStyle(formMode == mode ? Color.blue : Color.primary)
                Text(subtitle).font(.footnote)
                    .foregroundStyle(formMode == mode ? Color.blue : Color.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(formMode == mode ? Color.blue.opacity(0.12) : Color(.systemBackground),
                        in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(formMode == mode ? Color.blue : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func migrateAndSeed() {
        // Old 4-field lines -> 6-field with id and empty date.
        let lines = stored.split(separator: "\n").map(String.init)
        var changed = false
        let migrated = lines.map { line -> String in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if parts.count == 4 {
                changed = true
                let mode = parts[3].contains("操作") ? "到点自动操作" : "到点提醒我"
                return [UUID().uuidString, parts[0], parts[1], parts[2], mode, "", ""]
                    .joined(separator: "|")
            }
            if parts.count == 6 {
                changed = true
                var migrated = parts + [""]
                if migrated[4].contains("操作") { migrated[4] = "到点自动操作" }
                return migrated.joined(separator: "|")
            }
            if parts.count == 7 && parts[4].contains("操作") && parts[4] != "到点自动操作" {
                changed = true
                var migrated = parts
                migrated[4] = "到点自动操作"
                return migrated.joined(separator: "|")
            }
            return line
        }
        if changed { stored = migrated.joined(separator: "\n") }
        if !seeded {
            if stored.isEmpty {
                stored = presetLines.map { UUID().uuidString + "|" + $0 }
                    .joined(separator: "\n")
            }
            seeded = true
        }
    }

    private func openEdit(_ index: Int) {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        editingIndex = index
        formTitle = item[1]; formCategory = item[2]; formMode = item[4]
        formNote = item[6]
        if let date = ISO8601DateFormatter().date(from: item[5]) {
            formDate = date
        } else {
            formDate = Date().addingTimeInterval(3600)
        }
        showForm = true
    }

    private func save() {
        let title = formTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let clean = { (v: String) in
            v.replacingOccurrences(of: "|", with: "／")
             .replacingOccurrences(of: "\n", with: " ")
        }
        let iso = ISO8601DateFormatter().string(from: formDate)
        let whenText = dateText(iso)
        var lines = stored.split(separator: "\n").map(String.init)
        let id: String
        if let index = editingIndex, lines.indices.contains(index) {
            id = items[index][0]
            lines[index] = [id, clean(title), formCategory, whenText, formMode, iso, clean(formNote)]
                .joined(separator: "|")
        } else {
            id = UUID().uuidString
            lines.append([id, clean(title), formCategory, whenText, formMode, iso, clean(formNote)]
                .joined(separator: "|"))
        }
        stored = lines.joined(separator: "\n")
        if formDate > Date() {
            TaplyTaskNotifications.schedule(id: id, title: title, mode: formMode, date: formDate)
        } else {
            TaplyTaskNotifications.cancel(id: id)
        }
        showForm = false
    }

    private func remove(at index: Int) {
        var lines = stored.split(separator: "\n").map(String.init)
        guard lines.indices.contains(index), items.indices.contains(index) else { return }
        TaplyTaskNotifications.cancel(id: items[index][0])
        lines.remove(at: index)
        stored = lines.joined(separator: "\n")
    }
}

// MARK: - Connection

private struct TaplyConnectionPage: View {
    @Environment(AppModel.self) private var model
    var openConnection: () -> Void
    @State private var detail: TaplyDetail? = nil
    @State private var showDeploy = false
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "连接配对", subtitle: "每人部署自己的中继，数据不过他人手")
            TaplyCard {
                let relay = taplyRelayLabel(model)
                let loop = taplyLoopbackLabel(model)
                TaplyRow(icon: "wifi", color: .blue, title: "远程连接服务",
                         subtitle: taplyRelayHost(model),
                         trailing: relay.0, trailingColor: relay.1) { openConnection() }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "sparkles", color: .purple, title: "执行方",
                         subtitle: "主智能体 · 可操作手机",
                         trailing: model.relayStatus == .ready ? "已连接" : "未连接",
                         trailingColor: model.relayStatus == .ready ? .green : .secondary) { openConnection() }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                         subtitle: taplyLoopbackSubtitle(model),
                         trailing: loop.0, trailingColor: loop.1) { openConnection() }
            }
            TaplyBlackButton(title: "打开连接设置") { openConnection() }
            TaplyCard {
                TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                         title: "部署自己的中继",
                         subtitle: "半自动引导 · 需登录 Render 确认") { showDeploy = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "安全说明",
                         subtitle: "锁屏和付款须你确认") {
                    detail = TaplyDetail(title: "安全说明",
                        body: "锁屏和付款须你确认；发送和付款先经你批准；你在聊天界面时不操作手机，你说开始才动。")
                }
            }
            Text("部署后生成配对地址，填回连接设置即可")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .taplyDetailSheet(item: $detail)
        .sheet(isPresented: $showDeploy) {
            TaplyDeployGuidePage(openConnection: openConnection)
        }
    }
}

// MARK: - Deploy guide (semi-automatic, one step per card)
//
// True one-click is impossible: deploying into the user's own Render account
// needs the user to log in and confirm. This wizard teaches one step at a
// time: where to tap, what they will see, next button, and what to do if stuck.

private struct TaplyDeployGuidePage: View {
    @Environment(AppModel.self) private var model
    var openConnection: () -> Void
    @State private var step = 1
    @State private var pastedAddress = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TaplyPage {
            HStack {
                Text("Taply").font(.headline).foregroundStyle(.blue)
                Spacer()
                Button("取消") { dismiss() }
            }
            Text("部署自己的中继").font(.system(size: 32, weight: .bold))
            Text("第 \(step) / 4 步").font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            if step == 1 {
                stepCard(title: "打开 Render 部署页",
                         body: "点下面按钮，会打开 Render 网站。你会看到登录页或控制台首页。\n\n卡住怎么办：打不开就检查网络，或在浏览器手动输入 render.com。",
                         button: "打开 Render") {
                    TaplyFastLane.open(URL(string: "https://dashboard.render.com/")!)
                }
            } else if step == 2 {
                stepCard(title: "登录并确认创建",
                         body: "在 Render 登录你自己的账号，点 New 新建 Web Service，选免费档，一路点确认创建。你会看到服务开始部署、状态变成 Live。\n\n卡住怎么办：登录和授权只能你本人点，我替不了；选错了可以删掉重建，不收费选免费档。",
                         button: "打开 Render 控制台") {
                    TaplyFastLane.open(URL(string: "https://dashboard.render.com/")!)
                }
            } else if step == 3 {
                TaplyCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("复制配对地址填回").font(.headline)
                        Text("部署好后 Render 会给你一个网址，复制它，点下面按钮打开连接设置，把网址填进去保存。\n\n卡住怎么办：找不到网址就回 Render 服务页顶部看，形如 xxx.onrender.com。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        TextField("先把网址粘在这里备着", text: $pastedAddress)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                    }
                    .padding(.vertical, 14)
                }
                TaplyBlackButton(title: "打开连接设置填地址") { openConnection() }
            } else {
                TaplyCard {
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                             subtitle: taplyRelayHost(model),
                             trailing: relay.0, trailingColor: relay.1) { openConnection() }
                    Divider().padding(.leading, 42)
                    TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                             subtitle: taplyLoopbackSubtitle(model),
                             trailing: loop.0, trailingColor: loop.1) { openConnection() }
                }
                Text("两行都显示在线/已通就是接好了。没通怎么办：等一分钟让免费服务醒来，再回连接页看；还不行就核对填回的网址有没有抄错。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if step > 1 {
                    Button { step -= 1 } label: {
                        Text("上一步").font(.body.weight(.semibold)).foregroundStyle(.blue)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                Button {
                    if step < 4 { step += 1 } else { dismiss() }
                } label: {
                    Text(step < 4 ? "做完了，下一步" : "完成")
                        .font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Color.blue, in: Capsule())
                }
            }
        }
    }

    private func stepCard(title: String, body: String, button: String,
                          action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            TaplyCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(.headline)
                    Text(body).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 14)
            }
            TaplyBlackButton(title: button, action: action)
        }
    }
}

// MARK: - History

private struct TaplyHistoryPage: View {
    @State private var detail: TaplyDetail? = nil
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
            TaplyHeader(title: "操作记录", subtitle: "示例记录 · 真实记录还没接通")
            HStack {
                stat("6", "今天"); Spacer(); stat("3", "已完成"); Spacer(); stat("2", "待确认")
            }
            .padding(.horizontal, 28).padding(.vertical, 14)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 20))
            TaplyCard {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().padding(.leading, 42) }
                    TaplyRow(icon: row.0, color: row.1, title: row.2, subtitle: row.3,
                             trailing: row.4, trailingColor: row.5) {
                        detail = TaplyDetail(title: row.2,
                            body: "这是示例记录，真实操作记录还没接通到这一页。状态：\(row.4)（\(row.3)）。接通后这里会显示真实做过的事。")
                    }
                }
            }
            Text("上面的数字和条目都是示例，接通真实记录后会换掉。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .taplyDetailSheet(item: $detail)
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
    @Environment(AppModel.self) private var model
    @State private var detail: TaplyDetail? = nil
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "断线恢复", subtitle: "远程在线，不等于回环通")
            TaplyCard {
                let relay = taplyRelayLabel(model)
                let loop = taplyLoopbackLabel(model)
                TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                         subtitle: taplyRelayHost(model),
                         trailing: relay.0, trailingColor: relay.1) {
                    detail = TaplyDetail(title: "远程连接",
                        body: "这是中继的真实状态。远程在线只说明中继通，不等于手机回环通，两样都要看。")
                }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                         subtitle: taplyLoopbackSubtitle(model),
                         trailing: loop.0, trailingColor: loop.1) {
                    detail = TaplyDetail(title: "手机回环",
                        body: "回环通才能读屏和点按。没通时先按下面恢复三步做：会话关开、密码马上输、稳住网络。")
                }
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
                         subtitle: "设置 → 此 App → 高级 → 调试") {
                    detail = TaplyDetail(title: "连接检查",
                        body: "连接检查在原设置里：打开设置页，拉到最底「此 App」→「高级」→「调试」→「连接检查」。这一行只是指路，不直接跳转。")
                }
            }
            Text("恢复不了就杀掉重开 Taply 再试")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .taplyDetailSheet(item: $detail)
    }
    private func step(_ n: Int, _ title: String, _ subtitle: String) -> some View {
        Button {
            detail = TaplyDetail(title: title, body: subtitle + "。做完这步再试一次操作，还不行就杀掉重开 Taply。")
        } label: {
        HStack(spacing: 12) {
            Text("\(n)").font(.body.weight(.bold)).foregroundStyle(.blue)
                .frame(width: 30, height: 30)
                .background(Color.blue.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Siri fast-lane routing
//
// Which lane a request should take. .siri executes through TaplyFastLane above
// (tel:/sms:/named Shortcuts); .taply stays with the screen-tap automation.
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


private struct TaplyModelSettingsCard: View {
    @AppStorage("taplyExecutor") private var executor = "当前模型"
    @State private var modelKey = TaplyKeychain.read()
    @State private var showKey = false
    var body: some View {
        TaplyCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.purple.gradient,
                                    in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("模型设置").font(.body.weight(.medium))
                        Text("选择执行方，填你的模型密钥")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Picker("执行方", selection: $executor) {
                    Text("Muse").tag("Muse")
                    Text("App 里配置的模型").tag("App 里配置的模型")
                }
                TextField("执行方名称", text: $executor)
                    .textFieldStyle(.roundedBorder)
                Text("模型密钥").font(.body.weight(.semibold))
                HStack(spacing: 10) {
                    if showKey {
                        TextField("模型密钥", text: $modelKey)
                    } else {
                        SecureField("模型密钥", text: $modelKey)
                    }
                    Button(showKey ? "隐藏" : "显示") { showKey.toggle() }
                        .font(.subheadline)
                }
                .textFieldStyle(.roundedBorder)
                .onChange(of: modelKey) { TaplyKeychain.save(modelKey) }
                Text("密钥只存本机钥匙串，不上传。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
        }
    }
}

// MARK: - Settings + preferred apps

private struct TaplySettingsPage: View {
    var openConnection: () -> Void
    var openSettings: () -> Void
    @AppStorage("taplySiriFastLane") private var siriFastLane = true
    @AppStorage("taplyCompletionPrompt") private var completionPrompt = true
    @State private var showPreferred = false
    @State private var showAdvanced = false
    var body: some View {
        TaplyPage {
            TaplyHomeSection(openConnection: openConnection)
            TaplyModelSettingsCard()
            TaplyCard {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.purple.gradient, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Siri 快速通道").font(.body.weight(.semibold))
                        Text(siriFastLane ? "简单事走系统正门，几秒办完" : "已关，简单事也走 Taply 点屏幕")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $siriFastLane).labelsHidden()
                }
                .padding(.vertical, 10)
                Divider().padding(.leading, 42)
                TaplyRow(icon: "star.fill", color: .orange, title: "常用软件优选",
                         subtitle: "购物拼多多 · 打车高德 · 外卖美团") { showPreferred = true }
                Divider().padding(.leading, 42)
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.teal.gradient, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("完成提示").font(.body.weight(.semibold))
                        Text(completionPrompt ? "做完写明已完成什么" : "已关，做完不弹水印")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $completionPrompt).labelsHidden()
                }
                .padding(.vertical, 10)
            }
            TaplyCard {
                TaplyRow(icon: "gearshape.fill", color: .gray, title: "高级设置",
                         subtitle: "连接检查在上方连接状态里") { showAdvanced = true }
            }
        }
        .sheet(isPresented: $showPreferred) { TaplyPreferredPage() }
        .sheet(isPresented: $showAdvanced) {
            TaplyDetailSheet(detail: TaplyDetail(title: "高级设置",
                body: "连接检查、配对状态在设置页上方连接状态里看，点远程连接或手机回环进入。原 App 的设置页已删除，不再从这里进入。"))
        }
    }
}

private struct TaplyExpiryPage: View {
    @AppStorage("taplyExpiryDateISO") private var expiryISO = ""
    @AppStorage("taplyExpiryAdvanceDays") private var advanceDays = 1
    @AppStorage("taplyExpiryReminderOn") private var reminderOn = true
    @State private var expiryDate = Date().addingTimeInterval(6 * 86400)
    @State private var savedNote = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "签名到期提醒", subtitle: "7 天续签，提前提醒你")
            TaplyCard {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("到期前提醒我", isOn: $reminderOn)
                    DatePicker("签名到期日", selection: $expiryDate,
                               displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                    Picker("提前几天提醒", selection: $advanceDays) {
                        Text("提前1天").tag(1)
                        Text("提前2天").tag(2)
                        Text("提前3天").tag(3)
                    }
                    Text("保存后按本地通知提醒。到期前连电脑重装续签；通知权限没允许就不会响，可在系统设置打开 Taply 通知。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !savedNote.isEmpty {
                        Text(savedNote).font(.footnote.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.vertical, 14)
            }
            TaplyBlackButton(title: "保存提醒") { save() }
        }
        .onAppear {
            if let date = ISO8601DateFormatter().date(from: expiryISO) {
                expiryDate = date
            }
        }
    }
    private func save() {
        expiryISO = ISO8601DateFormatter().string(from: expiryDate)
        if reminderOn {
            let fire = expiryDate.addingTimeInterval(-Double(advanceDays) * 86400)
            TaplyTaskNotifications.schedule(id: "expiry", title: "Taply 签名快到期",
                                            mode: "到点提醒我", date: fire)
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "M月d日 HH:mm"
            savedNote = "已保存，\(f.string(from: fire)) 提醒你续签。"
        } else {
            TaplyTaskNotifications.cancel(id: "expiry")
            savedNote = "已保存，提醒已关。"
        }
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
    @AppStorage("taplyPreferredApps") private var storedChosen = ""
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
                        saveChosen()
                    }
                }
            }
            Text("选择会保存在这部手机里。没装或打不开，先问我，不默默换别的")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear { loadChosen() }
    }
    private func loadChosen() {
        guard chosen.isEmpty else { return }
        for line in storedChosen.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2 { chosen[parts[0]] = parts[1] }
        }
    }
    private func saveChosen() {
        storedChosen = chosen.map { "\($0.key)|\($0.value)" }.sorted().joined(separator: "\n")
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
