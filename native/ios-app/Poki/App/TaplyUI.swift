import SwiftUI
import Combine
import UIKit
import UserNotifications
import PhotosUI
import UniformTypeIdentifiers
import Security
import Speech
import AVFoundation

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
    // No callbacks into the original app's pages: every surface is Taply's own.
    @State private var tab = 0
    @State private var keyboardVisible = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var model
    // Clear the icon badge whenever Taply opens / returns to foreground,
    // so a delivered reminder's red dot never lingers after it's seen.
    private func clearBadge() {
        UNUserNotificationCenter.current().setBadgeCount(0)
    }
    // Custom tab bar instead of TabView (user 2026-12-14): slim bar pinned
    // to the bottom, Apple-style — hairline on top, icons only, selected
    // is just a blue icon (no capsule). While the keyboard is up the bar
    // hides completely (user decision 2026-12-14: no floating capsule
    // above the keyboard); tapping blank / dragging / sending puts the
    // keyboard away and the bar comes back. Pages stay alive in a ZStack
    // so chat draft / scroll state survive switches.
    private func tabButton(_ index: Int, _ icon: String, _ label: String) -> some View {
        Button { tab = index } label: {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(tab == index ? Color.blue : Color.secondary)
                .frame(maxWidth: .infinity).frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(tab == index ? [.isSelected] : [])
    }

    var body: some View {
        // Home merged into Settings (user 2026-12-14): three tabs only,
        // icons only, chat first and open by default.
        VStack(spacing: 0) {
            ZStack {
                TaplyCommandPage(isTab: true)
                    .opacity(tab == 0 ? 1 : 0)
                    .allowsHitTesting(tab == 0)
                    .accessibilityHidden(tab != 0)
                TaplyTasksPage()
                    .opacity(tab == 1 ? 1 : 0)
                    .allowsHitTesting(tab == 1)
                    .accessibilityHidden(tab != 1)
                TaplySettingsPage()
                    .opacity(tab == 2 ? 1 : 0)
                    .allowsHitTesting(tab == 2)
                    .accessibilityHidden(tab != 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !keyboardVisible {
                HStack(spacing: 0) {
                    tabButton(0, "message.fill", "聊天")
                    tabButton(1, "list.bullet", "任务")
                    tabButton(2, "gearshape", "设置")
                }
                .padding(.horizontal, 24)
                .background(Color(.systemBackground))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
                }
                .padding(.bottom, 2)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color(.systemBackground))
        .tint(.blue)
        // Pending approval card (2026-12-14): the engine's approval flow
        // was never deleted, but its in-app card lived on the original
        // chat page Taply replaced, so tapping the island landed here
        // with nothing to approve and the step sat at 待批准. Surface
        // AppModel.approvals directly: island / lock-screen tap opens
        // Taply (widgetURL poki://activity) and this card is waiting.
        .overlay(alignment: .bottom) {
            if let approval = model.approvals.first {
                VStack(alignment: .leading, spacing: 10) {
                    Text("待批准").font(.headline)
                    Text(approval.question).font(.subheadline.weight(.semibold))
                    if !approval.summary.isEmpty {
                        Text(approval.summary).font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        Button("拒绝") {
                            Task { await model.decide(ApprovalDecision(
                                approvalID: approval.id, approved: false,
                                waitForIslandCollapse: false)) }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        Button("允许") {
                            Task { await model.decide(ApprovalDecision(
                                approvalID: approval.id, approved: true,
                                waitForIslandCollapse: false)) }
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(16)
                .background(Color(.systemBackground),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.12), radius: 16, y: 4)
                .padding(.horizontal, 16)
                .padding(.bottom, keyboardVisible ? 12 : 64)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.approvals.first?.id)
        .animation(.easeInOut(duration: 0.25), value: keyboardVisible)
        .onReceive(NotificationCenter.default.publisher(
            for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onAppear { clearBadge() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { clearBadge() }
        }
    }
}

// MARK: - Shared pieces

private struct TaplyHeader: View {
    let title: String
    let subtitle: String
    // Sub-pages only. Home/tasks/settings headers were removed whole
    // (user circled all three 2026-12-14); mascot lives only on command page.
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 28, weight: .bold))
                .tracking(-0.5)
            if !subtitle.isEmpty {
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

// Final Taply dog (taply-icon-dog-refined-v2), embedded so the chat avatar
// defaults to the dog even before any asset catalog change lands. The V2
// storage key deliberately ignores the legacy taplyAvatarData value (the old
// Poki-bear / plane test photo), so upgrading restores the icon dog. A photo
// picked from now on is stored under V2; restoring clears it back to this.
private enum TaplyDefaultDogAvatar {
    private static let base64 =
        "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"
    static let image: UIImage? = Data(base64Encoded: base64).flatMap(UIImage.init(data:))
}

private struct TaplyDogAvatar: View {
    var size: CGFloat = 64
    var body: some View {
        ZStack {
            Circle().fill(Color.blue.gradient).frame(width: size, height: size)
                .shadow(color: .blue.opacity(0.25), radius: 8, y: 3)
            if let image = TaplyDefaultDogAvatar.image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(Circle())
            } else {
                Image(systemName: "dog.fill")
                    .font(.system(size: size / 2, weight: .semibold)).foregroundStyle(.white)
                Image(systemName: "pawprint.fill")
                    .font(.system(size: size / 5, weight: .bold)).foregroundStyle(.pink)
                    .offset(x: size / 3, y: size / 3)
            }
        }
    }
}

private struct TaplyMascotPage: View {
    @AppStorage("taplyAppName") private var appName = "Taply"
    @AppStorage("taplyAvatarDataV2") private var avatarData = ""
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
            HStack {
                Spacer()
                if let data = Data(base64Encoded: avatarData),
                   let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 64, height: 64).clipShape(Circle())
                } else {
                    TaplyDogAvatar(size: 64)
                }
                Spacer()
            }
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
                    Button("恢复小狗头像") { avatarData = "" }
                        .foregroundStyle(.red)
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

private struct TaplySectionHeader: View {
    let title: String
    var body: some View {
        Text(title).font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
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
            TaplyHeader(title: detail.title, subtitle: "")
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
// wired yet, and the page says so. Voice entry is real dictation (Speech + AVAudioEngine,
// zh-CN, on-device when supported); tap mic to start/stop.


// Real on-device dictation for the chat mic button (not a focus-only fake):
// tap to start listening, tap again to stop; transcript lands in the draft.
@MainActor
private final class TaplyDictation: ObservableObject {
    @Published var isListening = false
    @Published var status = ""
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var baseText = ""
    var onTranscript: ((String) -> Void)?

    func toggle(baseText: String) {
        if isListening { stop(); return }
        self.baseText = baseText
        Task { await start() }
    }

    private func start() async {
        status = ""
        let micOK = await AVAudioApplication.requestRecordPermission()
        guard micOK else { status = "没给麦克风权限，去设置里打开再试。"; return }
        let speechStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            status = "没给语音识别权限，去设置里打开再试。"; return
        }
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
            ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            status = "语音识别现在不可用，稍后再试。"; return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            request = req
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                self?.request?.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isListening = true
            status = "正在听，再点一次麦克风停止。"
            task = recognizer.recognitionTask(with: req) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        let spoken = result.bestTranscription.formattedString
                        let joined = self.baseText.isEmpty ? spoken
                            : self.baseText + spoken
                        self.onTranscript?(joined)
                        if result.isFinal { self.stop() }
                    }
                    if error != nil, self.isListening { self.stop() }
                }
            }
        } catch {
            status = "听写没启动起来：\(error.localizedDescription)"
            stop()
        }
    }

    func stop() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
        if status.hasPrefix("正在听") { status = "" }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private struct TaplyCommandPage: View {
    var isTab: Bool = false
    @AppStorage("taplyCommands") private var stored = ""
    @AppStorage("taplySiriFastLane") private var siriFastLane = true
    @State private var fastLaneStatus = ""
    @AppStorage("taplyExecutor") private var executor = "当前模型"
    @AppStorage("taplyAvatarDataV2") private var avatarData = ""
    @State private var draft = ""
    @State private var showMascot = false
    @State private var pendingApproval = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var thumbnails: [UIImage] = []
    @State private var videoCount = 0
    @FocusState private var inputFocused: Bool
    @StateObject private var dictation = TaplyDictation()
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
                            TaplyDogAvatar(size: 64)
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
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { inputFocused = false })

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
                    if !fastLaneStatus.isEmpty {
                        HStack {
                            Text(fastLaneStatus)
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
                                Button { pendingApproval = false; inputFocused = false } label: {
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
                .frame(maxWidth: .infinity, minHeight: 200, alignment: .top)
                .contentShape(Rectangle())
            }
            // Tap blank chat area / drag the list to put the keyboard away
            // (user 2026-12-14); simultaneous so bubble menus and the
            // approval buttons still receive their taps.
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { inputFocused = false })

            if !dictation.status.isEmpty {
                Text(dictation.status)
                    .font(.footnote)
                    .foregroundStyle(dictation.isListening ? Color.red : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.top, 6)
            }
            // One fused input container (user 2026-12-14): + on the left,
            // text in the middle, mic and send arrow inside the right end
            // — no floating circles outside the field. Send is grey with
            // no text, black with text; mic is a plain icon, red while
            // listening.
            HStack(alignment: .bottom, spacing: 2) {
                PhotosPicker(selection: $pickerItems, maxSelectionCount: 9,
                             matching: .any(of: [.images, .videos])) {
                    Image(systemName: "plus").font(.body.weight(.semibold))
                        .foregroundStyle(.secondary).frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("添加照片或视频")
                TextField("说要干什么…", text: $draft, axis: .vertical)
                    .lineLimit(1...3).focused($inputFocused)
                    .padding(.vertical, 10)
                Button {
                    dictation.onTranscript = { draft = $0 }
                    dictation.toggle(baseText: draft)
                } label: {
                    Image(systemName: dictation.isListening ? "stop.fill" : "mic.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(dictation.isListening ? Color.red : Color.secondary)
                        .frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(dictation.isListening ? "停止听写" : "语音输入，点一下开始听写")
                Button {
                    // Sending always puts the keyboard away so the tab bar
                    // is reachable again (user 2026-12-14).
                    inputFocused = false
                    if sensitive { pendingApproval = true } else { save() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty
                                         ? Color(.systemGray3) : Color.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("发送消息")
            }
            .padding(.horizontal, 6)
            .background(Color(.systemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Color(.systemBackground))
        .sheet(isPresented: $showMascot) { TaplyMascotPage() }
        .onChange(of: pickerItems) { loadAttachments() }
        .onDisappear { dictation.stop() }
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
        inputFocused = false
        dictation.stop()
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var clean = text.replacingOccurrences(of: "\n", with: " ")
        if !pickerItems.isEmpty {
            clean += " [附件 \(pickerItems.count) 个：照片 \(thumbnails.count) / 视频 \(videoCount)]"
        }
        stored = stored.isEmpty ? clean : clean + "\n" + stored
        // Siri fast lane, wired 2026-12-14: simple tasks go through the
        // system front door (tel:/sms:/named Shortcut) instead of screen
        // taps, so a call never sits behind the approval gate. When the
        // front door cannot do it (bare name with no Shortcut, WeChat),
        // say so plainly — no fake "done".
        if TaplyTaskRouter.route(for: text, siriFastLaneEnabled: siriFastLane) == .siri {
            if TaplyFastLane.execute(text, siriFastLaneEnabled: siriFastLane) {
                fastLaneStatus = "已走系统快速通道打开，剩下的确认你点一下就行。"
            } else {
                fastLaneStatus = "这条快速通道还没接通：打电话要么带号码，要么先在快捷指令里建一个「打电话给某人」；发微信只能走点屏幕。已记下，没执行。"
            }
        } else {
            fastLaneStatus = ""
        }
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
    // Deep-fix 2026-12-14 round 2 (build 17 test still did not pop):
    // 1. .active does NOT break through Focus / Scheduled Summary /
    //    Reduce Interruptions, so a silenced phone shows nothing.
    //    .timeSensitive without the entitlement silently degrades to
    //    .active (never dropped); with the entitlement (requested in
    //    project-base.yml, kept by the signer only if the profile
    //    carries it) it breaks through. Use .timeSensitive.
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
            // No badge: user 2026-12-14 — red dot stayed on icon after opening.
            content.badge = nil
            content.interruptionLevel = .timeSensitive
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
                 interval: 10, completion: completion)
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
                    let nextDate = mine.compactMap { req -> Date? in
                        if let t = req.trigger as? UNTimeIntervalNotificationTrigger { return t.nextTriggerDate() }
                        if let t = req.trigger as? UNCalendarNotificationTrigger { return t.nextTriggerDate() }
                        return nil
                    }.min()
                    let next = nextDate.map {
                        "，最近一条\(max(0, Int($0.timeIntervalSinceNow)))秒后"
                    } ?? ""
                    let mineDelivered = delivered.filter {
                        $0.request.identifier.hasPrefix("taply-task-")
                    }
                    let lastDelivered = mineDelivered.map(\.date).max().map { date -> String in
                        let f = DateFormatter()
                        f.locale = Locale(identifier: "zh_CN")
                        f.dateFormat = "HH:mm:ss"
                        return "，Taply最近送达\(f.string(from: date))"
                    } ?? ""
                    let text = "诊断：授权\(statusText(settings.authorizationStatus))"
                        + " · 横幅\(settingText(settings.alertSetting))"
                        + " · 锁屏\(settingText(settings.lockScreenSetting))"
                        + " · 通知中心\(settingText(settings.notificationCenterSetting))"
                        + " · 声音\(settingText(settings.soundSetting))"
                        + " · 优先显示\(settingText(settings.timeSensitiveSetting))"
                        + " · 待发\(pending.count)条(Taply \(mine.count)条\(next))"
                        + " · 已送达\(delivered.count)条(Taply \(mineDelivered.count)条\(lastDelivered))"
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
    @State private var showTestAlert = false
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
                    testNote = ok ? "测试提醒已排上，10秒后弹。可以锁屏等，也可以停在本页。\(note)" : note
                    TaplyTaskNotifications.diagnostics { diagNote = $0 }
                    if ok {
                        // Foreground fallback: if the system banner is silenced
                        // (Focus / Scheduled Summary) while Taply is in front,
                        // the app itself pops at fire time, so the test can
                        // never look like nothing happened. Lock-screen and
                        // other-app delivery still rely on the system banner.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                            TaplyTaskNotifications.diagnostics { diagNote = $0 }
                            if UIApplication.shared.applicationState == .active {
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                showTestAlert = true
                            }
                        }
                    }
                }
            } label: {
                Text("10秒后测试提醒").font(.body.weight(.semibold)).foregroundStyle(.blue)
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
        .alert("Taply 测试提醒", isPresented: $showTestAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("到点了，这是你交代的提醒。停在本页时由 Taply 自己弹出；锁屏和刷别的 App 时走系统通知横幅。")
        }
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
    @State private var detail: TaplyDetail? = nil
    @State private var showDeploy = false
    @State private var address = ""
    @State private var note = ""
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "连接与配对", subtitle: "每人部署自己的中继，数据不过他人手")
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
                        body: "回环通才能读屏和点按。没通时：小火箭开关打开、包含路由 10.7.0.1/32 打开，会话关掉再打开，密码框出来马上输。")
                }
                Divider().padding(.leading, 42)
                HStack(spacing: 12) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("远程连接开关").font(.body.weight(.semibold))
                        Text(model.relayAddress == nil ? "先在下面填中继地址" : "关掉后外面连不进来")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.relayEnabled && model.relayAddress != nil },
                        set: { model.setRelayEnabled($0) })).labelsHidden()
                }
                .padding(.vertical, 10)
            }
            TaplyCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("中继地址").font(.body.weight(.semibold))
                    TextField("https://你的中继.onrender.com", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    Text("部署好自己的中继后，把网址填这里保存。配对密钥在部署时生成，不要发给别人。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !note.isEmpty {
                        Text(note).font(.footnote.weight(.semibold))
                            .foregroundStyle(note.hasPrefix("已保存") ? .green : .red)
                    }
                }
                .padding(.vertical, 14)
            }
            TaplyBlackButton(title: "保存中继地址") {
                let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
                note = model.setRelay(text) ? "已保存，正在连接。" : "地址不对，检查有没有抄错，要带 https://。"
            }
            TaplyCard {
                TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                         title: "部署自己的中继",
                         subtitle: "半自动引导 · 一步一步教你") { showDeploy = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "安全说明",
                         subtitle: "锁屏和付款须你确认") {
                    detail = TaplyDetail(title: "安全说明",
                        body: "锁屏和付款须你确认；发送和付款先经你批准；你在聊天界面时不操作手机，你说开始才动。")
                }
            }
        }
        .onAppear { if address.isEmpty { address = model.relayAddress?.origin.absoluteString ?? "" } }
        .taplyDetailSheet(item: $detail)
        .sheet(isPresented: $showDeploy) { TaplyDeployGuidePage() }
    }
}

