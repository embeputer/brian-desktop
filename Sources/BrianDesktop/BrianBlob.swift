#if os(macOS)
import AppKit
import SwiftUI

enum BrianBlobShape: String, CaseIterable, Identifiable, Codable {
    case pebble = "Pebble"
    case cloud = "Cloud"
    case clover = "Clover"
    case droplet = "Droplet"
    case spark = "Spark"
    case circle = "Orb"

    var id: String { rawValue }

    func radius(at theta: Double) -> Double {
        switch self {
        case .circle:
            return 0.96
        case .pebble:
            return 0.94 + 0.055 * cos(2 * theta - 0.5) + 0.035 * sin(3 * theta + 0.4)
        case .cloud:
            return 0.87 + 0.125 * cos(5 * theta - 0.35)
        case .clover:
            return 0.86 + 0.135 * cos(4 * theta + .pi / 4)
        case .droplet:
            return 0.90 + 0.11 * sin(theta) - 0.045 * cos(2 * theta)
        case .spark:
            return 0.82 + 0.175 * cos(4 * theta)
        }
    }
}

enum BrianBlobColor: String, CaseIterable, Identifiable, Codable {
    case ink = "Ink"
    case cobalt = "Cobalt"
    case sage = "Sage"
    case terracotta = "Terracotta"
    case amber = "Amber"
    case plum = "Plum"
    case rose = "Rose"
    case slate = "Slate"

    var id: String { rawValue }

    var fill: Color {
        switch self {
        case .ink:
            return BrianTheme.accent
        case .cobalt:
            return Color(red: 0.18, green: 0.42, blue: 0.94)
        case .sage:
            return Color(red: 0.13, green: 0.62, blue: 0.40)
        case .terracotta:
            return Color(red: 0.89, green: 0.38, blue: 0.18)
        case .amber:
            return Color(red: 0.88, green: 0.60, blue: 0.12)
        case .plum:
            return Color(red: 0.48, green: 0.30, blue: 0.88)
        case .rose:
            return Color(red: 0.86, green: 0.24, blue: 0.44)
        case .slate:
            return Color(red: 0.36, green: 0.43, blue: 0.52)
        }
    }

    var eyeColor: Color {
        switch self {
        case .ink:
            return BrianTheme.onAccent
        default:
            return .white
        }
    }
}

enum BrianBlobState: Equatable {
    case idle
    case thinking
    case dreaming
    case listening
}

@MainActor
final class BrianBlobStore: ObservableObject {
    static let shared = BrianBlobStore()

    private let shapeKey = "brian.desktop.blob.shape.v1"
    private let colorKey = "brian.desktop.blob.color.v1"
    private let nameKey = "brian.desktop.agent.name.v1"
    private let defaults: UserDefaults

    @Published var shape: BrianBlobShape {
        didSet { defaults.set(shape.rawValue, forKey: shapeKey) }
    }

    @Published var color: BrianBlobColor {
        didSet { defaults.set(color.rawValue, forKey: colorKey) }
    }

    @Published var name: String {
        didSet { defaults.set(name, forKey: nameKey) }
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Brian" : trimmed
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: shapeKey), let parsed = BrianBlobShape(rawValue: raw) {
            shape = parsed
        } else {
            shape = .pebble
        }
        if let raw = defaults.string(forKey: colorKey), let parsed = BrianBlobColor(rawValue: raw) {
            color = parsed
        } else {
            color = .ink
        }
        name = defaults.string(forKey: nameKey) ?? "Brian"
    }

    func randomize() {
        shape = BrianBlobShape.allCases.randomElement() ?? .pebble
        color = BrianBlobColor.allCases.randomElement() ?? .ink
    }

    func reset() {
        shape = .pebble
        color = .ink
        name = "Brian"
        defaults.removeObject(forKey: shapeKey)
        defaults.removeObject(forKey: colorKey)
        defaults.removeObject(forKey: nameKey)
    }

    static func projectIdentity(for id: UUID) -> (shape: BrianBlobShape, color: BrianBlobColor) {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        let shapes = BrianBlobShape.allCases
        let colors = BrianBlobColor.allCases.filter { $0 != .ink }
        let s = shapes[Int(bytes[0]) % shapes.count]
        let c = colors[Int(bytes[1]) % colors.count]
        return (s, c)
    }
}

