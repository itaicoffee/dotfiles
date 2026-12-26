import AppKit
import SwiftUI

/// The app icon, drawn in code so the repo stays all text. The build runs the app
/// once with `--write-icon` to export it.
struct IconArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: "#5AA6FF"), Color(hex: "#1767DE")], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 70, style: .continuous).fill(.white)
                .frame(width: 540, height: 560).shadow(color: .black.opacity(0.22), radius: 26, y: 14)
            VStack(alignment: .leading, spacing: 66) {
                line(on: true, width: 250)
                line(on: true, width: 190)
                line(on: false, width: 230)
            }
        }
        .frame(width: 824, height: 824).frame(width: 1024, height: 1024)
    }
    private func line(on: Bool, width: CGFloat) -> some View {
        HStack(spacing: 44) {
            ZStack {
                if on { Circle().fill(Color(hex: "#1F7CF2")) } else { Circle().strokeBorder(Color(hex: "#B9C0CA"), lineWidth: 13) }
                if on { Image(systemName: "checkmark").font(.system(size: 46, weight: .heavy)).foregroundStyle(.white) }
            }
            .frame(width: 88, height: 88)
            Capsule().fill(Color(hex: on ? "#3A4250" : "#C9CFD7")).frame(width: width, height: 30)
        }
        .frame(width: 400, alignment: .leading)
    }

    @MainActor static func write(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let r = ImageRenderer(content: IconArt())
                r.scale = CGFloat(size * scale) / 1024
                guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: URL(fileURLWithPath: "\(dir)/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
