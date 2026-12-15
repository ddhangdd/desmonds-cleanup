import AppKit
import SwiftUI

@main struct IconTool {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let source = URL(fileURLWithPath: "Resources/AppIcon.png")
        let iconImage = NSImage(contentsOf: source)
        for size in [16, 32, 128, 256, 512] {
            for scale in 1...2 {
                let n = CGFloat(size * scale)
                let content: AnyView
                if let iconImage {
                    // Apple macOS HIG icon grid: 824/1024 squircle centered with soft drop shadow.
                    let inset = n * (100.0 / 1024.0)
                    let inner = n - inset * 2
                    content = AnyView(
                        ZStack {
                            Image(nsImage: iconImage)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: inner, height: inner)
                                .shadow(
                                    color: n >= 32 ? .black.opacity(0.28) : .clear,
                                    radius: n * 0.020,
                                    y: n * 0.014
                                )
                        }
                        .frame(width: n, height: n)
                    )
                } else {
                    content = AnyView(Art(icon: true).frame(width: n, height: n))
                }
                let render = ImageRenderer(content: content)
                render.scale = 1
                let image = NSBitmapImageRep(cgImage: render.cgImage!)
                let png = image.representation(using: .png, properties: [:])!
                try png.write(to: URL(fileURLWithPath: ".build/DesmondCleanup.iconset/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
