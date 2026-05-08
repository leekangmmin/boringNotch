//
//  NotchHomeView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-18.
//  Modified by Harsh Vardhan Goswami & Richard Kunkli & Mustafa Ramadan
//

import Combine
import CoreLocation
import Defaults
import SwiftUI

// MARK: - Music Player Components

struct MusicPlayerView: View {
    @EnvironmentObject var vm: BoringViewModel
    let albumArtNamespace: Namespace.ID

    var body: some View {
        HStack {
            AlbumArtView(vm: vm, albumArtNamespace: albumArtNamespace).padding(.all, 5)
            MusicControlsView().drawingGroup().compositingGroup()
        }
    }
}

struct AlbumArtView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var vm: BoringViewModel
    @Default(.audioReactiveAlbumGlow) private var audioReactiveAlbumGlow
    @Default(.cinematicMoodPreset) private var cinematicMoodPreset
    @Default(.vinylAlbumArt) private var vinylAlbumArt
    let albumArtNamespace: Namespace.ID

    // Vinyl rotation state
    @State private var vinylAccumTime: Double = 0
    @State private var vinylPlayStart: Date? = nil

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if Defaults[.lightingEffect] {
                albumArtBackground
            }
            albumArtButton
        }
    }

    private var albumArtBackground: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            .clipped()
            .clipShape(
                RoundedRectangle(
                    cornerRadius: Defaults[.cornerRadiusScaling]
                        ? MusicPlayerImageSizes.cornerRadiusInset.opened
                        : MusicPlayerImageSizes.cornerRadiusInset.closed)
            )
            .aspectRatio(1, contentMode: .fit)
            .scaleEffect(x: 1.3, y: 1.4)
            .rotationEffect(.degrees(92))
            .blur(radius: 40)
            .opacity(musicManager.isPlaying ? 0.5 : 0)
    }

    private var albumArtButton: some View {
        ZStack {
            Button {
                musicManager.openMusicApp()
            } label: {
                ZStack(alignment:.bottomTrailing) {
                    albumArtImage
                    appIconOverlay
                }
            }
            .buttonStyle(PlainButtonStyle())
            .scaleEffect(musicManager.isPlaying ? 1 : 0.85)

            if audioReactiveAlbumGlow && musicManager.isPlaying {
                reactiveAlbumGlow
            }
            
            albumArtDarkOverlay
        }
    }

    private var reactiveAlbumGlow: some View {
        TimelineView(.animation(minimumInterval: 0.07)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let profile = glowProfile(for: cinematicMoodPreset)

            let pulse = (sin(t * profile.pulseSpeed) + 1) * 0.5
            let baseLevel = max(0.15, min(1.0, musicManager.volume))
            let intensity = (0.4 + baseLevel * 0.7) * (0.65 + pulse * 0.75)
            let warmColor = Color(red: 0.96, green: 0.62, blue: 0.42)
            let coolColor = Color(red: 0.42, green: 0.73, blue: 0.97)

            RoundedRectangle(
                cornerRadius: Defaults[.cornerRadiusScaling]
                    ? MusicPlayerImageSizes.cornerRadiusInset.opened
                    : MusicPlayerImageSizes.cornerRadiusInset.closed
            )
            .stroke(
                LinearGradient(
                    colors: [
                        warmColor.opacity((0.10 + intensity * 0.24) * profile.warmthBoost),
                        Color(nsColor: musicManager.avgColor).opacity(0.16 + intensity * 0.28),
                        coolColor.opacity((0.10 + intensity * 0.24) * profile.coolBoost)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.3 + intensity * 2.8
            )
            .padding(-4)
            .shadow(color: warmColor.opacity((0.14 + intensity * 0.22) * profile.warmthBoost), radius: 6 + intensity * 11)
            .shadow(color: coolColor.opacity((0.14 + intensity * 0.22) * profile.coolBoost), radius: 8 + intensity * 13)
            .blendMode(.screen)
            .allowsHitTesting(false)
        }
    }

    private func glowProfile(for preset: CinematicMoodPreset) -> (pulseSpeed: Double, warmthBoost: Double, coolBoost: Double) {
        switch preset {
        case .poetic:
            return (pulseSpeed: 3.9, warmthBoost: 0.9, coolBoost: 0.55)
        case .balanced:
            return (pulseSpeed: 5.2, warmthBoost: 0.75, coolBoost: 0.75)
        case .vivid:
            return (pulseSpeed: 6.8, warmthBoost: 0.62, coolBoost: 1.0)
        }
    }

    private var albumArtDarkOverlay: some View {
        Rectangle()
            .aspectRatio(1, contentMode: .fit)
            .foregroundColor(Color.black)
            .opacity(musicManager.isPlaying ? 0 : 0.8)
            .blur(radius: 50)
    }
                

    private var albumArtImage: some View {
        Group {
            if vinylAlbumArt {
                vinylAlbumArtImage
            } else {
                standardAlbumArtImage
            }
        }
    }

    private var standardAlbumArtImage: some View {
        Image(nsImage: musicManager.albumArt)
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
            .clipped()
            .clipShape(
                RoundedRectangle(
                    cornerRadius: Defaults[.cornerRadiusScaling]
                        ? MusicPlayerImageSizes.cornerRadiusInset.opened
                        : MusicPlayerImageSizes.cornerRadiusInset.closed)
            )
    }

    private var vinylGrooveOverlay: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let maxR = size.width / 2 - 1
            for factor in stride(from: 0.20, to: 0.96, by: 0.040) {
                let r = maxR * factor
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                var path = Path()
                path.addEllipse(in: rect)
                ctx.stroke(path, with: .color(white: 0.0, opacity: 0.28), lineWidth: 0.65)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(Circle())
        .allowsHitTesting(false)
    }

    private var vinylAlbumArtImage: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !musicManager.isPlaying)) { ctx in
            let elapsed: Double = {
                if let start = vinylPlayStart {
                    return vinylAccumTime + ctx.date.timeIntervalSince(start)
                }
                return vinylAccumTime
            }()
            let angle = elapsed * (360.0 / 10.0)   // full rotation every 10 s (~6 rpm)

            ZStack {
                // Album art – rotates, circle-clipped
                Image(nsImage: musicManager.albumArt)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(Circle())
                    .rotationEffect(.degrees(angle))

                // Groove rings – co-rotate so they look embossed
                vinylGrooveOverlay
                    .rotationEffect(.degrees(angle))

                // Centre spindle hole
                Circle()
                    .fill(Color(white: 0.10))
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: musicManager.isPlaying) { _, playing in
            if playing {
                vinylPlayStart = Date()
            } else {
                if let start = vinylPlayStart {
                    vinylAccumTime += Date().timeIntervalSince(start)
                    vinylPlayStart = nil
                }
            }
        }
        .onAppear {
            if musicManager.isPlaying { vinylPlayStart = Date() }
        }
    }

    @ViewBuilder
    private var appIconOverlay: some View {
        if vm.notchState == .open && !musicManager.usingAppIconForArtwork {
            AppIcon(for: musicManager.bundleIdentifier ?? "com.apple.Music")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 30, height: 30)
                .offset(x: 10, y: 10)
                .transition(.scale.combined(with: .opacity))
                .zIndex(2)
        }
    }
}

