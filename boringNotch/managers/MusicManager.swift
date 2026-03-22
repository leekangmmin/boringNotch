//
//  MusicManager.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 03/08/24.
//
import AppKit
import Combine
import Defaults
import SwiftUI

let defaultImage: NSImage = .init(
    systemSymbolName: "heart.fill",
    accessibilityDescription: "Album Art"
)!

class MusicManager: ObservableObject {
    private struct CachedLyricsPayload: Codable {
        let plain: String
        let synced: String
        let isManualOverride: Bool
    }

    // MARK: - Properties
    static let shared = MusicManager()
    private var cancellables = Set<AnyCancellable>()
    private var controllerCancellables = Set<AnyCancellable>()
    private var debounceIdleTask: Task<Void, Never>?

    // Helper to check if macOS has removed support for NowPlayingController
    public private(set) var isNowPlayingDeprecated: Bool = false
    private let mediaChecker = MediaChecker()

    // Active controller
    private var activeController: (any MediaControllerProtocol)?

    // Published properties for UI
    @Published var songTitle: String = "I'm Handsome"
    @Published var artistName: String = "Me"
    @Published var albumArt: NSImage = defaultImage
    @Published var isPlaying = false
    @Published var album: String = "Self Love"
    @Published var isPlayerIdle: Bool = true
    @Published var animations: BoringAnimations = .init()
    @Published var avgColor: NSColor = .white
    @Published var bundleIdentifier: String? = nil
    @Published var songDuration: TimeInterval = 0
    @Published var elapsedTime: TimeInterval = 0
    @Published var timestampDate: Date = .init()
    @Published var playbackRate: Double = 1
    @Published var isShuffled: Bool = false
    @Published var repeatMode: RepeatMode = .off
    @Published var volume: Double = 0.5
    @Published var volumeControlSupported: Bool = true
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Published var usingAppIconForArtwork: Bool = false
    @Published var currentLyrics: String = ""
    @Published var isFetchingLyrics: Bool = false
    @Published var syncedLyrics: [(time: Double, text: String)] = []
    @Published var canFavoriteTrack: Bool = false
    @Published var isFavoriteTrack: Bool = false
    @Published var hasManualLyricsOverride: Bool = false

    private var artworkData: Data? = nil
    private var lyricsCache: [String: CachedLyricsPayload] = [:]

    // Store last values at the time artwork was changed
    private var lastArtworkTitle: String = "I'm Handsome"
    private var lastArtworkArtist: String = "Me"
    private var lastArtworkAlbum: String = "Self Love"
    private var lastArtworkBundleIdentifier: String? = nil

    @Published var isFlipping: Bool = false
    private var flipWorkItem: DispatchWorkItem?

    @Published var isTransitioning: Bool = false
    private var transitionWorkItem: DispatchWorkItem?

    // MARK: - Initialization
    init() {
        loadLyricsCache()

        // Listen for changes to the default controller preference
        NotificationCenter.default.publisher(for: Notification.Name.mediaControllerChanged)
            .sink { [weak self] _ in
                self?.setActiveControllerBasedOnPreference()
            }
            .store(in: &cancellables)

        // Initialize deprecation check asynchronously
        Task { @MainActor in
            do {
                self.isNowPlayingDeprecated = try await self.mediaChecker.checkDeprecationStatus()
                print("Deprecation check completed: \(self.isNowPlayingDeprecated)")
            } catch {
                print("Failed to check deprecation status: \(error). Defaulting to false.")
                self.isNowPlayingDeprecated = false
            }
            
            // Initialize the active controller after deprecation check
            self.setActiveControllerBasedOnPreference()
        }
    }

    deinit {
        destroy()
    }
    
    public func destroy() {
        debounceIdleTask?.cancel()
        cancellables.removeAll()
        controllerCancellables.removeAll()
        flipWorkItem?.cancel()
        transitionWorkItem?.cancel()

        // Release active controller
        activeController = nil
    }

