//
//  BoringViewCoordinator.swift
//  boringNotch
//
//  Created by Alexander on 2024-11-20.
//

import AppKit
import Combine
import CoreGraphics
import Defaults
import SwiftUI
@preconcurrency import Vision

enum SneakContentType {
    case brightness
    case volume
    case backlight
    case music
    case mic
    case battery
    case download
}

struct sneakPeek {
    var show: Bool = false
    var type: SneakContentType = .music
    var value: CGFloat = 0
    var icon: String = ""
}

struct SharedSneakPeek: Codable {
    var show: Bool
    var type: String
    var value: String
    var icon: String
}

enum BrowserType {
    case chromium
    case safari
}

struct ExpandedItem {
    var show: Bool = false
    var type: SneakContentType = .battery
    var value: CGFloat = 0
    var browser: BrowserType = .chromium
}

@MainActor
class BoringViewCoordinator: ObservableObject {
    static let shared = BoringViewCoordinator()

    @Published var currentView: NotchViews = .home
    @Published var helloAnimationRunning: Bool = false
    private var sneakPeekDispatch: DispatchWorkItem?
    private var expandingViewDispatch: DispatchWorkItem?
    private var hudEnableTask: Task<Void, Never>?

    @AppStorage("firstLaunch") var firstLaunch: Bool = true
    @AppStorage("showWhatsNew") var showWhatsNew: Bool = true
    @AppStorage("musicLiveActivityEnabled") var musicLiveActivityEnabled: Bool = true
    @AppStorage("currentMicStatus") var currentMicStatus: Bool = true

    @AppStorage("alwaysShowTabs") var alwaysShowTabs: Bool = true {
        didSet {
            if !alwaysShowTabs {
                openLastTabByDefault = false
                if ShelfStateViewModel.shared.isEmpty || !Defaults[.openShelfByDefault] {
                    currentView = .home
                }
            }
        }
    }

    @AppStorage("openLastTabByDefault") var openLastTabByDefault: Bool = false {
        didSet {
            if openLastTabByDefault {
                alwaysShowTabs = true
            }
        }
    }
    
    @Default(.hudReplacement) var hudReplacement: Bool
    
    // Legacy storage for migration
    @AppStorage("preferred_screen_name") private var legacyPreferredScreenName: String?
    
    // New UUID-based storage
    @AppStorage("preferred_screen_uuid") var preferredScreenUUID: String? {
        didSet {
            if let uuid = preferredScreenUUID {
                selectedScreenUUID = uuid
            }
            NotificationCenter.default.post(name: Notification.Name.selectedScreenChanged, object: nil)
        }
    }

    @Published var selectedScreenUUID: String = NSScreen.main?.displayUUID ?? ""

    @Published var optionKeyPressed: Bool = true
    private var accessibilityObserver: Any?
    private var hudReplacementCancellable: AnyCancellable?

