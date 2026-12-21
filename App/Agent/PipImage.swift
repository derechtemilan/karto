import SwiftUI

/// Pip ist aus einzelnen, unabhängig beweglichen Formen aufgebaut.
struct PipImage: View {
    let size: CGFloat
    var thinking = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scene
    @State private var hovered = false

    var body: some View {
        let still = reduce || scene != .active || (size < 30 && !thinking && !hovered)
        TimelineView(.animation(minimumInterval: 1 / 24, paused: still)) { tick in
            let time = still ? 0 : tick.date.timeIntervalSinceReferenceDate
            Canvas { context, bounds in
                context.scaleBy(x: bounds.width / 100, y: bounds.height / 100)
                Self.draw(&context, time: time, thinking: thinking, curious: hovered && !reduce)
            }
        }
        .frame(width: size, height: size)
        .onHover { hovered = $0 }
        .accessibilityHidden(true)
    }

    private static func draw(_ ctx: inout GraphicsContext, time t: Double, thinking: Bool, curious: Bool) {
        let sky = Color(red: 0.62, green: 0.83, blue: 1)
        let blue = Color(red: 0.24, green: 0.51, blue: 0.94)
        let navy = Color(red: 0.07, green: 0.11, blue: 0.23)
        let snow = Color(red: 0.92, green: 0.96, blue: 1)
        let glow = GraphicsContext.Shading.radialGradient(Gradient(colors: [.white, sky, blue]),
            center: CGPoint(x: 37, y: 22), startRadius: 0, endRadius: 69)
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path {
            Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }
        let bob = sin(t * (thinking ? 3.9 : 2.15))
        ctx.translateBy(x: 0, y: bob * 2 - (curious ? 3 : 0))
        for sign in [-1.0, 1.0] {
            var wing = ctx
            wing.translateBy(x: 50 + 33 * sign, y: 54)
            wing.rotate(by: .degrees(-sign * (curious ? 74 + 18 * sin(t * 12) : 14 + (thinking ? 12 : 4) * bob)))
            wing.fill(oval(0, 9, 17, 34), with: .linearGradient(Gradient(colors: [sky, blue]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 22)))
        }
        ctx.fill(oval(50, 56, 76, 73), with: glow)
        ctx.fill(oval(50, 67, 45, 37), with: .linearGradient(Gradient(colors: [.white, snow, sky]),
            startPoint: CGPoint(x: 50, y: 63), endPoint: CGPoint(x: 50, y: 93)))
        ctx.translateBy(x: 50, y: 43)
        ctx.rotate(by: .degrees(curious ? -12 : (thinking ? 7 : 3) * sin(t * 1.65)))
        ctx.translateBy(x: -50, y: -43)
        var head = Path()
        head.move(to: CGPoint(x: 10, y: 45))
        head.addCurve(to: CGPoint(x: 14, y: 10), control1: CGPoint(x: 11, y: 25), control2: CGPoint(x: 8, y: 11))
        head.addQuadCurve(to: CGPoint(x: 31, y: 17), control: CGPoint(x: 19, y: 9))
        head.addQuadCurve(to: CGPoint(x: 69, y: 17), control: CGPoint(x: 50, y: 10))
        head.addQuadCurve(to: CGPoint(x: 86, y: 10), control: CGPoint(x: 81, y: 9))
        head.addCurve(to: CGPoint(x: 90, y: 45), control1: CGPoint(x: 92, y: 11), control2: CGPoint(x: 89, y: 25))
        head.addCurve(to: CGPoint(x: 10, y: 45), control1: CGPoint(x: 92, y: 87), control2: CGPoint(x: 8, y: 87))
        ctx.fill(head, with: glow)
        ctx.fill(oval(50, 57, 50, 36), with: .linearGradient(Gradient(colors: [.white, snow]), startPoint: CGPoint(x: 50, y: 58), endPoint: CGPoint(x: 50, y: 75)))
        let blink = abs(t.truncatingRemainder(dividingBy: 4.7) - 3.6)
        let eye = min(1, max(0.11, blink * 10))
        let gaze = thinking ? 3 * sin(t * 2) : 1.5 * sin(t * 0.95)
        for sign in [-1.0, 1.0] {
            let x = 50 + sign * 14
            ctx.fill(oval(x, 48, 39, 39), with: .color(snow))
            ctx.fill(oval(x, 48, 37, 37), with: .color(.white))
            let y = thinking ? 43.0 : 47.0
            ctx.fill(oval(x + gaze, y, 13, 18 * eye), with: .color(navy))
            ctx.fill(oval(x + gaze - 2, y - 4 * eye, 4 * eye, 4 * eye), with: .color(.white))
            ctx.fill(oval(x + 7 * sign, 58, 9, 4), with: .color(.pink.opacity(0.19)))
        }
        var beak = Path()
        beak.move(to: CGPoint(x: 45, y: 54))
        beak.addQuadCurve(to: CGPoint(x: 55, y: 54), control: CGPoint(x: 50, y: 48))
        beak.addQuadCurve(to: CGPoint(x: 45, y: 54), control: CGPoint(x: 50, y: 67))
        ctx.fill(beak, with: .color(.orange))
    }
}