    // MARK: - Setup Methods
    private func createController(for type: MediaControllerType) -> (any MediaControllerProtocol)? {
        // Cleanup previous controller
        if activeController != nil {
            controllerCancellables.removeAll()
            activeController = nil
        }

        let newController: (any MediaControllerProtocol)?

        switch type {
        case .nowPlaying:
            // Only create NowPlayingController if not deprecated on this macOS version
            if !self.isNowPlayingDeprecated {
                newController = NowPlayingController()
            } else {
                return nil
            }
        case .appleMusic:
            newController = AppleMusicController()
        case .spotify:
            newController = SpotifyController()
        case .youtubeMusic:
            newController = YouTubeMusicController()
        }

        // Set up state observation for the new controller
        if let controller = newController {
            controller.playbackStatePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] state in
                    guard let self = self,
                          self.activeController === controller else { return }
                    self.updateFromPlaybackState(state)
                }
                .store(in: &controllerCancellables)
        }

        return newController
    }

    private func setActiveControllerBasedOnPreference() {
        let preferredType = Defaults[.mediaController]
        print("Preferred Media Controller: \(preferredType)")

        // If NowPlaying is deprecated but that's the preference, use Apple Music instead
        let controllerType = (self.isNowPlayingDeprecated && preferredType == .nowPlaying)
            ? .appleMusic
            : preferredType

        if let controller = createController(for: controllerType) {
            setActiveController(controller)
        } else if controllerType != .appleMusic, let fallbackController = createController(for: .appleMusic) {
            // Fallback to Apple Music if preferred controller couldn't be created
            setActiveController(fallbackController)
        }
    }

    private func setActiveController(_ controller: any MediaControllerProtocol) {
        // Cancel any existing flip animation
        flipWorkItem?.cancel()

        // Set new active controller
        activeController = controller
        
        self.canFavoriteTrack = controller.supportsFavorite

        // Get current state from active controller
        forceUpdate()
    }

    // MARK: - Update Methods
    @MainActor
    private func updateFromPlaybackState(_ state: PlaybackState) {
        if state.bundleIdentifier.contains("youtube-music") || state.bundleIdentifier.contains("youtube") {
            let nativePlainLyrics = state.plainLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
            let nativeSyncedLyrics = state.syncedLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
            if !nativePlainLyrics.isEmpty || !nativeSyncedLyrics.isEmpty {
                self.currentLyrics = nativePlainLyrics.isEmpty ? nativeSyncedLyrics : nativePlainLyrics
                self.syncedLyrics = nativeSyncedLyrics.isEmpty ? [] : self.parseLRC(nativeSyncedLyrics)
                self.isFetchingLyrics = false
                self.hasManualLyricsOverride = false
            }
        }

        // Check for playback state changes (playing/paused)
        if state.isPlaying != self.isPlaying {
            NSLog("Playback state changed: \(state.isPlaying ? "Playing" : "Paused")")
            withAnimation(.smooth) {
                self.isPlaying = state.isPlaying
                self.updateIdleState(state: state.isPlaying)
            }

            if state.isPlaying && !state.title.isEmpty && !state.artist.isEmpty {
                self.updateSneakPeek()
            }
        }

        // Check for changes in track metadata using last artwork change values
        let titleChanged = state.title != self.lastArtworkTitle
        let artistChanged = state.artist != self.lastArtworkArtist
        let albumChanged = state.album != self.lastArtworkAlbum
        let bundleChanged = state.bundleIdentifier != self.lastArtworkBundleIdentifier

        // Check for artwork changes
        let artworkChanged = state.artwork != nil && state.artwork != self.artworkData
        let hasContentChange = titleChanged || artistChanged || albumChanged || artworkChanged || bundleChanged

        // Handle artwork and visual transitions for changed content
        if hasContentChange {
            self.triggerFlipAnimation()

            if artworkChanged, let artwork = state.artwork {
                self.updateArtwork(artwork)
            } else if state.artwork == nil {
                // Try to use app icon if no artwork but track changed
                if let appIconImage = AppIconAsNSImage(for: state.bundleIdentifier) {
                    self.usingAppIconForArtwork = true
                    self.updateAlbumArt(newAlbumArt: appIconImage)
                }
            }
            self.artworkData = state.artwork

            if artworkChanged || state.artwork == nil {
                // Update last artwork change values
                self.lastArtworkTitle = state.title
                self.lastArtworkArtist = state.artist
                self.lastArtworkAlbum = state.album
                self.lastArtworkBundleIdentifier = state.bundleIdentifier
            }

            // Only update sneak peek if there's actual content and something changed
            if !state.title.isEmpty && !state.artist.isEmpty && state.isPlaying {
                self.updateSneakPeek()
            }

            // Fetch lyrics on content change
            self.fetchLyricsIfAvailable(bundleIdentifier: state.bundleIdentifier, title: state.title, artist: state.artist)
        }

        let timeChanged = state.currentTime != self.elapsedTime
        let durationChanged = state.duration != self.songDuration
        let playbackRateChanged = state.playbackRate != self.playbackRate
        let shuffleChanged = state.isShuffled != self.isShuffled
        let repeatModeChanged = state.repeatMode != self.repeatMode
        let volumeChanged = state.volume != self.volume
        
        if state.title != self.songTitle {
            self.songTitle = state.title
        }

        if state.artist != self.artistName {
            self.artistName = state.artist
        }

        if state.album != self.album {
            self.album = state.album
        }

        if timeChanged {
            self.elapsedTime = state.currentTime
        }

        if durationChanged {
            self.songDuration = state.duration
        }

        if playbackRateChanged {
            self.playbackRate = state.playbackRate
        }
        
        if shuffleChanged {
            self.isShuffled = state.isShuffled
        }

        if state.bundleIdentifier != self.bundleIdentifier {
            self.bundleIdentifier = state.bundleIdentifier
            // Update volume control support from active controller
            self.volumeControlSupported = activeController?.supportsVolumeControl ?? false
        }

        if repeatModeChanged {
            self.repeatMode = state.repeatMode
        }
        if state.isFavorite != self.isFavoriteTrack {
            self.isFavoriteTrack = state.isFavorite
        }
        
        if volumeChanged {
            self.volume = state.volume
        }
        
        self.timestampDate = state.lastUpdated
    }

    func toggleFavoriteTrack() {
        guard canFavoriteTrack else { return }
        // Toggle based on current state
        setFavorite(!isFavoriteTrack)
    }

    @MainActor
    private func toggleAppleMusicFavorite() async {
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
        guard !runningApps.isEmpty else { return }

        let script = """
        tell application \"Music\"
            if it is running then
                try
                    set loved of current track to (not loved of current track)
                    return loved of current track
                on error
                    return false
                end try
            else
                return false
            end if
        end tell
        """

        if let result = try? await AppleScriptHelper.execute(script) {
            let loved = result.booleanValue
            self.isFavoriteTrack = loved
            self.forceUpdate()
        }
    }

    func setFavorite(_ favorite: Bool) {
        guard canFavoriteTrack else { return }
        guard let controller = activeController else { return }

        Task { @MainActor in
            await controller.setFavorite(favorite)
            try? await Task.sleep(for: .milliseconds(150))
            await controller.updatePlaybackInfo()
        }
    }

    /// Placeholder dislike function
    func dislikeCurrentTrack() {
        setFavorite(false)
    }

    // MARK: - Lyrics
    private func fetchLyricsIfAvailable(bundleIdentifier: String?, title: String, artist: String) {
        guard Defaults[.enableLyrics], !title.isEmpty else {
            DispatchQueue.main.async {
                self.isFetchingLyrics = false
                self.currentLyrics = ""
                self.syncedLyrics = []
            }
            return
        }

        if SmartAutomationManager.shared.isMeetingModeActive && Defaults[.smartMeetingSuppressLyrics] {
            DispatchQueue.main.async {
                self.isFetchingLyrics = false
                self.currentLyrics = ""
                self.syncedLyrics = []
            }
            return
        }

        if let cached = cachedLyrics(for: title, artist: artist) {
            DispatchQueue.main.async {
                self.hasManualLyricsOverride = cached.isManualOverride
                self.currentLyrics = cached.plain
                self.syncedLyrics = cached.synced.isEmpty ? [] : self.parseLRC(cached.synced)
                self.isFetchingLyrics = false
            }
            if !cached.synced.isEmpty || cached.isManualOverride {
                return
            }
        }

        hasManualLyricsOverride = false

        // Prefer native Apple Music lyrics when available
        if let bundleIdentifier = bundleIdentifier, bundleIdentifier.contains("com.apple.Music") {
            Task { @MainActor in
                let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
                guard !runningApps.isEmpty else {
                    await self.fetchLyricsFromWeb(title: title, artist: artist)
                    return
                }

                self.isFetchingLyrics = true
                self.currentLyrics = ""
                do {
                    let script = """
                    tell application \"Music\"
                        if it is running then
                            if player state is playing or player state is paused then
                                try
                                    set l to lyrics of current track
                                    if l is missing value then
                                        return \"\"
                                    else
                                        return l
                                    end if
                                on error
                                    return \"\"
                                end try
                            else
                                return \"\"
                            end if
                        else
                            return \"\"
                        end if
                    end tell
                    """
                    if let result = try await AppleScriptHelper.execute(script), let lyricsString = result.stringValue, !lyricsString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.currentLyrics = lyricsString.trimmingCharacters(in: .whitespacesAndNewlines)
                        self.isFetchingLyrics = false
                        self.syncedLyrics = []
                        return
                    }
                } catch {
                    // fall through to web lookup
                }
                await self.fetchLyricsFromWeb(title: title, artist: artist)
            }
        } else {
            Task { @MainActor in
                self.isFetchingLyrics = true
                self.currentLyrics = ""
                self.syncedLyrics = []

                if let bundleIdentifier, bundleIdentifier.contains("com.github.th-ch.youtube-music") {
                    let resolved = await self.fetchLyricsFromYouTubeCompanionIfAvailable(title: title, artist: artist)
                    if resolved {
                        return
                    }
                }

                await self.fetchLyricsFromWeb(title: title, artist: artist)
            }
        }
    }

    @MainActor
    private func fetchLyricsFromYouTubeCompanionIfAvailable(title: String, artist: String) async -> Bool {
        let client = YouTubeMusicHTTPClient(baseURL: YouTubeMusicConfiguration.default.baseURL)
        let auth = YouTubeMusicAuthManager(httpClient: client)

        do {
            let token = try await auth.authenticate()
            guard let lyrics = try await client.getLyrics(token: token) else {
                return false
            }

            let resolvedPlain = lyrics.plainLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedSynced = lyrics.syncedLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
            let display = resolvedPlain.isEmpty ? resolvedSynced : resolvedPlain

            guard !display.isEmpty else {
                return false
            }

            currentLyrics = display
            syncedLyrics = resolvedSynced.isEmpty ? [] : parseLRC(resolvedSynced)
            isFetchingLyrics = false
            cacheLyrics(display, synced: resolvedSynced, manualOverride: false, for: title, artist: artist)
            return true
        } catch {
            return false
        }
    }

    private func normalizedQuery(_ string: String) -> String {
        string
            .folding(options: .diacriticInsensitive, locale: .current)
            .replacingOccurrences(of: "\u{FFFD}", with: "")
    }

    @MainActor
    private func fetchLyricsFromWeb(title: String, artist: String) async {
        let cleanTitle = normalizedQuery(title).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = normalizedQuery(artist).trimmingCharacters(in: .whitespacesAndNewlines)
        let compactTitle = sanitizeLyricsTitle(cleanTitle)
        let compactArtist = sanitizeLyricsArtist(cleanArtist)

        for query in buildLyricsQueries(
            cleanTitle: cleanTitle,
            compactTitle: compactTitle,
            cleanArtist: cleanArtist,
            compactArtist: compactArtist
        ) {
            if let result = await requestLyrics(track: query.track, artist: query.artist) {
                let resolved = result.plain.isEmpty ? result.synced : result.plain
                self.currentLyrics = resolved
                self.isFetchingLyrics = false
                self.syncedLyrics = result.synced.isEmpty ? [] : self.parseLRC(result.synced)
                cacheLyrics(resolved, synced: result.synced, manualOverride: false, for: title, artist: artist)
                return
            }
        }

        self.currentLyrics = ""
        self.isFetchingLyrics = false
        self.syncedLyrics = []
    }

    private struct LyricsQuery: Hashable {
        let track: String
        let artist: String?
    }

    private func buildLyricsQueries(
        cleanTitle: String,
        compactTitle: String,
        cleanArtist: String,
        compactArtist: String
    ) -> [LyricsQuery] {
        var queries: [LyricsQuery] = []

        func append(_ track: String, _ artist: String?) {
            let trimmedTrack = track.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedTrack.isEmpty else { return }
            let query = LyricsQuery(track: trimmedTrack, artist: trimmedArtist?.isEmpty == true ? nil : trimmedArtist)
            if !queries.contains(query) {
                queries.append(query)
            }
        }

        let titles = Array(Set(buildLyricsTitleVariants(from: [cleanTitle, compactTitle]))).filter { !$0.isEmpty }
        let artists = Array(Set(buildLyricsArtistVariants(from: [cleanArtist, compactArtist]))).filter { !$0.isEmpty }

        for title in titles {
            for artist in artists {
                append(title, artist)
            }
            append(title, nil)

            if let split = splitPotentialArtistAndTrack(from: title) {
                append(split.track, artists.first)
                append(split.track, split.artist)
                append(split.track, nil)
            }
        }

        return queries
    }

    private func buildLyricsTitleVariants(from inputs: [String]) -> [String] {
        var variants: [String] = []

        func append(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !variants.contains(trimmed) else { return }
            variants.append(trimmed)
        }

        for input in inputs {
            let sanitized = sanitizeLyricsTitle(input)
            append(input)
            append(sanitized)
            append(stripTitleDecorators(from: sanitized))

            if let split = splitPotentialArtistAndTrack(from: input) {
                append(split.track)
                append(stripTitleDecorators(from: split.track))
            }
        }

        return variants
    }

    private func buildLyricsArtistVariants(from inputs: [String]) -> [String] {
        var variants: [String] = []

        func append(_ value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !variants.contains(trimmed) else { return }
            variants.append(trimmed)
        }

        for input in inputs {
            let sanitized = sanitizeLyricsArtist(input)
            append(input)
            append(sanitized)

            let separators = [",", "&", " x ", " feat.", " ft.", " featuring "]
            for separator in separators {
                if let range = sanitized.range(of: separator, options: .caseInsensitive) {
                    append(String(sanitized[..<range.lowerBound]))
                }
            }
        }

        return variants
    }

    private func stripTitleDecorators(from title: String) -> String {
        title
            .replacingOccurrences(of: #"(?i)\s*\((live|remaster(?:ed)?|remix|version|ver\.?|edit|explicit|clean|karaoke|instrumental|acoustic)[^\)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s*\[(live|remaster(?:ed)?|remix|version|ver\.?|edit|explicit|clean|karaoke|instrumental|acoustic)[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s*[-–—]\s*(live|remaster(?:ed)?|remix|version|ver\.?|edit|explicit|clean|karaoke|instrumental|acoustic).*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sanitizeLyricsTitle(_ title: String) -> String {
        var result = title
        let garbagePatterns: [String] = [
            #"(?i)\s*\((official|lyrics?|lyric video|audio|visualizer|mv|music video)[^\)]*\)"#,
            #"(?i)\s*\[(official|lyrics?|lyric video|audio|visualizer|mv|music video)[^\]]*\]"#,
            #"(?i)\s*\((from|ost|original soundtrack)[^\)]*\)"#,
            #"(?i)\s*\((prod\.? by|produced by)[^\)]*\)"#,
            #"(?i)\s*\[(prod\.? by|produced by)[^\]]*\]"#,
            #"(?i)\s*\((feat\.?|ft\.?|featuring)[^\)]*\)"#,
            #"(?i)\s*\[(feat\.?|ft\.?|featuring)[^\]]*\]"#,
            #"(?i)\s*[-–—]\s*(feat\.?|ft\.?|featuring)\s+.*$"#,
            #"(?i)\s*-\s*youtube$"#,
            #"(?i)\s*\|.*$"#
        ]

        for pattern in garbagePatterns {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }

        // Remove hash-tags and trailing boilerplate often injected in uploads.
        result = result
            .replacingOccurrences(of: #"(?i)#[^\s]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s*(official artist channel|topic|vevo)$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func splitPotentialArtistAndTrack(from title: String) -> (artist: String, track: String)? {
        let separators = [" - ", " – ", " — ", ": "]
        for separator in separators {
            guard let range = title.range(of: separator) else { continue }
            let left = String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(title[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if left.count >= 2 && right.count >= 2 {
                return (artist: sanitizeLyricsArtist(left), track: sanitizeLyricsTitle(right))
            }
        }
        return nil
    }

    private func lyricsCacheKey(title: String, artist: String) -> String {
        let t = sanitizeLyricsTitle(normalizedQuery(title)).lowercased()
        let a = sanitizeLyricsArtist(normalizedQuery(artist)).lowercased()
        return "\(t)|\(a)"
    }

    private func cachedLyrics(for title: String, artist: String) -> CachedLyricsPayload? {
        let key = lyricsCacheKey(title: title, artist: artist)
        if let exact = lyricsCache[key], !exact.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !exact.synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return exact
        }

        let titleOnlyPrefix = "\(sanitizeLyricsTitle(normalizedQuery(title)).lowercased())|"
        if let fallback = lyricsCache.first(where: { $0.key.hasPrefix(titleOnlyPrefix) })?.value,
           !fallback.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !fallback.synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fallback
        }
        return nil
    }

    private func cacheLyrics(_ lyrics: String, synced: String = "", manualOverride: Bool, for title: String, artist: String) {
        let trimmed = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSynced = synced.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !trimmedSynced.isEmpty else { return }

        let key = lyricsCacheKey(title: title, artist: artist)
        lyricsCache[key] = CachedLyricsPayload(plain: trimmed, synced: trimmedSynced, isManualOverride: manualOverride)
        saveLyricsCache()
    }

    private func loadLyricsCache() {
        let data = Defaults[.smartLyricsCacheData]
        guard !data.isEmpty else {
            lyricsCache = [:]
            return
        }

        if let decoded = try? JSONDecoder().decode([String: CachedLyricsPayload].self, from: data) {
            lyricsCache = decoded
            return
        }

        if let legacy = try? JSONDecoder().decode([String: String].self, from: data) {
            lyricsCache = legacy.mapValues { CachedLyricsPayload(plain: $0, synced: "", isManualOverride: true) }
            return
        }

        lyricsCache = [:]
    }

    private func saveLyricsCache() {
        guard let encoded = try? JSONEncoder().encode(lyricsCache) else { return }
        Defaults[.smartLyricsCacheData] = encoded
    }

    func saveManualLyricsForCurrentTrack(_ lyrics: String) {
        guard Defaults[.smartEnableManualLyricsOverride] else { return }
        let trimmed = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        cacheLyrics(trimmed, synced: "", manualOverride: true, for: songTitle, artist: artistName)
        currentLyrics = trimmed
        syncedLyrics = []
        hasManualLyricsOverride = true
    }

    func clearManualLyricsForCurrentTrack() {
        let key = lyricsCacheKey(title: songTitle, artist: artistName)
        lyricsCache.removeValue(forKey: key)
        saveLyricsCache()
        hasManualLyricsOverride = false
    }

    func retryLyricsLookupForCurrentTrack() {
        guard Defaults[.enableLyrics], !songTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let key = lyricsCacheKey(title: songTitle, artist: artistName)
        lyricsCache.removeValue(forKey: key)
        saveLyricsCache()
        hasManualLyricsOverride = false

        Task { @MainActor in
            currentLyrics = ""
            syncedLyrics = []
            isFetchingLyrics = true
            await fetchLyricsFromWeb(title: songTitle, artist: artistName)
        }
    }

    func markCurrentLyricsAsWrongAndRetry() {
        guard !songTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let key = lyricsCacheKey(title: songTitle, artist: artistName)
        lyricsCache.removeValue(forKey: key)
        saveLyricsCache()
        hasManualLyricsOverride = false
        retryLyricsLookupForCurrentTrack()
    }

    func confirmCurrentLyricsAsPreferred() {
        guard !songTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let syncedRaw = syncedLyrics
            .map { timestamp, text in
                let minutes = Int(timestamp) / 60
                let seconds = Int(timestamp) % 60
                let centiseconds = Int((timestamp - floor(timestamp)) * 100)
                return String(format: "[%02d:%02d.%02d] %@", minutes, seconds, centiseconds, text)
            }
            .joined(separator: "\n")
        cacheLyrics(currentLyrics, synced: syncedRaw, manualOverride: false, for: songTitle, artist: artistName)
    }

    private func sanitizeLyricsArtist(_ artist: String) -> String {
        guard !artist.isEmpty else { return artist }
        let sanitized = artist
            .replacingOccurrences(of: #"(?i)\s*\((official artist channel|topic|vevo)\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s*-\s*(official artist channel|topic|vevo)$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+official$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let separators = [",", "&", " x ", " feat.", " ft.", " featuring "]
        for separator in separators {
            if let range = sanitized.range(of: separator, options: .caseInsensitive) {
                let primary = String(sanitized[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                return primary.isEmpty ? sanitized : primary
            }
        }
        return sanitized
    }

    private func compactLyricsMatchString(_ input: String) -> String {
        input
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: .current)
            .replacingOccurrences(of: #"[^a-z0-9가-힣 ]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func lyricsTokens(from input: String) -> Set<String> {
        Set(compactLyricsMatchString(input).split(separator: " ").map(String.init).filter { !$0.isEmpty })
    }

    private func mismatchPenalty(for candidate: String, expected: String) -> Int {
        let candidateLower = candidate.lowercased()
        let expectedLower = expected.lowercased()
        let sensitiveTerms = ["live", "remix", "karaoke", "instrumental", "acoustic", "remaster", "edit"]

        var penalty = 0
        for term in sensitiveTerms {
            let candidateHas = candidateLower.contains(term)
            let expectedHas = expectedLower.contains(term)
            if candidateHas != expectedHas {
                penalty += 2
            }
        }
        return penalty
    }

    private func bestLyricsMatchScore(candidate: String, variants: [String]) -> Int {
        let compactCandidate = compactLyricsMatchString(candidate)
        let candidateTokens = lyricsTokens(from: candidate)
        var best = Int.min

        for variant in variants where !variant.isEmpty {
            let compactVariant = compactLyricsMatchString(variant)
            let variantTokens = lyricsTokens(from: variant)
            var score = 0

            if compactCandidate == compactVariant {
                score += 14
            } else if compactCandidate.contains(compactVariant) || compactVariant.contains(compactCandidate) {
                score += 8
            }

            let overlap = candidateTokens.intersection(variantTokens).count
            score += overlap * 2

            if candidateTokens == variantTokens && !candidateTokens.isEmpty {
                score += 4
            }

            score -= mismatchPenalty(for: candidate, expected: variant)
            best = max(best, score)
        }

        return best == Int.min ? 0 : best
    }

    private func syncedLyricsTimingScore(_ synced: String, expectedDuration: TimeInterval) -> Int {
        let parsed = parseLRC(synced)
        guard !parsed.isEmpty else { return -8 }

        let lineCount = parsed.count
        let lastTimestamp = parsed.last?.time ?? 0
        var score = 0

        if lineCount >= 12 {
            score += 4
        } else if lineCount >= 6 {
            score += 2
        } else if lineCount <= 2 {
            score -= 5
        }

        guard expectedDuration > 30 else {
            return score
        }

        let delta = abs(lastTimestamp - expectedDuration)
        if delta <= 3 {
            score += 8
        } else if delta <= 7 {
            score += 5
        } else if delta <= 12 {
            score += 2
        } else if delta >= 35 {
            score -= 8
        } else if delta >= 20 {
            score -= 4
        }

        let coverage = lastTimestamp / expectedDuration
        if coverage < 0.55 {
            score -= 10
        } else if coverage < 0.75 {
            score -= 5
        } else if coverage > 1.08 {
            score -= 4
        } else if coverage >= 0.9 && coverage <= 1.03 {
            score += 3
        }

        let linesPerMinute = Double(lineCount) / max(expectedDuration / 60.0, 1)
        if linesPerMinute >= 8 && linesPerMinute <= 34 {
            score += 3
        } else if linesPerMinute < 3 {
            score -= 6
        } else if linesPerMinute > 45 {
            score -= 3
        }

        return score
    }

    private func durationCompatibilityScore(candidateDuration: TimeInterval, expectedDuration: TimeInterval) -> Int {
        guard candidateDuration > 0, expectedDuration > 30 else { return 0 }
        let delta = abs(candidateDuration - expectedDuration)
        if delta <= 2 { return 8 }
        if delta <= 5 { return 6 }
        if delta <= 10 { return 3 }
        if delta <= 18 { return 0 }
        if delta >= 45 { return -8 }
        if delta >= 30 { return -5 }
        return -2
    }

    private func plainLyricsQualityScore(_ plain: String) -> Int {
        let lines = plain
            .split(whereSeparator: \ .isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count >= 10 { return 2 }
        if lines.count <= 1 { return -3 }
        return 0
    }

    private func shouldRejectSyncedLyrics(_ synced: String, expectedDuration: TimeInterval) -> Bool {
        let parsed = parseLRC(synced)
        guard !parsed.isEmpty else { return true }
        guard expectedDuration > 30 else { return false }

        let lastTimestamp = parsed.last?.time ?? 0
        let coverage = lastTimestamp / expectedDuration
        return parsed.count <= 2 || coverage < 0.45
    }

    @MainActor
    private func requestLyrics(track: String, artist: String?) async -> (plain: String, synced: String)? {
        let base = "https://lrclib.net/api/search"

        func hasStrongOverlap(_ candidate: String, expectedVariants: [String]) -> Bool {
            let candidateCompact = compactLyricsMatchString(candidate)
            guard !candidateCompact.isEmpty else { return false }

            let candidateTokens = lyricsTokens(from: candidate)
            for variant in expectedVariants where !variant.isEmpty {
                let variantCompact = compactLyricsMatchString(variant)
                if variantCompact.isEmpty { continue }

                if candidateCompact == variantCompact || candidateCompact.contains(variantCompact) || variantCompact.contains(candidateCompact) {
                    return true
                }

                let overlap = candidateTokens.intersection(lyricsTokens(from: variant)).count
                if overlap >= 2 {
                    return true
                }
            }

            return false
        }

        func parseLyricsPayload(_ data: Data, expectedTrack: String, expectedArtist: String?, strictArtist: Bool) -> (plain: String, synced: String)? {
            guard let jsonArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !jsonArray.isEmpty else {
                return nil
            }

            let expectedTrackVariants = buildLyricsTitleVariants(from: [expectedTrack])
            let expectedArtistVariants = buildLyricsArtistVariants(from: [expectedArtist ?? ""])
            let expectedDuration = self.songDuration

            var bestScore = Int.min
            var bestLyrics: (plain: String, synced: String)?

            for entry in jsonArray {
                let plain = (entry["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let synced = (entry["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !plain.isEmpty || !synced.isEmpty else { continue }

                let entryTrackRaw = ((entry["trackName"] as? String) ?? (entry["name"] as? String) ?? "")
                let entryArtistRaw = ((entry["artistName"] as? String) ?? "")

                // Reject obviously unrelated entries early to avoid false positives.
                if !hasStrongOverlap(entryTrackRaw, expectedVariants: expectedTrackVariants) {
                    continue
                }

                if let expectedArtist, !expectedArtist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let artistOverlap = hasStrongOverlap(entryArtistRaw, expectedVariants: expectedArtistVariants)
                    if strictArtist && !artistOverlap {
                        continue
                    }
                }

                let trackScore = bestLyricsMatchScore(candidate: entryTrackRaw, variants: expectedTrackVariants)
                let artistScore = bestLyricsMatchScore(candidate: entryArtistRaw, variants: expectedArtistVariants)

                var score = 0
                score += trackScore
                score += artistScore
                score += plainLyricsQualityScore(plain)

                if let expectedArtist, !expectedArtist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, artistScore <= 0 {
                    score -= 5
                }

                if let durationSeconds = entry["duration"] as? Double {
                    score += durationCompatibilityScore(candidateDuration: durationSeconds, expectedDuration: expectedDuration)
                } else if let durationInt = entry["duration"] as? Int {
                    score += durationCompatibilityScore(candidateDuration: TimeInterval(durationInt), expectedDuration: expectedDuration)
                }

                if !synced.isEmpty {
                    if shouldRejectSyncedLyrics(synced, expectedDuration: expectedDuration) {
                        continue
                    }

                    score += 1
                    score += syncedLyricsTimingScore(synced, expectedDuration: expectedDuration)
                }

                if score > bestScore {
                    bestScore = score
                    bestLyrics = (plain, synced)
                }
            }

            // Avoid returning low-confidence lyrics; caller can try broader queries next.
            let minimumScore = strictArtist ? 12 : 8
            guard bestScore >= minimumScore else { return nil }

            return bestLyrics
        }

        func fetch(_ url: URL, strictArtist: Bool) async -> (plain: String, synced: String)? {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    return nil
                }
                return parseLyricsPayload(data, expectedTrack: track, expectedArtist: artist, strictArtist: strictArtist)
            } catch {
                return nil
            }
        }

        if let encodedTrack = track.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            if let artist = artist,
               let encodedArtist = artist.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let preciseURL = URL(string: "\(base)?track_name=\(encodedTrack)&artist_name=\(encodedArtist)") {
                if let preciseResult = await fetch(preciseURL, strictArtist: true) {
                    return preciseResult
                }
            }

            let query = artist.map { "\(track) \($0)" } ?? track
            if let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let queryURL = URL(string: "\(base)?q=\(encodedQuery)") {
                if let queryResult = await fetch(queryURL, strictArtist: false) {
                    return queryResult
                }
            }
        }

        return nil
    }

    // MARK: - Synced lyrics helpers
    private func parseLRC(_ lrc: String) -> [(time: Double, text: String)] {
        var result: [(Double, String)] = []
        lrc.split(separator: "\n").forEach { lineSub in
            let line = String(lineSub)
            // Match [mm:ss.xx] or [m:ss]
            let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,2}))?\]"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            let nsLine = line as NSString
            if let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                let csRange = match.range(at: 3)
                let centiStr = csRange.location != NSNotFound ? nsLine.substring(with: csRange) : "0"
                let minutes = Double(minStr) ?? 0
                let seconds = Double(secStr) ?? 0
                let centis = Double(centiStr) ?? 0
                let time = minutes * 60 + seconds + centis / 100.0
                let textStart = match.range.location + match.range.length
                let text = nsLine.substring(from: textStart).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty {
                    result.append((time, text))
                }
            }
        }
        return result.sorted { $0.0 < $1.0 }
    }

    func lyricIndex(at elapsed: Double) -> Int? {
        guard !syncedLyrics.isEmpty else { return nil }
        // Binary search for last line with time <= elapsed
        var low = 0
        var high = syncedLyrics.count - 1
        var idx = 0
        while low <= high {
            let mid = (low + high) / 2
            if syncedLyrics[mid].time <= elapsed {
                idx = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return idx
    }

    func lyricState(at elapsed: Double) -> (line: String, index: Int?) {
        if let idx = lyricIndex(at: elapsed), idx >= 0, idx < syncedLyrics.count {
            return (line: syncedLyrics[idx].text, index: idx)
        }

        let trimmed = currentLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        return (line: trimmed.isEmpty ? "No lyrics found" : trimmed.replacingOccurrences(of: "\n", with: " "), index: nil)
    }

    func lyricLine(at elapsed: Double) -> String {
        lyricState(at: elapsed).line
    }

    func hoverLyricsState(at elapsed: Double) -> (current: String, next: String?, index: Int?) {
        if let idx = lyricIndex(at: elapsed), idx >= 0, idx < syncedLyrics.count {
            let current = syncedLyrics[idx].text
            let nextLine = idx + 1 < syncedLyrics.count ? syncedLyrics[idx + 1].text : nil
            return (current: current, next: nextLine?.isEmpty == true ? nil : nextLine, index: idx)
        }

        let plainLines = currentLyrics
            .split(whereSeparator: \ .isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let first = plainLines.first {
            let second = plainLines.count > 1 ? plainLines[1] : nil
            return (current: first, next: second, index: nil)
        }

        return (current: "No lyrics found", next: nil, index: nil)
    }

    private func triggerFlipAnimation() {
        // Cancel any existing animation
        flipWorkItem?.cancel()

        // Create a new animation
        let workItem = DispatchWorkItem { [weak self] in
            self?.isFlipping = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self?.isFlipping = false
            }
        }

        flipWorkItem = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    private func updateArtwork(_ artworkData: Data) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            if let artworkImage = NSImage(data: artworkData) {
                DispatchQueue.main.async { [weak self] in
                    self?.usingAppIconForArtwork = false
                    self?.updateAlbumArt(newAlbumArt: artworkImage)
                }
            }
        }
    }

    private func updateIdleState(state: Bool) {
        if state {
            isPlayerIdle = false
            debounceIdleTask?.cancel()
        } else {
            debounceIdleTask?.cancel()
            debounceIdleTask = Task { [weak self] in
                guard let self = self else { return }
                try? await Task.sleep(for: .seconds(Defaults[.waitInterval]))
                withAnimation {
                    self.isPlayerIdle = !self.isPlaying
                }
            }
        }
    }

    private var workItem: DispatchWorkItem?

    func updateAlbumArt(newAlbumArt: NSImage) {
        workItem?.cancel()
        withAnimation(.smooth) {
            self.albumArt = newAlbumArt
            if Defaults[.coloredSpectrogram] {
                self.calculateAverageColor()
            }
        }
    }

    // MARK: - Playback Position Estimation
    public func estimatedPlaybackPosition(at date: Date = Date()) -> TimeInterval {
        guard isPlaying else { return min(elapsedTime, songDuration) }

        let timeDifference = date.timeIntervalSince(timestampDate)
        let estimated = elapsedTime + (timeDifference * playbackRate)
        return min(max(0, estimated), songDuration)
    }

    func calculateAverageColor() {
        albumArt.averageColor { [weak self] color in
            DispatchQueue.main.async {
                withAnimation(.smooth) {
                    self?.avgColor = color ?? .white
                }
            }
        }
    }

    private func updateSneakPeek() {
        if isPlaying && Defaults[.enableSneakPeek] {
            if Defaults[.sneakPeekStyles] == .standard {
                coordinator.toggleSneakPeek(status: true, type: .music)
            } else {
                coordinator.toggleExpandingView(status: true, type: .music)
            }
        }
    }

    // MARK: - Public Methods for controlling playback
    func playPause() {
        Task {
            await activeController?.togglePlay()
        }
    }

    func play() {
        Task {
            await activeController?.play()
        }
    }

    func pause() {
        Task {
            await activeController?.pause()
        }
    }

    func toggleShuffle() {
        Task {
            await activeController?.toggleShuffle()
        }
    }

    func toggleRepeat() {
        Task {
            await activeController?.toggleRepeat()
        }
    }
    
    func togglePlay() {
        Task {
            await activeController?.togglePlay()
        }
    }

    func nextTrack() {
        Task {
            await activeController?.nextTrack()
        }
    }

    func previousTrack() {
        Task {
            await activeController?.previousTrack()
        }
    }

    func seek(to position: TimeInterval) {
        Task {
            await activeController?.seek(to: position)
        }
    }
    func skip(seconds: TimeInterval) {
        let newPos = min(max(0, elapsedTime + seconds), songDuration)
        seek(to: newPos)
    }
    
    func setVolume(to level: Double) {
        if let controller = activeController {
            Task {
                await controller.setVolume(level)
            }
        }
    }
    func openMusicApp() {
        guard let bundleID = bundleIdentifier else {
            print("Error: appBundleIdentifier is nil")
            return
        }

        let workspace = NSWorkspace.shared
        if let appURL = workspace.urlForApplication(withBundleIdentifier: bundleID) {
            let configuration = NSWorkspace.OpenConfiguration()
            workspace.openApplication(at: appURL, configuration: configuration) { (app, error) in
                if let error = error {
                    print("Failed to launch app with bundle ID: \(bundleID), error: \(error)")
                } else {
                    print("Launched app with bundle ID: \(bundleID)")
                }
            }
        } else {
            print("Failed to find app with bundle ID: \(bundleID)")
        }
    }

    func forceUpdate() {
        // Request immediate update from the active controller
        Task { [weak self] in
            if self?.activeController?.isActive() == true {
                if let youtubeController = self?.activeController as? YouTubeMusicController {
                    await youtubeController.pollPlaybackState()
                } else {
                    await self?.activeController?.updatePlaybackInfo()
                }
            }
        }
    }
    
    
    func syncVolumeFromActiveApp() async {
        // Check if bundle identifier is valid and if the app is actually running
        guard let bundleID = bundleIdentifier, !bundleID.isEmpty,
              NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleID }) else { return }
        
        var script: String?
        if bundleID == "com.apple.Music" {
            script = """
            tell application "Music"
                if it is running then
                    get sound volume
                else
                    return 50
                end if
            end tell
            """
        } else if bundleID == "com.spotify.client" {
            script = """
            tell application "Spotify"
                if it is running then
                    get sound volume
                else
                    return 50
                end if
            end tell
            """
        } else {
            // For unsupported apps, don't sync volume
            return
        }
        
        if let volumeScript = script,
           let result = try? await AppleScriptHelper.execute(volumeScript) {
            let volumeValue = result.int32Value
            let currentVolume = Double(volumeValue) / 100.0
            
            await MainActor.run {
                if abs(currentVolume - self.volume) > 0.01 {
                    self.volume = currentVolume
                }
            }
        }
    }
}
