//
//  Constants.swift
//  boringNotch
//
//  Created by Richard Kunkli on 2024. 10. 17..
//

import SwiftUI
import Defaults

private let availableDirectories = FileManager
    .default
    .urls(for: .documentDirectory, in: .userDomainMask)
let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
let bundleIdentifier = Bundle.main.bundleIdentifier!
let appVersion = "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))"

let temporaryDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
let spacing: CGFloat = 16

struct CustomVisualizer: Codable, Hashable, Equatable, Defaults.Serializable {
    let UUID: UUID
    var name: String
    var url: URL
    var speed: CGFloat = 1.0
}

enum CalendarSelectionState: Codable, Defaults.Serializable {
    case all
    case selected(Set<String>)
}

enum HideNotchOption: String, Defaults.Serializable {
    case always
    case nowPlayingOnly
    case never
}

// Define notification names at file scope
extension Notification.Name {
    static let mediaControllerChanged = Notification.Name("mediaControllerChanged")
}

// Media controller types for selection in settings
enum MediaControllerType: String, CaseIterable, Identifiable, Defaults.Serializable {
    case nowPlaying = "Now Playing"
    case appleMusic = "Apple Music"
    case spotify = "Spotify"
    case youtubeMusic = "YouTube Music"
    
    var id: String { self.rawValue }
}

// Sneak peek styles for selection in settings
enum SneakPeekStyle: String, CaseIterable, Identifiable, Defaults.Serializable {
    case standard = "Default"
    case inline = "Inline"
    
    var id: String { self.rawValue }
}

enum CinematicTransitionIntensity: String, CaseIterable, Identifiable, Defaults.Serializable {
    case soft = "Soft"
    case classic = "Classic"
    case intense = "Intense"

    var id: String { rawValue }
}

enum CinematicMoodPreset: String, CaseIterable, Identifiable, Defaults.Serializable {
    case poetic = "Poetic"
    case balanced = "Balanced"
    case vivid = "Vivid"

    var id: String { rawValue }
}

// Action to perform when Option (⌥) is held while pressing media keys
enum OptionKeyAction: String, CaseIterable, Identifiable, Defaults.Serializable {
    case openSettings = "Open System Settings"
    case showHUD = "Show HUD"
    case none = "No Action"

    var id: String { self.rawValue }
}

enum BatteryDisplayMode: String, CaseIterable, Identifiable, Defaults.Serializable {
    case charge = "Current Charge"
    case efficiency = "Battery Efficiency"

    var id: String { self.rawValue }
}

extension Defaults.Keys {
    // MARK: General
    static let menubarIcon = Key<Bool>("menubarIcon", default: true)
    static let showOnAllDisplays = Key<Bool>("showOnAllDisplays", default: false)
    static let automaticallySwitchDisplay = Key<Bool>("automaticallySwitchDisplay", default: true)
    static let releaseName = Key<String>("releaseName", default: "Flying Rabbit 🐇🪽")
    
    // MARK: Behavior
    static let minimumHoverDuration = Key<TimeInterval>("minimumHoverDuration", default: 0.3)
    static let enableHaptics = Key<Bool>("enableHaptics", default: true)
    static let openNotchOnHover = Key<Bool>("openNotchOnHover", default: true)
    static let extendHoverArea = Key<Bool>("extendHoverArea", default: false)
    static let notchHeightMode = Key<WindowHeightMode>(
        "notchHeightMode",
        default: WindowHeightMode.matchRealNotchSize
    )
    static let nonNotchHeightMode = Key<WindowHeightMode>(
        "nonNotchHeightMode",
        default: WindowHeightMode.matchMenuBar
    )
    static let nonNotchHeight = Key<CGFloat>("nonNotchHeight", default: 32)
    static let notchHeight = Key<CGFloat>("notchHeight", default: 32)
    //static let openLastTabByDefault = Key<Bool>("openLastTabByDefault", default: false)
    static let showOnLockScreen = Key<Bool>("showOnLockScreen", default: false)
    static let hideFromScreenRecording = Key<Bool>("hideFromScreenRecording", default: false)
    
    // MARK: Appearance
    static let showEmojis = Key<Bool>("showEmojis", default: false)
    //static let alwaysShowTabs = Key<Bool>("alwaysShowTabs", default: true)
    static let showMirror = Key<Bool>("showMirror", default: false)
    static let mirrorShape = Key<MirrorShapeEnum>("mirrorShape", default: MirrorShapeEnum.rectangle)
    static let settingsIconInNotch = Key<Bool>("settingsIconInNotch", default: true)
    static let lightingEffect = Key<Bool>("lightingEffect", default: true)
    static let enableShadow = Key<Bool>("enableShadow", default: true)
    static let cornerRadiusScaling = Key<Bool>("cornerRadiusScaling", default: true)