struct MusicControlsView: View {
    @ObservedObject var musicManager = MusicManager.shared
        @EnvironmentObject var vm: BoringViewModel
        @ObservedObject var webcamManager = WebcamManager.shared
    @State private var sliderValue: Double = 0
    @State private var dragging: Bool = false
    @State private var lastDragged: Date = .distantPast
    @Default(.musicControlSlots) private var slotConfig
    @Default(.musicControlSlotLimit) private var slotLimit

    var body: some View {
        VStack(alignment: .leading) {
            songInfoAndSlider
            slotToolbar
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var songInfoAndSlider: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 4) {
                songInfo(width: geo.size.width)
                musicSlider
            }
        }
        .padding(.top, 10)
        .padding(.leading, 5)
    }

    private func songInfo(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MarqueeText(
                musicManager.songTitle, font: .headline, nsFont: .headline, textColor: .white,
                frameWidth: width)
            MarqueeText(
                musicManager.artistName,
                font: .headline,
                nsFont: .headline,
                textColor: Defaults[.playerColorTinting]
                    ? Color(nsColor: musicManager.avgColor)
                        .ensureMinimumBrightness(factor: 0.6) : .gray,
                frameWidth: width
            )
            .fontWeight(.medium)
            if Defaults[.enableLyrics] {
                TimelineView(.animation(minimumInterval: 0.08)) { timeline in
                    let currentElapsed: Double = {
                        guard musicManager.isPlaying else { return musicManager.elapsedTime }
                        let delta = timeline.date.timeIntervalSince(musicManager.timestampDate)
                        let progressed = musicManager.elapsedTime + (delta * musicManager.playbackRate)
                        return min(max(progressed, 0), musicManager.songDuration)
                    }()
                    let lyricState = musicManager.lyricState(at: currentElapsed)
                    let line = musicManager.isFetchingLyrics ? "Loading lyrics…" : lyricState.line
                    let isPersian = line.unicodeScalars.contains { scalar in
                        let v = scalar.value
                        return v >= 0x0600 && v <= 0x06FF
                    }
                    LyricHighlightMarquee(
                        line: line,
                        lineIndex: musicManager.isFetchingLyrics ? nil : lyricState.index,
                        frameWidth: width,
                        font: .subheadline,
                        nsFont: .subheadline,
                        textColor: musicManager.isFetchingLyrics ? .gray.opacity(0.7) : .gray,
                        highlightColor: Defaults[.playerColorTinting]
                            ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.75)
                            : Color.white.opacity(0.88)
                    )
                    .font(isPersian ? .custom("Vazirmatn-Regular", size: NSFont.preferredFont(forTextStyle: .subheadline).pointSize) : .subheadline)
                    .lineLimit(1)
                    .opacity(musicManager.isPlaying ? 1 : 0)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var musicSlider: some View {
        TimelineView(.animation(minimumInterval: musicManager.playbackRate > 0 ? 0.1 : nil)) { timeline in
            MusicSliderView(
                sliderValue: $sliderValue,
                duration: musicManager.songDuration,
                lastDragged: $lastDragged,
                color: musicManager.avgColor,
                dragging: $dragging,
                currentDate: timeline.date,
                timestampDate: musicManager.timestampDate,
                elapsedTime: musicManager.elapsedTime,
                playbackRate: musicManager.playbackRate,
                isPlaying: musicManager.isPlaying
            ) { newValue in
                MusicManager.shared.seek(to: newValue)
            }
            .padding(.top, 5)
            .frame(height: 36)
        }
    }

    private var slotToolbar: some View {
        let slots = activeSlots
        return HStack(spacing: 6) {
            ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                slotView(for: slot)
                    .frame(alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var activeSlots: [MusicControlButton] {
        let sanitizedLimit = min(
            max(slotLimit, MusicControlButton.minSlotCount),
            MusicControlButton.maxSlotCount
        )
        let padded = slotConfig.padded(to: sanitizedLimit, filler: .none)
        let result = Array(padded.prefix(sanitizedLimit))
        // If calendar and camera are both visible alongside music, hide the edge slots
        let shouldHideEdges = Defaults[.showCalendar] && Defaults[.showMirror] && webcamManager.cameraAvailable && vm.isCameraExpanded
        if shouldHideEdges && result.count >= 5 {
            return Array(result.dropFirst().dropLast())
        }

        return result
    }

    @ViewBuilder
    private func slotView(for slot: MusicControlButton) -> some View {
        switch slot {
        case .shuffle:
            HoverButton(icon: "shuffle", iconColor: musicManager.isShuffled ? .red : .primary, scale: .medium) {
                MusicManager.shared.toggleShuffle()
            }
        case .previous:
            HoverButton(icon: "backward.fill", scale: .medium) {
                MusicManager.shared.previousTrack()
            }
        case .playPause:
            HoverButton(icon: musicManager.isPlaying ? "pause.fill" : "play.fill", scale: .large) {
                MusicManager.shared.togglePlay()
            }
        case .next:
            HoverButton(icon: "forward.fill", scale: .medium) {
                MusicManager.shared.nextTrack()
            }
        case .repeatMode:
            HoverButton(icon: repeatIcon, iconColor: repeatIconColor, scale: .medium) {
                MusicManager.shared.toggleRepeat()
            }
        case .volume:
            VolumeControlView()
        case .favorite:
            FavoriteControlButton()
        case .goBackward:
            HoverButton(icon: "gobackward.15", scale: .medium) {
                MusicManager.shared.skip(seconds: -15)
            }
        case .goForward:
            HoverButton(icon: "goforward.15", scale: .medium) {
                MusicManager.shared.skip(seconds: 15)
            }
        case .none:
            Color.clear.frame(height: 1)
        }
    }

    private var repeatIcon: String {
        switch musicManager.repeatMode {
        case .off:
            return "repeat"
        case .all:
            return "repeat"
        case .one:
            return "repeat.1"
        }
    }

    private var repeatIconColor: Color {
        switch musicManager.repeatMode {
        case .off:
            return .primary
        case .all, .one:
            return .red
        }
    }
}

struct FavoriteControlButton: View {
    @ObservedObject var musicManager = MusicManager.shared

    var body: some View {
        HoverButton(icon: iconName, iconColor: iconColor, scale: .medium) {
            MusicManager.shared.toggleFavoriteTrack()
        }
        .disabled(!musicManager.canFavoriteTrack)
        .opacity(musicManager.canFavoriteTrack ? 1 : 0.35)
    }

    private var iconName: String {
        musicManager.isFavoriteTrack ? "heart.fill" : "heart"
    }

    private var iconColor: Color {
        musicManager.isFavoriteTrack ? .red : .primary
    }
}

private extension Array where Element == MusicControlButton {
    func padded(to length: Int, filler: MusicControlButton) -> [MusicControlButton] {
        if count >= length { return self }
        return self + Array(repeating: filler, count: length - count)
    }
}

// MARK: - Volume Control View

struct VolumeControlView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @State private var volumeSliderValue: Double = 0.5
    @State private var dragging: Bool = false
    @State private var showVolumeSlider: Bool = false
    @State private var lastVolumeUpdateTime: Date = Date.distantPast
    private let volumeUpdateThrottle: TimeInterval = 0.1
    
    var body: some View {
        HStack(spacing: 4) {
            Button(action: {
                if musicManager.volumeControlSupported {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        showVolumeSlider.toggle()
                    }
                }
            }) {
                Image(systemName: volumeIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(musicManager.volumeControlSupported ? .white : .gray)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!musicManager.volumeControlSupported)
            .frame(width: 24)

            if showVolumeSlider && musicManager.volumeControlSupported {
                CustomSlider(
                    value: $volumeSliderValue,
                    range: 0.0...1.0,
                    color: .white,
                    dragging: $dragging,
                    lastDragged: .constant(Date.distantPast),
                    onValueChange: { newValue in
                        MusicManager.shared.setVolume(to: newValue)
                    },
                    onDragChange: { newValue in
                        let now = Date()
                        if now.timeIntervalSince(lastVolumeUpdateTime) > volumeUpdateThrottle {
                            MusicManager.shared.setVolume(to: newValue)
                            lastVolumeUpdateTime = now
                        }
                    }
                )
                .frame(width: 48, height: 8)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .clipped()
        .onReceive(musicManager.$volume) { volume in
            if !dragging {
                volumeSliderValue = volume
            }
        }
        .onReceive(musicManager.$volumeControlSupported) { supported in
            if !supported {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showVolumeSlider = false
                }
            }
        }
        .onChange(of: showVolumeSlider) { _, isShowing in
            if isShowing {
                // Sync volume from app when slider appears
                Task {
                    await MusicManager.shared.syncVolumeFromActiveApp()
                }
            }
        }
        .onDisappear {
            // volumeUpdateTask?.cancel() // No longer needed
        }
    }
    
    
    private var volumeIcon: String {
        if !musicManager.volumeControlSupported {
            return "speaker.slash"
        } else if volumeSliderValue == 0 {
            return "speaker.slash.fill"
        } else if volumeSliderValue < 0.33 {
            return "speaker.1.fill"
        } else if volumeSliderValue < 0.66 {
            return "speaker.2.fill"
        } else {
            return "speaker.3.fill"
        }
    }
}

// MARK: - Main View

struct NotchHomeView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var webcamManager = WebcamManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    let albumArtNamespace: Namespace.ID

    var body: some View {
        Group {
            if !coordinator.firstLaunch {
                mainContent
            }
        }
        // simplified: use a straightforward opacity transition
        .transition(.opacity)
    }

    private var shouldShowCamera: Bool {
        Defaults[.showMirror] && webcamManager.cameraAvailable && vm.isCameraExpanded
    }

    private var mainContent: some View {
        HStack(alignment: .top, spacing: (shouldShowCamera && Defaults[.showCalendar]) ? 10 : 15) {
            MusicPlayerView(albumArtNamespace: albumArtNamespace)

            if Defaults[.showCalendar] {
                CalendarView()
                    .frame(width: shouldShowCamera ? 170 : 215)
                    .onHover { isHovering in
                        vm.isHoveringCalendar = isHovering
                    }
                    .environmentObject(vm)
                    .transition(.opacity)
            }

            if shouldShowCamera {
                CameraPreviewView(webcamManager: webcamManager)
                    .scaledToFit()
                    .opacity(vm.notchState == .closed ? 0 : 1)
                    .blur(radius: vm.notchState == .closed ? 20 : 0)
                    .animation(.interactiveSpring(response: 0.32, dampingFraction: 0.76, blendDuration: 0), value: shouldShowCamera)
            }
        }
        .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
        .blur(radius: vm.notchState == .closed ? 30 : 0)
    }
}

struct MusicSliderView: View {
    @Binding var sliderValue: Double
    var duration: Double
    @Binding var lastDragged: Date
    var color: NSColor
    @Binding var dragging: Bool
    let currentDate: Date
    let timestampDate: Date
    let elapsedTime: Double
    let playbackRate: Double
    let isPlaying: Bool
    var onValueChange: (Double) -> Void


    var body: some View {
        VStack {
            CustomSlider(
                value: $sliderValue,
                range: 0...duration,
                color: Defaults[.sliderColor] == SliderColorEnum.albumArt
                    ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.8)
                    : Defaults[.sliderColor] == SliderColorEnum.accent ? .effectiveAccent : .white,
                dragging: $dragging,
                lastDragged: $lastDragged,
                onValueChange: onValueChange
            )
            .frame(height: 10, alignment: .center)

            HStack {
                Text(timeString(from: sliderValue))
                Spacer()
                Text(timeString(from: duration))
            }
            .fontWeight(.medium)
            .foregroundColor(
                Defaults[.playerColorTinting]
                    ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.6) : .gray
            )
            .font(.caption)
        }
        .onChange(of: currentDate) {
           guard !dragging, timestampDate.timeIntervalSince(lastDragged) > -1 else { return }
            sliderValue = MusicManager.shared.estimatedPlaybackPosition(at: currentDate)
        }
    }

    func timeString(from seconds: Double) -> String {
        let totalMinutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        } else {
            return String(format: "%d:%02d", minutes, remainingSeconds)
        }
    }
}