/// Smooth closed harmonic blob shape with zero harsh corners.
struct BrianBlobBody: Shape {
    var kind: BrianBlobShape
    var wobblePhase: Double = 0
    var wobbleAmount: Double = 0

    func path(in rect: CGRect) -> Path {
        let count = 64
        let cx = rect.midX
        let cy = rect.midY
        let maxR = min(rect.width, rect.height) * 0.48

        var points: [CGPoint] = []
        points.reserveCapacity(count)
        for i in 0..<count {
            let theta = (Double(i) / Double(count)) * 2.0 * .pi
            let base = kind.radius(at: theta)
            let wobble = wobbleAmount * (0.045 * sin(3 * theta + wobblePhase) + 0.03 * cos(2 * theta - wobblePhase * 1.3))
            let r = maxR * (base + wobble)
            points.append(CGPoint(x: cx + cos(theta) * r, y: cy + sin(theta) * r))
        }

        var path = Path()
        guard count >= 3 else { return path }
        let firstMid = CGPoint(
            x: (points[count - 1].x + points[0].x) * 0.5,
            y: (points[count - 1].y + points[0].y) * 0.5
        )
        path.move(to: firstMid)
        for i in 0..<count {
            let current = points[i]
            let next = points[(i + 1) % count]
            let mid = CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: current)
        }
        path.closeSubpath()
        return path
    }
}