    static let showNotHumanFace = Key<Bool>("showNotHumanFace", default: true)
    static let tileShowLabels = Key<Bool>("tileShowLabels", default: false)
    static let showCalendar = Key<Bool>("showCalendar", default: false)
    static let hideCompletedReminders = Key<Bool>("hideCompletedReminders", default: true)
    static let sliderColor = Key<SliderColorEnum>(
        "sliderUseAlbumArtColor",
        default: SliderColorEnum.white
    )
    static let playerColorTinting = Key<Bool>("playerColorTinting", default: true)
    static let useMusicVisualizer = Key<Bool>("useMusicVisualizer", default: true)
    static let cinematicNotchTransition = Key<Bool>("cinematicNotchTransition", default: true)
    static let cinematicTransitionIntensity = Key<CinematicTransitionIntensity>(
        "cinematicTransitionIntensity",
        default: .classic
    )
    static let cinematicMoodPreset = Key<CinematicMoodPreset>(
        "cinematicMoodPreset",
        default: .balanced
    )
    static let audioReactiveAlbumGlow = Key<Bool>("audioReactiveAlbumGlow", default: true)
    static let vinylAlbumArt = Key<Bool>("vinylAlbumArt", default: true)
    static let notchEdgeSpectrum = Key<Bool>("notchEdgeSpectrum", default: true)
    static let albumMeshGradient = Key<Bool>("albumMeshGradient", default: true)
    static let hudRippleEffect = Key<Bool>("hudRippleEffect", default: true)
    static let customVisualizers = Key<[CustomVisualizer]>("customVisualizers", default: [])
    static let selectedVisualizer = Key<CustomVisualizer?>("selectedVisualizer", default: nil)
    
    // MARK: Gestures
    static let enableGestures = Key<Bool>("enableGestures", default: true)
    static let closeGestureEnabled = Key<Bool>("closeGestureEnabled", default: true)
    static let gestureSensitivity = Key<CGFloat>("gestureSensitivity", default: 200.0)
    
    // MARK: Media playback
    static let coloredSpectrogram = Key<Bool>("coloredSpectrogram", default: true)
    static let enableSneakPeek = Key<Bool>("enableSneakPeek", default: false)
    static let sneakPeekStyles = Key<SneakPeekStyle>("sneakPeekStyles", default: .standard)
    static let waitInterval = Key<Double>("waitInterval", default: 3)
    static let showShuffleAndRepeat = Key<Bool>("showShuffleAndRepeat", default: false)
    static let enableLyrics = Key<Bool>("enableLyrics", default: true)
    static let musicControlSlots = Key<[MusicControlButton]>(
        "musicControlSlots",
        default: MusicControlButton.defaultLayout
    )
    static let musicControlSlotLimit = Key<Int>(
        "musicControlSlotLimit",
        default: MusicControlButton.defaultLayout.count
    )
    
    // MARK: Battery
    static let showPowerStatusNotifications = Key<Bool>("showPowerStatusNotifications", default: true)
    static let showBatteryIndicator = Key<Bool>("showBatteryIndicator", default: true)
    static let showBatteryPercentage = Key<Bool>("showBatteryPercentage", default: true)
    static let showPowerStatusIcons = Key<Bool>("showPowerStatusIcons", default: true)
    static let batteryDisplayMode = Key<BatteryDisplayMode>("batteryDisplayMode", default: .charge)
    
    // MARK: Downloads
    static let enableDownloadListener = Key<Bool>("enableDownloadListener", default: true)
    static let enableSafariDownloads = Key<Bool>("enableSafariDownloads", default: true)
    static let selectedDownloadIndicatorStyle = Key<DownloadIndicatorStyle>("selectedDownloadIndicatorStyle", default: DownloadIndicatorStyle.progress)
    static let selectedDownloadIconStyle = Key<DownloadIconStyle>("selectedDownloadIconStyle", default: DownloadIconStyle.onlyAppIcon)
    
    // MARK: HUD
    static let hudReplacement = Key<Bool>("hudReplacement", default: false)
    static let inlineHUD = Key<Bool>("inlineHUD", default: false)
    static let enableGradient = Key<Bool>("enableGradient", default: false)
    static let systemEventIndicatorShadow = Key<Bool>("systemEventIndicatorShadow", default: false)
    static let systemEventIndicatorUseAccent = Key<Bool>("systemEventIndicatorUseAccent", default: false)
    static let showOpenNotchHUD = Key<Bool>("showOpenNotchHUD", default: true)
    static let showOpenNotchHUDPercentage = Key<Bool>("showOpenNotchHUDPercentage", default: true)
    static let showClosedNotchHUDPercentage = Key<Bool>("showClosedNotchHUDPercentage", default: false)
    // Option key modifier behaviour for media keys
    static let optionKeyAction = Key<OptionKeyAction>("optionKeyAction", default: OptionKeyAction.openSettings)
    