// MARK: - Deploy guide (semi-automatic, one step per card)
//
// True one-click is impossible: deploying into the user's own Render account
// needs the user to log in and confirm. This wizard teaches one step at a
// time: where to tap, what they will see, next button, and what to do if stuck.

private struct TaplyDeployGuidePage: View {
    @Environment(AppModel.self) private var model
    @State private var step = 1
    @State private var pastedAddress = ""
    @State private var note = ""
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
                        Text("部署好后 Render 会给你一个网址，复制它粘在下面，点保存。\n\n卡住怎么办：找不到网址就回 Render 服务页顶部看，形如 xxx.onrender.com。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        TextField("把网址粘在这里", text: $pastedAddress)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                    }
                    .padding(.vertical, 14)
                }
                if !note.isEmpty {
                    Text(note).font(.footnote.weight(.semibold))
                        .foregroundStyle(note.hasPrefix("已保存") ? .green : .red)
                }
                TaplyBlackButton(title: "保存中继地址") {
                    let text = pastedAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                    note = model.setRelay(text) ? "已保存，点下一步看状态。" : "地址不对，检查有没有抄错，要带 https://。"
                }
            } else {
                TaplyCard {
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                             subtitle: taplyRelayHost(model),
                             trailing: relay.0, trailingColor: relay.1) { note = "远程连接：\(relay.0)" }
                    Divider().padding(.leading, 42)
                    TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                             subtitle: taplyLoopbackSubtitle(model),
                             trailing: loop.0, trailingColor: loop.1) { note = "手机回环：\(loop.0)" }
                }
                Text("两行都显示正常就是接好了。没通怎么办：等一分钟让免费服务醒来，再回来看；还不行就核对填回的网址有没有抄错。")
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
                         subtitle: "看远程与回环真实状态") {
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    detail = TaplyDetail(title: "连接检查",
                        body: "远程连接：\(relay.0)（\(taplyRelayHost(model))）。手机回环：\(loop.0)，\(taplyLoopbackSubtitle(model))。两样都正常才能操作手机；远程正常回环不通，先开小火箭回环路由，再关开会话。")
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
    // Wired back to the original Poki model layer 2026-12-14: provider +
    // key go through ModelKeys (the same store the engine reads), not a
    // Taply-only keychain slot nothing consumed.
    @AppStorage("taplyExecutor") private var executor = "当前模型"
    @State private var provider: ModelProvider = ModelKeys.selectedProvider
    @State private var modelKey = ""
    @State private var showKey = false
    @State private var status = ""
    private var keyProviders: [ModelProvider] {
        ModelProvider.allCases.filter { !$0.signsIn && $0 != .custom }
    }
    var body: some View {
        TaplyCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("执行方").font(.body.weight(.semibold))
                Picker("执行方", selection: $executor) {
                    Text("Muse").tag("Muse")
                    Text("App 里配置的模型").tag("App 里配置的模型")
                }
                Text("模型服务").font(.body.weight(.semibold))
                Picker("模型服务", selection: $provider) {
                    ForEach(keyProviders) { p in
                        Text(p.name).tag(p)
                    }
                }
                .onChange(of: provider) {
                    ModelKeys.selectedProvider = provider
                    modelKey = ""
                    status = ModelKeys.hasKey(provider)
                        ? "\(provider.name) 已有密钥，当前模型 \(ModelKeys.selectedModelName)"
                        : "\(provider.name) 还没填密钥"
                }
                Text("模型密钥").font(.body.weight(.semibold))
                HStack(spacing: 10) {
                    if showKey {
                        TextField(provider.keyPrompt, text: $modelKey)
                    } else {
                        SecureField(provider.keyPrompt, text: $modelKey)
                    }
                    Button(showKey ? "隐藏" : "显示") { showKey.toggle() }
                        .font(.subheadline)
                }
                .textFieldStyle(.roundedBorder)
                Button("保存密钥并启用 \(provider.name)") {
                    let key = modelKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { status = "先填密钥再保存"; return }
                    do {
                        try ModelKeys.save(key, for: provider)
                        ModelKeys.selectedProvider = provider
                        executor = "App 里配置的模型"
                        modelKey = ""
                        status = "已保存，当前模型 \(ModelKeys.selectedModelName)"
                    } catch {
                        status = "保存失败：\(error.localizedDescription)"
                    }
                }
                .buttonStyle(.borderedProminent)
                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
                Text("密钥只存本机钥匙串，不上传。ChatGPT 账号登录和自定义接口还没接进这个页面。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
        }
        .onAppear {
            provider = ModelKeys.selectedProvider.signsIn || ModelKeys.selectedProvider == .custom
                ? .openai : ModelKeys.selectedProvider
            status = ModelKeys.hasKey(provider)
                ? "\(provider.name) 已有密钥，当前模型 \(ModelKeys.selectedModelName)"
                : "\(provider.name) 还没填密钥"
        }
    }
}

