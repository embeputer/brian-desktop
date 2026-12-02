#if os(macOS)
import SwiftUI

// MARK: - Motion Tokens

/// Brian's shared motion curves: soft, buttery springs with no overshoot wobble.
enum BrianMotion {
    /// Page / tab switches.
    static let page = Animation.spring(response: 0.46, dampingFraction: 0.9)
    /// Small selection moves (segmented control, nav pill highlight).
    static let select = Animation.spring(response: 0.34, dampingFraction: 0.82)
    /// Message entrance.
    static let message = Animation.spring(response: 0.52, dampingFraction: 0.86)
    /// Hover fades.
    static let hover = Animation.easeOut(duration: 0.16)
}

// MARK: - Mood Palette

/// Brian's emotional color palette: sunrise, daylight, sunset and mythic hues that
/// tint the ambient glow, composer aura and accents depending on what Brian is doing
/// and the time of day.
struct BrianMood: Equatable {
    let colors: [Color]

    static let sunrise = BrianMood(colors: [
        Color(red: 1.00, green: 0.66, blue: 0.46),  // peach
        Color(red: 0.98, green: 0.47, blue: 0.60),  // dawn rose
        Color(red: 1.00, green: 0.82, blue: 0.42)   // first light gold
    ])

    static let daylight = BrianMood(colors: [
        Color(red: 1.00, green: 0.76, blue: 0.40),  // honey
        Color(red: 0.46, green: 0.72, blue: 1.00),  // clear sky
        Color(red: 0.98, green: 0.58, blue: 0.52)   // coral
    ])

    static let sunset = BrianMood(colors: [
        Color(red: 1.00, green: 0.47, blue: 0.33),  // ember coral
        Color(red: 0.89, green: 0.31, blue: 0.62),  // magenta
        Color(red: 0.54, green: 0.34, blue: 0.95)   // dusk violet
    ])

    static let mythic = BrianMood(colors: [
        Color(red: 0.58, green: 0.32, blue: 1.00),  // mythic purple
        Color(red: 0.86, green: 0.40, blue: 0.96),  // orchid
        Color(red: 0.34, green: 0.44, blue: 1.00)   // arcane indigo
    ])

    static let dreaming = BrianMood(colors: [
        Color(red: 0.36, green: 0.34, blue: 0.95),  // night indigo
        Color(red: 0.30, green: 0.80, blue: 0.86),  // aurora teal
        Color(red: 0.66, green: 0.38, blue: 0.98)   // violet
    ])

    static let listening = BrianMood(colors: [
        Color(red: 0.98, green: 0.44, blue: 0.56),  // rose
        Color(red: 1.00, green: 0.62, blue: 0.44),  // apricot
        Color(red: 0.90, green: 0.40, blue: 0.86)   // pink orchid
    ])

    /// Ambient mood for a resting Brian, following the sky outside.
    static func timeOfDay(_ date: Date = Date()) -> BrianMood {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<10: return .sunrise
        case 10..<16: return .daylight
        case 16..<20: return .sunset
        default: return .mythic
        }
    }

    static func current(for state: BrianBlobState, date: Date = Date()) -> BrianMood {
        switch state {
        case .idle: return timeOfDay(date)
        case .thinking: return .mythic
        case .dreaming: return .dreaming
        case .listening: return .listening
        }
    }

    var primary: Color { colors[0] }

    var linear: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    func angular(rotation: Angle = .zero) -> AngularGradient {
        AngularGradient(
            colors: colors + [colors[0]],
            center: .center,
            angle: rotation
        )
    }
}

// MARK: - Ambient Glow

/// Slowly drifting, softly blurred pools of mood-colored light that sit behind the
/// workspace canvas. They brighten and quicken while Brian is thinking.
struct BrianAmbientGlow: View {
    var state: BrianBlobState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mood = BrianMood.current(for: state)
        let active = state != .idle
        let base: Double = colorScheme == .dark ? 0.20 : 0.13
        let intensity = active ? base * 1.55 : base

        Group {
            if reduceMotion {
                glowField(mood: mood, intensity: intensity, time: 0, speed: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { context in
                    glowField(
                        mood: mood,
                        intensity: intensity,
                        time: context.date.timeIntervalSinceReferenceDate,
                        speed: active ? 0.32 : 0.12
                    )
                }
            }
        }
        .animation(.easeInOut(duration: 1.2), value: mood)
        .animation(.easeInOut(duration: 1.2), value: intensity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glowField(mood: BrianMood, intensity: Double, time: TimeInterval, speed: Double) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let t = time * speed
            let r = max(w, h)
            ZStack {
                pool(mood.colors[0], radius: r * 0.42, intensity: intensity)
                    .position(x: w * (0.18 + 0.07 * sin(t * 0.9)), y: h * (0.12 + 0.05 * cos(t * 0.7)))
                pool(mood.colors[1], radius: r * 0.38, intensity: intensity * 0.9)
                    .position(x: w * (0.84 + 0.06 * cos(t * 0.8 + 1.3)), y: h * (0.18 + 0.07 * sin(t * 0.6 + 0.4)))
                pool(mood.colors[2], radius: r * 0.34, intensity: intensity * 0.75)
                    .position(x: w * (0.52 + 0.12 * sin(t * 0.5 + 2.1)), y: h * (0.46 + 0.08 * cos(t * 0.75 + 0.9)))
            }
            .frame(width: w, height: h)
        }
    }

