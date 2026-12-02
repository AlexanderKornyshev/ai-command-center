import SwiftUI

struct RunningTaskBorder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var color: Color {
        colorScheme == .dark ? Color(red:0.75,green:0.64,blue:1) : Color(red:0.49,green:0.28,blue:0.79)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval:1.0/30,paused:reduceMotion)) { frame in
            Canvas { context,size in
                let rect = CGRect(origin:.zero,size:size).insetBy(dx:3,dy:3)
                guard min(rect.width,rect.height) > 0 else { return }
                let radius = min(7,min(rect.width,rect.height)/2)
                let travel = reduceMotion ? 0 : CGFloat(frame.date.timeIntervalSinceReferenceDate * 24)
                let track = Path(roundedRect:rect,cornerRadius:radius)
                context.stroke(track,with:.color(color.opacity(0.32)),lineWidth:0.8)
                context.stroke(Self.stripes(in:rect,radius:radius,travel:travel),with:.color(color),
                               style:StrokeStyle(lineWidth:1.55,lineCap:.round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func stripes(in rect: CGRect, radius: CGFloat, travel: CGFloat) -> Path {
        let horizontal = rect.width - 2*radius
        let vertical = rect.height - 2*radius
        let cornerLength = radius * .pi / 2
        let perimeter = 2*(horizontal + vertical) + 4*cornerLength
        let stripeCount = max(1,Int((perimeter/9).rounded()))
        let spacing = perimeter / CGFloat(stripeCount)
        let left = rect.minX, top = rect.minY, right = rect.maxX, bottom = rect.maxY
        let sides: [(start:CGPoint,tangent:CGVector,length:CGFloat,center:CGPoint)] = [
            (.init(x:left+radius,y:top),.init(dx:1,dy:0),horizontal,.init(x:right-radius,y:top+radius)),
            (.init(x:right,y:top+radius),.init(dx:0,dy:1),vertical,.init(x:right-radius,y:bottom-radius)),
            (.init(x:right-radius,y:bottom),.init(dx:-1,dy:0),horizontal,.init(x:left+radius,y:bottom-radius)),
            (.init(x:left,y:bottom-radius),.init(dx:0,dy:-1),vertical,.init(x:left+radius,y:top+radius))
        ]
        let phase = travel.truncatingRemainder(dividingBy:spacing)
        var sideIndex = 0
        var sideStart: CGFloat = 0
        var path = Path()

        func addStripe(at point: CGPoint, tangent: CGVector) {
            let dx = 2*tangent.dx - 1.65*tangent.dy
            let dy = 2*tangent.dy + 1.65*tangent.dx
            path.move(to:CGPoint(x:point.x-dx,y:point.y-dy))
            path.addLine(to:CGPoint(x:point.x+dx,y:point.y+dy))
        }

        for stripe in 0..<stripeCount {
            let position = phase + CGFloat(stripe)*spacing
            while sideIndex < sides.count-1 && position >= sideStart + sides[sideIndex].length + cornerLength {
                sideStart += sides[sideIndex].length + cornerLength
                sideIndex += 1
            }
            let side = sides[sideIndex]
            let distance = position - sideStart
            if distance < side.length {
                let point = CGPoint(x:side.start.x + distance*side.tangent.dx,
                                    y:side.start.y + distance*side.tangent.dy)
                addStripe(at:point,tangent:side.tangent)
            } else {
                let angle = CGFloat(sideIndex-1) * .pi / 2 + (distance-side.length)/radius
                addStripe(at:CGPoint(x:side.center.x + radius*cos(angle),y:side.center.y + radius*sin(angle)),
                          tangent:CGVector(dx:-sin(angle),dy:cos(angle)))
            }
        }
        return path
    }
}
