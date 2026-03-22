//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//

import AVFoundation
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI
import SwiftUIIntrospect

@MainActor
struct ContentView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var webcamManager = WebcamManager.shared

    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var brightnessManager = BrightnessManager.shared
    @ObservedObject var volumeManager = VolumeManager.shared
    @ObservedObject var smartManager = SmartAutomationManager.shared
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var anyDropDebounceTask: Task<Void, Never>?

    @State private var gestureProgress: CGFloat = .zero

    @State private var haptics: Bool = false
    @State private var cinematicPulse: CGFloat = 0

    @Namespace var albumArtNamespace

    @Default(.useMusicVisualizer) var useMusicVisualizer
    @Default(.cinematicNotchTransition) var cinematicNotchTransition
    @Default(.cinematicTransitionIntensity) var cinematicTransitionIntensity
    @Default(.cinematicMoodPreset) var cinematicMoodPreset
    @Default(.notchEdgeSpectrum) var notchEdgeSpectrum
    @Default(.albumMeshGradient) var albumMeshGradient

    @Default(.showNotHumanFace) var showNotHumanFace

    // Shared interactive spring for movement/resizing to avoid conflicting animations
    private let animationSpring = Animation.interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)

    private let extendedHoverPadding: CGFloat = 30
    private let zeroHeightHoverPadding: CGFloat = 10

    private var topCornerRadius: CGFloat {
       ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.top
                : cornerRadiusInsets.closed.top
    }

    private var currentNotchShape: NotchShape {
        NotchShape(
            topCornerRadius: topCornerRadius,
            bottomCornerRadius: ((vm.notchState == .open) && Defaults[.cornerRadiusScaling])
                ? cornerRadiusInsets.opened.bottom
                : cornerRadiusInsets.closed.bottom
        )
    }

    private var computedChinWidth: CGFloat {
        var chinWidth: CGFloat = vm.closedNotchSize.width

        if coordinator.expandingView.type == .battery && coordinator.expandingView.show
            && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
        {
            chinWidth = 640
        } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed
            && !shouldHideNowPlayingForContext
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        } else if !coordinator.expandingView.show && vm.notchState == .closed
            && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace]
            && !vm.hideOnClosed
        {
            chinWidth += (2 * max(0, vm.effectiveClosedNotchHeight - 12) + 20)
        }

        return chinWidth
    }

    private var shouldHideNowPlayingForContext: Bool {
        Defaults[.smartMasterEnabled]
            && Defaults[.smartContextAwareness]
            && smartManager.shouldCollapseForContext
    }

    private var canShowHoverLyricsOnClosedNotch: Bool {
        Defaults[.showHoverLyricsOnIdleNotch]
            && !Defaults[.smartStabilityMode]
            && musicManager.isPlaying
            && vm.notchState == .closed
            && !vm.hideOnClosed
            && coordinator.musicLiveActivityEnabled
            && !shouldHideNowPlayingForContext
            && (!musicManager.currentLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || musicManager.isFetchingLyrics || !musicManager.syncedLyrics.isEmpty)
    }

    private var shouldAutoOpenOnHover: Bool {
        Defaults[.openNotchOnHover] && !canShowHoverLyricsOnClosedNotch
    }

    private var cinematicStrength: CGFloat {
        switch cinematicTransitionIntensity {
        case .soft: return 0.75
        case .classic: return 1.0
        case .intense: return 1.35
        }
    }

    private var cinematicHoldMilliseconds: UInt64 {
        switch cinematicTransitionIntensity {
        case .soft: return 430
        case .classic: return 620
        case .intense: return 820
        }
    }

    private var cinematicFadeDuration: Double {
        switch cinematicTransitionIntensity {
        case .soft: return 0.35
        case .classic: return 0.55
        case .intense: return 0.78
        }
    }

    private var cinematicWarmColor: Color {
        switch cinematicMoodPreset {
        case .poetic: return Color(red: 0.98, green: 0.68, blue: 0.47)
        case .balanced: return Color(red: 0.95, green: 0.62, blue: 0.44)
        case .vivid: return Color(red: 0.98, green: 0.58, blue: 0.36)
        }
    }

    private var cinematicCoolColor: Color {
        switch cinematicMoodPreset {
        case .poetic: return Color(red: 0.48, green: 0.70, blue: 0.90)
        case .balanced: return Color(red: 0.41, green: 0.70, blue: 0.96)
        case .vivid: return Color(red: 0.35, green: 0.74, blue: 0.98)
        }
    }

    private var cinematicCurve: Animation {
        switch cinematicMoodPreset {
        case .poetic:
            return .easeInOut(duration: cinematicFadeDuration + 0.08)
        case .balanced:
            return .easeOut(duration: cinematicFadeDuration)
        case .vivid:
            return .interpolatingSpring(stiffness: 190, damping: 20)
        }
    }

    var body: some View {
        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard gestureProgress != 0 else { return 1.0 }
            let scaleFactor = 1.0 + gestureProgress * 0.01
            return max(0.6, scaleFactor)
        }()
        
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                let mainLayout = NotchLayout()
                    .frame(alignment: .top)
                    .padding(
                        .horizontal,
                        vm.notchState == .open
                        ? Defaults[.cornerRadiusScaling]
                        ? (cornerRadiusInsets.opened.top) : (cornerRadiusInsets.opened.bottom)
                        : cornerRadiusInsets.closed.bottom
                    )
                    .padding([.horizontal, .bottom], vm.notchState == .open ? 12 : 0)
                    .background {
                        Color.black
                        if albumMeshGradient && vm.notchState == .open {
                            liveAlbumColorBackground
                        }
                    }
                    .clipShape(currentNotchShape)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(.black)
                            .frame(height: 1)
                            .padding(.horizontal, topCornerRadius)
                    }
                    .overlay {
                        if cinematicNotchTransition {
                            cinematicNotchOverlay
                        }
                    }
                    .overlay(alignment: .bottom) {
                        notchEdgeSpectrumView
                    }
                    .shadow(
                        color: ((vm.notchState == .open || isHovering) && Defaults[.enableShadow])
                            ? .black.opacity(0.7) : .clear, radius: Defaults[.cornerRadiusScaling] ? 6 : 4
                    )
                    .padding(
                        .bottom,
                        vm.effectiveClosedNotchHeight == 0 ? 10 : 0
                    )
                
                mainLayout
                    .frame(height: vm.notchState == .open ? vm.notchSize.height : nil)
                    .conditionalModifier(true) { view in
                        let openAnimation = Animation.spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
                        let closeAnimation = Animation.spring(response: 0.45, dampingFraction: 1.0, blendDuration: 0)
                        
                        return view
                            .animation(vm.notchState == .open ? openAnimation : closeAnimation, value: vm.notchState)
                            .animation(.smooth, value: gestureProgress)
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        handleHover(hovering)
                    }
                    .onTapGesture {
                        doOpen()
                    }
                    .conditionalModifier(Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .down) { translation, phase in
                                handleDownGesture(translation: translation, phase: phase)
                            }
                    }
                    .conditionalModifier(Defaults[.closeGestureEnabled] && Defaults[.enableGestures]) { view in
                        view
                            .panGesture(direction: .up, includeScrollMonitor: false) { translation, phase in
                                handleUpGesture(translation: translation, phase: phase)
                            }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                        if vm.notchState == .open && !isHovering && !vm.isBatteryPopoverActive {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if self.vm.notchState == .open && !self.isHovering && !self.vm.isBatteryPopoverActive && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .onChange(of: vm.notchState) { _, newState in
                        if newState == .closed && isHovering {
                            withAnimation {
                                isHovering = false
                            }
                        }

                        if cinematicNotchTransition && newState == .open {
                            triggerCinematicPulse()
                        }
                    }
                    .onChange(of: vm.isBatteryPopoverActive) {
                        if !vm.isBatteryPopoverActive && !isHovering && vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                            hoverTask?.cancel()
                            hoverTask = Task {
                                try? await Task.sleep(for: .milliseconds(100))
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    if !self.vm.isBatteryPopoverActive && !self.isHovering && self.vm.notchState == .open && !SharingStateManager.shared.preventNotchClose {
                                        self.vm.close()
                                    }
                                }
                            }
                        }
                    }
                    .sensoryFeedback(.alignment, trigger: haptics)
                    .contextMenu {
                        Button("Settings") {
                            SettingsWindowController.shared.showWindow()
                        }
                        .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
                        //                    Button("Edit") { // Doesnt work....
                        //                        let dn = DynamicNotch(content: EditPanelView())
                        //                        dn.toggle()
                        //                    }
                        //                    .keyboardShortcut("E", modifiers: .command)
                    }
                if vm.chinHeight > 0 {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: computedChinWidth, height: vm.chinHeight)
                }
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: windowSize.width, maxHeight: windowSize.height, alignment: .top)
        .compositingGroup()
        .scaleEffect(
            x: gestureScale,
            y: gestureScale,
            anchor: .top
        )
        .animation(.smooth, value: gestureProgress)
        .background(dragDetector)
        .preferredColorScheme(.dark)
        .environmentObject(vm)
        .onChange(of: vm.anyDropZoneTargeting) { _, isTargeted in
            anyDropDebounceTask?.cancel()

            if isTargeted {
                if vm.notchState == .closed {
                    coordinator.currentView = .shelf
                    doOpen()
                }
                return
            }

            anyDropDebounceTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                if vm.dropEvent {
                    vm.dropEvent = false
                    return
                }

                vm.dropEvent = false
                if !SharingStateManager.shared.preventNotchClose {
                    vm.close()
                }
            }
        }
        .onChange(of: smartManager.shouldCollapseForContext) {
            guard Defaults[.smartContextAwareness] else { return }
            if smartManager.shouldCollapseForContext, vm.notchState == .open {
                vm.close()
            }
        }
        .onAppear {
            smartManager.refreshContext()
            if smartManager.pomodoroRemaining <= 0 {
                smartManager.resetPomodoro()
            }
        }
    }

    @ViewBuilder
    private var cinematicNotchOverlay: some View {
        if vm.notchState == .open || cinematicPulse > 0.01 {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack {
                    RoundedRectangle(cornerRadius: max(12, topCornerRadius + 3))
                        .fill(
                            LinearGradient(
                                colors: [
                                    cinematicWarmColor.opacity(0.03 + cinematicPulse * 0.09 * cinematicStrength),
                                    Color.clear,
                                    cinematicCoolColor.opacity(0.03 + cinematicPulse * 0.08 * cinematicStrength)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0),
                                    cinematicWarmColor.opacity(0.22 * cinematicPulse * cinematicStrength),
                                    cinematicCoolColor.opacity(0.14 * cinematicPulse * cinematicStrength),
                                    Color.white.opacity(0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(40.0, w * (0.22 + 0.08 * cinematicStrength)), height: h * (1.0 + 0.25 * cinematicStrength))
                        .rotationEffect(.degrees(Double(-6.0 - 4.0 * cinematicStrength)))
                        .offset(x: (w * (0.52 + 0.16 * cinematicStrength) * cinematicPulse) - (w * (0.3 + 0.08 * cinematicStrength)))
                        .blur(radius: 4.0 + cinematicStrength * 2.0)
                }
            }
            .allowsHitTesting(false)
            .compositingGroup()
            .blendMode(.screen)
            .animation(cinematicCurve, value: cinematicPulse)
        }
    }

    private func triggerCinematicPulse() {
        cinematicPulse = 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(cinematicHoldMilliseconds))
            withAnimation(cinematicCurve) {
                cinematicPulse = 0
            }
        }
    }

    // MARK: - Album Mesh / Gradient Background

    @ViewBuilder
    private var liveAlbumColorBackground: some View {
        TimelineView(.animation(minimumInterval: 0.09)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let col = musicManager.avgColor
            ZStack {
                RadialGradient(
                    colors: [Color(nsColor: col).opacity(0.60), .clear],
                    center: UnitPoint(
                        x: 0.22 + 0.16 * sin(t * 0.48),
                        y: 0.25 + 0.10 * cos(t * 0.39)
                    ),
                    startRadius: 0,
                    endRadius: 180
                )
                RadialGradient(
                    colors: [Color(nsColor: col).opacity(0.45), .clear],
                    center: UnitPoint(
                        x: 0.78 - 0.12 * cos(t * 0.57),
                        y: 0.75 + 0.12 * sin(t * 0.65)
                    ),
                    startRadius: 0,
                    endRadius: 150
                )
                RadialGradient(
                    colors: [Color(red: 0.35, green: 0.50, blue: 0.92).opacity(0.28), .clear],
                    center: UnitPoint(x: 0.5 + 0.18 * cos(t * 0.44), y: 0.5),
                    startRadius: 0,
                    endRadius: 120
                )
            }
        }
        .opacity(0.22)
        .blur(radius: 22)
        .allowsHitTesting(false)
    }

    // MARK: - Notch Edge Spectrum

    @ViewBuilder
    private var notchEdgeSpectrumView: some View {
        if notchEdgeSpectrum && musicManager.isPlaying && vm.notchState == .closed {
            TimelineView(.animation(minimumInterval: 0.055)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                Canvas { gCtx, size in
                    let count = 22
                    let slotW = size.width / CGFloat(count)
                    let barW  = slotW * 0.52
                    let maxH  = size.height
                    for i in 0..<count {
                        let ph: Double = Double(i) * 0.44 + 0.1
                        let wave = (sin(t * 5.5 + ph) + 1.0) * 0.5
                        let sec  = (sin(t * 3.0 + ph * 1.6) + 1.0) * 0.25
                        let h: CGFloat = maxH * max(0.07, CGFloat(wave * 0.75 + sec))
                        let x: CGFloat = CGFloat(i) * slotW + (slotW - barW) * 0.5
                        let rect = CGRect(x: x, y: size.height - h, width: barW, height: h)
                        let hue = 0.55 + Double(i) / Double(count) * 0.30
                        gCtx.fill(
                            Path(rect),
                            with: .color(Color(hue: hue, saturation: 0.80, brightness: 1.0).opacity(0.52))
                        )
                    }
                }
                .frame(height: 8)
            }
            .frame(height: 8)
            .mask(
                LinearGradient(
                    colors: [.clear, .black, .black, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .offset(y: 5)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    func NotchLayout() -> some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading) {
                if coordinator.helloAnimationRunning {
                    Spacer()
                    HelloAnimation(onFinish: {
                        vm.closeHello()
                    }).frame(
                        width: getClosedNotchSize().width,
                        height: 80
                    )
                    .padding(.top, 40)
                    Spacer()
                } else {
                    if coordinator.expandingView.type == .battery && coordinator.expandingView.show
                        && vm.notchState == .closed && Defaults[.showPowerStatusNotifications]
                    {
                        HStack(spacing: 0) {
                            HStack {
                                Text(batteryModel.statusText)
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                            }

                            Rectangle()
                                .fill(.black)
                                .frame(width: vm.closedNotchSize.width + 10)

                            HStack {
                                BoringBatteryView(
                                    batteryWidth: 30,
                                    isCharging: batteryModel.isCharging,
                                    isInLowPowerMode: batteryModel.isInLowPowerMode,
                                    isPluggedIn: batteryModel.isPluggedIn,
                                    levelBattery: batteryModel.levelBattery,
                                    isForNotification: true
                                )
                            }
                            .frame(width: 76, alignment: .trailing)
                        }
                        .frame(height: vm.effectiveClosedNotchHeight, alignment: .center)
                      } else if coordinator.sneakPeek.show && Defaults[.inlineHUD] && (coordinator.sneakPeek.type != .music) && (coordinator.sneakPeek.type != .battery) && vm.notchState == .closed {
                          InlineHUD(type: $coordinator.sneakPeek.type, value: $coordinator.sneakPeek.value, icon: $coordinator.sneakPeek.icon, hoverAnimation: $isHovering, gestureProgress: $gestureProgress)
                              .transition(.opacity)
                      } else if (!coordinator.expandingView.show || coordinator.expandingView.type == .music) && vm.notchState == .closed && (musicManager.isPlaying || !musicManager.isPlayerIdle) && coordinator.musicLiveActivityEnabled && !vm.hideOnClosed && !shouldHideNowPlayingForContext {
                          Group {
                              if canShowHoverLyricsOnClosedNotch && isHovering {
                                  HoverLyricsLiveActivity()
                              } else {
                                  MusicLiveActivity()
                              }
                          }
                          .frame(alignment: .center)
                      } else if !coordinator.expandingView.show && vm.notchState == .closed && (!musicManager.isPlaying && musicManager.isPlayerIdle) && Defaults[.showNotHumanFace] && !vm.hideOnClosed && !(smartManager.isMeetingModeActive && Defaults[.smartMeetingSuppressFace])  {
                          BoringFaceAnimation()
                       } else if vm.notchState == .open {
                           BoringHeader()
                               .frame(height: max(24, vm.effectiveClosedNotchHeight))
                               .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
                       } else {
                           Rectangle().fill(.clear).frame(width: vm.closedNotchSize.width - 20, height: vm.effectiveClosedNotchHeight)
                       }

                      if coordinator.sneakPeek.show {
                          if (coordinator.sneakPeek.type != .music) && (coordinator.sneakPeek.type != .battery) && !Defaults[.inlineHUD] && vm.notchState == .closed {
                              SystemEventIndicatorModifier(
                                  eventType: $coordinator.sneakPeek.type,
                                  value: $coordinator.sneakPeek.value,
                                  icon: $coordinator.sneakPeek.icon,
                                  sendEventBack: { newVal in
                                      switch coordinator.sneakPeek.type {
                                      case .volume:
                                          VolumeManager.shared.setAbsolute(Float32(newVal))
                                      case .brightness:
                                          BrightnessManager.shared.setAbsolute(value: Float32(newVal))
                                      default:
                                          break
                                      }
                                  }
                              )
                              .padding(.bottom, 10)
                              .padding(.leading, 4)
                              .padding(.trailing, 8)
                          }
                          // Old sneak peek music
                          else if coordinator.sneakPeek.type == .music {
                              if vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard {
                                  if !shouldHideNowPlayingForContext {
                                      HStack(alignment: .center) {
                                          Image(systemName: "music.note")
                                          GeometryReader { geo in
                                              MarqueeText(.constant(musicManager.songTitle + " - " + musicManager.artistName),  textColor: Defaults[.playerColorTinting] ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : .gray, minDuration: 1, frameWidth: geo.size.width)
                                          }
                                      }
                                      .foregroundStyle(.gray)
                                      .padding(.bottom, 10)
                                  }
                              }
                          }
                      }
                  }
              }
              .conditionalModifier((coordinator.sneakPeek.show && (coordinator.sneakPeek.type == .music) && vm.notchState == .closed && !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard && !shouldHideNowPlayingForContext) || (coordinator.sneakPeek.show && (coordinator.sneakPeek.type != .music) && (vm.notchState == .closed))) { view in
                  view
                      .fixedSize()
              }
              .zIndex(2)
            if vm.notchState == .open {
                VStack {
                    switch coordinator.currentView {
                    case .home:
                        NotchHomeView(albumArtNamespace: albumArtNamespace)
                    case .shelf:
                        ShelfView()
                    case .smart:
                        SmartHubView()
                    }
                }
                .transition(
                    .scale(scale: 0.8, anchor: .top)
                    .combined(with: .opacity)
                    .animation(.smooth(duration: 0.35))
                )
                .zIndex(1)
                .allowsHitTesting(vm.notchState == .open)
                .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $vm.generalDropTargeting))
    }

    @ViewBuilder
    func BoringFaceAnimation() -> some View {
        HStack {
            HStack {
                Rectangle()
                    .fill(.clear)
                    .frame(
                        width: max(0, vm.effectiveClosedNotchHeight - 12),
                        height: max(0, vm.effectiveClosedNotchHeight - 12)
                    )
                Rectangle()
                    .fill(.black)
                    .frame(width: vm.closedNotchSize.width - 20)
                MinimalFaceFeatures()
            }
        }.frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack {
            Image(nsImage: musicManager.albumArt)
                .resizable()
                .clipped()
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: MusicPlayerImageSizes.cornerRadiusInset.closed)
                )
                .matchedGeometryEffect(id: "albumArt", in: albumArtNamespace)
                .frame(
                    width: max(0, vm.effectiveClosedNotchHeight - 12),
                    height: max(0, vm.effectiveClosedNotchHeight - 12)
                )

            Rectangle()
                .fill(.black)
                .overlay(
                    HStack(alignment: .top) {
                        if coordinator.expandingView.show
                            && coordinator.expandingView.type == .music
                        {
                            MarqueeText(
                                .constant(musicManager.songTitle),
                                textColor: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                minDuration: 0.4,
                                frameWidth: 100
                            )
                            .opacity(
                                (coordinator.expandingView.show
                                    && Defaults[.sneakPeekStyles] == .inline)
                                    ? 1 : 0
                            )
                            Spacer(minLength: vm.closedNotchSize.width)
                            // Song Artist
                            Text(musicManager.artistName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(
                                    Defaults[.coloredSpectrogram]
                                        ? Color(nsColor: musicManager.avgColor)
                                        : Color.gray
                                )
                                .opacity(
                                    (coordinator.expandingView.show
                                        && coordinator.expandingView.type == .music
                                        && Defaults[.sneakPeekStyles] == .inline)
                                        ? 1 : 0
                                )
                        }
                    }
                )
                .frame(
                    width: (coordinator.expandingView.show
                        && coordinator.expandingView.type == .music
                        && Defaults[.sneakPeekStyles] == .inline)
                        ? 380
                        : vm.closedNotchSize.width
                            + -cornerRadiusInsets.closed.top
                )

            HStack {
                if useMusicVisualizer {
                    Rectangle()
                        .fill(
                            Defaults[.coloredSpectrogram]
                                ? Color(nsColor: musicManager.avgColor).gradient
                                : Color.gray.gradient
                        )
                        .frame(width: 50, alignment: .center)
                        .matchedGeometryEffect(id: "spectrum", in: albumArtNamespace)
                        .mask {
                            AudioSpectrumView(isPlaying: $musicManager.isPlaying)
                                .frame(width: 16, height: 12)
                        }
                } else {
                    LottieAnimationContainer()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(
                width: max(
                    0,
                    vm.effectiveClosedNotchHeight - 12
                        + gestureProgress / 2
                ),
                height: max(
                    0,
                    vm.effectiveClosedNotchHeight - 12
                ),
                alignment: .center
            )
        }
        .frame(
            height: vm.effectiveClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    func HoverLyricsLiveActivity() -> some View {
        let verticalLift = max(8, vm.effectiveClosedNotchHeight * 0.25)

        HStack(spacing: 8) {
            Image(systemName: "music.note")
                .foregroundStyle(.gray)

            TimelineView(.animation(minimumInterval: Defaults[.smartPerformanceSaver] ? 0.45 : 0.25)) { timeline in
                let currentElapsed: Double = {
                    guard musicManager.isPlaying else { return musicManager.elapsedTime }
                    let delta = timeline.date.timeIntervalSince(musicManager.timestampDate)
                    let progressed = musicManager.elapsedTime + (delta * musicManager.playbackRate)
                    return min(max(progressed, 0), musicManager.songDuration)
                }()

                let lyricsState = musicManager.hoverLyricsState(at: currentElapsed)
                let line: String = {
                    if Defaults[.smartMaskNowPlayingText] { return "Private Session" }
                    if musicManager.isFetchingLyrics { return "Loading lyrics..." }
                    return lyricsState.current
                }()

                let secondaryLine: String? = {
                    guard !Defaults[.smartMaskNowPlayingText], !musicManager.isFetchingLyrics else { return nil }
                    return lyricsState.next
                }()

                let lineIndex: Int? = {
                    guard !Defaults[.smartMaskNowPlayingText], !musicManager.isFetchingLyrics else { return nil }
                    return lyricsState.index
                }()

                LyricHighlightMarquee(
                    line: line,
                    secondaryLine: secondaryLine,
                    lineIndex: lineIndex,
                    frameWidth: vm.closedNotchSize.width + 140,
                    font: .body,
                    nsFont: .body,
                    textColor: Defaults[.playerColorTinting]
                        ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6)
                        : .gray,
                    highlightColor: Defaults[.playerColorTinting]
                        ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.75)
                        : Color.white.opacity(0.88)
                )
            }
        }
        .padding(.top, verticalLift)
        .padding(.horizontal, 8)
        .frame(height: vm.effectiveClosedNotchHeight + verticalLift, alignment: .bottom)
    }

    @ViewBuilder
    var dragDetector: some View {
        if Defaults[.boringShelf] && vm.notchState == .closed {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $vm.dragDetectorTargeting) { providers in
            vm.dropEvent = true
            if Defaults[.smartDropRouting] {
                smartManager.handleSmartDrop(providers)
            } else {
                ShelfStateViewModel.shared.load(providers)
            }
            return true
        }
        } else {
            EmptyView()
        }
    }

    private func doOpen() {
        withAnimation(animationSpring) {
            vm.open()
            smartManager.registerNotchOpen()
        }
    }

    // MARK: - Hover Management

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()
        
        if hovering {
            withAnimation(animationSpring) {
                isHovering = true
            }
            
            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }
            
            guard vm.notchState == .closed,
                  !coordinator.sneakPeek.show,
                shouldAutoOpenOnHover else { return }
            
            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering,
                          !self.coordinator.sneakPeek.show else { return }
                    
                    self.doOpen()
                }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                
                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }
                    
                    if self.vm.notchState == .open && !self.vm.isBatteryPopoverActive && !SharingStateManager.shared.preventNotchClose {
                        self.vm.close()
                    }
                }
            }
        }
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            doOpen()
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .open && !vm.isHoveringCalendar else { return }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            if !SharingStateManager.shared.preventNotchClose { 
                gestureProgress = .zero
                vm.close()
            }

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }
}

struct FullScreenDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onDrop: () -> Void

    func dropEntered(info _: DropInfo) {
        isTargeted = true
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info _: DropInfo) -> Bool {
        isTargeted = false
        onDrop()
        return true
    }

}

struct GeneralDropTargetDelegate: DropDelegate {
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        return false
    }
}

#Preview {
    let vm = BoringViewModel()
    vm.open()
    return ContentView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}