    private func pool(_ color: Color, radius: CGFloat, intensity: Double) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [color.opacity(intensity), color.opacity(intensity * 0.35), color.opacity(0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: radius
                )
            )
            .frame(width: radius * 2, height: radius * 2)
    }
}

// MARK: - Aura (glowing gradient rim)

/// Soft glowing mood-colored rim around a rounded shape. Slowly spins while Brian
/// is working so the composer feels alive.
struct BrianAura: ViewModifier {
    var cornerRadius: CGFloat
    var mood: BrianMood
    var strength: Double
    var spinning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.background {
            if strength > 0.001 {
                Group {
                    if spinning && !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                            rim(rotation: .degrees(context.date.timeIntervalSinceReferenceDate * 70))
                        }
                    } else {
                        rim(rotation: .degrees(30))
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: strength)
        .animation(.easeInOut(duration: 0.8), value: mood)
    }

    private func rim(rotation: Angle) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return ZStack {
            shape
                .stroke(mood.angular(rotation: rotation), lineWidth: 6)
                .blur(radius: 12)
                .opacity(strength)
            shape
                .stroke(mood.angular(rotation: rotation), lineWidth: 1.2)
                .opacity(strength * 0.75)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func brianAura(cornerRadius: CGFloat, mood: BrianMood, strength: Double, spinning: Bool = false) -> some View {
        modifier(BrianAura(cornerRadius: cornerRadius, mood: mood, strength: strength, spinning: spinning))
    }
}

// MARK: - Halo (soft glow behind the blob)

struct BrianHalo: View {
    var mood: BrianMood
    var size: CGFloat
    var pulsing: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [mood.colors[0].opacity(0.55), mood.colors[1].opacity(0.22), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: size
                )
            )
            .frame(width: size * 2, height: size * 2)
            .scaleEffect(breathe ? 1.08 : 0.94)
            .opacity(breathe ? 1 : 0.75)
            .animation(.easeInOut(duration: 0.8), value: mood)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: pulsing ? 1.4 : 3.2).repeatForever(autoreverses: true)) {
                    breathe = true
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Page Transition

private struct BrianPageTransitionModifier: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .scaleEffect(0.985 + 0.015 * progress, anchor: .center)
            .offset(y: 10 * (1 - progress))
            .blur(radius: 6 * (1 - progress))
    }
}

extension AnyTransition {
    /// Soft fade-up-and-focus page entrance with a quick fade out, so stacked pages
    /// never visibly overlap.
    static var brianPage: AnyTransition {
        .asymmetric(
            insertion: .modifier(
                active: BrianPageTransitionModifier(progress: 0),
                identity: BrianPageTransitionModifier(progress: 1)
            ),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
}

// MARK: - Message Entrance

/// Remembers which messages have already played their entrance, so rows recycled by
/// the lazy stack don't re-animate while scrolling.
@MainActor
enum MessageEntranceLedger {
    static var seen: Set<UUID> = []
}

private struct MessageEntranceModifier: ViewModifier {
    let id: UUID
    let fromUser: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Bool

    init(id: UUID, fromUser: Bool) {
        self.id = id
        self.fromUser = fromUser
        _shown = State(initialValue: MessageEntranceLedger.seen.contains(id))
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : (fromUser ? 0.92 : 0.98), anchor: fromUser ? .bottomTrailing : .topLeading)
            .offset(y: shown ? 0 : (fromUser ? 18 : 10))
            .blur(radius: shown ? 0 : 5)
            .onAppear {
                guard !shown else { return }
                MessageEntranceLedger.seen.insert(id)
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(fromUser ? BrianMotion.select : BrianMotion.message) {
                        shown = true
                    }
                }
            }
    }
}

extension View {
    func brianMessageEntrance(id: UUID, fromUser: Bool) -> some View {
        modifier(MessageEntranceModifier(id: id, fromUser: fromUser))
    }
}

// MARK: - Thinking Indicator

/// Shown while Brian is working on a reply but no words have arrived yet: the blob
/// plus a softly shimmering mythic-gradient label.
struct BrianThinkingRow: View {
    var name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                BrianHalo(mood: .mythic, size: 16, pulsing: true)
                BrianMark(size: 18, state: .thinking)
            }
            .frame(width: 22, height: 22)

            Group {
                if reduceMotion {
                    label(phase: 0.5)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                        let t = context.date.timeIntervalSinceReferenceDate
                        label(phase: (t * 0.6).truncatingRemainder(dividingBy: 1))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) is thinking")
    }

    private func label(phase: Double) -> some View {
        let colors = BrianMood.mythic.colors
        return Text("\(name) is thinking…")
            .font(BrianFont.ui(13.5, weight: .medium))
            .foregroundStyle(
                LinearGradient(
                    stops: [
                        .init(color: colors[2], location: 0),
                        .init(color: colors[0], location: max(0, phase - 0.25)),
                        .init(color: colors[1], location: phase),
                        .init(color: colors[0], location: min(1, phase + 0.25)),
                        .init(color: colors[2], location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
    }
}

// MARK: - Pressable Button Style

/// Plain button that gives a soft springy squish on press.
struct BrianPressStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.9

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
#endif