    // MARK: Shelf
    static let boringShelf = Key<Bool>("boringShelf", default: true)
    static let openShelfByDefault = Key<Bool>("openShelfByDefault", default: true)
    static let shelfTapToOpen = Key<Bool>("shelfTapToOpen", default: true)
    static let quickShareProvider = Key<String>("quickShareProvider", default: QuickShareProvider.defaultProvider.id)
    static let copyOnDrag = Key<Bool>("copyOnDrag", default: false)
    static let autoRemoveShelfItems = Key<Bool>("autoRemoveShelfItems", default: false)
    static let expandedDragDetection = Key<Bool>("expandedDragDetection", default: true)
    
    // MARK: Calendar
    static let calendarSelectionState = Key<CalendarSelectionState>("calendarSelectionState", default: .all)
    static let hideAllDayEvents = Key<Bool>("hideAllDayEvents", default: false)
    static let showFullEventTitles = Key<Bool>("showFullEventTitles", default: false)
    static let autoScrollToNextEvent = Key<Bool>("autoScrollToNextEvent", default: true)
    
    // MARK: Fullscreen Media Detection
    static let hideNotchOption = Key<HideNotchOption>("hideNotchOption", default: .nowPlayingOnly)
    
    // MARK: Media Controller
    static let mediaController = Key<MediaControllerType>("mediaController", default: defaultMediaController)
    
    // MARK: Advanced Settings
    static let useCustomAccentColor = Key<Bool>("useCustomAccentColor", default: false)
    static let customAccentColorData = Key<Data?>("customAccentColorData", default: nil)
    // Show or hide the title bar
    static let hideTitleBar = Key<Bool>("hideTitleBar", default: true)
    
    // Helper to determine the default media controller based on NowPlaying deprecation status
    static var defaultMediaController: MediaControllerType {
        if MusicManager.shared.isNowPlayingDeprecated {
            return .appleMusic
        } else {
            return .nowPlaying
        }
    }

    static let didClearLegacyURLCacheV1 = Key<Bool>("didClearLegacyURLCache_v1", default: false)