    private init() {
        // Perform migration from name-based to UUID-based storage
        if preferredScreenUUID == nil, let legacyName = legacyPreferredScreenName {
            // Try to find screen by name and migrate to UUID
            if let screen = NSScreen.screens.first(where: { $0.localizedName == legacyName }),
               let uuid = screen.displayUUID {
                preferredScreenUUID = uuid
                NSLog("✅ Migrated display preference from name '\(legacyName)' to UUID '\(uuid)'")
            } else {
                // Fallback to main screen if legacy screen not found
                preferredScreenUUID = NSScreen.main?.displayUUID
                NSLog("⚠️ Could not find display named '\(legacyName)', falling back to main screen")
            }
            // Clear legacy value after migration
            legacyPreferredScreenName = nil
        } else if preferredScreenUUID == nil {
            // No legacy value, use main screen
            preferredScreenUUID = NSScreen.main?.displayUUID
        }
        
        selectedScreenUUID = preferredScreenUUID ?? NSScreen.main?.displayUUID ?? ""
        // Observe changes to accessibility authorization and react accordingly
        accessibilityObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.accessibilityAuthorizationChanged,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                if Defaults[.hudReplacement] {
                    await MediaKeyInterceptor.shared.start(promptIfNeeded: false)
                }
            }
        }

        // Observe changes to hudReplacement
        hudReplacementCancellable = Defaults.publisher(.hudReplacement)
            .sink { [weak self] change in
                Task { @MainActor in
                    guard let self = self else { return }

                    self.hudEnableTask?.cancel()
                    self.hudEnableTask = nil

                    if change.newValue {
                        self.hudEnableTask = Task { @MainActor in
                            let granted = await XPCHelperClient.shared.ensureAccessibilityAuthorization(promptIfNeeded: true)
                            if Task.isCancelled { return }

                            if granted {
                                await MediaKeyInterceptor.shared.start()
                            } else {
                                Defaults[.hudReplacement] = false
                            }
                        }
                    } else {
                        MediaKeyInterceptor.shared.stop()
                    }
                }
            }

        Task { @MainActor in
            helloAnimationRunning = firstLaunch

            if Defaults[.hudReplacement] {
                let authorized = await XPCHelperClient.shared.isAccessibilityAuthorized()
                if !authorized {
                    Defaults[.hudReplacement] = false
                } else {
                    await MediaKeyInterceptor.shared.start(promptIfNeeded: false)
                }
            }
        }
    }
    
    @objc func sneakPeekEvent(_ notification: Notification) {
        let decoder = JSONDecoder()
        if let decodedData = try? decoder.decode(
            SharedSneakPeek.self, from: notification.userInfo?.first?.value as! Data)
        {
            let contentType =
                decodedData.type == "brightness"
                ? SneakContentType.brightness
                : decodedData.type == "volume"
                    ? SneakContentType.volume
                    : decodedData.type == "backlight"
                        ? SneakContentType.backlight
                        : decodedData.type == "mic"
                            ? SneakContentType.mic : SneakContentType.brightness

            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.numberStyle = .decimal
            let value = CGFloat((formatter.number(from: decodedData.value) ?? 0.0).floatValue)
            let icon = decodedData.icon

            print("Decoded: \(decodedData), Parsed value: \(value)")

            toggleSneakPeek(status: decodedData.show, type: contentType, value: value, icon: icon)

        } else {
            print("Failed to decode JSON data")
        }
    }

    func toggleSneakPeek(
        status: Bool, type: SneakContentType, duration: TimeInterval = 1.5, value: CGFloat = 0,
        icon: String = ""
    ) {
        let minimumDuration: TimeInterval
        switch type {
        case .volume, .brightness, .backlight:
            minimumDuration = 0.9
        default:
            minimumDuration = 0.5
        }

        sneakPeekDuration = max(duration, minimumDuration)

        let isSameVisibleType = sneakPeek.show && sneakPeek.type == type
        Task { @MainActor in
            withAnimation(isSameVisibleType ? .linear(duration: 0.08) : .smooth) {
                self.sneakPeek.show = status
                self.sneakPeek.type = type
                self.sneakPeek.value = value
                self.sneakPeek.icon = icon
            }
        }

        if type == .mic {
            currentMicStatus = value == 1
        }
    }

    private var sneakPeekDuration: TimeInterval = 1.5
    private var sneakPeekTask: Task<Void, Never>?

    // Helper function to manage sneakPeek timer using Swift Concurrency
    private func scheduleSneakPeekHide(after duration: TimeInterval) {
        sneakPeekTask?.cancel()

        sneakPeekTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self = self, !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation {
                    self.toggleSneakPeek(status: false, type: .music)
                    self.sneakPeekDuration = 1.5
                }
            }
        }
    }

    @Published var sneakPeek: sneakPeek = .init() {
        didSet {
            if sneakPeek.show {
                scheduleSneakPeekHide(after: sneakPeekDuration)
            } else {
                sneakPeekTask?.cancel()
            }
        }
    }

    func toggleExpandingView(
        status: Bool,
        type: SneakContentType,
        value: CGFloat = 0,
        browser: BrowserType = .chromium
    ) {
        Task { @MainActor in
            withAnimation(.smooth) {
                self.expandingView.show = status
                self.expandingView.type = type
                self.expandingView.value = value
                self.expandingView.browser = browser
            }
        }
    }

    private var expandingViewTask: Task<Void, Never>?

    @Published var expandingView: ExpandedItem = .init() {
        didSet {
            if expandingView.show {
                expandingViewTask?.cancel()
                let duration: TimeInterval = (expandingView.type == .download ? 2 : 3)
                let currentType = expandingView.type
                expandingViewTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(duration))
                    guard let self = self, !Task.isCancelled else { return }
                    self.toggleExpandingView(status: false, type: currentType)
                }
            } else {
                expandingViewTask?.cancel()
            }
        }
    }
    
    func showEmpty() {
        currentView = .home
    }
}