struct CustomSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var color: Color = .white
    @Binding var dragging: Bool
    @Binding var lastDragged: Date
    var onValueChange: ((Double) -> Void)?
    var onDragChange: ((Double) -> Void)?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = CGFloat(dragging ? 9 : 5)
            let rangeSpan = range.upperBound - range.lowerBound

            let progress = rangeSpan == .zero ? 0 : (value - range.lowerBound) / rangeSpan
            let filledTrackWidth = min(max(progress, 0), 1) * width

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(.gray.opacity(0.3))
                    .frame(height: height)

                Rectangle()
                    .fill(color)
                    .frame(width: filledTrackWidth, height: height)
            }
            .cornerRadius(height / 2)
            .frame(height: 10)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        withAnimation {
                            dragging = true
                        }
                        let newValue = range.lowerBound + Double(gesture.location.x / width) * rangeSpan
                        value = min(max(newValue, range.lowerBound), range.upperBound)
                        onDragChange?(value)
                    }
                    .onEnded { _ in
                        onValueChange?(value)
                        dragging = false
                        lastDragged = Date()
                    }
            )
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: dragging)
        }
    }
}

enum SmartSceneMode: String, CaseIterable, Identifiable {
    case adaptive
    case focus
    case chill
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adaptive: return "Adaptive"
        case .focus: return "Focus"
        case .chill: return "Chill"
        case .night: return "Night"
        }
    }

    var subtitle: String {
        switch self {
        case .adaptive: return "상황에 맞춰 자동 조정"
        case .focus: return "집중형 레이아웃"
        case .chill: return "미디어 중심 레이아웃"
        case .night: return "저자극 야간 톤"
        }
    }

    var tint: Color {
        switch self {
        case .adaptive: return Color(red: 0.35, green: 0.58, blue: 0.83).opacity(0.20)
        case .focus: return Color(red: 0.27, green: 0.74, blue: 0.80).opacity(0.20)
        case .chill: return Color(red: 0.91, green: 0.58, blue: 0.42).opacity(0.20)
        case .night: return Color(red: 0.34, green: 0.42, blue: 0.70).opacity(0.24)
        }
    }
}

