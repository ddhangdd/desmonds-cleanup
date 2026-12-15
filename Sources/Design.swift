import SwiftUI

extension Color {
    init(rgb hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255)/255, green: Double(hex >> 8 & 255)/255, blue: Double(hex & 255)/255)
    }
    static let ink = Color(rgb:0x182B39)
    static let muted = Color(rgb:0x5D6F7E)
    static let teal = Color(rgb:0x006D69)
    static let wash = Color(rgb:0xE5F5F2)
    static let paper = Color(rgb:0xF6F8FA)
    static let rule = Color(rgb:0xDDE4EB)
    static let navy = Color(rgb:0x112737)
    static let mint = Color(rgb:0x6DE3D3)
}

extension Bucket {
    var color: Color {
        switch self {
        case .review: Color(rgb:0x965610)
        case .protected: Color(rgb:0x486490)
        case .ignored: .muted
        default: .teal
        }
    }
    var sideColor: Color {
        switch self {
        case .high: .mint
        case .review: Color(rgb:0xFFBF70)
        case .protected: Color(rgb:0xA4C1FF)
        default: .white.opacity(0.78)
        }
    }
}

struct ActionStyle: ButtonStyle {
    var primary = false
    var danger = false
    var compact = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: compact ? 12 : 14,weight:.semibold))
            .foregroundStyle(primary || danger ? Color.white : Color.ink)
            .padding(.horizontal,compact ? 12 : 18)
            .frame(height:compact ? 32 : 42)
            .background(danger ? Color(rgb:0xB33731) : primary ? Color.teal : Color.white, in: RoundedRectangle(cornerRadius:compact ? 8 : 11))
            .overlay(RoundedRectangle(cornerRadius:compact ? 8 : 11).stroke(primary || danger ? Color.clear : .rule,lineWidth:1))
            .shadow(color:Color.black.opacity(0.05),radius:2,y:1)
            .opacity(!enabled ? 0.42 : c.isPressed ? 0.72 : 1)
            .contentShape(Rectangle())
    }
}

struct Tag: View {
    var bucket: Bucket
    var body: some View {
        Label(bucket.rawValue,systemImage:bucket.icon)
            .font(.system(size:11,weight:.semibold)).foregroundStyle(bucket.color)
            .padding(.horizontal,9).padding(.vertical,5)
            .background(bucket.color.opacity(0.09),in:Capsule())
    }
}

struct Tile: View {
    let item: Finding
    var large = false
    var body: some View {
        Image(systemName:item.icon)
            .font(.system(size:large ? 27 : 16,weight:.medium))
            .foregroundStyle(Color.teal).frame(width:large ? 56 : 36,height:large ? 56 : 36)
            .background(Color.wash,in:RoundedRectangle(cornerRadius:large ? 14 : 10))
            .accessibilityHidden(true)
    }
}