enum SmartFocusProfile: String, CaseIterable, Identifiable {
    case work
    case coding
    case meeting
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .work:
            return "Work"
        case .coding:
            return "Coding"
        case .meeting:
            return "Meeting"
        case .night:
            return "Night"
        }
    }
}

struct SmartQuickAction: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let keywords: [String]
    let run: () -> Void
}

struct ClipboardEntry: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let capturedAt: Date
}

@MainActor
final class ClipboardHistoryManager: ObservableObject {
    static let shared = ClipboardHistoryManager()

    @Published private(set) var entries: [ClipboardEntry] = []

    private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount

    private init() {
        start()
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        timer?.invalidate()
        let interval = Defaults[.smartPerformanceSaver] ? 1.8 : 1.0
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func pollPasteboard() {
        guard Defaults[.smartMasterEnabled], Defaults[.smartClipboardHistoryEnabled] else { return }

        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        if let string = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty {
            addEntry(string)
            return
        }

        if let urlString = pasteboard.string(forType: .URL)?.trimmingCharacters(in: .whitespacesAndNewlines), !urlString.isEmpty {
            addEntry(urlString)
            return
        }

        if let file = pasteboard.string(forType: .fileURL)?.trimmingCharacters(in: .whitespacesAndNewlines), !file.isEmpty {
            addEntry(file)
        }
    }

    private func addEntry(_ rawText: String) {
        let sanitized = rawText.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard !sanitized.isEmpty else { return }

        if let idx = entries.firstIndex(where: { $0.text == sanitized }) {
            entries.remove(at: idx)
        }

        entries.insert(ClipboardEntry(text: sanitized, capturedAt: Date()), at: 0)

        let limit = max(3, min(50, Defaults[.smartClipboardHistoryLimit]))
        if entries.count > limit {
            entries = Array(entries.prefix(limit))
        }
    }

    func copy(_ entry: ClipboardEntry) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(entry.text, forType: .string)
    }

    func clear() {
        entries.removeAll()
    }
}

@MainActor
final class SmartAutomationManager: ObservableObject {
    static let shared = SmartAutomationManager()

    @Published var activeAppName: String = "Finder"
    @Published var activeBundleIdentifier: String = "com.apple.finder"
    @Published var isFullscreen: Bool = false
    @Published var suggestedProfile: SmartFocusProfile = .work
    @Published var selectedProfile: SmartFocusProfile = .work
    @Published var shouldCollapseForContext: Bool = false
    @Published var lastDropSummary: String = Defaults[.smartLastDropSummary]
    @Published var recommendations: [String] = []
    @Published var contextualActions: [SmartQuickAction] = []
    @Published var isMeetingModeActive: Bool = false
    @Published var meetingModeReason: String = ""
    @Published var adaptiveModeSummary: String = "Balanced"

    @Published var pomodoroMinutes: Int = 25
    @Published var pomodoroRemaining: TimeInterval = 0
    @Published var isPomodoroRunning: Bool = false

    private var appActivationObserver: Any?
    private var contextTimer: Timer?
    private var pomodoroTimer: Timer?
    private var pomodoroEndDate: Date?
    private var thermalObserver: Any?
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        if let loaded = SmartFocusProfile(rawValue: Defaults[.smartFocusProfileRaw]) {
            selectedProfile = loaded
        }