struct MiniNowPlayingWaveform: View {
    let level: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.07)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<11, id: \.self) { idx in
                    let phase = t * 4.6 + Double(idx) * 0.6
                    let amp = (sin(phase) + cos(phase * 0.73)) * 0.5
                    let normalized = (amp + 1) * 0.5
                    let h = 4 + (normalized * (14 + level * 14))

                    Capsule()
                        .fill(LinearGradient(
                            colors: [.white.opacity(0.85), .white.opacity(0.35)],
                            startPoint: .top,
                            endPoint: .bottom
                        ))
                        .frame(width: 3, height: h)
                }
            }
            .frame(height: 22)
        }
    }
}

struct SmartHubView: View {
    @ObservedObject private var smart = SmartAutomationManager.shared
    @ObservedObject private var clipboard = ClipboardHistoryManager.shared
    @ObservedObject private var music = MusicManager.shared
    @ObservedObject private var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject private var volume = VolumeManager.shared
    @ObservedObject private var brightness = BrightnessManager.shared
    @ObservedObject private var weather = WeatherManager.shared
    @ObservedObject private var network = NetworkSpeedManager.shared
    @State private var query: String = ""
    @State private var volumeValue: Double = Double(VolumeManager.shared.rawVolume)
    @State private var manualLyricsInput: String = ""
    @State private var easterPattern: [Int] = []
    @State private var easterPatternLastAt: Date = .distantPast
    @State private var showEasterEggPanel = false
    @State private var easterHideTask: Task<Void, Never>?