private struct TaplyModelSettingsPage: View {
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "模型设置", subtitle: "选择执行方，填你的模型密钥")
            TaplyModelSettingsCard()
        }
    }
}

private var taplyVersionText: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? ""
    let build = info?["CFBundleVersion"] as? String ?? ""
    return build.isEmpty ? "Taply \(version)" : "Taply \(version) (\(build))"
}

// MARK: - Settings + preferred apps

private struct TaplySettingsPage: View {
    @Environment(AppModel.self) private var model
    @AppStorage("taplySiriFastLane") private var siriFastLane = true
    @AppStorage("taplyCompletionPrompt") private var completionPrompt = true
    @AppStorage("taplyExecutor") private var executor = "当前模型"
    @State private var detail: TaplyDetail? = nil
    @State private var showConnection = false
    @State private var showExpiry = false
    @State private var showPreferred = false
    @State private var showModel = false
    @State private var showDeploy = false
    @State private var showRecovery = false
    @State private var showHistory = false

    var body: some View {
        TaplyPage {
            // 连接组: status / remote / loopback / pairing / deploy /
            // recovery / signature. Connection is connection.
            VStack(alignment: .leading, spacing: 8) {
                TaplySectionHeader(title: "连接")
                TaplyCard {
                    let connected = taplyRelayLabel(model).0 == "在线"
                        && taplyLoopbackLabel(model).0 == "已通"
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    TaplyRow(icon: "checkmark.circle.fill",
                             color: connected ? .green : .orange,
                             title: connected ? "已连接" : "还没连上",
                             trailing: connected ? "在线" : "检查",
                             trailingColor: connected ? .green : .orange) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "wifi", color: .blue, title: "远程连接",
                             subtitle: taplyRelayHost(model),
                             trailing: relay.0, trailingColor: relay.1) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "iphone", color: .green, title: "手机回环",
                             subtitle: taplyLoopbackSubtitle(model),
                             trailing: loop.0, trailingColor: loop.1) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "link", color: .indigo, title: "连接与配对") { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                             title: "部署自己的中继") { showDeploy = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "arrow.uturn.backward.circle.fill", color: .orange,
                             title: "断线恢复") { showRecovery = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "bell.fill", color: .red, title: "签名剩余",
                             trailing: "设置", trailingColor: .blue) { showExpiry = true }
                }
            }
            // 配置组: model / approval / security / Siri / preferred /
            // completion. Configuration is configuration.
            VStack(alignment: .leading, spacing: 8) {
                TaplySectionHeader(title: "配置")
                TaplyCard {
                    TaplyRow(icon: "sparkles", color: .purple, title: "模型设置",
                             subtitle: executor.isEmpty ? nil : "当前：\(executor)") {
                        showModel = true
                    }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "shield.fill", color: .green, title: "批准闸门",
                             trailing: "开", trailingColor: .green) {
                        detail = TaplyDetail(title: "批准闸门",
                            body: "发送消息、付款这类动作，执行前先在聊天里等你批准，没批准不执行。这个闸门不能关。")
                    }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "lock.shield.fill", color: .green, title: "安全说明") {
                        detail = TaplyDetail(title: "安全说明",
                            body: "锁屏和付款须你确认；发送和付款先经你批准；你在聊天界面时不操作手机，你说开始才动。")
                    }
                    Divider().padding(.leading, 44)
                    toggleRow(icon: "bolt.fill", color: .purple,
                              title: "Siri 快速通道", isOn: $siriFastLane)
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "star.fill", color: .orange,
                             title: "常用软件优选") { showPreferred = true }
                    Divider().padding(.leading, 44)
                    toggleRow(icon: "checkmark.circle.fill", color: .teal,
                              title: "完成提示", isOn: $completionPrompt)
                }
            }
            // 记录组: history / version.
            VStack(alignment: .leading, spacing: 8) {
                TaplySectionHeader(title: "记录")
                TaplyCard {
                    TaplyRow(icon: "clock.fill", color: .gray,
                             title: "操作记录") { showHistory = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "info.circle.fill", color: .gray, title: "版本",
                             trailing: taplyVersionText, trailingColor: .secondary)
                }
            }
        }
        .sheet(isPresented: $showConnection) { TaplyConnectionPage() }
        .sheet(isPresented: $showExpiry) { TaplyExpiryPage() }
        .sheet(isPresented: $showPreferred) { TaplyPreferredPage() }
        .sheet(isPresented: $showModel) { TaplyModelSettingsPage() }
        .sheet(isPresented: $showDeploy) { TaplyDeployGuidePage() }
        .sheet(isPresented: $showRecovery) { TaplyRecoveryPage() }
        .sheet(isPresented: $showHistory) { TaplyHistoryPage() }
        .taplyDetailSheet(item: $detail)
    }

    private func toggleRow(icon: String, color: Color, title: String,
                           isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white).frame(width: 32, height: 32)
                .background(color.gradient,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: color.opacity(0.25), radius: 4, y: 2)
            Text(title).font(.body.weight(.medium))
            Spacer()
            Toggle("", isOn: isOn).labelsHidden()
        }
        .padding(.vertical, 11)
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