        CalendarManager.shared.$events
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        setupObservers()
        startContextTimer()
        refreshContext()
        refreshRecommendations()
        refreshAdaptivePerformance()
    }

    deinit {
        if let appActivationObserver {
            NotificationCenter.default.removeObserver(appActivationObserver)
        }
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
        }
        contextTimer?.invalidate()
        pomodoroTimer?.invalidate()
    }

    private func setupObservers() {
        appActivationObserver = NotificationCenter.default.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshContext()
            }
        }

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAdaptivePerformance()
            }
        }
    }

    private func startContextTimer() {
        contextTimer?.invalidate()
        let interval = Defaults[.smartPerformanceSaver] ? 4.0 : 2.0
        contextTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshContext()
            }
        }
        RunLoop.main.add(contextTimer!, forMode: .common)
    }

    func refreshContext() {
        guard Defaults[.smartMasterEnabled], Defaults[.smartContextAwareness] else {
            shouldCollapseForContext = false
            return
        }

        let app = NSWorkspace.shared.frontmostApplication
        activeAppName = app?.localizedName ?? "Unknown"
        activeBundleIdentifier = app?.bundleIdentifier ?? ""
        isFullscreen = detectFrontmostFullscreen(for: app)
        suggestedProfile = deriveProfile(appName: activeAppName, bundleIdentifier: activeBundleIdentifier)
        evaluateMeetingMode()

        if Defaults[.smartAutoApplyProfiles], suggestedProfile != selectedProfile {
            applyProfile(suggestedProfile)
        }

        let forcedCollapse = shouldForceCollapseNotch(for: activeBundleIdentifier)

        shouldCollapseForContext = forcedCollapse
            || (Defaults[.smartHideInFullscreen]
                && isFullscreen
                && !shouldKeepNotchVisible(for: activeBundleIdentifier))
        refreshContextualActions()
        refreshAdaptivePerformance()
    }

    private func shouldKeepNotchVisible(for bundleIdentifier: String) -> Bool {
        let lowered = bundleIdentifier.lowercased()
        if lowered.contains("com.apple.safari") || lowered.contains("safari") {
            return true
        }

        return configuredBundleRules(from: Defaults[.smartAlwaysVisibleAppsRaw]).contains {
            lowered.contains($0)
        }
    }

    private func shouldForceCollapseNotch(for bundleIdentifier: String) -> Bool {
        let lowered = bundleIdentifier.lowercased()
        return configuredBundleRules(from: Defaults[.smartAlwaysCollapseAppsRaw]).contains {
            lowered.contains($0)
        }
    }

    private func configuredBundleRules(from raw: String) -> [String] {
        raw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    private func deriveProfile(appName: String, bundleIdentifier: String) -> SmartFocusProfile {
        if Defaults[.smartPerAppProfilesEnabled], let mapped = mappedProfile(for: bundleIdentifier) {
            return mapped
        }

        let lowered = "\(appName) \(bundleIdentifier)".lowercased()
        let meetingKeywords = ["zoom", "meet", "teams", "webex", "slack huddle", "discord"]
        if meetingKeywords.contains(where: { lowered.contains($0) }) {
            return .meeting
        }

        let codingKeywords = ["xcode", "code", "terminal", "iterm", "android studio", "pycharm"]
        if codingKeywords.contains(where: { lowered.contains($0) }) {
            return .coding
        }

        let hour = Calendar.current.component(.hour, from: Date())
        if hour >= 21 || hour < 6 {
            return .night
        }

        return .work
    }

    private func mappedProfile(for bundleIdentifier: String) -> SmartFocusProfile? {
        let bid = bundleIdentifier.lowercased()

        if bid.contains("com.apple.safari") {
            return SmartFocusProfile(rawValue: Defaults[.smartProfileForSafariRaw])
        }

        let codingApps = ["com.apple.dt.xcode", "com.microsoft.vscode", "com.google.android.studio", "com.jetbrains", "com.googlecode.iterm2", "com.apple.terminal"]
        if codingApps.contains(where: { bid.contains($0) }) {
            return SmartFocusProfile(rawValue: Defaults[.smartProfileForCodingAppsRaw])
        }

        let meetingApps = ["zoom", "teams", "webex", "meet", "discord", "slack"]
        if meetingApps.contains(where: { bid.contains($0) }) {
            return SmartFocusProfile(rawValue: Defaults[.smartProfileForMeetingAppsRaw])
        }

        let mediaApps = ["music", "spotify", "youtube", "vlc"]
        if mediaApps.contains(where: { bid.contains($0) }) {
            return SmartFocusProfile(rawValue: Defaults[.smartProfileForMediaAppsRaw])
        }

        return nil
    }

    private func evaluateMeetingMode() {
        guard Defaults[.smartMeetingModeAuto] else {
            isMeetingModeActive = false
            meetingModeReason = ""
            return
        }

        let lowered = "\(activeAppName) \(activeBundleIdentifier)".lowercased()
        let meetingAppKeywords = ["zoom", "meet", "teams", "webex", "huddle"]
        let byApp = meetingAppKeywords.contains(where: { lowered.contains($0) })

        let now = Date()
        let meetingEvent = CalendarManager.shared.events.first(where: { event in
            guard event.start <= now, event.end >= now else { return false }
            let haystack = "\(event.title) \(event.location ?? "") \(event.notes ?? "") \(event.url?.absoluteString ?? "")".lowercased()
            return ["zoom", "meet", "teams", "webex", "huddle"].contains(where: { haystack.contains($0) }) || event.isMeeting
        })

        isMeetingModeActive = byApp || meetingEvent != nil
        if byApp {
            meetingModeReason = "회의 앱 감지"
        } else if meetingEvent != nil {
            meetingModeReason = "캘린더 회의 감지"
        } else {
            meetingModeReason = ""
        }

        if isMeetingModeActive {
            BoringViewCoordinator.shared.musicLiveActivityEnabled = !Defaults[.smartMeetingSuppressLyrics]
        }
    }

    private func refreshAdaptivePerformance() {
        guard Defaults[.smartAdaptivePerformance] else { return }

        let thermal = ProcessInfo.processInfo.thermalState
        let lowPower = BatteryStatusViewModel.shared.isInLowPowerMode
        let stabilityMode = Defaults[.smartStabilityMode]

        let shouldSave = stabilityMode || lowPower || thermal == .serious || thermal == .critical
        if Defaults[.smartPerformanceSaver] != shouldSave {
            Defaults[.smartPerformanceSaver] = shouldSave
            startContextTimer()
            ClipboardHistoryManager.shared.start()
        }

        if lowPower {
            adaptiveModeSummary = "Low Power"
        } else {
            switch thermal {
            case .nominal: adaptiveModeSummary = "Balanced"
            case .fair: adaptiveModeSummary = "Warm"
            case .serious: adaptiveModeSummary = "Performance Saver"
            case .critical: adaptiveModeSummary = "Critical Saver"
            @unknown default: adaptiveModeSummary = "Balanced"
            }
        }
    }

    private func refreshContextualActions() {
        var actions: [SmartQuickAction] = []
        let bid = activeBundleIdentifier.lowercased()

        if bid.contains("safari") {
            actions.append(
                SmartQuickAction(id: "safari_capture_ocr", title: "퀵 캡처 + OCR", subtitle: "영역 캡처 후 텍스트 복사", keywords: ["capture", "ocr", "safari"]) {
                    Task { @MainActor in
                        await self.quickCaptureAndOCR(openTranslator: false)
                    }
                }
            )
            actions.append(
                SmartQuickAction(id: "safari_translate", title: "캡처 번역 열기", subtitle: "OCR 후 번역 탭 열기", keywords: ["translate", "ocr", "safari"]) {
                    Task { @MainActor in
                        await self.quickCaptureAndOCR(openTranslator: true)
                    }
                }
            )
        }

        if isMeetingModeActive {
            actions.append(
                SmartQuickAction(id: "meeting_mode", title: "회의 집중 프로필", subtitle: "노치를 회의 친화적으로 조정", keywords: ["meeting", "focus"]) {
                    self.applyProfile(.meeting)
                }
            )
        }

        if ClipboardHistoryManager.shared.entries.first != nil {
            actions.append(
                SmartQuickAction(id: "clipboard_recent", title: "최근 클립보드 붙여넣기 준비", subtitle: "최근 복사 항목을 다시 클립보드로", keywords: ["clipboard", "paste"]) {
                    if let first = ClipboardHistoryManager.shared.entries.first {
                        ClipboardHistoryManager.shared.copy(first)
                    }
                }
            )
        }

        contextualActions = Array(actions.prefix(3))
    }

    private func detectFrontmostFullscreen(for app: NSRunningApplication?) -> Bool {
        guard Defaults[.smartHideInFullscreen], let app else { return false }
        if shouldKeepNotchVisible(for: app.bundleIdentifier ?? "") {
            return false
        }

        let pid = Int32(app.processIdentifier)

        guard
            let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else {
            return false
        }

        let candidateWindows = windowList.filter { info in
            let ownerMatches = (info[kCGWindowOwnerPID as String] as? Int32) == pid
            let layer = info[kCGWindowLayer as String] as? Int ?? 1
            return ownerMatches && layer == 0
        }

        for win in candidateWindows {
            guard
                let boundsDict = win[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDict)
            else {
                continue
            }

            for screen in NSScreen.screens {
                let f = screen.frame
                let isWideMatch = abs(bounds.width - f.width) < 12
                let isHighMatch = abs(bounds.height - f.height) < 12
                let startsOnScreen = f.insetBy(dx: -8, dy: -8).contains(bounds.origin)
                if isWideMatch && isHighMatch && startsOnScreen {
                    return true
                }
            }
        }

        return false
    }

    func applyProfile(_ profile: SmartFocusProfile) {
        selectedProfile = profile
        Defaults[.smartFocusProfileRaw] = profile.rawValue

        switch profile {
        case .work:
            Defaults[.openNotchOnHover] = true
            Defaults[.showMirror] = false
            Defaults[.enableShadow] = true
            BoringViewCoordinator.shared.musicLiveActivityEnabled = true
        case .coding:
            Defaults[.openNotchOnHover] = false
            Defaults[.showMirror] = false
            Defaults[.enableShadow] = true
            BoringViewCoordinator.shared.musicLiveActivityEnabled = true
        case .meeting:
            Defaults[.openNotchOnHover] = false
            Defaults[.showMirror] = true
            Defaults[.enableShadow] = false
            BoringViewCoordinator.shared.musicLiveActivityEnabled = false
        case .night:
            Defaults[.openNotchOnHover] = true
            Defaults[.showMirror] = false
            Defaults[.enableShadow] = false
            BoringViewCoordinator.shared.musicLiveActivityEnabled = false
        }
    }

    func registerNotchOpen() {
        Defaults[.smartOpenCount] += 1
        refreshRecommendations()
    }

    func registerQuickActionUsed() {
        Defaults[.smartQuickActionCount] += 1
        refreshRecommendations()
    }

    func refreshRecommendations() {
        var hints: [String] = []

        if Defaults[.smartPerAppProfilesEnabled] {
            hints.append("앱별 프로필 자동 전환이 켜져 있습니다. Safari/Xcode/회의 앱/미디어 앱에서 자동 적용됩니다.")
        }

        if isMeetingModeActive {
            hints.append("회의 모드 활성화됨(\(meetingModeReason)). 화면 노출을 줄이는 프로필을 추천합니다.")
        }

        if Defaults[.smartClipboardHistoryEnabled], ClipboardHistoryManager.shared.entries.count < 3 {
            hints.append("클립보드 히스토리가 켜져 있습니다. 복사한 텍스트를 Smart 탭에서 바로 재사용할 수 있습니다.")
        }

        if Defaults[.smartOpenCount] > 10 && Defaults[.smartQuickActionCount] < 3 {
            hints.append("퀵 액션을 자주 쓰도록 Smart 탭 상단 커맨드 팔레트를 활용해 보세요.")
        }

        if Defaults[.smartDropCount] > 8 && !Defaults[.smartAutoOpenLinks] {
            hints.append("링크를 자주 드롭하고 있습니다. Smart Drop에서 링크 자동 열기를 켜면 더 빠릅니다.")
        }

        let hasCustomShortcut = !Defaults[.smartShortcut1Command].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !Defaults[.smartShortcut2Command].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !Defaults[.smartShortcut3Command].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !hasCustomShortcut {
            hints.append("자주 쓰는 Shortcut 또는 shell 명령을 Smart Shortcuts에 등록해 보세요.")
        }

        if hints.isEmpty {
            hints.append("현재 설정이 안정적으로 동작 중입니다. 필요하면 상황 인식 자동 프로필만 켜두세요.")
        }

        recommendations = hints
    }

    func quickActions(matching query: String) -> [SmartQuickAction] {
        guard Defaults[.smartMasterEnabled], Defaults[.smartQuickActions] else { return [] }

        let all: [SmartQuickAction] = [
            SmartQuickAction(
                id: "brightness_up",
                title: "밝기 +10%",
                subtitle: "화면 밝기를 올립니다",
                keywords: ["brightness", "light", "밝기", "up"]
            ) {
                BrightnessManager.shared.setRelative(delta: 0.1)
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "brightness_down",
                title: "밝기 -10%",
                subtitle: "화면 밝기를 내립니다",
                keywords: ["brightness", "light", "밝기", "down"]
            ) {
                BrightnessManager.shared.setRelative(delta: -0.1)
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "volume_up",
                title: "음량 +",
                subtitle: "볼륨을 한 단계 올립니다",
                keywords: ["volume", "sound", "audio", "음량"]
            ) {
                Task { @MainActor in
                    VolumeManager.shared.increase()
                    self.registerQuickActionUsed()
                }
            },
            SmartQuickAction(
                id: "volume_down",
                title: "음량 -",
                subtitle: "볼륨을 한 단계 내립니다",
                keywords: ["volume", "sound", "audio", "음량"]
            ) {
                Task { @MainActor in
                    VolumeManager.shared.decrease()
                    self.registerQuickActionUsed()
                }
            },
            SmartQuickAction(
                id: "mute",
                title: "음소거 토글",
                subtitle: "출력 음소거 상태를 전환합니다",
                keywords: ["mute", "sound", "audio", "음소거"]
            ) {
                Task { @MainActor in
                    VolumeManager.shared.toggleMuteAction()
                    self.registerQuickActionUsed()
                }
            },
            SmartQuickAction(
                id: "open_settings",
                title: "설정 열기",
                subtitle: "이강민앱 설정 창을 엽니다",
                keywords: ["settings", "preferences", "설정"]
            ) {
                SettingsWindowController.shared.showWindow()
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "open_sound",
                title: "사운드 설정 열기",
                subtitle: "macOS 사운드 설정으로 이동합니다",
                keywords: ["sound", "audio", "output", "사운드"]
            ) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "profile_work",
                title: "프로필: Work",
                subtitle: "업무용 UI 설정을 적용합니다",
                keywords: ["profile", "work", "업무"]
            ) {
                self.applyProfile(.work)
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "profile_coding",
                title: "프로필: Coding",
                subtitle: "코딩용 UI 설정을 적용합니다",
                keywords: ["profile", "coding", "개발"]
            ) {
                self.applyProfile(.coding)
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "profile_meeting",
                title: "프로필: Meeting",
                subtitle: "회의용 UI 설정을 적용합니다",
                keywords: ["profile", "meeting", "회의"]
            ) {
                self.applyProfile(.meeting)
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "profile_night",
                title: "프로필: Night",
                subtitle: "야간용 UI 설정을 적용합니다",
                keywords: ["profile", "night", "야간"]
            ) {
                self.applyProfile(.night)
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "open_shelf",
                title: "Shelf 열기",
                subtitle: "노치를 Shelf 탭으로 전환합니다",
                keywords: ["shelf", "drop", "tray"]
            ) {
                BoringViewCoordinator.shared.currentView = .shelf
                self.registerQuickActionUsed()
            },
            SmartQuickAction(
                id: "quick_capture_ocr",
                title: "퀵 캡처 + OCR",
                subtitle: "캡처 후 텍스트를 추출해 복사합니다",
                keywords: ["capture", "ocr", "text", "번역"]
            ) {
                guard Defaults[.smartQuickCaptureEnabled] else { return }
                Task { @MainActor in
                    await self.quickCaptureAndOCR(openTranslator: false)
                    self.registerQuickActionUsed()
                }
            },
            SmartQuickAction(
                id: "quick_capture_translate",
                title: "퀵 캡처 번역",
                subtitle: "OCR 결과를 번역 페이지로 엽니다",
                keywords: ["capture", "ocr", "translate", "번역"]
            ) {
                guard Defaults[.smartQuickCaptureEnabled] else { return }
                Task { @MainActor in
                    await self.quickCaptureAndOCR(openTranslator: true)
                    self.registerQuickActionUsed()
                }
            }
        ]

        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { action in
            action.title.lowercased().contains(q)
                || action.subtitle.lowercased().contains(q)
                || action.keywords.contains(where: { $0.contains(q) })
        }
    }

    func runShortcut(slot: Int) {
        let command: String
        switch slot {
        case 1:
            command = Defaults[.smartShortcut1Command]
        case 2:
            command = Defaults[.smartShortcut2Command]
        case 3:
            command = Defaults[.smartShortcut3Command]
        default:
            return
        }

        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        executeShellCommand(trimmed)
        registerQuickActionUsed()
    }

    private func executeShellCommand(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            NSLog("Smart shortcut failed: \(error.localizedDescription)")
        }
    }

    private func executeShellCommandAndWait(_ command: String) async {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            process.terminationHandler = { _ in
                continuation.resume()
            }

            do {
                try process.run()
            } catch {
                continuation.resume()
            }
        }
    }

    func quickCaptureAndOCR(openTranslator: Bool) async {
        await executeShellCommandAndWait("/usr/sbin/screencapture -i -c")

        let pasteboard = NSPasteboard.general
        guard let tiff = pasteboard.data(forType: .tiff),
              let image = NSImage(data: tiff),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            lastDropSummary = "퀵 캡처 취소됨 또는 이미지 없음"
            return
        }

        let recognized = await recognizeText(in: cgImage)
        let trimmed = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastDropSummary = "OCR 텍스트를 찾지 못했습니다"
            return
        }

        pasteboard.clearContents()
        pasteboard.setString(trimmed, forType: .string)
        lastDropSummary = "OCR 완료: \(trimmed.prefix(60))"

        if openTranslator,
           let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://translate.google.com/?sl=auto&tl=ko&text=\(encoded)&op=translate") {
            NSWorkspace.shared.open(url)
        }
    }

    private func recognizeText(in cgImage: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { request, _ in
                    let observations = request.results as? [VNRecognizedTextObservation] ?? []
                    let text = observations
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")
                    continuation.resume(returning: text)
                }

                request.recognitionLanguages = ["ko-KR", "en-US", "ja-JP"]
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage)
                try? handler.perform([request])
            }
        }
    }

    func handleSmartDrop(_ providers: [NSItemProvider]) {
        guard Defaults[.smartMasterEnabled] else {
            ShelfStateViewModel.shared.load(providers)
            return
        }
        guard !providers.isEmpty else { return }

        Task { @MainActor in
            let dropped = await ShelfDropService.items(from: providers)
            guard !dropped.isEmpty else { return }

            ShelfStateViewModel.shared.add(dropped)
            Defaults[.smartDropCount] += dropped.count

            let summary = summarizeDroppedItems(dropped)
            lastDropSummary = summary
            Defaults[.smartLastDropSummary] = summary

            if Defaults[.smartDropRouting], let first = dropped.first {
                routeDropAction(for: first)
            }

            BoringViewCoordinator.shared.currentView = .shelf
            refreshRecommendations()
        }
    }

    private func summarizeDroppedItems(_ items: [ShelfItem]) -> String {
        var fileCount = 0
        var linkCount = 0
        var textCount = 0

        for item in items {
            switch item.kind {
            case .file:
                fileCount += 1
            case .link:
                linkCount += 1
            case .text:
                textCount += 1
            }
        }

        return "드롭 완료: 파일 \(fileCount)개, 링크 \(linkCount)개, 텍스트 \(textCount)개"
    }

    private func routeDropAction(for item: ShelfItem) {
        switch item.kind {
        case .link(let url):
            if Defaults[.smartAutoOpenLinks] {
                NSWorkspace.shared.open(url)
            }
        case .text(let string):
            guard Defaults[.smartAutoCopyTextDrops] else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(string, forType: .string)
        case .file:
            guard Defaults[.smartAutoCopyImageDrops], let fileURL = item.fileURL else { return }
            let ext = fileURL.pathExtension.lowercased()
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "bmp"]
            guard imageExts.contains(ext), let image = NSImage(contentsOf: fileURL) else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([image])
        }
    }

    var nextEventSummary: String {
        let now = Date()
        guard let event = CalendarManager.shared.events
            .filter({ $0.end > now })
            .sorted(by: { $0.start < $1.start })
            .first
        else {
            return "다음 일정 없음"
        }

        if event.start <= now && event.end > now {
            return "진행 중: \(event.title)"
        }

        let interval = max(0, event.start.timeIntervalSince(now))
        return "다음 일정 \(formatInterval(interval)): \(event.title)"
    }

    private func formatInterval(_ interval: TimeInterval) -> String {
        let total = Int(interval)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours)시간 \(minutes)분 후"
        }
        return "\(minutes)분 후"
    }

    func startPomodoro(minutes: Int? = nil) {
        if let minutes {
            pomodoroMinutes = min(max(minutes, 1), 120)
        }

        if pomodoroRemaining <= 0 {
            pomodoroRemaining = TimeInterval(pomodoroMinutes * 60)
        }

        pomodoroEndDate = Date().addingTimeInterval(pomodoroRemaining)
        isPomodoroRunning = true
        ensurePomodoroTimer()
    }

    func togglePomodoro() {
        if isPomodoroRunning {
            pausePomodoro()
        } else {
            startPomodoro()
        }
    }

    func resetPomodoro() {
        isPomodoroRunning = false
        pomodoroEndDate = nil
        pomodoroRemaining = TimeInterval(pomodoroMinutes * 60)
    }

    private func pausePomodoro() {
        guard let endDate = pomodoroEndDate else {
            isPomodoroRunning = false
            return
        }
        pomodoroRemaining = max(0, endDate.timeIntervalSinceNow)
        isPomodoroRunning = false
        pomodoroEndDate = nil
    }

    private func ensurePomodoroTimer() {
        if pomodoroTimer != nil { return }

        pomodoroTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickPomodoro()
            }
        }

        if let pomodoroTimer {
            RunLoop.main.add(pomodoroTimer, forMode: .common)
        }
    }

    private func tickPomodoro() {
        guard isPomodoroRunning, let endDate = pomodoroEndDate else { return }

        let remaining = endDate.timeIntervalSinceNow
        if remaining <= 0 {
            isPomodoroRunning = false
            pomodoroEndDate = nil
            pomodoroRemaining = 0
            NSSound.beep()
            return
        }

        pomodoroRemaining = remaining
    }
}
