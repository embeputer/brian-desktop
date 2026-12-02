#if os(macOS)
import SwiftUI

/// Bespoke geometric stroke-matched vector icon set on a 24×24 viewBox.
/// Replaces Apple SF Symbols with a uniform, opinionated lineweight for Brian.
struct BrianIcon: View {
    enum Kind {
        case sidebar
        case quickChat
        case plus
        case home
        case dream
        case pin
        case memory
        case goals
        case routines
        case integrations
        case copy
        case check
        case fork
        case mic
        case arrowUp
        case stop
        case folder
        case chevronDown
        case ellipsis
        case pencil
        case close
        case expand
        case windowFloat
        case arrowLeft
        case arrowRight
        case laptop
        case server
        case refresh
        case info
        case vault
        case creditCard
        case eye
        case eyeOff
        case trash
    }

    let kind: Kind
    var size: CGFloat = 15
    var strokeWidth: CGFloat = 1.65

    var body: some View {
        Canvas { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 24.0
            let ox = (canvasSize.width - 24.0 * s) / 2.0
            let oy = (canvasSize.height - 24.0 * s) / 2.0
            ctx.translateBy(x: ox, y: oy)
            ctx.scaleBy(x: s, y: s)

            let style = StrokeStyle(
                lineWidth: strokeWidth / s,
                lineCap: .round,
                lineJoin: .round
            )

            switch kind {
            case .sidebar:
                let rect = Path(roundedRect: CGRect(x: 3, y: 4, width: 18, height: 16), cornerRadius: 3.2)
                ctx.stroke(rect, with: .foreground, style: style)
                var div = Path()
                div.move(to: CGPoint(x: 9, y: 4))
                div.addLine(to: CGPoint(x: 9, y: 20))
                ctx.stroke(div, with: .foreground, style: style)

            case .quickChat:
                var p = Path()
                p.move(to: CGPoint(x: 5, y: 5))
                p.addLine(to: CGPoint(x: 19, y: 5))
                p.addQuadCurve(to: CGPoint(x: 21, y: 7), control: CGPoint(x: 21, y: 5))
                p.addLine(to: CGPoint(x: 21, y: 15))
                p.addQuadCurve(to: CGPoint(x: 19, y: 17), control: CGPoint(x: 21, y: 17))
                p.addLine(to: CGPoint(x: 10, y: 17))
                p.addLine(to: CGPoint(x: 5, y: 20.5))
                p.addLine(to: CGPoint(x: 5, y: 17))
                p.addQuadCurve(to: CGPoint(x: 3, y: 15), control: CGPoint(x: 3, y: 17))
                p.addLine(to: CGPoint(x: 3, y: 7))
                p.addQuadCurve(to: CGPoint(x: 5, y: 5), control: CGPoint(x: 3, y: 5))
                ctx.stroke(p, with: .foreground, style: style)

            case .plus:
                var p = Path()
                p.move(to: CGPoint(x: 12, y: 5))
                p.addLine(to: CGPoint(x: 12, y: 19))
                p.move(to: CGPoint(x: 5, y: 12))
                p.addLine(to: CGPoint(x: 19, y: 12))
                ctx.stroke(p, with: .foreground, style: style)

            case .home:
                let topLeft = Path(roundedRect: CGRect(x: 3.5, y: 3.5, width: 7.5, height: 9.5), cornerRadius: 2.0)
                let topRight = Path(roundedRect: CGRect(x: 13.0, y: 3.5, width: 7.5, height: 6.5), cornerRadius: 2.0)
                let botLeft = Path(roundedRect: CGRect(x: 3.5, y: 15.0, width: 7.5, height: 5.5), cornerRadius: 2.0)
                let botRight = Path(roundedRect: CGRect(x: 13.0, y: 12.0, width: 7.5, height: 8.5), cornerRadius: 2.0)
                ctx.stroke(topLeft, with: .foreground, style: style)
                ctx.stroke(topRight, with: .foreground, style: style)
                ctx.stroke(botLeft, with: .foreground, style: style)
                ctx.stroke(botRight, with: .foreground, style: style)

            case .dream:
                var moon = Path()
                moon.move(to: CGPoint(x: 19.5, y: 14.2))
                moon.addCurve(
                    to: CGPoint(x: 9.8, y: 4.5),
                    control1: CGPoint(x: 13.8, y: 15.0),
                    control2: CGPoint(x: 9.0, y: 10.2)
                )
                moon.addCurve(
                    to: CGPoint(x: 4.5, y: 12.2),
                    control1: CGPoint(x: 6.4, y: 5.5),
                    control2: CGPoint(x: 4.5, y: 8.6)
                )
                moon.addCurve(
                    to: CGPoint(x: 12.3, y: 19.5),
                    control1: CGPoint(x: 4.5, y: 16.3),
                    control2: CGPoint(x: 8.0, y: 19.5)
                )
                moon.addCurve(
                    to: CGPoint(x: 19.5, y: 14.2),
                    control1: CGPoint(x: 15.6, y: 19.5),
                    control2: CGPoint(x: 18.4, y: 17.3)
                )
                moon.closeSubpath()
                ctx.stroke(moon, with: .foreground, style: style)

            case .pin:
                var p = Path()
                p.move(to: CGPoint(x: 12, y: 15))
                p.addLine(to: CGPoint(x: 12, y: 21))
                ctx.stroke(p, with: .foreground, style: style)
                let head = Path(roundedRect: CGRect(x: 7, y: 4, width: 10, height: 11), cornerRadius: 3.0)
                ctx.stroke(head, with: .foreground, style: style)

            case .memory:
                // Clean stacked vault layers
                var top = Path()
                top.move(to: CGPoint(x: 12, y: 3.5))
                top.addLine(to: CGPoint(x: 20.5, y: 8))
                top.addLine(to: CGPoint(x: 12, y: 12.5))
                top.addLine(to: CGPoint(x: 3.5, y: 8))
                top.closeSubpath()
                ctx.stroke(top, with: .foreground, style: style)

                var mid = Path()
                mid.move(to: CGPoint(x: 3.5, y: 12.5))
                mid.addLine(to: CGPoint(x: 12, y: 17))
                mid.addLine(to: CGPoint(x: 20.5, y: 12.5))
                ctx.stroke(mid, with: .foreground, style: style)

                var bot = Path()
                bot.move(to: CGPoint(x: 3.5, y: 16.5))
                bot.addLine(to: CGPoint(x: 12, y: 21))
                bot.addLine(to: CGPoint(x: 20.5, y: 16.5))
                ctx.stroke(bot, with: .foreground, style: style)

            case .goals:
                // Geometric concentric target
                let outer = Path(ellipseIn: CGRect(x: 4, y: 4, width: 16, height: 16))
                ctx.stroke(outer, with: .foreground, style: style)
                let mid = Path(ellipseIn: CGRect(x: 8.2, y: 8.2, width: 7.6, height: 7.6))
                ctx.stroke(mid, with: .foreground, style: style)
                let center = Path(ellipseIn: CGRect(x: 10.9, y: 10.9, width: 2.2, height: 2.2))
                ctx.fill(center, with: .foreground)

        case .routines:
                // Minimal geometric clock-arc
                let circle = Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 17, height: 17))
                ctx.stroke(circle, with: .foreground, style: style)
                var hands = Path()
                hands.move(to: CGPoint(x: 12, y: 7.5))
                hands.addLine(to: CGPoint(x: 12, y: 12))
                hands.addLine(to: CGPoint(x: 15.5, y: 14))
                ctx.stroke(hands, with: .foreground, style: style)

            case .integrations:
                // Crisp 4-module geometric grid with subtle rotated top-right node
                let r1 = Path(roundedRect: CGRect(x: 3.5, y: 3.5, width: 7, height: 7), cornerRadius: 2)
                let r2 = Path(roundedRect: CGRect(x: 13.5, y: 3.5, width: 7, height: 7), cornerRadius: 3.5)
                let r3 = Path(roundedRect: CGRect(x: 3.5, y: 13.5, width: 7, height: 7), cornerRadius: 2)
                let r4 = Path(roundedRect: CGRect(x: 13.5, y: 13.5, width: 7, height: 7), cornerRadius: 2)
                ctx.stroke(r1, with: .foreground, style: style)
                ctx.stroke(r2, with: .foreground, style: style)
                ctx.stroke(r3, with: .foreground, style: style)
                ctx.stroke(r4, with: .foreground, style: style)

            case .copy:
                let front = Path(roundedRect: CGRect(x: 9, y: 9, width: 11.5, height: 11.5), cornerRadius: 2.2)
                ctx.stroke(front, with: .foreground, style: style)
                var back = Path()
                back.move(to: CGPoint(x: 6, y: 15))
                back.addLine(to: CGPoint(x: 5.5, y: 15))
                back.addQuadCurve(to: CGPoint(x: 3.5, y: 13), control: CGPoint(x: 3.5, y: 15))
                back.addLine(to: CGPoint(x: 3.5, y: 5.5))
                back.addQuadCurve(to: CGPoint(x: 5.5, y: 3.5), control: CGPoint(x: 3.5, y: 3.5))
                back.addLine(to: CGPoint(x: 13, y: 3.5))
                back.addQuadCurve(to: CGPoint(x: 15, y: 5.5), control: CGPoint(x: 15, y: 3.5))
                back.addLine(to: CGPoint(x: 15, y: 6))
                ctx.stroke(back, with: .foreground, style: style)

            case .check:
                var p = Path()
                p.move(to: CGPoint(x: 5, y: 12.5))
                p.addLine(to: CGPoint(x: 10, y: 17.5))
                p.addLine(to: CGPoint(x: 19.5, y: 7))
                ctx.stroke(p, with: .foreground, style: style)

            case .fork:
                // Crisp git-branch / fork glyph
                ctx.stroke(Path(ellipseIn: CGRect(x: 4.5, y: 3.5, width: 4, height: 4)), with: .foreground, style: style)
                ctx.stroke(Path(ellipseIn: CGRect(x: 15.5, y: 3.5, width: 4, height: 4)), with: .foreground, style: style)
                ctx.stroke(Path(ellipseIn: CGRect(x: 4.5, y: 16.5, width: 4, height: 4)), with: .foreground, style: style)
                var lines = Path()
                lines.move(to: CGPoint(x: 6.5, y: 7.5))
                lines.addLine(to: CGPoint(x: 6.5, y: 16.5))
                lines.move(to: CGPoint(x: 17.5, y: 7.5))
                lines.addLine(to: CGPoint(x: 17.5, y: 9.5))
                lines.addQuadCurve(to: CGPoint(x: 13.5, y: 13.5), control: CGPoint(x: 17.5, y: 13.5))
                lines.addLine(to: CGPoint(x: 6.5, y: 13.5))
                ctx.stroke(lines, with: .foreground, style: style)

            case .mic:
                let capsule = Path(roundedRect: CGRect(x: 9, y: 3, width: 6, height: 11), cornerRadius: 3)
                ctx.stroke(capsule, with: .foreground, style: style)
                var arc = Path()
                arc.move(to: CGPoint(x: 5.5, y: 11))
                arc.addArc(center: CGPoint(x: 12, y: 11), radius: 6.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                arc.move(to: CGPoint(x: 12, y: 17.5))
                arc.addLine(to: CGPoint(x: 12, y: 21))
                arc.move(to: CGPoint(x: 8.5, y: 21))
                arc.addLine(to: CGPoint(x: 15.5, y: 21))
                ctx.stroke(arc, with: .foreground, style: style)

            case .arrowUp:
                var p = Path()
                p.move(to: CGPoint(x: 12, y: 19))
                p.addLine(to: CGPoint(x: 12, y: 5.5))
                p.move(to: CGPoint(x: 6.5, y: 11))
                p.addLine(to: CGPoint(x: 12, y: 5.5))
                p.addLine(to: CGPoint(x: 17.5, y: 11))
                ctx.stroke(p, with: .foreground, style: style)

            case .stop:
                let sq = Path(roundedRect: CGRect(x: 6.5, y: 6.5, width: 11, height: 11), cornerRadius: 2.4)
                ctx.fill(sq, with: .foreground)

            case .folder:
                var p = Path()
                p.move(to: CGPoint(x: 3.5, y: 6.5))
                p.addQuadCurve(to: CGPoint(x: 5.5, y: 4.5), control: CGPoint(x: 3.5, y: 4.5))
                p.addLine(to: CGPoint(x: 9.2, y: 4.5))
                p.addLine(to: CGPoint(x: 11.2, y: 7))
                p.addLine(to: CGPoint(x: 18.5, y: 7))
                p.addQuadCurve(to: CGPoint(x: 20.5, y: 9), control: CGPoint(x: 20.5, y: 7))
                p.addLine(to: CGPoint(x: 20.5, y: 17.5))
                p.addQuadCurve(to: CGPoint(x: 18.5, y: 19.5), control: CGPoint(x: 20.5, y: 19.5))
                p.addLine(to: CGPoint(x: 5.5, y: 19.5))
                p.addQuadCurve(to: CGPoint(x: 3.5, y: 17.5), control: CGPoint(x: 3.5, y: 19.5))
                p.closeSubpath()
                ctx.stroke(p, with: .foreground, style: style)

            case .chevronDown:
                var p = Path()
                p.move(to: CGPoint(x: 6.5, y: 9.5))
                p.addLine(to: CGPoint(x: 12, y: 15))
                p.addLine(to: CGPoint(x: 17.5, y: 9.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .ellipsis:
                for x in [6.0, 12.0, 18.0] {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1.35, y: 10.65, width: 2.7, height: 2.7)), with: .foreground)
                }

            case .pencil:
                var p = Path()
                p.move(to: CGPoint(x: 16.5, y: 4))
                p.addLine(to: CGPoint(x: 20, y: 7.5))
                p.addLine(to: CGPoint(x: 8.5, y: 19))
                p.addLine(to: CGPoint(x: 4, y: 20))
                p.addLine(to: CGPoint(x: 5, y: 15.5))
                p.closeSubpath()
                ctx.stroke(p, with: .foreground, style: style)

            case .close:
                var p = Path()
                p.move(to: CGPoint(x: 6.5, y: 6.5))
                p.addLine(to: CGPoint(x: 17.5, y: 17.5))
                p.move(to: CGPoint(x: 17.5, y: 6.5))
                p.addLine(to: CGPoint(x: 6.5, y: 17.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .expand:
                var p = Path()
                p.move(to: CGPoint(x: 14.5, y: 4.5))
                p.addLine(to: CGPoint(x: 19.5, y: 4.5))
                p.addLine(to: CGPoint(x: 19.5, y: 9.5))
                p.move(to: CGPoint(x: 19.5, y: 4.5))
                p.addLine(to: CGPoint(x: 13.5, y: 10.5))
                p.move(to: CGPoint(x: 9.5, y: 19.5))
                p.addLine(to: CGPoint(x: 4.5, y: 19.5))
                p.addLine(to: CGPoint(x: 4.5, y: 14.5))
                p.move(to: CGPoint(x: 4.5, y: 19.5))
                p.addLine(to: CGPoint(x: 10.5, y: 13.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .windowFloat:
                let outer = Path(roundedRect: CGRect(x: 3.5, y: 4.5, width: 17, height: 15), cornerRadius: 3)
                ctx.stroke(outer, with: .foreground, style: style)
                let inner = Path(roundedRect: CGRect(x: 10.5, y: 11, width: 7, height: 5.5), cornerRadius: 1.5)
                ctx.fill(inner, with: .foreground)

            case .arrowLeft:
                var p = Path()
                p.move(to: CGPoint(x: 18, y: 12))
                p.addLine(to: CGPoint(x: 6, y: 12))
                p.move(to: CGPoint(x: 11.5, y: 6.5))
                p.addLine(to: CGPoint(x: 6, y: 12))
                p.addLine(to: CGPoint(x: 11.5, y: 17.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .arrowRight:
                var p = Path()
                p.move(to: CGPoint(x: 6, y: 12))
                p.addLine(to: CGPoint(x: 18, y: 12))
                p.move(to: CGPoint(x: 12.5, y: 6.5))
                p.addLine(to: CGPoint(x: 18, y: 12))
                p.addLine(to: CGPoint(x: 12.5, y: 17.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .laptop:
                let screen = Path(roundedRect: CGRect(x: 4.5, y: 5, width: 15, height: 10.5), cornerRadius: 2)
                ctx.stroke(screen, with: .foreground, style: style)
                var base = Path()
                base.move(to: CGPoint(x: 2.5, y: 18.5))
                base.addLine(to: CGPoint(x: 21.5, y: 18.5))
                ctx.stroke(base, with: .foreground, style: style)

            case .server:
                let top = Path(roundedRect: CGRect(x: 3.5, y: 4.5, width: 17, height: 6), cornerRadius: 2)
                let bot = Path(roundedRect: CGRect(x: 3.5, y: 13.5, width: 17, height: 6), cornerRadius: 2)
                ctx.stroke(top, with: .foreground, style: style)
                ctx.stroke(bot, with: .foreground, style: style)
                ctx.fill(Path(ellipseIn: CGRect(x: 6.2, y: 6.5, width: 2, height: 2)), with: .foreground)
                ctx.fill(Path(ellipseIn: CGRect(x: 6.2, y: 15.5, width: 2, height: 2)), with: .foreground)

            case .refresh:
                var arc = Path()
                arc.addArc(center: CGPoint(x: 12, y: 12), radius: 7.5, startAngle: .degrees(-40), endAngle: .degrees(240), clockwise: false)
                ctx.stroke(arc, with: .foreground, style: style)
                var head = Path()
                head.move(to: CGPoint(x: 16.5, y: 4.5))
                head.addLine(to: CGPoint(x: 18.2, y: 8.2))
                head.addLine(to: CGPoint(x: 14.2, y: 8.8))
                ctx.stroke(head, with: .foreground, style: style)

            case .info:
                ctx.stroke(Path(ellipseIn: CGRect(x: 3.5, y: 3.5, width: 17, height: 17)), with: .foreground, style: style)
                var stem = Path()
                stem.move(to: CGPoint(x: 12, y: 11))
                stem.addLine(to: CGPoint(x: 12, y: 16.5))
                ctx.stroke(stem, with: .foreground, style: style)
                ctx.fill(Path(ellipseIn: CGRect(x: 10.9, y: 7.2, width: 2.2, height: 2.2)), with: .foreground)

            case .vault:
                let body = Path(roundedRect: CGRect(x: 5, y: 10.5, width: 14, height: 10), cornerRadius: 2.8)
                ctx.stroke(body, with: .foreground, style: style)
                var shackle = Path()
                shackle.move(to: CGPoint(x: 8.2, y: 10.5))
                shackle.addLine(to: CGPoint(x: 8.2, y: 7.5))
                shackle.addArc(
                    center: CGPoint(x: 12, y: 7.5),
                    radius: 3.8,
                    startAngle: .degrees(180),
                    endAngle: .degrees(0),
                    clockwise: false
                )
                shackle.addLine(to: CGPoint(x: 15.8, y: 10.5))
                ctx.stroke(shackle, with: .foreground, style: style)
                ctx.fill(Path(ellipseIn: CGRect(x: 10.9, y: 14.2, width: 2.2, height: 2.2)), with: .foreground)

            case .creditCard:
                let card = Path(roundedRect: CGRect(x: 3, y: 5.5, width: 18, height: 13), cornerRadius: 2.5)
                ctx.stroke(card, with: .foreground, style: style)
                var stripe = Path()
                stripe.move(to: CGPoint(x: 3, y: 9.8))
                stripe.addLine(to: CGPoint(x: 21, y: 9.8))
                stripe.move(to: CGPoint(x: 6.5, y: 14.5))
                stripe.addLine(to: CGPoint(x: 11, y: 14.5))
                ctx.stroke(stripe, with: .foreground, style: style)

            case .eye:
                var outer = Path()
                outer.move(to: CGPoint(x: 2.5, y: 12))
                outer.addQuadCurve(to: CGPoint(x: 21.5, y: 12), control: CGPoint(x: 12, y: 4.5))
                outer.addQuadCurve(to: CGPoint(x: 2.5, y: 12), control: CGPoint(x: 12, y: 19.5))
                ctx.stroke(outer, with: .foreground, style: style)
                ctx.stroke(Path(ellipseIn: CGRect(x: 9.2, y: 9.2, width: 5.6, height: 5.6)), with: .foreground, style: style)

            case .eyeOff:
                var outer = Path()
                outer.move(to: CGPoint(x: 2.5, y: 12))
                outer.addQuadCurve(to: CGPoint(x: 21.5, y: 12), control: CGPoint(x: 12, y: 4.5))
                outer.addQuadCurve(to: CGPoint(x: 2.5, y: 12), control: CGPoint(x: 12, y: 19.5))
                ctx.stroke(outer, with: .foreground, style: style)
                var slash = Path()
                slash.move(to: CGPoint(x: 4, y: 4))
                slash.addLine(to: CGPoint(x: 20, y: 20))
                ctx.stroke(slash, with: .foreground, style: style)

            case .trash:
                var top = Path()
                top.move(to: CGPoint(x: 4.5, y: 6.5))
                top.addLine(to: CGPoint(x: 19.5, y: 6.5))
                top.move(to: CGPoint(x: 9, y: 6.5))
                top.addLine(to: CGPoint(x: 9.6, y: 4.2))
                top.addLine(to: CGPoint(x: 14.4, y: 4.2))
                top.addLine(to: CGPoint(x: 15, y: 6.5))
                ctx.stroke(top, with: .foreground, style: style)
                var bin = Path()
                bin.move(to: CGPoint(x: 6.5, y: 6.5))
                bin.addLine(to: CGPoint(x: 7.5, y: 19.2))
                bin.addQuadCurve(to: CGPoint(x: 9.2, y: 20.5), control: CGPoint(x: 7.7, y: 20.5))
                bin.addLine(to: CGPoint(x: 14.8, y: 20.5))
                bin.addQuadCurve(to: CGPoint(x: 16.5, y: 19.2), control: CGPoint(x: 16.3, y: 20.5))
                bin.addLine(to: CGPoint(x: 17.5, y: 6.5))
                ctx.stroke(bin, with: .foreground, style: style)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
#endif