    @Default(.smartSceneModeRaw) private var smartSceneModeRaw
    @Default(.smartNowPlayingWaveform) private var smartNowPlayingWaveform
    @Default(.smartSummaryCardEnabled) private var smartSummaryCardEnabled
    @Default(.smartAmbientPulseEnabled) private var smartAmbientPulseEnabled
    @Default(.smartEasterEggEnabled) private var smartEasterEggEnabled
    @Default(.smartInsightCardEnabled) private var smartInsightCardEnabled
    @Default(.smartInsightLastDate) private var smartInsightLastDate
    @Default(.smartInsightDailyOpenCount) private var smartInsightDailyOpenCount
    @Default(.smartInsightStreakDays) private var smartInsightStreakDays

    private var shouldRefreshWeather: Bool {
        Defaults[.smartShowWeatherModule] || Defaults[.smartWeatherAdaptiveBackground]
    }

    private var sceneMode: SmartSceneMode {
        SmartSceneMode(rawValue: smartSceneModeRaw) ?? .adaptive
    }

    private func boolBinding(_ key: Defaults.Key<Bool>) -> Binding<Bool> {
        Binding(
            get: { Defaults[key] },
            set: { Defaults[key] = $0 }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if Defaults[.smartMasterEnabled] {
                    if Defaults[.smartShowWeatherModule] {
                        weatherCard
                    }
                    if smartSummaryCardEnabled {
                        smartSummaryCard
                    }
                    contextCard
                    focusSceneCard
                    contextualActionsCard
                    quickActionsCard
                    if smartInsightCardEnabled {
                        insightsCard
                    }
                    if showEasterEggPanel {
                        easterEggCard
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                widgetLayoutCard
                if Defaults[.smartMasterEnabled] && Defaults[.smartLiveActivities] {
                    liveActivitiesCard
                }
                if Defaults[.smartMasterEnabled] && Defaults[.smartAudioHub] {
                    audioHubCard
                }
                networkSpeedCard
                if Defaults[.smartMasterEnabled] && Defaults[.smartClipboardHistoryEnabled] {
                    clipboardHistoryCard
                }
                focusProfilesCard
                shortcutsCard
                recommendationsCard
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
        .background {
            ambientBackground
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.white.opacity(0.08))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            refreshDailyInsightCounters()
            smart.refreshContext()
            smart.refreshRecommendations()
            volumeValue = Double(volume.rawVolume)
            manualLyricsInput = music.currentLyrics
            if shouldRefreshWeather {
                weather.refreshIfNeeded()
            }
        }
        .onReceive(volume.$rawVolume) { newVal in
            volumeValue = Double(newVal)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    handleEasterGesture(value)
                }
        )
    }

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Label(weather.snapshot.city, systemImage: weather.snapshot.symbolName)
                    .font(.headline)
                Spacer()
                Text(weather.snapshot.summary)
                    .font(.title3.weight(.semibold))
            }

