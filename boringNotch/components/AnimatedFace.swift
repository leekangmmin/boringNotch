//
//  AnimatedFace.swift
//
// Created by Harsh Vardhan  Goswami  on  04/08/24.
//

import SwiftUI
import Defaults

struct MinimalFaceFeatures: View {
    enum FaceExpression: CaseIterable {
        case normal
        case wink
        case surprised
        case derp
    }

    @State private var isBlinking = false
    @State var height:CGFloat = 22;
    @State var width:CGFloat = 32;
    @State private var lookOffset: CGSize = .zero
    @State private var trackingTask: Task<Void, Never>?
    @State private var expression: FaceExpression = .normal
    @State private var tapCount: Int = 0
    @State private var bubbleText: String?
    @State private var bubbleTask: Task<Void, Never>?
    
    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 3) {
                // Eyes
                HStack(spacing: 5) {
                    Eye(isBlinking: $isBlinking, lookOffset: lookOffset, expression: expression, isLeft: true)
                    Eye(isBlinking: $isBlinking, lookOffset: lookOffset, expression: expression, isLeft: false)
                }

                // Nose and mouth combined
                VStack(spacing: 2) {
                    // Nose
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white)
                        .frame(width: 3, height: 4)
                        .offset(x: lookOffset.width * 0.45)

                    // Mouth moves with the eyes so cursor direction is obvious.
                    GeometryReader { geometry in
                        Path { path in
                            let width = geometry.size.width
                            let height = geometry.size.height
                            let smileBend = mouthBend(base: height)
                            path.move(to: CGPoint(x: 0, y: height / 2))
                            path.addQuadCurve(to: CGPoint(x: width, y: height / 2), control: CGPoint(x: width / 2, y: smileBend))
                        }
                        .stroke(Color.white, lineWidth: 2)
                    }
                    .frame(width: 15, height: 9)
                    .offset(x: lookOffset.width * 0.35)
                }
            }
            .frame(width: self.width, height: self.height)

            if let bubbleText {
                Text(bubbleText)
                    .font(.system(size: 8, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.95))
                    .foregroundStyle(.black)
                    .clipShape(Capsule())
                    .offset(y: -12)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .onAppear {
            startBlinking()
            startTrackingCursor()
        }
        .onDisappear {
            trackingTask?.cancel()
            bubbleTask?.cancel()
        }
        .onTapGesture {
            triggerEasterEggIfNeeded()
        }
    }

    private func mouthBend(base: CGFloat) -> CGFloat {
        switch expression {
        case .normal:
            return base + abs(lookOffset.width) * 0.25
        case .wink:
            return base + 0.4
        case .surprised:
            return base * 0.35
        case .derp:
            return base + 1.2
        }
    }

    private func triggerEasterEggIfNeeded() {
        tapCount += 1
        guard tapCount % 5 == 0 else { return }

        expression = FaceExpression.allCases.randomElement() ?? .normal
        bubbleTask?.cancel()
        bubbleText = ["잡았다", "일하는 중", "헿", "👀"].randomElement() ?? "👀"

        bubbleTask = Task {
            try? await Task.sleep(for: .seconds(2.2))
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    bubbleText = nil
                    expression = .normal
                }
            }
        }
    }
    
    func startBlinking() {
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            withAnimation(.spring(duration: 0.2)) {
                isBlinking = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(.spring(duration: 0.2)) {
                    isBlinking = false
                }
            }
        }
    }

    func startTrackingCursor() {
        trackingTask?.cancel()
        guard Defaults[.faceFollowsCursor] else {
            lookOffset = .zero
            return
        }

        trackingTask = Task {
            while !Task.isCancelled {
                let mouse = NSEvent.mouseLocation
                let screen = NSScreen.screenWithMouse ?? NSScreen.main
                let frame = screen?.frame ?? .zero
                let notchAnchor = CGPoint(x: frame.midX, y: frame.maxY - 18)
                let horizontalRange = max(min(frame.width * 0.22, 260), 120)
                let verticalRange = max(min(frame.height * 0.09, 90), 44)

                // Anchor eye tracking around the notch instead of the whole screen.
                let nx = ((mouse.x - notchAnchor.x) / horizontalRange).clamped(to: -1...1)
                let ny = ((mouse.y - notchAnchor.y) / verticalRange).clamped(to: -1...1)

                await MainActor.run {
                    withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.76)) {
                        // Keep it playful but still constrained in a tiny notch area.
                        lookOffset = CGSize(width: nx * 2.6, height: -ny * 2.1)
                    }
                }

                try? await Task.sleep(for: .milliseconds(32))
            }
        }
    }
}

struct Eye: View {
    @Binding var isBlinking: Bool
    var lookOffset: CGSize
    var expression: MinimalFaceFeatures.FaceExpression
    var isLeft: Bool
    
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color.white)
            .frame(width: 7, height: eyeHeight)
            .overlay {
                Circle()
                    .fill(Color.black)
                    .overlay(
                        Circle()
                            .fill(Color.white.opacity(0.9))
                            .frame(width: isBlinking ? 0 : 1.1, height: isBlinking ? 0 : 1.1)
                            .offset(x: -0.5, y: -0.5)
                    )
                    .frame(width: isBlinking ? 0 : 3.3, height: isBlinking ? 0 : 3.3)
                    .offset(x: lookOffset.width * 0.85 + pupilHorizontalBias, y: lookOffset.height * 0.85 + pupilVerticalBias)
                    .opacity((isBlinking || expression == .surprised) ? 0 : 1)
            }
            .frame(maxWidth: 15, maxHeight: 15)
            .animation(.easeInOut(duration: 0.1), value: isBlinking)
    }

    private var eyeHeight: CGFloat {
        if isBlinking { return 1 }
        if expression == .wink && isLeft { return 1 }
        if expression == .surprised { return 8 }
        return 7
    }

    private var pupilHorizontalBias: CGFloat {
        expression == .derp && !isLeft ? 0.6 : 0
    }

    private var pupilVerticalBias: CGFloat {
        expression == .derp && !isLeft ? 0.4 : 0
    }
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

struct MinimalFaceFeatures_Previews: PreviewProvider {
    static var previews: some View {
        ZStack {
            Color.black
            MinimalFaceFeatures()
        }
        .previewLayout(.fixed(width: 60, height: 60)) // Adjusted preview size for better visibility
    }
}