    // MARK: Smart Hub
    static let smartContextAwareness = Key<Bool>("smartContextAwareness", default: true)
    static let smartHideInFullscreen = Key<Bool>("smartHideInFullscreen", default: true)
    static let smartAutoApplyProfiles = Key<Bool>("smartAutoApplyProfiles", default: true)
    static let smartQuickActions = Key<Bool>("smartQuickActions", default: true)
    static let smartDropRouting = Key<Bool>("smartDropRouting", default: true)
    static let smartAutoOpenLinks = Key<Bool>("smartAutoOpenLinks", default: false)
    static let smartAutoCopyTextDrops = Key<Bool>("smartAutoCopyTextDrops", default: true)
    static let smartAutoCopyImageDrops = Key<Bool>("smartAutoCopyImageDrops", default: false)
    static let smartLiveActivities = Key<Bool>("smartLiveActivities", default: true)
    static let smartAudioHub = Key<Bool>("smartAudioHub", default: true)
    static let smartMasterEnabled = Key<Bool>("smartMasterEnabled", default: true)
    static let smartShowQuickActionSearch = Key<Bool>("smartShowQuickActionSearch", default: true)
    static let smartShowPomodoroModule = Key<Bool>("smartShowPomodoroModule", default: true)
    static let smartShowNextEventModule = Key<Bool>("smartShowNextEventModule", default: true)
    static let smartAudioShowVolumeSlider = Key<Bool>("smartAudioShowVolumeSlider", default: true)
    static let smartAudioShowMuteButton = Key<Bool>("smartAudioShowMuteButton", default: true)
    static let smartAudioShowSoundSettingsButton = Key<Bool>("smartAudioShowSoundSettingsButton", default: true)
    static let smartPerformanceSaver = Key<Bool>("smartPerformanceSaver", default: false)
    static let smartAdaptivePerformance = Key<Bool>("smartAdaptivePerformance", default: true)
    static let smartMaskNowPlayingText = Key<Bool>("smartMaskNowPlayingText", default: false)
    static let smartMeetingModeAuto = Key<Bool>("smartMeetingModeAuto", default: true)
    static let smartMeetingSuppressLyrics = Key<Bool>("smartMeetingSuppressLyrics", default: true)
    static let smartMeetingSuppressFace = Key<Bool>("smartMeetingSuppressFace", default: true)
    static let smartPerAppProfilesEnabled = Key<Bool>("smartPerAppProfilesEnabled", default: true)
    static let smartProfileForSafariRaw = Key<String>("smartProfileForSafariRaw", default: "work")
    static let smartProfileForCodingAppsRaw = Key<String>("smartProfileForCodingAppsRaw", default: "coding")
    static let smartProfileForMeetingAppsRaw = Key<String>("smartProfileForMeetingAppsRaw", default: "meeting")
    static let smartProfileForMediaAppsRaw = Key<String>("smartProfileForMediaAppsRaw", default: "night")
    static let smartAlwaysVisibleAppsRaw = Key<String>("smartAlwaysVisibleAppsRaw", default: "com.apple.safari")
    static let smartAlwaysCollapseAppsRaw = Key<String>("smartAlwaysCollapseAppsRaw", default: "")
    static let smartClipboardHistoryEnabled = Key<Bool>("smartClipboardHistoryEnabled", default: true)
    static let smartClipboardHistoryLimit = Key<Int>("smartClipboardHistoryLimit", default: 12)
    static let smartQuickCaptureEnabled = Key<Bool>("smartQuickCaptureEnabled", default: true)
    static let smartLyricsCacheData = Key<Data>("smartLyricsCacheData", default: Data())
    static let smartEnableManualLyricsOverride = Key<Bool>("smartEnableManualLyricsOverride", default: true)
    static let smartShowLyricsFeedback = Key<Bool>("smartShowLyricsFeedback", default: true)
    static let showHoverLyricsOnIdleNotch = Key<Bool>("showHoverLyricsOnIdleNotch", default: true)
    static let faceFollowsCursor = Key<Bool>("faceFollowsCursor", default: true)
    static let showBatteryHealthInsights = Key<Bool>("showBatteryHealthInsights", default: true)
    static let smartShowBatteryTrend = Key<Bool>("smartShowBatteryTrend", default: true)
    static let smartBatteryEfficiencyHistoryData = Key<Data>("smartBatteryEfficiencyHistoryData", default: Data())
    static let smartShowWeatherModule = Key<Bool>("smartShowWeatherModule", default: true)
    static let smartWeatherAdaptiveBackground = Key<Bool>("smartWeatherAdaptiveBackground", default: true)
    static let smartWeatherFallbackCity = Key<String>("smartWeatherFallbackCity", default: "Seoul")
    static let smartSceneModeRaw = Key<String>("smartSceneModeRaw", default: "chill")
    static let smartNowPlayingWaveform = Key<Bool>("smartNowPlayingWaveform", default: true)
    static let smartSummaryCardEnabled = Key<Bool>("smartSummaryCardEnabled", default: true)
    static let smartAmbientPulseEnabled = Key<Bool>("smartAmbientPulseEnabled", default: true)
    static let smartEasterEggEnabled = Key<Bool>("smartEasterEggEnabled", default: true)
    static let smartInsightCardEnabled = Key<Bool>("smartInsightCardEnabled", default: false)
    static let smartInsightLastDate = Key<String>("smartInsightLastDate", default: "")
    static let smartInsightDailyOpenCount = Key<Int>("smartInsightDailyOpenCount", default: 0)
    static let smartInsightStreakDays = Key<Int>("smartInsightStreakDays", default: 1)
    static let smartStabilityMode = Key<Bool>("smartStabilityMode", default: false)
    static let smartFocusProfileRaw = Key<String>("smartFocusProfileRaw", default: "work")
    static let smartShortcut1Name = Key<String>("smartShortcut1Name", default: "Open Downloads")
    static let smartShortcut1Command = Key<String>("smartShortcut1Command", default: "open ~/Downloads")
    static let smartShortcut2Name = Key<String>("smartShortcut2Name", default: "Focus On")
    static let smartShortcut2Command = Key<String>("smartShortcut2Command", default: "shortcuts run \"Turn Focus On\"")
    static let smartShortcut3Name = Key<String>("smartShortcut3Name", default: "Battery")
    static let smartShortcut3Command = Key<String>("smartShortcut3Command", default: "pmset -g batt")
    static let smartOpenCount = Key<Int>("smartOpenCount", default: 0)
    static let smartDropCount = Key<Int>("smartDropCount", default: 0)
    static let smartQuickActionCount = Key<Int>("smartQuickActionCount", default: 0)
    static let smartLastDropSummary = Key<String>("smartLastDropSummary", default: "아직 드롭된 항목이 없습니다")
}