            Text(weather.snapshot.conditionText)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.88))

            if let apparent = weather.snapshot.apparentTemperature {
                Text("체감 \(Int(apparent.rounded()))° · 위치 기반 날씨")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
            }

            if let updatedAt = weather.snapshot.updatedAt {
                Text(updatedAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.62))
            }

            if let lastErrorMessage = weather.lastErrorMessage,
               weather.authorizationStatus == .denied || weather.authorizationStatus == .restricted {
                Divider().overlay(Color.white.opacity(0.16))
                Text(lastErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Button("위치 권한 열기") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.white.opacity(0.16))
            }
        }
        .padding(10)
        .background(weather.snapshot.gradient)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.white.opacity(0.14))
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var ambientBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.04))

            if Defaults[.smartWeatherAdaptiveBackground] {
                RoundedRectangle(cornerRadius: 16)
                    .fill(weather.snapshot.gradient)
                    .opacity(0.34)
            }

            RoundedRectangle(cornerRadius: 16)
                .fill(sceneMode.tint)
                .opacity(0.45)

            RoundedRectangle(cornerRadius: 16)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.98, green: 0.66, blue: 0.46).opacity(0.16),
                            Color(red: 0.39, green: 0.69, blue: 0.96).opacity(0.14),
                            Color(red: 0.95, green: 0.78, blue: 0.55).opacity(0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if smartAmbientPulseEnabled {
                TimelineView(.animation(minimumInterval: 0.08)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let pulse = (sin(t * 1.55) + 1) * 0.5
                    RoundedRectangle(cornerRadius: 16)
                        .fill(LinearGradient(
                            colors: [
                                .white.opacity(0.04 + pulse * 0.12),
                                .clear,
                                .white.opacity(0.04 + (1 - pulse) * 0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                }
            }
        }
    }

    private var smartSummaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Smart Summary", systemImage: "text.quote")
                    .font(.headline)
                Spacer()
                if smartNowPlayingWaveform && music.isPlaying {
                    MiniNowPlayingWaveform(level: max(0.12, Double(volume.rawVolume)))
                }
            }

            Text(summaryLine)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var summaryLine: String {
        let battery = "배터리 \(Int(batteryModel.levelBattery.rounded()))%"
        let weatherSummary = "\(weather.snapshot.city) \(weather.snapshot.summary)"

        if music.isPlaying {
            let track = music.songTitle.isEmpty ? "재생 중" : music.songTitle
            return "\(battery) · \(weatherSummary) · \(track)"
        }

        return "\(battery) · \(weatherSummary)"
    }

    private var focusSceneCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Focus Scene", systemImage: "wand.and.stars")
                .font(.headline)

            HStack(spacing: 6) {
                ForEach(SmartSceneMode.allCases) { scene in
                    Button(scene.title) {
                        applyScene(scene)
                    }
                    .buttonStyle(.bordered)
                    .tint(sceneMode == scene ? .white.opacity(0.35) : .white.opacity(0.14))
                }
            }

            Text(sceneMode.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Daily Insight", systemImage: "chart.line.uptrend.xyaxis")
                .font(.headline)

            HStack {
                Text("연속 사용")
                Spacer()
                Text("\(smartInsightStreakDays)일")
                    .foregroundStyle(.white.opacity(0.9))
            }
            .font(.caption)

            HStack {
                Text("오늘 Smart Hub 열기")
                Spacer()
                Text("\(smartInsightDailyOpenCount)회")
                    .foregroundStyle(.white.opacity(0.9))
            }
            .font(.caption)

            HStack {
                Text("오늘 퀵 액션")
                Spacer()
                Text("\(Defaults[.smartQuickActionCount])회")
                    .foregroundStyle(.white.opacity(0.9))
            }
            .font(.caption)
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var easterEggCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Hidden Panel", systemImage: "sparkles")
                .font(.headline)

            Text("노치 제스처가 인식됐어요. 자주 쓰는 액션을 빠르게 실행할 수 있습니다.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("집중 모드") {
                    smart.applyProfile(.coding)
                    hideEasterEggPanelSoon()
                }
                .buttonStyle(.bordered)

                Button("회의 모드") {
                    smart.applyProfile(.meeting)
                    hideEasterEggPanelSoon()
                }
                .buttonStyle(.bordered)

                Button("야간 모드") {
                    applyScene(.night)
                    hideEasterEggPanelSoon()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .background(
            LinearGradient(
                colors: [Color.white.opacity(0.12), Color.white.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func applyScene(_ scene: SmartSceneMode) {
        smartSceneModeRaw = scene.rawValue

        switch scene {
        case .adaptive:
            smart.applyProfile(smart.suggestedProfile)
            Defaults[.smartAdaptivePerformance] = true
            Defaults[.smartPerformanceSaver] = false
            Defaults[.smartShowQuickActionSearch] = true
        case .focus:
            smart.applyProfile(.coding)
            Defaults[.smartAdaptivePerformance] = true
            Defaults[.smartPerformanceSaver] = false
            Defaults[.smartLiveActivities] = false
            Defaults[.smartAudioHub] = true
        case .chill:
            smart.applyProfile(.night)
            Defaults[.smartLiveActivities] = true
            Defaults[.smartAudioHub] = true
            Defaults[.smartShowWeatherModule] = true
            Defaults[.smartShowQuickActionSearch] = false
        case .night:
            smart.applyProfile(.night)
            Defaults[.smartPerformanceSaver] = true
            Defaults[.smartAdaptivePerformance] = true
            Defaults[.smartShowQuickActionSearch] = false
            Defaults[.smartWeatherAdaptiveBackground] = true
        }
    }

    private func handleEasterGesture(_ value: DragGesture.Value) {
        guard smartEasterEggEnabled else { return }

        let now = Date()
        if now.timeIntervalSince(easterPatternLastAt) > 1.4 {
            easterPattern.removeAll()
        }
        easterPatternLastAt = now

        let dx = value.translation.width
        let dy = value.translation.height
        guard abs(dx) > 95, abs(dx) > abs(dy) * 1.4 else { return }

        let direction = dx > 0 ? 1 : -1
        easterPattern.append(direction)
        if easterPattern.count > 3 {
            easterPattern.removeFirst()
        }

        if easterPattern == [1, -1, 1] {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                showEasterEggPanel = true
            }
            hideEasterEggPanelSoon()
            easterPattern.removeAll()
        }
    }

    private func hideEasterEggPanelSoon() {
        easterHideTask?.cancel()
        easterHideTask = Task {
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showEasterEggPanel = false
                }
            }
        }
    }

    private func refreshDailyInsightCounters() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())

        if smartInsightLastDate.isEmpty {
            smartInsightLastDate = today
            smartInsightDailyOpenCount = 1
            smartInsightStreakDays = max(1, smartInsightStreakDays)
            return
        }

        if smartInsightLastDate == today {
            smartInsightDailyOpenCount += 1
            return
        }

        let calendar = Calendar.current
        let oldDate = formatter.date(from: smartInsightLastDate)
        let currentDate = formatter.date(from: today)
        let deltaDays = oldDate.flatMap { o in currentDate.map { c in calendar.dateComponents([.day], from: o, to: c).day ?? 0 } } ?? 999

        if deltaDays == 1 {
            smartInsightStreakDays += 1
        } else {
            smartInsightStreakDays = 1
        }

        smartInsightLastDate = today
        smartInsightDailyOpenCount = 1
    }

    private var contextCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("상황 인식", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                if smart.isFullscreen {
                    Text("Fullscreen")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            Text("활성 앱: \(smart.activeAppName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("추천 프로필: \(smart.suggestedProfile.title) · 현재 프로필: \(smart.selectedProfile.title)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("적응형 성능: \(smart.adaptiveModeSummary)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if Defaults[.smartStabilityMode] {
                Text("안정화 모드 활성: 애니메이션/업데이트 빈도를 줄입니다")
                    .font(.caption)
                    .foregroundStyle(.yellow)
            }

            if smart.isMeetingModeActive {
                Text("회의 모드 활성: \(smart.meetingModeReason)")
                    .font(.caption)
                    .foregroundStyle(.yellow)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var contextualActionsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("상황별 추천 액션", systemImage: "sparkles.rectangle.stack")
                .font(.headline)

            if smart.contextualActions.isEmpty {
                Text("현재 컨텍스트에 맞는 추천 액션이 없습니다")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(smart.contextualActions) { action in
                    Button {
                        action.run()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.title)
                                    .foregroundStyle(.white)
                                Text(action.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "bolt.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("퀵 액션 커맨드 팔레트", systemImage: "command")
                .font(.headline)

            if Defaults[.smartShowQuickActionSearch] {
                TextField("명령 검색", text: $query)
                    .textFieldStyle(.roundedBorder)
            }

            let actions = smart.quickActions(matching: query)
            if actions.isEmpty {
                Text("표시할 퀵 액션이 없습니다")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(actions.prefix(6)) { action in
                    Button {
                        action.run()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.title)
                                    .foregroundStyle(.white)
                                Text(action.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var liveActivitiesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("라이브 활동", systemImage: "timer")
                .font(.headline)

            HStack {
                if Defaults[.smartShowPomodoroModule] {
                    Text("포모도로")
                    Spacer()
                    Text(pomodoroText)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("포모도로 모듈 꺼짐")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if Defaults[.smartShowPomodoroModule] {
                HStack(spacing: 8) {
                    Button(smart.isPomodoroRunning ? "일시정지" : "시작") {
                        smart.togglePomodoro()
                    }
                    .buttonStyle(.bordered)

                    Button("리셋") {
                        smart.resetPomodoro()
                    }
                    .buttonStyle(.bordered)

                    Stepper("\(smart.pomodoroMinutes)분", value: $smart.pomodoroMinutes, in: 5...90, step: 5)
                }
            }

            Divider().overlay(Color.white.opacity(0.15))

            HStack {
                if Defaults[.smartShowNextEventModule] {
                    Text("캘린더")
                    Spacer()
                    Text(smart.nextEventSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("다음 일정 모듈 꺼짐")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if Defaults[.smartEnableManualLyricsOverride], Defaults[.enableLyrics] {
                Divider().overlay(Color.white.opacity(0.15))
                Text("가사 보정")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TextField("현재 곡 가사 수동 입력", text: $manualLyricsInput, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("현재 곡에 저장") {
                        music.saveManualLyricsForCurrentTrack(manualLyricsInput)
                    }
                    .buttonStyle(.bordered)

                    Button("현재 곡 캐시 제거") {
                        music.clearManualLyricsForCurrentTrack()
                    }
                    .buttonStyle(.bordered)

                    if music.hasManualLyricsOverride {
                        Text("수동 보정 적용됨")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }

                if Defaults[.smartShowLyricsFeedback] {
                    HStack {
                        Button("가사 정확함") {
                            music.confirmCurrentLyricsAsPreferred()
                        }
                        .buttonStyle(.bordered)

                        Button("다른 후보 찾기") {
                            music.retryLyricsLookupForCurrentTrack()
                        }
                        .buttonStyle(.bordered)

                        Button("가사 틀림") {
                            music.markCurrentLyricsAsWrongAndRetry()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var widgetLayoutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("위젯 편집", systemImage: "square.grid.2x2")
                .font(.headline)

            Toggle("날씨 카드", isOn: boolBinding(.smartShowWeatherModule))
            Toggle("라이브 활동 카드", isOn: boolBinding(.smartLiveActivities))
            Toggle("오디오 허브 카드", isOn: boolBinding(.smartAudioHub))
            Toggle("클립보드 히스토리 카드", isOn: boolBinding(.smartClipboardHistoryEnabled))
            Toggle("퀵 액션 검색", isOn: boolBinding(.smartShowQuickActionSearch))
            Toggle("가사 피드백 버튼", isOn: boolBinding(.smartShowLyricsFeedback))
            Toggle("Smart Summary 카드", isOn: boolBinding(.smartSummaryCardEnabled))
            Toggle("Now Playing 파형", isOn: boolBinding(.smartNowPlayingWaveform))
            Toggle("Ambient Pulse 배경", isOn: boolBinding(.smartAmbientPulseEnabled))
            Toggle("이스터에그 제스처", isOn: boolBinding(.smartEasterEggEnabled))
            Toggle("Daily Insight 카드", isOn: boolBinding(.smartInsightCardEnabled))
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var audioHubCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("오디오 허브", systemImage: "speaker.wave.2.fill")
                .font(.headline)

            HStack {
                if Defaults[.smartAudioShowMuteButton] {
                    Button("음소거") {
                        Task { @MainActor in
                            volume.toggleMuteAction()
                        }
                    }
                    .buttonStyle(.bordered)
                }

                if Defaults[.smartAudioShowSoundSettingsButton] {
                    Button("사운드 설정") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

            if Defaults[.smartAudioShowVolumeSlider] {
                HStack {
                    Text("출력 볼륨")
                    Slider(value: $volumeValue, in: 0...1) { _ in
                        volume.setAbsolute(Float32(volumeValue))
                    }
                }
            }

            HStack {
                Text("밝기")
                Slider(value: Binding(
                    get: { Double(brightness.rawBrightness) },
                    set: { brightness.setAbsolute(value: Float($0)) }
                ), in: 0...1)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var networkSpeedCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("네트워크 속도", systemImage: "network")
                .font(.headline)

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(NetworkSpeedManager.format(network.downloadSpeed), systemImage: "arrow.down.circle.fill")
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                        .foregroundStyle(.green)
                    Text("다운로드")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Label(NetworkSpeedManager.format(network.uploadSpeed), systemImage: "arrow.up.circle.fill")
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                        .foregroundStyle(.blue)
                    Text("업로드")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var focusProfilesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("집중 모드 프로필", systemImage: "person.crop.circle.badge.checkmark")
                .font(.headline)

            Picker("프로필", selection: Binding(
                get: { smart.selectedProfile },
                set: { smart.applyProfile($0) }
            )) {
                ForEach(SmartFocusProfile.allCases) { profile in
                    Text(profile.title).tag(profile)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var clipboardHistoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("클립보드 히스토리", systemImage: "doc.on.clipboard")
                    .font(.headline)
                Spacer()
                Button("비우기") {
                    clipboard.clear()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if clipboard.entries.isEmpty {
                Text("최근 복사 항목이 없습니다")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(clipboard.entries.prefix(5)) { entry in
                    Button {
                        clipboard.copy(entry)
                    } label: {
                        HStack {
                            Text(entry.text)
                                .lineLimit(1)
                                .foregroundStyle(.white)
                            Spacer()
                            Text(entry.capturedAt, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var shortcutsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Smart Shortcuts", systemImage: "bolt.horizontal")
                .font(.headline)

            HStack(spacing: 8) {
                Button(Defaults[.smartShortcut1Name]) { smart.runShortcut(slot: 1) }
                    .buttonStyle(.bordered)
                Button(Defaults[.smartShortcut2Name]) { smart.runShortcut(slot: 2) }
                    .buttonStyle(.bordered)
                Button(Defaults[.smartShortcut3Name]) { smart.runShortcut(slot: 3) }
                    .buttonStyle(.bordered)
            }

            Text(smart.lastDropSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if Defaults[.smartMaskNowPlayingText] {
                Text("프라이버시 모드: 재생 정보가 마스킹됩니다")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var recommendationsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("온보딩 추천", systemImage: "lightbulb.max")
                .font(.headline)

            ForEach(Array(smart.recommendations.enumerated()), id: \.offset) { _, hint in
                Text("• \(hint)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var pomodoroText: String {
        let total = max(0, Int(smart.pomodoroRemaining))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct LyricHighlightMarquee: View {
    let line: String
    let secondaryLine: String?
    let lineIndex: Int?
    let frameWidth: CGFloat
    let font: Font
    let nsFont: NSFont.TextStyle
    let textColor: Color
    let highlightColor: Color

    @State private var flashOpacity: CGFloat = 0
    @State private var shimmer: Bool = false

    init(
        line: String,
        secondaryLine: String? = nil,
        lineIndex: Int?,
        frameWidth: CGFloat,
        font: Font,
        nsFont: NSFont.TextStyle,
        textColor: Color,
        highlightColor: Color
    ) {
        self.line = line
        self.secondaryLine = secondaryLine
        self.lineIndex = lineIndex
        self.frameWidth = frameWidth
        self.font = font
        self.nsFont = nsFont
        self.textColor = textColor
        self.highlightColor = highlightColor
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if lineIndex != nil {
                RoundedRectangle(cornerRadius: 6)
                    .fill(highlightColor.opacity(0.08 + flashOpacity * 0.22))
                    .overlay(alignment: .leading) {
                        LinearGradient(
                            colors: [
                                .clear,
                                highlightColor.opacity(0.5),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 64)
                        .offset(x: shimmer ? frameWidth : -72)
                        .opacity(0.55)
                    }
                    .animation(.easeInOut(duration: 0.55), value: shimmer)
            }

            if let secondaryLine, !secondaryLine.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    MarqueeText(
                        line,
                        font: font,
                        nsFont: nsFont,
                        textColor: textColor,
                        frameWidth: frameWidth
                    )
                    Text(secondaryLine)
                        .font(.caption2)
                        .foregroundStyle(textColor.opacity(0.72))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            } else {
                MarqueeText(
                    line,
                    font: font,
                    nsFont: nsFont,
                    textColor: textColor,
                    frameWidth: frameWidth
                )
                .padding(.horizontal, 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onChange(of: lineIndex) { _, newValue in
            guard newValue != nil else { return }

            flashOpacity = 1
            shimmer = true

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                withAnimation(.easeOut(duration: 0.24)) {
                    flashOpacity = 0
                }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                shimmer = false
            }
        }
    }
}