/// Brian's animated native SwiftUI blob companion.
struct BrianBlobView: View {
    var shape: BrianBlobShape
    var color: BrianBlobColor
    var size: CGFloat = 28
    var state: BrianBlobState = .idle
    var animated: Bool = true

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: state == .idle ? 1.0 / 20.0 : 1.0 / 30.0)) { context in
                render(time: context.date.timeIntervalSinceReferenceDate)
            }
        } else {
            render(time: 0)
        }
    }

    private func render(time: TimeInterval) -> some View {
        let wobbleAmount: Double
        let wobblePhase: Double
        let scaleX: CGFloat
        let scaleY: CGFloat
        let rotation: Double
        let eyeOffsetX: CGFloat
        let eyeOffsetY: CGFloat
        let eyeScaleY: CGFloat

        switch state {
        case .idle:
            wobbleAmount = animated ? 0.32 : 0
            wobblePhase = time * 1.1
            let breathe = animated ? sin(time * 1.6) * 0.02 : 0
            scaleX = CGFloat(1.0 + breathe)
            scaleY = CGFloat(1.0 - breathe * 0.7)
            rotation = animated ? sin(time * 0.7) * 2.0 : 0
            eyeOffsetX = size * 0.06
            eyeOffsetY = -size * 0.04
            // Natural quick blink every ~4.8 seconds
            let blinkCycle = time.truncatingRemainder(dividingBy: 4.8)
            eyeScaleY = (animated && blinkCycle > 4.62 && blinkCycle < 4.76) ? 0.14 : 1.0

        case .thinking:
            wobbleAmount = 1.1
            wobblePhase = time * 4.4
            let bounce = sin(time * 5.2)
            scaleX = CGFloat(1.0 + bounce * 0.06)
            scaleY = CGFloat(1.0 - bounce * 0.06)
            rotation = sin(time * 2.8) * 8.0
            eyeOffsetX = CGFloat(cos(time * 3.1)) * size * 0.09
            eyeOffsetY = CGFloat(sin(time * 3.1)) * size * 0.05 - size * 0.02
            eyeScaleY = 0.88

        case .dreaming:
            wobbleAmount = 0.45
            wobblePhase = time * 0.7
            let slow = sin(time * 1.1) * 0.03
            scaleX = CGFloat(1.0 + slow)
            scaleY = CGFloat(1.0 - slow * 0.8)
            rotation = sin(time * 0.5) * 3.0
            eyeOffsetX = size * 0.04
            eyeOffsetY = 0
            eyeScaleY = 1.0

        case .listening:
            wobbleAmount = 0.9
            wobblePhase = time * 5.6
            let pulse = sin(time * 7.0) * 0.055
            scaleX = CGFloat(1.0 + pulse)
            scaleY = CGFloat(1.0 + pulse)
            rotation = 0
            eyeOffsetX = size * 0.04
            eyeOffsetY = -size * 0.05
            eyeScaleY = 1.12
        }

        return ZStack {
            BrianBlobBody(kind: shape, wobblePhase: wobblePhase, wobbleAmount: wobbleAmount)
                .fill(color.fill)
                .overlay(
                    BrianBlobBody(kind: shape, wobblePhase: wobblePhase, wobbleAmount: wobbleAmount)
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.16), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .center
                            )
                        )
                )
                .scaleEffect(x: scaleX, y: scaleY)
                .rotationEffect(.degrees(rotation))

            eyes(offsetX: eyeOffsetX, offsetY: eyeOffsetY, scaleY: eyeScaleY)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func eyes(offsetX: CGFloat, offsetY: CGFloat, scaleY: CGFloat) -> some View {
        let spacing = size * 0.165
        let eyeW = max(1.8, size * 0.105)
        let eyeH = max(3.2, size * 0.215)

        if state == .dreaming {
            HStack(spacing: spacing * 0.85) {
                SleepingEyeArc()
                    .stroke(color.eyeColor, style: StrokeStyle(lineWidth: max(1.4, size * 0.07), lineCap: .round))
                    .frame(width: eyeW * 1.65, height: eyeW * 0.95)
                SleepingEyeArc()
                    .stroke(color.eyeColor, style: StrokeStyle(lineWidth: max(1.4, size * 0.07), lineCap: .round))
                    .frame(width: eyeW * 1.65, height: eyeW * 0.95)
            }
            .rotationEffect(.degrees(-8))
            .offset(x: offsetX, y: offsetY + size * 0.02)
        } else {
            HStack(spacing: spacing) {
                Capsule()
                    .fill(color.eyeColor)
                    .frame(width: eyeW, height: eyeH * scaleY)
                Capsule()
                    .fill(color.eyeColor)
                    .frame(width: eyeW, height: eyeH * scaleY)
            }
            .rotationEffect(.degrees(-14))
            .offset(x: offsetX, y: offsetY)
        }
    }
}

private struct SleepingEyeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return path
    }
}

/// Interactive popover for customizing Brian's blob shape and color.
struct BrianBlobPickerView: View {
    @ObservedObject var store: BrianBlobStore = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                BrianBlobView(shape: store.shape, color: store.color, size: 46, state: .idle, animated: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(store.displayName)'s look")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.ink)
                    Text("\(store.shape.rawValue) · \(store.color.rawValue)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                Spacer()
                BrianSecondaryButton(title: "Shuffle") {
                    store.randomize()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Name")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "Brian", text: $store.name)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Shape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                HStack(spacing: 6) {
                    ForEach(BrianBlobShape.allCases) { option in
                        Button {
                            store.shape = option
                        } label: {
                            BrianBlobView(shape: option, color: store.color, size: 26, state: .idle, animated: false)
                                .frame(width: 36, height: 36)
                                .background(
                                    store.shape == option ? BrianTheme.selectedFill : BrianTheme.surface,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(store.shape == option ? BrianTheme.borderStrong : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(option.rawValue)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Color")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                HStack(spacing: 8) {
                    ForEach(BrianBlobColor.allCases) { option in
                        Button {
                            store.color = option
                        } label: {
                            Circle()
                                .fill(option.fill)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle()
                                        .strokeBorder(BrianTheme.canvas, lineWidth: store.color == option ? 2.5 : 0)
                                        .padding(2)
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(store.color == option ? BrianTheme.ink : BrianTheme.border, lineWidth: store.color == option ? 1.5 : 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(option.rawValue)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 274)
    }
}
#endif
