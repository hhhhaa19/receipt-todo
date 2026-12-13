import SwiftUI
import AppKit

/// App icon drawn in code (rendered by `--write-icon` during packaging).
struct AppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.93, green: 0.80, blue: 0.55),
                                              Color(red: 0.80, green: 0.62, blue: 0.36)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 46) {
                    ForEach(0..<4) { i in
                        HStack(spacing: 26) {
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(white: 0.2), lineWidth: 14)
                                .frame(width: 52, height: 52)
                                .overlay(i < 2 ? Image(systemName: "xmark").font(.system(size: 34, weight: .black)) : nil)
                            Capsule().fill(Color(white: 0.2).opacity(i < 2 ? 0.35 : 0.85))
                                .frame(width: [250, 200, 270, 180][i], height: 22)
                        }
                    }
                }
                .padding(.top, 70)
                .padding(.bottom, 60)
                .frame(width: 480)
                .background(PaperShape(top: .zigzag, bottom: .straight, notchBottom: true)
                    .fill(Color(red: 0.99, green: 0.98, blue: 0.96)))
                // the strip being torn off
                Color.clear.frame(width: 480, height: 110)
                    .background(PaperShape(top: .ragged, bottom: .zigzag, seed: 5)
                        .fill(Color(red: 0.99, green: 0.98, blue: 0.96)))
                    .rotationEffect(.degrees(9), anchor: .topLeading)
                    .offset(x: 14, y: 22)
            }
            .foregroundStyle(Color(white: 0.2))
            .shadow(color: .black.opacity(0.3), radius: 18, y: 10)
            .offset(y: -20)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor
func writeIconset(to dir: String) {
    let url = URL(fileURLWithPath: dir)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let px = base * scale
            let r = ImageRenderer(content: AppIconView().scaleEffect(CGFloat(px) / 1024).frame(width: CGFloat(px), height: CGFloat(px)))
            r.scale = 1
            guard let cg = r.cgImage else { continue }
            let rep = NSBitmapImageRep(cgImage: cg)
            let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            try? rep.representation(using: .png, properties: [:])?.write(to: url.appendingPathComponent(name))
        }
    }
}
