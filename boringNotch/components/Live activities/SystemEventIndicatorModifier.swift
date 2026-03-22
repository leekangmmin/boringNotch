    //
    //  SystemEventIndicatorModifier.swift
    //  boringNotch
    //
    //  Created by Richard Kunkli on 12/08/2024.
    //

import SwiftUI
import Defaults

struct SystemEventIndicatorModifier: View {
    @EnvironmentObject var vm: BoringViewModel
    @Binding var eventType: SneakContentType
    @Binding var value: CGFloat {
        didSet {
            DispatchQueue.main.async {
                self.sendEventBack(value)
                self.vm.objectWillChange.send()
            }
        }
    }
    @Binding var icon: String
    let showSlider: Bool = false
    var sendEventBack: (CGFloat) -> Void

    // Ripple ring state
    @State private var rippleScaleA: CGFloat = 0.5
    @State private var rippleOpacA:  Double   = 0.0
    @State private var rippleScaleB: CGFloat = 0.5
    @State private var rippleOpacB:  Double   = 0.0

    var body: some View {
        HStack(spacing: 14) {
            Group {
                switch (eventType) {
                    case .volume:
                        if icon.isEmpty {
                            Image(systemName: SpeakerSymbol(value))
                                .contentTransition(.interpolate)
                                .symbolVariant(value > 0 ? .none : .slash)
                                .frame(width: 20, height: 15, alignment: .leading)
                        } else {
                            Image(systemName: icon)
                                .contentTransition(.interpolate)
                                .opacity(value.isZero ? 0.6 : 1)
                                .scaleEffect(value.isZero ? 0.85 : 1)
                                .frame(width: 20, height: 15, alignment: .leading)
                        }
                    case .brightness:
                        Image(systemName: "sun.max.fill")
                            .contentTransition(.symbolEffect)
                            .frame(width: 20, height: 15)
                            .foregroundStyle(.white)
                    case .backlight:
                        Image(systemName: value > 0.5 ? "light.max" : "light.min")
                            .contentTransition(.interpolate)
                            .frame(width: 20, height: 15)
                            .foregroundStyle(.white)
                    case .mic:
                        Image(systemName: "mic")
                            .symbolVariant(value > 0 ? .none : .slash)
                            .contentTransition(.interpolate)
                            .frame(width: 20, height: 15)
                            .foregroundStyle(.white)
                    default:
                        EmptyView()
                }
            }
            .overlay {
                if Defaults[.hudRippleEffect] {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(rippleOpacA), lineWidth: 1.0)
                            .scaleEffect(rippleScaleA)
                        Circle()
                            .stroke(Color.white.opacity(rippleOpacB), lineWidth: 0.7)
                            .scaleEffect(rippleScaleB)
                    }
                }
            }
            .onChange(of: value) { _, _ in triggerRipple() }
            if (eventType != .mic) {
                DraggableProgressBar(value: $value)
                    .frame(minWidth: 210)
                if Defaults[.showClosedNotchHUDPercentage] {
                    Text("\(Int(value * 100))%")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .frame(width: 35, alignment: .trailing)
                }
            } else {
                Text("Mic \(value > 0 ? "unmuted" : "muted")")
                    .foregroundStyle(.gray)
                    .lineLimit(1)
                    .allowsTightening(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .symbolVariant(.fill)
        .imageScale(.large)
    }

    private func triggerRipple() {
        guard Defaults[.hudRippleEffect] else { return }
        rippleScaleA = 0.5
        rippleOpacA  = 0.72
        withAnimation(.easeOut(duration: 0.52)) {
            rippleScaleA = 2.0
            rippleOpacA  = 0.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            rippleScaleB = 0.5
            rippleOpacB  = 0.52
            withAnimation(.easeOut(duration: 0.52)) {
                rippleScaleB = 2.0
                rippleOpacB  = 0.0
            }
        }
    }

    func SpeakerSymbol(_ value: CGFloat) -> String {
        switch(value) {
            case 0:
                return "speaker.slash"
            case 0...0.3:
                return "speaker.wave.1"
            case 0.3...0.8:
                return "speaker.wave.2"
            case 0.8...1:
                return "speaker.wave.3"
            default:
                return "speaker.wave.2"
        }
    }
}

struct DraggableProgressBar: View {
    @EnvironmentObject var vm: BoringViewModel
    @Binding var value: CGFloat
    var onChange: ((CGFloat) -> Void)? = nil
    
    @State private var isDragging = false
    @State private var dragOffset: CGFloat = 0
    
    var body: some View {
        VStack {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.tertiary)
                    Capsule()
                        .fill(
                            Defaults[.enableGradient] ?
                                AnyShapeStyle(LinearGradient(
                                    colors: Defaults[.systemEventIndicatorUseAccent] ?
                                        [Color.effectiveAccent, Color.effectiveAccent.ensureMinimumBrightness(factor: 0.2)] :
                                        [Color.white, Color.white.opacity(0.2)],
                                    startPoint: .trailing,
                                    endPoint: .leading
                                )) :
                                AnyShapeStyle(Defaults[.systemEventIndicatorUseAccent] ? Color.effectiveAccent : Color.white)
                        )
                        .frame(width: max(0, min(geo.size.width * value, geo.size.width)))
                        .shadow(color: Defaults[.systemEventIndicatorShadow] ?
                            (Defaults[.systemEventIndicatorUseAccent] ?
                                Color.effectiveAccent.ensureMinimumBrightness(factor: 0.7) :
                                Color.white) :
                            Color.clear,
                            radius: 8, x: 3)
                        .opacity(value.isZero ? 0 : 1)
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            withAnimation(.smooth(duration: 0.3)) {
                                isDragging = true
                                updateValue(gesture: gesture, in: geo)
                            }
                        }
                        .onEnded { _ in
                            withAnimation(.smooth(duration: 0.3)) {
                                isDragging = false
                            }
                        }
                )
            }
            .frame(height: Defaults[.inlineHUD] ? isDragging ? 8 : 5 : isDragging ? 9 : 6)
        }
    }
    
    private func updateValue(gesture: DragGesture.Value, in geometry: GeometryProxy) {
        let dragPosition = gesture.location.x
        let newValue = dragPosition / geometry.size.width
        
        value = max(0, min(newValue, 1))
        onChange?(value)
    }
}