struct Art: View {
    var icon = false
    private static let bundledIcon: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        let local = URL(fileURLWithPath: "Resources/AppIcon.png")
        return NSImage(contentsOf: local)
    }()

    var body: some View {
        if icon, let img = Self.bundledIcon {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let inner = side * 0.88
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: inner, height: inner)
                    .shadow(color: .black.opacity(0.24), radius: max(2, side * 0.05), y: max(1, side * 0.03))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .accessibilityHidden(true)
        } else {
            vectorBody
        }
    }

    private var vectorBody: some View {
        Canvas { c, sz in
            let scale = min(sz.width / (icon ? 228 : 460),sz.height / (icon ? 228 : 232))
            c.translateBy(x:sz.width/2,y:sz.height/2)
            c.scaleBy(x:scale,y:scale)
            func rounded(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> Path {
                Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerSize:CGSize(width:r,height:r),style:.continuous)
            }
            func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat) -> Path {
                Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
            }
            func grad(_ a:Int,_ b:Int,_ p:CGPoint,_ q:CGPoint)->GraphicsContext.Shading {
                .linearGradient(Gradient(colors:[Color(rgb:a),Color(rgb:b)]), startPoint:p,endPoint:q)
            }
            func sparkle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat)->Path {
                Path { p in
                    p.move(to:CGPoint(x:x,y:y-r))
                    for (dx,dy) in [(1,0),(0,1),(-1,0),(0,-1)] {
                        let pt = CGPoint(x:x+CGFloat(dx)*r,y:y+CGFloat(dy)*r)
                        let center = CGPoint(x:x,y:y)
                        p.addQuadCurve(to:pt,control:center)
                    }
                }
            }
            if icon {
                let back = rounded(-95,-95,190,190,46)
                c.fill(back,with:grad(0x215670,0x0A1F30,CGPoint(x:-70,y:-90),CGPoint(x:60,y:85)))
                c.stroke(back,with:.color(.white.opacity(0.23)),lineWidth:1.3)
                c.scaleBy(x:0.84,y:0.84)
                c.translateBy(x:-3,y:1)
            } else {
                for (r,opacity) in [(99.0,0.5),(128,0.38),(161,0.24)] {
                    c.stroke(Path(ellipseIn:CGRect(x:-r*1.19,y:-r*0.68,width:r*2.38,height:r*1.36)),with:.color(Color(rgb:0x9BCCCA).opacity(opacity)),style:StrokeStyle(lineWidth:1,dash:r==128 ? [3,5] : []))
                }
                for (x,y,r) in [(-186.0,-28.0,3.0),(153,-65,4),(-128,48,3),(114,73,3),(186,25,2.5)] {
                    c.fill(circle(x,y,r),with:.color(Color(rgb:0x75C8BF)))
                }
                c.fill(sparkle(-143,-45,10),with:.color(Color(rgb:0x46B7AC)))
                c.fill(sparkle(144,14,9),with:.color(Color(rgb:0xF6AC56)))
                c.fill(sparkle(-97,66,6),with:.color(Color(rgb:0xF6AC56)))
            }
            var folder = c
            folder.rotate(by:.degrees(-7))
            var shade = folder
            shade.addFilter(.shadow(color: Color(rgb:0x125769).opacity(0.25),radius:11,y:12))
            shade.fill(rounded(-83,-42,156,103,15),with: .color(Color(rgb:0x007A82)))
            folder.fill(rounded(-83,-59,71,48,12),with:grad(0x6EE3D4,0x0B9E99,CGPoint(x:-65,y:-60),CGPoint(x:-65,y:-28)))
            folder.fill(rounded(-83,-44,156,106,15),with:grad(0x35B9AE,0x00656D,CGPoint(x:-69,y:-51),CGPoint(x:48,y:40)))
            var sheet = c
            sheet.rotate(by:.degrees(12))
            sheet.fill(rounded(-52,-74,103,92,8),with:.color(Color(rgb:0xC1E7E6)))
            sheet.rotate(by:.degrees(-9))
            let page = rounded(-61,-69,111,91,9)
            sheet.fill(page,with:grad(0xFFFFFF,0xD7EFEE,CGPoint(x:-9,y:-65),CGPoint(x:8,y:0)))
            sheet.stroke(page,with:.color(Color(rgb:0xA5DAD8)),lineWidth:1)
            for (i,w) in [49.0,79,60].enumerated() {
                sheet.fill(rounded(-46,-54+CGFloat(i)*11,w,4,2),with:.color(Color(rgb:0x9DD4D1)))
            }
            let front = rounded(-84,-23,161,85,14)
            folder.fill(front,with:grad(0x7AECD9,0x09A99F,CGPoint(x:-56,y:-31),CGPoint(x:-10,y:62)))
            folder.stroke(front,with:.color(.white.opacity(0.46)),lineWidth:1.6)
            folder.fill(sparkle(-51,9,10),with:.color(.white.opacity(0.85)))
            var glass = c
            glass.translateBy(x:37,y:18)
            var behind = glass
            behind.addFilter(.shadow(color:.black.opacity(0.18),radius:5,y:6))
            behind.fill(circle(0,0,38),with:.color(Color(rgb:0x174054)))
            var handle = glass
            handle.rotate(by:.degrees(48))
            handle.fill(rounded(30,-6,26,12,3),with:.color(Color(rgb:0x70B6C5)))
            handle.fill(rounded(46,-9,39,18,9),with:grad(0x285B6C,0x0B2335,CGPoint(x:52,y:-8),CGPoint(x:52,y:8)))
            let border = circle(0,0,40)
            glass.fill(border,with:grad(0x315F73,0x102A3A,CGPoint(x:-26,y:-33),CGPoint(x:15,y:28)))
            glass.stroke(border,with:.color(.white.opacity(0.5)),lineWidth:1.5)
            glass.fill(circle(0,0,32),with:grad(0xF4FFFF,0x8DE6DC,CGPoint(x:-19,y:-20),CGPoint(x:18,y:28)))
            glass.stroke(circle(0,0,32),with:.color(.white),lineWidth:2)
            glass.fill(sparkle(1,0,19),with:.color(Color(rgb:0x068883)))
            var arc = Path()
            arc.addArc(center:.zero,radius:26,startAngle:.degrees(198),endAngle:.degrees(257),clockwise:false)
            glass.stroke(arc,with:.color(.white),style:StrokeStyle(lineWidth:3,lineCap:.round))
            c.fill(sparkle(79,-64,14),with:.color(icon ? Color.mint : Color(rgb:0x159C91)))
            c.fill(sparkle(97,-78,6),with:.color(Color(rgb:0xF9B85F)))
        }.accessibilityHidden(true)
    }
}
