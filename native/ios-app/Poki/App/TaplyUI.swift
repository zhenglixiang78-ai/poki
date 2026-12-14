import SwiftUI
import Combine
import UIKit
import UserNotifications
import PhotosUI
import UniformTypeIdentifiers
import Security
import Speech
import AVFoundation

// Taply UI v1 鈥?design finalized 2026-12-13 (v13 set + approval v15 + history v14).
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
// translucent floating watermark names what was completed (e.g. "宸插畬鎴愯矾绾胯鍒?),
// never blocks touches, and fades by itself after 30 seconds. In-app overlay only
// shows while Taply is foreground; over other apps the Live Activity path carries
// the finished state (ActivityController foldAfter is already 30 s).
// Silent/display mode removed 2026-12-13 by user decision: iOS cannot hide
// the Automation Running banner or background screen switches, so no silent
// toggle is offered. Rules are fixed: user says start, approval gate, chat report.
// Real status: home/connection/recovery rows read AppModel (relayStatus, loopback,
// relayAddress, sessionOn, runner) from the environment 鈥?no placeholder text.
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
    // Clear the icon badge whenever Taply opens / returns to foreground,
    // so a delivered reminder's red dot never lingers after it's seen.
    private func clearBadge() {
        UNUserNotificationCenter.current().setBadgeCount(0)
    }
    // Custom tab bar instead of TabView (user 2026-12-14): slim bar pinned
    // to the bottom, Apple-style 鈥?hairline on top, icons only, selected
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
                    tabButton(0, "message.fill", "鑱婂ぉ")
                    tabButton(1, "list.bullet", "浠诲姟")
                    tabButton(2, "gearshape", "璁剧疆")
                }
                .padding(.horizontal, 8)
                .background(Color(.systemBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08)))
                .padding(.horizontal, 72)
                .padding(.top, 4)
                .padding(.bottom, 2)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color(.systemBackground))
        .tint(.blue)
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
                Text("灏忕嫍").font(.headline).foregroundStyle(.blue)
                Spacer()
                Button("瀹屾垚") { dismiss() }
            }
            Text("鏀瑰悕瀛楀拰澶村儚").font(.system(size: 32, weight: .bold))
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
                    Text("鍚嶅瓧").font(.body.weight(.semibold))
                    TextField("Taply", text: $appName)
                        .textFieldStyle(.roundedBorder)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label("鎹㈠ご鍍忕収鐗?, systemImage: "photo.fill")
                            .font(.body.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Color.blue,
                                        in: RoundedRectangle(cornerRadius: 16))
                    }
                    Button("鎭㈠灏忕嫍澶村儚") { avatarData = "" }
                        .foregroundStyle(.red)
                    Text("鍚嶅瓧鍜屽ご鍍忓彧鏀?App 閲屾樉绀猴紝妗岄潰鍥炬爣涓嶅彉銆?)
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
                Text("鐭ラ亾浜?).font(.body.weight(.semibold)).foregroundStyle(.blue)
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
// names the finished item, e.g. title "宸插畬鎴愯矾绾胯鍒?, detail "鐐广€屽紑濮嬪鑸€嶅嚭鍙?.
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
        .accessibilityLabel(detail.map { "\(title)锛孿($0)" } ?? title)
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
    if model.relayAddress == nil { return ("鏈缃?, .orange) }
    if !model.relayEnabled { return ("宸插叧闂?, .secondary) }
    switch model.relayStatus {
    case .ready: return ("鍦ㄧ嚎", .green)
    case .connecting: return ("杩炴帴涓?, .orange)
    case .off: return ("鏈繛鎺?, .secondary)
    case .offline: return ("绂荤嚎", .red)
    }
}

/// Chinese label + color for the loopback, from AppModel.loopback.state.
@MainActor
private func taplyLoopbackLabel(_ model: AppModel) -> (String, Color) {
    switch model.loopback.state {
    case .working: return ("宸查€?, .green)
    case .checking: return ("妫€鏌ヤ腑", .orange)
    case .noAnswer: return ("鏃犲搷搴?, .red)
    case .off: return ("鏈紑", .secondary)
    }
}

/// Subtitle consistent with the loopback label: never "鏈紑" next to "浼氳瘽寮€鐫€".
@MainActor
private func taplyLoopbackSubtitle(_ model: AppModel) -> String {
    switch model.loopback.state {
    case .working: return "鑷姩鍖栦細璇濆紑鐫€锛屽洖鐜€?
    case .checking: return "姝ｅ湪妫€鏌ュ洖鐜?
    case .noAnswer: return model.sessionOn ? "浼氳瘽寮€鐫€锛屼絾鍥炵幆鏃犲搷搴? : "鑷姩鍖栦細璇濇病寮€"
    case .off: return "鑷姩鍖栦細璇濇病寮€"
    }
}

@MainActor
private func taplyRelayHost(_ model: AppModel) -> String {
    model.relayAddress.map { $0.origin.host() ?? $0.origin.absoluteString } ?? "杩樻病璁剧疆涓户鍦板潃"
}

// MARK: - Siri fast-lane execution
//
// What iOS actually allows an app to execute through the system front door:
// - tel://<number> opens the dialer with the number filled (user taps call, or
//   the system prompts); there is no silent-dial API for third-party apps.
// - sms:<number>&body=<text> opens Messages prefilled; sending stays manual.
// - shortcuts://run-shortcut?name=<name> runs a Shortcut the user already made
//   (e.g. "鎵撶數璇濈粰榛勮嫳" built from the Call action 鈥?that one dials in seconds,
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
    /// rather than guessed (a name alone cannot dial 鈥?use a named Shortcut).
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
    /// A bare name with no number falls back to a Shortcut named 鎵撶數璇濈粰<name>.
    @MainActor
    @discardableResult
    static func execute(_ text: String, siriFastLaneEnabled: Bool) -> Bool {
        guard TaplyTaskRouter.route(for: text, siriFastLaneEnabled: siriFastLaneEnabled) == .siri
        else { return false }
        let digits = text.filter { $0.isNumber }
        if text.contains("鎵撶數璇?) || text.contains("鎷ㄦ墦") || text.contains("鍛煎彨") {
            if digits.count >= 3 { return call(number: digits) }
            if let name = taplyNameAfterCallVerb(text) {
                return runShortcut(named: "鎵撶數璇濈粰\(name)")
            }
            return false
        }
        if text.contains("鍙戠煭淇?) || text.contains("鍙戞秷鎭?) {
            return digits.count >= 3 ? message(number: digits, body: "") : false
        }
        // 闂归挓/鎻愰啋/澶╂皵 have no URL front door; a same-named Shortcut is the path.
        return runShortcut(named: text)
    }

    private static func taplyNameAfterCallVerb(_ text: String) -> String? {
        for verb in ["鎵撶數璇濈粰", "鎷ㄦ墦缁?, "鍛煎彨", "鎵撶粰"] {
            if let range = text.range(of: verb) {
                let rest = text[range.upperBound...]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let name = String(rest.prefix(while: { !$0.isWhitespace && $0 != "锛? && $0 != "銆? }))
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
        guard micOK else { status = "娌＄粰楹﹀厠椋庢潈闄愶紝鍘昏缃噷鎵撳紑鍐嶈瘯銆?; return }
        let speechStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            status = "娌＄粰璇煶璇嗗埆鏉冮檺锛屽幓璁剧疆閲屾墦寮€鍐嶈瘯銆?; return
        }
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
            ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            status = "璇煶璇嗗埆鐜板湪涓嶅彲鐢紝绋嶅悗鍐嶈瘯銆?; return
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
            status = "姝ｅ湪鍚紝鍐嶇偣涓€娆￠害鍏嬮鍋滄銆?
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
            status = "鍚啓娌″惎鍔ㄨ捣鏉ワ細\(error.localizedDescription)"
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
        if status.hasPrefix("姝ｅ湪鍚?) { status = "" }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private struct TaplyCommandPage: View {
    var isTab: Bool = false
    @AppStorage("taplyCommands") private var stored = ""
    @AppStorage("taplyExecutor") private var executor = "褰撳墠妯″瀷"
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
        ["鍙戦€?, "浠樻", "涓嬪崟", "鏀粯", "杞处"].contains { draft.contains($0) }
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
                .accessibilityLabel("鏀瑰悕瀛楀拰澶村儚")
                Text("褰撳墠妯″瀷 路 \(executor)")
                    .font(.footnote).foregroundStyle(.secondary)
                if !isTab { Button("鍙栨秷") { dismiss() } }
            }
            .padding(.top, 12).padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded { inputFocused = false })

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if commands.isEmpty {
                        Text("璇翠竴鍙ヨ瘽浜や唬瀹冿紝鑱婂ぉ浼氳鍦ㄨ繖閲屻€?)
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
                                        Label("鍒犻櫎杩欐潯", systemImage: "trash")
                                    }
                                }
                        }
                        HStack {
                            Text("宸茶涓嬨€傛墽琛屾椂鍙戦€佸拰浠樻鍏堢瓑浣犳壒鍑嗐€?)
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
                                Text("闇€瑕佷綘鎵瑰噯").font(.headline)
                            }
                            Text("杩欐潯娑堟伅娑夊強鍙戦€佹垨浠樻锛歕(draft)")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                Button { pendingApproval = false; inputFocused = false } label: {
                                    Text("鎷掔粷").font(.body.weight(.semibold)).foregroundStyle(.red)
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .background(Color(.systemBackground), in: Capsule())
                                }
                                Button { pendingApproval = false; save() } label: {
                                    Text("鎵瑰噯").font(.body.weight(.semibold)).foregroundStyle(.white)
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
            // 鈥?no floating circles outside the field. Send is grey with
            // no text, black with text; mic is a plain icon, red while
            // listening.
            HStack(alignment: .bottom, spacing: 2) {
                PhotosPicker(selection: $pickerItems, maxSelectionCount: 9,
                             matching: .any(of: [.images, .videos])) {
                    Image(systemName: "plus").font(.body.weight(.semibold))
                        .foregroundStyle(.secondary).frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("娣诲姞鐓х墖鎴栬棰?)
                TextField("璇磋骞蹭粈涔堚€?, text: $draft, axis: .vertical)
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
                .accessibilityLabel(dictation.isListening ? "鍋滄鍚啓" : "璇煶杈撳叆锛岀偣涓€涓嬪紑濮嬪惉鍐?)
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
                .accessibilityLabel("鍙戦€佹秷鎭?)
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
            clean += " [闄勪欢 \(pickerItems.count) 涓細鐓х墖 \(thumbnails.count) / 瑙嗛 \(videoCount)]"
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
// Types: 鍒扮偣鎻愰啋鎴?(notification only) / 鍒扮偣鑷姩鎿嶄綔 (notification at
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
                                completion?(false, "閫氱煡鏉冮檺娌″紑锛歕(error?.localizedDescription ?? "鐢ㄦ埛鏈厑璁?)")
                            }
                        }
                    }
                } else {
                    DispatchQueue.main.async { completion?(false, "閫氱煡鏉冮檺鐘舵€侊細\(statusText(status))锛岃鍦ㄧ郴缁熻缃墦寮€") }
                }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = mode == "鍒扮偣鑷姩鎿嶄綔"
                ? "鍒扮偣浜嗐€傝瑙ｉ攣鎵嬫満纭鍚庯紝鍐嶇敱浣犲湪鑱婂ぉ椤甸€夌殑妯″瀷鎿嶄綔锛涢攣灞忓悗鍙颁笉鑳借嚜鍔ㄧ偣銆?
                : "鍒扮偣浜嗭紝杩欐槸浣犱氦浠ｇ殑鎻愰啋銆?
            content.sound = .default
            // No badge: user 2026-12-14 鈥?red dot stayed on icon after opening.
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
                                completion?(true, "宸叉帓涓婏紝\(Int(interval))绉掑悗鍝嶏紙寰呭彂\(mine.count)鏉★級")
                            } else {
                                completion?(false, "鎺掗€氱煡澶辫触锛歕(addError?.localizedDescription ?? "鍥炴煡涓嶅埌杩欐潯")锛堝緟鍙慭(mine.count)鏉★級")
                            }
                        }
                    }
                }
            }
        }
    }

    static func scheduleTest(completion: @escaping (Bool, String) -> Void) {
        schedule(id: "test-1min", title: "Taply 娴嬭瘯鎻愰啋", mode: "鍒扮偣鎻愰啋鎴?,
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
        case .authorized: return "宸叉巿鏉?
        case .denied: return "宸叉嫆缁?
        case .notDetermined: return "鏈闂?
        case .provisional: return "涓存椂鎺堟潈(闈欓粯)"
        case .ephemeral: return "涓存椂鎺堟潈"
        @unknown default: return "鏈煡(\(status.rawValue))"
        }
    }

    private static func settingText(_ setting: UNNotificationSetting) -> String {
        switch setting {
        case .enabled: return "寮€"
        case .disabled: return "鍏?
        case .notSupported: return "涓嶆敮鎸?
        @unknown default: return "鏈煡"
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
                        "锛屾渶杩戜竴鏉(max(0, Int($0.timeIntervalSinceNow)))绉掑悗"
                    } ?? ""
                    let mineDelivered = delivered.filter {
                        $0.request.identifier.hasPrefix("taply-task-")
                    }
                    let lastDelivered = mineDelivered.map(\.date).max().map { date -> String in
                        let f = DateFormatter()
                        f.locale = Locale(identifier: "zh_CN")
                        f.dateFormat = "HH:mm:ss"
                        return "锛孴aply鏈€杩戦€佽揪\(f.string(from: date))"
                    } ?? ""
                    let text = "璇婃柇锛氭巿鏉僜(statusText(settings.authorizationStatus))"
                        + " 路 妯箙\(settingText(settings.alertSetting))"
                        + " 路 閿佸睆\(settingText(settings.lockScreenSetting))"
                        + " 路 閫氱煡涓績\(settingText(settings.notificationCenterSetting))"
                        + " 路 澹伴煶\(settingText(settings.soundSetting))"
                        + " 路 浼樺厛鏄剧ず\(settingText(settings.timeSensitiveSetting))"
                        + " 路 寰呭彂\(pending.count)鏉?Taply \(mine.count)鏉(next))"
                        + " 路 宸查€佽揪\(delivered.count)鏉?Taply \(mineDelivered.count)鏉(lastDelivered))"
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
    @State private var formCategory = "鐢熸椿鐞愪簨"
    @State private var formMode = "鍒扮偣鎻愰啋鎴?
    @State private var formNote = ""
    @State private var formDate = Date().addingTimeInterval(3600)
    @State private var testNote = ""
    @State private var showTestAlert = false
    @State private var diagNote = ""

    private let categories = ["鎷峆鍦板潡", "灏忚鏇存柊", "璁㈡満绁ㄦ煡浠?, "鏃呮父娓呭崟", "鐢熸椿鐞愪簨"]
    private let modes = ["鍒扮偣鎻愰啋鎴?, "鍒扮偣鑷姩鎿嶄綔"]
    private let presetLines = [
        "鎷峆鍦板潡鐓х墖|鎷峆鍦板潡|鐝鏃?鐧界彮13:50 / 澶滅彮20:00|鍒扮偣鎻愰啋鎴憒|",
        "灏忚鏇存柊|灏忚鏇存柊|姣忓ぉ姣忔湰2绔爘鍒扮偣鑷姩鎿嶄綔||",
        "璁㈡満绁ㄦ煡浠穦璁㈡満绁ㄦ煡浠穦鏃堕棿鏈畾|鍒扮偣鎻愰啋鎴憒|",
        "鏃呮父娓呭崟|鏃呮父娓呭崟|鍑哄彂鍓峾鍒扮偣鎻愰啋鎴憒|",
        "鐢熸椿鐞愪簨|鐢熸椿鐞愪簨|鏃堕棿鏈畾|鍒扮偣鎻愰啋鎴憒|",
    ]

    private var items: [[String]] {
        stored.split(separator: "\n").map {
            $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        }.filter { $0.count == 7 }
    }

    private func dateText(_ iso: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return "鏈瀹氭椂闂? }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M鏈坉鏃?HH:mm"
        return f.string(from: date)
    }

    var body: some View {
        TaplyPage {
            TaplyCard {
                TaplyRow(icon: "bell.fill", color: .red, title: "鍒扮偣鎻愰啋",
                         subtitle: "鏈湴閫氱煡宸叉帴閫?路 璁惧畾鏃ユ湡鏃跺垎鍚庡埌鐐瑰搷",
                         trailing: "宸叉帴閫?, trailingColor: .green) {
                    detail = TaplyDetail(title: "鍒扮偣鎻愰啋",
                        body: "鏈湴閫氱煡宸叉帴閫氾細鏂板鎴栫紪杈戜换鍔℃椂閫夊ソ鏃ユ湡鍜屾椂鍒嗭紝鍒扮偣鎵嬫満浼氬脊閫氱煡銆傜涓€娆′繚瀛樹細璇锋眰閫氱煡鏉冮檺锛岃鐐瑰厑璁革紱娌″厑璁稿氨涓嶄細鍝嶏紝鍙湪绯荤粺璁剧疆閲屾墦寮€ Taply 閫氱煡銆?)
                }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "hand.tap.fill", color: .blue, title: "鍒扮偣鑷姩鎿嶄綔",
                         subtitle: "鍒扮偣鍏堥€氱煡 路 瑙ｉ攣纭鍚庢墠鎿嶄綔",
                         trailing: "闇€纭", trailingColor: .orange) {
                    detail = TaplyDetail(title: "鍒扮偣鑷姩鎿嶄綔",
                        body: "閿佸睆鍜屽悗鍙颁笉鑳借嚜鍔ㄧ偣鍒殑App锛岃繖鏄嫻鏋滅殑闄愬埗銆傚埌鐐瑰厛鍙綘纭鍐嶅姩鎵嬶紝鎵ц鏂圭敱浣犻€夌殑妯″瀷鍐冲畾锛涘彂閫佸拰浠樻鍏堟壒鍑嗐€?)
                }
            }
            TaplyBlackButton(title: "+ 浜や唬涓€浠朵簨") {
                editingIndex = nil
                formTitle = ""; formCategory = "鐢熸椿鐞愪簨"
                formMode = "鍒扮偣鎻愰啋鎴?; formNote = ""
                formDate = Date().addingTimeInterval(3600)
                showForm = true
            }
            Button {
                testNote = "姝ｅ湪鎺掓祴璇曟彁閱掆€?
                TaplyTaskNotifications.scheduleTest { ok, note in
                    testNote = ok ? "娴嬭瘯鎻愰啋宸叉帓涓婏紝10绉掑悗寮广€傚彲浠ラ攣灞忕瓑锛屼篃鍙互鍋滃湪鏈〉銆俓(note)" : note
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
                Text("10绉掑悗娴嬭瘯鎻愰啋").font(.body.weight(.semibold)).foregroundStyle(.blue)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }
            if !testNote.isEmpty {
                Text(testNote).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text(diagNote.isEmpty ? "璇婃柇锛氱偣鍙宠竟鍒锋柊" : diagNote)
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("鍒锋柊璇婃柇") {
                    TaplyTaskNotifications.diagnostics { diagNote = $0 }
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(.blue)
            }
            .onAppear { TaplyTaskNotifications.diagnostics { diagNote = $0 } }
            if items.isEmpty {
                TaplyCard {
                    Text("娓呭崟鏄┖鐨勩€傜偣涓婇潰銆? 浜や唬涓€浠朵簨銆嶅姞绗竴鏉°€?)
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
                                Text("\(item[2]) 路 \(item[5].isEmpty ? item[3] : dateText(item[5])) 路 \(item[4])")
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
                                Label("缂栬緫", systemImage: "pencil")
                            }
                            Button(role: .destructive) { remove(at: index) } label: {
                                Label("鍒犻櫎杩欐潯", systemImage: "trash")
                            }
                        }
                    }
                }
                Text("鐐逛竴琛岀紪杈戞棩鏈熸椂鍒嗗拰绫诲瀷 路 闀挎寜鎴栫偣鍨冨溇妗跺垹闄?路 棰勭疆鐨勪篃鑳藉垹")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onAppear { migrateAndSeed() }
        .alert("Taply 娴嬭瘯鎻愰啋", isPresented: $showTestAlert) {
            Button("鐭ラ亾浜?, role: .cancel) {}
        } message: {
            Text("鍒扮偣浜嗭紝杩欐槸浣犱氦浠ｇ殑鎻愰啋銆傚仠鍦ㄦ湰椤垫椂鐢?Taply 鑷繁寮瑰嚭锛涢攣灞忓拰鍒峰埆鐨?App 鏃惰蛋绯荤粺閫氱煡妯箙銆?)
        }
        .taplyDetailSheet(item: $detail)
        .sheet(isPresented: $showForm) {
            TaplyPage {
                HStack {
                    Text("Taply").font(.headline).foregroundStyle(.blue)
                    Spacer()
                    Button("鍙栨秷") { showForm = false }
                }
                Text(editingIndex == nil ? "浜や唬涓€浠朵簨" : "缂栬緫浠诲姟")
                    .font(.system(size: 32, weight: .bold))
                Text("浠诲姟鍚嶇О").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("瑕佸仛浠€涔?, text: $formTitle)
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                Text("鏃堕棿").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TaplyCard {
                    DatePicker("鏃ユ湡", selection: $formDate, displayedComponents: [.date])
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
                    Text("杩欎釜鏃堕棿宸茬粡杩囦簡锛岄€氱煡涓嶄細鍝嶏紝璇烽€変互鍚庣殑鏃堕棿銆?)
                        .font(.footnote.weight(.semibold)).foregroundStyle(.orange)
                }
                Text("鍒扮偣鎬庝箞鍔?).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                modeCard("鍒扮偣鎻愰啋鎴?, "鎵嬫満寮归€氱煡鎻愰啋浣?)
                modeCard("鍒扮偣鑷姩鎿嶄綔", "鍒扮偣鍏堝彨浣犵‘璁わ紝鍐嶅姩鎵?)
                Text("澶囨敞").font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("澶囨敞锛堝彲涓嶅～锛?, text: $formNote)
                    .padding(.horizontal, 16).frame(height: 52)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                Button { save() } label: {
                    Text("淇濆瓨").font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(Color.blue, in: Capsule())
                }
                if let index = editingIndex {
                    Button {
                        remove(at: index)
                        showForm = false
                    } label: {
                        Text("鍒犻櫎浠诲姟").font(.body.weight(.semibold))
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
                let mode = parts[3].contains("鎿嶄綔") ? "鍒扮偣鑷姩鎿嶄綔" : "鍒扮偣鎻愰啋鎴?
                return [UUID().uuidString, parts[0], parts[1], parts[2], mode, "", ""]
                    .joined(separator: "|")
            }
            if parts.count == 6 {
                changed = true
                var migrated = parts + [""]
                if migrated[4].contains("鎿嶄綔") { migrated[4] = "鍒扮偣鑷姩鎿嶄綔" }
                return migrated.joined(separator: "|")
            }
            if parts.count == 7 && parts[4].contains("鎿嶄綔") && parts[4] != "鍒扮偣鑷姩鎿嶄綔" {
                changed = true
                var migrated = parts
                migrated[4] = "鍒扮偣鑷姩鎿嶄綔"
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
            v.replacingOccurrences(of: "|", with: "锛?)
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
            TaplyHeader(title: "杩炴帴涓庨厤瀵?, subtitle: "姣忎汉閮ㄧ讲鑷繁鐨勪腑缁э紝鏁版嵁涓嶈繃浠栦汉鎵?)
            TaplyCard {
                let relay = taplyRelayLabel(model)
                let loop = taplyLoopbackLabel(model)
                TaplyRow(icon: "wifi", color: .blue, title: "杩滅▼杩炴帴",
                         subtitle: taplyRelayHost(model),
                         trailing: relay.0, trailingColor: relay.1) {
                    detail = TaplyDetail(title: "杩滅▼杩炴帴",
                        body: "杩欐槸涓户鐨勭湡瀹炵姸鎬併€傝繙绋嬪湪绾垮彧璇存槑涓户閫氾紝涓嶇瓑浜庢墜鏈哄洖鐜€氾紝涓ゆ牱閮借鐪嬨€?)
                }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "鎵嬫満鍥炵幆",
                         subtitle: taplyLoopbackSubtitle(model),
                         trailing: loop.0, trailingColor: loop.1) {
                    detail = TaplyDetail(title: "鎵嬫満鍥炵幆",
                        body: "鍥炵幆閫氭墠鑳借灞忓拰鐐规寜銆傛病閫氭椂锛氬皬鐏寮€鍏虫墦寮€銆佸寘鍚矾鐢?10.7.0.1/32 鎵撳紑锛屼細璇濆叧鎺夊啀鎵撳紑锛屽瘑鐮佹鍑烘潵椹笂杈撱€?)
                }
                Divider().padding(.leading, 42)
                HStack(spacing: 12) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("杩滅▼杩炴帴寮€鍏?).font(.body.weight(.semibold))
                        Text(model.relayAddress == nil ? "鍏堝湪涓嬮潰濉腑缁у湴鍧€" : "鍏虫帀鍚庡闈㈣繛涓嶈繘鏉?)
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
                    Text("涓户鍦板潃").font(.body.weight(.semibold))
                    TextField("https://浣犵殑涓户.onrender.com", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    Text("閮ㄧ讲濂借嚜宸辩殑涓户鍚庯紝鎶婄綉鍧€濉繖閲屼繚瀛樸€傞厤瀵瑰瘑閽ュ湪閮ㄧ讲鏃剁敓鎴愶紝涓嶈鍙戠粰鍒汉銆?)
                        .font(.footnote).foregroundStyle(.secondary)
                    if !note.isEmpty {
                        Text(note).font(.footnote.weight(.semibold))
                            .foregroundStyle(note.hasPrefix("宸蹭繚瀛?) ? .green : .red)
                    }
                }
                .padding(.vertical, 14)
            }
            TaplyBlackButton(title: "淇濆瓨涓户鍦板潃") {
                let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
                note = model.setRelay(text) ? "宸蹭繚瀛橈紝姝ｅ湪杩炴帴銆? : "鍦板潃涓嶅锛屾鏌ユ湁娌℃湁鎶勯敊锛岃甯?https://銆?
            }
            TaplyCard {
                TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                         title: "閮ㄧ讲鑷繁鐨勪腑缁?,
                         subtitle: "鍗婅嚜鍔ㄥ紩瀵?路 涓€姝ヤ竴姝ユ暀浣?) { showDeploy = true }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "shield.fill", color: .green, title: "瀹夊叏璇存槑",
                         subtitle: "閿佸睆鍜屼粯娆鹃』浣犵‘璁?) {
                    detail = TaplyDetail(title: "瀹夊叏璇存槑",
                        body: "閿佸睆鍜屼粯娆鹃』浣犵‘璁わ紱鍙戦€佸拰浠樻鍏堢粡浣犳壒鍑嗭紱浣犲湪鑱婂ぉ鐣岄潰鏃朵笉鎿嶄綔鎵嬫満锛屼綘璇村紑濮嬫墠鍔ㄣ€?)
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
                Button("鍙栨秷") { dismiss() }
            }
            Text("閮ㄧ讲鑷繁鐨勪腑缁?).font(.system(size: 32, weight: .bold))
            Text("绗?\(step) / 4 姝?).font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            if step == 1 {
                stepCard(title: "鎵撳紑 Render 閮ㄧ讲椤?,
                         body: "鐐逛笅闈㈡寜閽紝浼氭墦寮€ Render 缃戠珯銆備綘浼氱湅鍒扮櫥褰曢〉鎴栨帶鍒跺彴棣栭〉銆俓n\n鍗′綇鎬庝箞鍔烇細鎵撲笉寮€灏辨鏌ョ綉缁滐紝鎴栧湪娴忚鍣ㄦ墜鍔ㄨ緭鍏?render.com銆?,
                         button: "鎵撳紑 Render") {
                    TaplyFastLane.open(URL(string: "https://dashboard.render.com/")!)
                }
            } else if step == 2 {
                stepCard(title: "鐧诲綍骞剁‘璁ゅ垱寤?,
                         body: "鍦?Render 鐧诲綍浣犺嚜宸辩殑璐﹀彿锛岀偣 New 鏂板缓 Web Service锛岄€夊厤璐规。锛屼竴璺偣纭鍒涘缓銆備綘浼氱湅鍒版湇鍔″紑濮嬮儴缃层€佺姸鎬佸彉鎴?Live銆俓n\n鍗′綇鎬庝箞鍔烇細鐧诲綍鍜屾巿鏉冨彧鑳戒綘鏈汉鐐癸紝鎴戞浛涓嶄簡锛涢€夐敊浜嗗彲浠ュ垹鎺夐噸寤猴紝涓嶆敹璐归€夊厤璐规。銆?,
                         button: "鎵撳紑 Render 鎺у埗鍙?) {
                    TaplyFastLane.open(URL(string: "https://dashboard.render.com/")!)
                }
            } else if step == 3 {
                TaplyCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("澶嶅埗閰嶅鍦板潃濉洖").font(.headline)
                        Text("閮ㄧ讲濂藉悗 Render 浼氱粰浣犱竴涓綉鍧€锛屽鍒跺畠绮樺湪涓嬮潰锛岀偣淇濆瓨銆俓n\n鍗′綇鎬庝箞鍔烇細鎵句笉鍒扮綉鍧€灏卞洖 Render 鏈嶅姟椤甸《閮ㄧ湅锛屽舰濡?xxx.onrender.com銆?)
                            .font(.subheadline).foregroundStyle(.secondary)
                        TextField("鎶婄綉鍧€绮樺湪杩欓噷", text: $pastedAddress)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                    }
                    .padding(.vertical, 14)
                }
                if !note.isEmpty {
                    Text(note).font(.footnote.weight(.semibold))
                        .foregroundStyle(note.hasPrefix("宸蹭繚瀛?) ? .green : .red)
                }
                TaplyBlackButton(title: "淇濆瓨涓户鍦板潃") {
                    let text = pastedAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                    note = model.setRelay(text) ? "宸蹭繚瀛橈紝鐐逛笅涓€姝ョ湅鐘舵€併€? : "鍦板潃涓嶅锛屾鏌ユ湁娌℃湁鎶勯敊锛岃甯?https://銆?
                }
            } else {
                TaplyCard {
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    TaplyRow(icon: "wifi", color: .blue, title: "杩滅▼杩炴帴",
                             subtitle: taplyRelayHost(model),
                             trailing: relay.0, trailingColor: relay.1) { note = "杩滅▼杩炴帴锛歕(relay.0)" }
                    Divider().padding(.leading, 42)
                    TaplyRow(icon: "iphone", color: .green, title: "鎵嬫満鍥炵幆",
                             subtitle: taplyLoopbackSubtitle(model),
                             trailing: loop.0, trailingColor: loop.1) { note = "鎵嬫満鍥炵幆锛歕(loop.0)" }
                }
                Text("涓よ閮芥樉绀烘甯稿氨鏄帴濂戒簡銆傛病閫氭€庝箞鍔烇細绛変竴鍒嗛挓璁╁厤璐规湇鍔￠啋鏉ワ紝鍐嶅洖鏉ョ湅锛涜繕涓嶈灏辨牳瀵瑰～鍥炵殑缃戝潃鏈夋病鏈夋妱閿欍€?)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if step > 1 {
                    Button { step -= 1 } label: {
                        Text("涓婁竴姝?).font(.body.weight(.semibold)).foregroundStyle(.blue)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                Button {
                    if step < 4 { step += 1 } else { dismiss() }
                } label: {
                    Text(step < 4 ? "鍋氬畬浜嗭紝涓嬩竴姝? : "瀹屾垚")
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
        ("message.fill", .green, "寰俊鍙戞秷鎭?, "绾?30 绉?, "宸插畬鎴?, .green),
        ("fork.knife", .pink, "缇庡洟鐐瑰皬鐐掕倝鐩栨祰楗?, "鏈粯娆?, "鍋滀粯娆鹃〉", .orange),
        ("car.fill", .blue, "楂樺痉鎵撹溅鍒拌強鍗庤嫅", "宸叉煡浠锋湭鍙溅", "宸叉煡浠?, .blue),
        ("play.fill", .red, "鎶栭煶鐐硅禐", "绾㈠績宸茬‘璁?, "宸插畬鎴?, .green),
        ("cart.fill", .orange, "鎷煎澶氫拱鎶撶粧琛?, "鏈笅鍗?, "鍋滅‘璁ら〉", .orange),
        ("magnifyingglass", .gray, "寰俊鎼滃皬绋嬪簭", "宸叉墦寮€", "宸插畬鎴?, .green),
    ]
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "鎿嶄綔璁板綍", subtitle: "绀轰緥璁板綍 路 鐪熷疄璁板綍杩樻病鎺ラ€?)
            HStack {
                stat("6", "浠婂ぉ"); Spacer(); stat("3", "宸插畬鎴?); Spacer(); stat("2", "寰呯‘璁?)
            }
            .padding(.horizontal, 28).padding(.vertical, 14)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 20))
            TaplyCard {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().padding(.leading, 42) }
                    TaplyRow(icon: row.0, color: row.1, title: row.2, subtitle: row.3,
                             trailing: row.4, trailingColor: row.5) {
                        detail = TaplyDetail(title: row.2,
                            body: "杩欐槸绀轰緥璁板綍锛岀湡瀹炴搷浣滆褰曡繕娌℃帴閫氬埌杩欎竴椤点€傜姸鎬侊細\(row.4)锛圽(row.3)锛夈€傛帴閫氬悗杩欓噷浼氭樉绀虹湡瀹炲仛杩囩殑浜嬨€?)
                    }
                }
            }
            Text("涓婇潰鐨勬暟瀛楀拰鏉＄洰閮芥槸绀轰緥锛屾帴閫氱湡瀹炶褰曞悗浼氭崲鎺夈€?)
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
            TaplyHeader(title: "鏂嚎鎭㈠", subtitle: "杩滅▼鍦ㄧ嚎锛屼笉绛変簬鍥炵幆閫?)
            TaplyCard {
                let relay = taplyRelayLabel(model)
                let loop = taplyLoopbackLabel(model)
                TaplyRow(icon: "wifi", color: .blue, title: "杩滅▼杩炴帴",
                         subtitle: taplyRelayHost(model),
                         trailing: relay.0, trailingColor: relay.1) {
                    detail = TaplyDetail(title: "杩滅▼杩炴帴",
                        body: "杩欐槸涓户鐨勭湡瀹炵姸鎬併€傝繙绋嬪湪绾垮彧璇存槑涓户閫氾紝涓嶇瓑浜庢墜鏈哄洖鐜€氾紝涓ゆ牱閮借鐪嬨€?)
                }
                Divider().padding(.leading, 42)
                TaplyRow(icon: "iphone", color: .green, title: "鎵嬫満鍥炵幆",
                         subtitle: taplyLoopbackSubtitle(model),
                         trailing: loop.0, trailingColor: loop.1) {
                    detail = TaplyDetail(title: "鎵嬫満鍥炵幆",
                        body: "鍥炵幆閫氭墠鑳借灞忓拰鐐规寜銆傛病閫氭椂鍏堟寜涓嬮潰鎭㈠涓夋鍋氾細浼氳瘽鍏冲紑銆佸瘑鐮侀┈涓婅緭銆佺ǔ浣忕綉缁溿€?)
                }
            }
            Text("鎭㈠涓夋").font(.headline)
            TaplyCard {
                step(1, "浼氳瘽鍏虫帀鍐嶆墦寮€", "娓呮帀瀵嗙爜瓒呮椂鏍囪")
                Divider().padding(.leading, 42)
                step(2, "瀵嗙爜妗嗗嚭鏉ラ┈涓婅緭", "閿佸睆瀵嗙爜锛屽埆绛夊畠娑堝け")
                Divider().padding(.leading, 42)
                step(3, "绋充綇缃戠粶", "Wi-Fi 鍜岃渹绐濆埆鏉ュ洖鍒?)
            }
            TaplyCard {
                TaplyRow(icon: "stethoscope", color: .gray, title: "杩炴帴妫€鏌?,
                         subtitle: "鐪嬭繙绋嬩笌鍥炵幆鐪熷疄鐘舵€?) {
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    detail = TaplyDetail(title: "杩炴帴妫€鏌?,
                        body: "杩滅▼杩炴帴锛歕(relay.0)锛圽(taplyRelayHost(model))锛夈€傛墜鏈哄洖鐜細\(loop.0)锛孿(taplyLoopbackSubtitle(model))銆備袱鏍烽兘姝ｅ父鎵嶈兘鎿嶄綔鎵嬫満锛涜繙绋嬫甯稿洖鐜笉閫氾紝鍏堝紑灏忕伀绠洖鐜矾鐢憋紝鍐嶅叧寮€浼氳瘽銆?)
                }
            }
            Text("鎭㈠涓嶄簡灏辨潃鎺夐噸寮€ Taply 鍐嶈瘯")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .taplyDetailSheet(item: $detail)
    }
    private func step(_ n: Int, _ title: String, _ subtitle: String) -> some View {
        Button {
            detail = TaplyDetail(title: title, body: subtitle + "銆傚仛瀹岃繖姝ュ啀璇曚竴娆℃搷浣滐紝杩樹笉琛屽氨鏉€鎺夐噸寮€ Taply銆?)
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
        "鎵撶數璇?, "鎷ㄦ墦", "鍛煎彨", "鍙戞秷鎭?, "鍙戠煭淇?, "鍙戝井淇?,
        "闂归挓", "鎻愰啋鎴?, "瀹氭椂鎻愰啋", "鏌ュぉ姘?, "澶╂皵鎬庝箞鏍?,
    ]
    private static let taplyKeywords = [
        "澶栧崠", "姣斾环", "鎵撹溅", "閫夎溅鍨?, "鍙戝皬璇?, "鍙戠珷鑺?,
        "鍥㈣喘", "涔?, "涓嬪崟", "浠樻", "璇勮", "鐐硅禐",
    ]

    /// Classify one user request. When the fast lane is off, everything is Taply.
    /// Complex keywords win over simple ones (e.g. "鎵撹溅" contains no simple match,
    /// but "鍙戞秷鎭棶澶栧崠鍒颁簡鍚? still needs the screen).
    static func route(for text: String, siriFastLaneEnabled: Bool) -> TaplyRoute {
        guard siriFastLaneEnabled else { return .taply }
        if taplyKeywords.contains(where: { text.contains($0) }) { return .taply }
        if siriKeywords.contains(where: { text.contains($0) }) { return .siri }
        return .taply
    }
}


private struct TaplyModelSettingsCard: View {
    @AppStorage("taplyExecutor") private var executor = "褰撳墠妯″瀷"
    @State private var modelKey = TaplyKeychain.read()
    @State private var showKey = false
    var body: some View {
        TaplyCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("鎵ц鏂?).font(.body.weight(.semibold))
                Picker("鎵ц鏂?, selection: $executor) {
                    Text("Muse").tag("Muse")
                    Text("App 閲岄厤缃殑妯″瀷").tag("App 閲岄厤缃殑妯″瀷")
                }
                TextField("鎵ц鏂瑰悕绉?, text: $executor)
                    .textFieldStyle(.roundedBorder)
                Text("妯″瀷瀵嗛挜").font(.body.weight(.semibold))
                HStack(spacing: 10) {
                    if showKey {
                        TextField("妯″瀷瀵嗛挜", text: $modelKey)
                    } else {
                        SecureField("妯″瀷瀵嗛挜", text: $modelKey)
                    }
                    Button(showKey ? "闅愯棌" : "鏄剧ず") { showKey.toggle() }
                        .font(.subheadline)
                }
                .textFieldStyle(.roundedBorder)
                .onChange(of: modelKey) { TaplyKeychain.save(modelKey) }
                Text("瀵嗛挜鍙瓨鏈満閽ュ寵涓诧紝涓嶄笂浼犮€?)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
        }
    }
}

private struct TaplyModelSettingsPage: View {
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "妯″瀷璁剧疆", subtitle: "閫夋嫨鎵ц鏂癸紝濉綘鐨勬ā鍨嬪瘑閽?)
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
    @AppStorage("taplyExecutor") private var executor = "褰撳墠妯″瀷"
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
            // 杩炴帴缁? status / remote / loopback / pairing / deploy /
            // recovery / signature. Connection is connection.
            VStack(alignment: .leading, spacing: 8) {
                TaplySectionHeader(title: "杩炴帴")
                TaplyCard {
                    let connected = taplyRelayLabel(model).0 == "鍦ㄧ嚎"
                        && taplyLoopbackLabel(model).0 == "宸查€?
                    let relay = taplyRelayLabel(model)
                    let loop = taplyLoopbackLabel(model)
                    TaplyRow(icon: "checkmark.circle.fill",
                             color: connected ? .green : .orange,
                             title: connected ? "宸茶繛鎺? : "杩樻病杩炰笂",
                             trailing: connected ? "鍦ㄧ嚎" : "妫€鏌?,
                             trailingColor: connected ? .green : .orange) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "wifi", color: .blue, title: "杩滅▼杩炴帴",
                             subtitle: taplyRelayHost(model),
                             trailing: relay.0, trailingColor: relay.1) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "iphone", color: .green, title: "鎵嬫満鍥炵幆",
                             subtitle: taplyLoopbackSubtitle(model),
                             trailing: loop.0, trailingColor: loop.1) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "link", color: .indigo, title: "杩炴帴涓庨厤瀵?) { showConnection = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "arrow.triangle.2.circlepath", color: .teal,
                             title: "閮ㄧ讲鑷繁鐨勪腑缁?) { showDeploy = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "arrow.uturn.backward.circle.fill", color: .orange,
                             title: "鏂嚎鎭㈠") { showRecovery = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "bell.fill", color: .red, title: "绛惧悕鍓╀綑",
                             trailing: "璁剧疆", trailingColor: .blue) { showExpiry = true }
                }
            }
            // 閰嶇疆缁? model / approval / security / Siri / preferred /
            // completion. Configuration is configuration.
            VStack(alignment: .leading, spacing: 8) {
                TaplySectionHeader(title: "閰嶇疆")
                TaplyCard {
                    TaplyRow(icon: "sparkles", color: .purple, title: "妯″瀷璁剧疆",
                             subtitle: executor.isEmpty ? nil : "褰撳墠锛歕(executor)") {
                        showModel = true
                    }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "shield.fill", color: .green, title: "鎵瑰噯闂搁棬",
                             trailing: "寮€", trailingColor: .green) {
                        detail = TaplyDetail(title: "鎵瑰噯闂搁棬",
                            body: "鍙戦€佹秷鎭€佷粯娆捐繖绫诲姩浣滐紝鎵ц鍓嶅厛鍦ㄨ亰澶╅噷绛変綘鎵瑰噯锛屾病鎵瑰噯涓嶆墽琛屻€傝繖涓椄闂ㄤ笉鑳藉叧銆?)
                    }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "lock.shield.fill", color: .green, title: "瀹夊叏璇存槑") {
                        detail = TaplyDetail(title: "瀹夊叏璇存槑",
                            body: "閿佸睆鍜屼粯娆鹃』浣犵‘璁わ紱鍙戦€佸拰浠樻鍏堢粡浣犳壒鍑嗭紱浣犲湪鑱婂ぉ鐣岄潰鏃朵笉鎿嶄綔鎵嬫満锛屼綘璇村紑濮嬫墠鍔ㄣ€?)
                    }
                    Divider().padding(.leading, 44)
                    toggleRow(icon: "bolt.fill", color: .purple,
                              title: "Siri 蹇€熼€氶亾", isOn: $siriFastLane)
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "star.fill", color: .orange,
                             title: "甯哥敤杞欢浼橀€?) { showPreferred = true }
                    Divider().padding(.leading, 44)
                    toggleRow(icon: "checkmark.circle.fill", color: .teal,
                              title: "瀹屾垚鎻愮ず", isOn: $completionPrompt)
                }
            }
            // 璁板綍缁? history / version.
            VStack(alignment: .leading, spacing: 8) {
                TaplySectionHeader(title: "璁板綍")
                TaplyCard {
                    TaplyRow(icon: "clock.fill", color: .gray,
                             title: "鎿嶄綔璁板綍") { showHistory = true }
                    Divider().padding(.leading, 44)
                    TaplyRow(icon: "info.circle.fill", color: .gray, title: "鐗堟湰",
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
            TaplyHeader(title: "绛惧悕鍒版湡鎻愰啋", subtitle: "7 澶╃画绛撅紝鎻愬墠鎻愰啋浣?)
            TaplyCard {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("鍒版湡鍓嶆彁閱掓垜", isOn: $reminderOn)
                    DatePicker("绛惧悕鍒版湡鏃?, selection: $expiryDate,
                               displayedComponents: [.date, .hourAndMinute])
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                    Picker("鎻愬墠鍑犲ぉ鎻愰啋", selection: $advanceDays) {
                        Text("鎻愬墠1澶?).tag(1)
                        Text("鎻愬墠2澶?).tag(2)
                        Text("鎻愬墠3澶?).tag(3)
                    }
                    Text("淇濆瓨鍚庢寜鏈湴閫氱煡鎻愰啋銆傚埌鏈熷墠杩炵數鑴戦噸瑁呯画绛撅紱閫氱煡鏉冮檺娌″厑璁稿氨涓嶄細鍝嶏紝鍙湪绯荤粺璁剧疆鎵撳紑 Taply 閫氱煡銆?)
                        .font(.footnote).foregroundStyle(.secondary)
                    if !savedNote.isEmpty {
                        Text(savedNote).font(.footnote.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.vertical, 14)
            }
            TaplyBlackButton(title: "淇濆瓨鎻愰啋") { save() }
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
            TaplyTaskNotifications.schedule(id: "expiry", title: "Taply 绛惧悕蹇埌鏈?,
                                            mode: "鍒扮偣鎻愰啋鎴?, date: fire)
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "M鏈坉鏃?HH:mm"
            savedNote = "宸蹭繚瀛橈紝\(f.string(from: fire)) 鎻愰啋浣犵画绛俱€?
        } else {
            TaplyTaskNotifications.cancel(id: "expiry")
            savedNote = "宸蹭繚瀛橈紝鎻愰啋宸插叧銆?
        }
    }
}

private struct TaplyPreferredPage: View {
    private let groups: [(String, String, Color, [String], String)] = [
        ("璐墿", "cart.fill", .orange, ["鎷煎澶?, "娣樺疂", "浜笢", "闂查奔"], "鎷煎澶?),
        ("鎵撹溅鍑鸿", "car.fill", .blue, ["楂樺痉鎵撹溅", "婊存淮", "鍝堝暟"], "楂樺痉鎵撹溅"),
        ("鍦板浘瀵艰埅", "map.fill", .green, ["楂樺痉鍦板浘", "鑻规灉鍦板浘"], "楂樺痉鍦板浘"),
        ("澶栧崠缇庨", "fork.knife", .pink, ["缇庡洟澶栧崠", "澶т紬鐐硅瘎", "娣樺疂闂喘"], "缇庡洟澶栧崠"),
        ("鏃呰閰掑簵", "airplane", .teal, ["鎼虹▼", "椋炵尓", "12306"], ""),
        ("瑙嗛", "play.fill", .red, ["鎶栭煶", "鍝斿摡鍝斿摡", "蹇墜"], ""),
        ("闊充箰", "music.note", .purple, ["Spotify", "缃戞槗浜戦煶涔?, "QQ闊充箰"], ""),
        ("绀句氦鑱婂ぉ", "message.fill", .green, ["寰俊", "QQ"], "寰俊"),
        ("鏀粯", "creditcard.fill", .blue, ["鏀粯瀹?, "寰俊鏀粯"], ""),
        ("蹇€掔墿娴?, "shippingbox.fill", .brown, ["鑿滈笩", "椤轰赴"], ""),
    ]
    @AppStorage("taplyPreferredApps") private var storedChosen = ""
    @State private var chosen: [String: String] = [:]
    var body: some View {
        TaplyPage {
            TaplyHeader(title: "甯哥敤杞欢浼橀€?, subtitle: "鍚岀被榛樿鎸夊枩濂介€夛紝涓嶇敤姣忔闂?)
            ForEach(groups, id: \.0) { group in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: group.1).foregroundStyle(group.2)
                        Text(group.0).font(.headline)
                        if selected(group).isEmpty {
                            Text("鏈€?).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    FlowChips(options: group.3, selected: selected(group)) {
                        chosen[group.0] = $0
                        saveChosen()
                    }
                }
            }
            Text("閫夋嫨浼氫繚瀛樺湪杩欓儴鎵嬫満閲屻€傛病瑁呮垨鎵撲笉寮€锛屽厛闂垜锛屼笉榛橀粯鎹㈠埆鐨?)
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
            TaplyBlackButton(title: "鎵瑰噯浠樻", action: approve)
            Button(action: reject) {
                Text("鎷掔粷").font(.body.weight(.semibold)).foregroundStyle(.red)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
            }
            Text("鏈壒鍑嗛浂鎵ц 路 鍙戦€佸拰浠樻閮借蛋杩欓亾闂搁棬")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .background(Color(.systemGroupedBackground))
    }
}
