import SwiftUI

@main struct IconTool {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        for size in [16,32,128,256,512] {
            for scale in 1...2 {
                let n = CGFloat(size * scale)
                let render = ImageRenderer(content:Art(icon:true).frame(width:n,height:n))
                render.scale = 1
                let image = NSBitmapImageRep(cgImage:render.cgImage!)
                let png = image.representation(using:.png,properties:[:])!
                try png.write(to:URL(fileURLWithPath:".build/DesmondCleanup.iconset/icon_\(size)x\(size)\(scale==2 ? "@2x" : "").png"))
            }
        }
    }
}
