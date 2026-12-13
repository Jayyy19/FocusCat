import AppKit
import Foundation

struct FrameMetrics: Codable {
    let row: Int
    let col: Int
    let minX: Int
    let maxX: Int
    let minY: Int
    let maxY: Int
    let centerX: Double
    let footY: Int
}

struct SpriteFrame {
    let cgImage: CGImage
    let metrics: FrameMetrics
}

enum CatAnimRow: Int, CaseIterable {
    case idle = 0
    case walk = 1
    case run = 2
    case groom = 3
    case sleep = 4
    case jump = 5
    case play = 6
    case stretch = 7
}

final class SpriteStore {
    static let shared = SpriteStore()

    private var frames: [[SpriteFrame]] = Array(repeating: [], count: 8)
    private(set) var isLoaded = false

    private init() {
        loadAll()
    }

    private func spritesDirectoryURL() -> URL? {
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("Sprites", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.path) {
                return bundled
            }
        }
        let devURL = URL(fileURLWithPath: "/Users/jayysalunke/Desktop/project/FocusCat/FocusCat/Resources/Sprites", isDirectory: true)
        if FileManager.default.fileExists(atPath: devURL.path) {
            return devURL
        }
        return nil
    }

    private func loadAll() {
        guard let dir = spritesDirectoryURL() else {
            NSLog("FocusCat: Could not locate Sprites directory")
            return
        }

        let metricsURL = dir.appendingPathComponent("frames.json")
        var metricsMap: [String: FrameMetrics] = [:]
        if let data = try? Data(contentsOf: metricsURL),
           let decoded = try? JSONDecoder().decode([FrameMetrics].self, from: data) {
            for m in decoded {
                metricsMap["\(m.row)_\(m.col)"] = m
            }
        }

        for r in 0..<8 {
            var rowFrames: [SpriteFrame] = []
            for c in 0..<6 {
                let fileURL = dir.appendingPathComponent("r\(r)_c\(c).png")
                guard let img = NSImage(contentsOf: fileURL),
                      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    NSLog("FocusCat: Failed to load sprite r\(r)_c\(c).png")
                    continue
                }
                let m = metricsMap["\(r)_\(c)"] ?? FrameMetrics(
                    row: r, col: c, minX: 0, maxX: 127, minY: 0, maxY: 127, centerX: 64, footY: 120
                )
                rowFrames.append(SpriteFrame(cgImage: cg, metrics: m))
            }
            frames[r] = rowFrames
        }

        isLoaded = frames.allSatisfy { !$0.isEmpty }
    }

    func frame(row: CatAnimRow, col: Int) -> SpriteFrame? {
        let rowFrames = frames[row.rawValue]
        guard !rowFrames.isEmpty else { return nil }
        let safeCol = ((col % rowFrames.count) + rowFrames.count) % rowFrames.count
        return rowFrames[safeCol]
    }
}
