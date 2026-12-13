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

let sourcePath = "/Users/jayysalunke/.gemini/antigravity/brain/c5af9f51-6544-4c40-9162-af0302c85b42/.user_uploaded/media_1797173804263_cee7714f.jpg"
let outDir = "/Users/jayysalunke/Desktop/project/FocusCat/FocusCat/Resources/Sprites"
let previewPath = "/Users/jayysalunke/.gemini/antigravity/brain/c5af9f51-6544-4c40-9162-af0302c85b42/scratch/sprites_preview.png"

try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

guard let img = NSImage(contentsOfFile: sourcePath),
      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Failed to load source sprite sheet at \(sourcePath)")
}

let sheetW = cg.width
let sheetH = cg.height
let cellW = 128
let cellH = 128
let rows = 8
let cols = 6

var raw = [UInt8](repeating: 0, count: sheetW * sheetH * 4)
let colorSpace = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(
    data: &raw,
    width: sheetW,
    height: sheetH,
    bitsPerComponent: 8,
    bytesPerRow: sheetW * 4,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sheetW, height: sheetH))

// Known enclosed pure-black background pockets verified from sheet geometry
let extraSeeds: [String: [(Int, Int)]] = [
    "6_1": [(27, 59)],
    "6_3": [(31, 94)],
    "6_5": [(30, 54)]
]

func savePNG(_ rgba: [UInt8], width: Int, height: Int, to path: String) {
    var premul = [UInt8](repeating: 0, count: width * height * 4)
    for i in stride(from: 0, to: rgba.count, by: 4) {
        let a = Int(rgba[i + 3])
        premul[i + 0] = UInt8((Int(rgba[i + 0]) * a + 127) / 255)
        premul[i + 1] = UInt8((Int(rgba[i + 1]) * a + 127) / 255)
        premul[i + 2] = UInt8((Int(rgba[i + 2]) * a + 127) / 255)
        premul[i + 3] = rgba[i + 3]
    }
    let outCtx = CGContext(
        data: &premul,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let outCG = outCtx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: outCG)
    let pngData = rep.representation(using: .png, properties: [:])!
    try! pngData.write(to: URL(fileURLWithPath: path))
}

var allMetrics: [FrameMetrics] = []
var previewCanvas = [UInt8](repeating: 0, count: sheetW * sheetH * 4)

for y in 0..<sheetH {
    for x in 0..<sheetW {
        let checker = ((x / 8) + (y / 8)) % 2 == 0
        let i = (y * sheetW + x) * 4
        if checker {
            previewCanvas[i + 0] = 225; previewCanvas[i + 1] = 240; previewCanvas[i + 2] = 255; previewCanvas[i + 3] = 255
        } else {
            previewCanvas[i + 0] = 248; previewCanvas[i + 1] = 250; previewCanvas[i + 2] = 255; previewCanvas[i + 3] = 255
        }
    }
}

for r in 0..<rows {
    for c in 0..<cols {
        var cellRGB = [UInt8](repeating: 0, count: cellW * cellH * 3)
        for dy in 0..<cellH {
            for dx in 0..<cellW {
                let sx = c * cellW + dx
                let sy = r * cellH + dy
                let si = (sy * sheetW + sx) * 4
                let di = (dy * cellW + dx) * 3
                cellRGB[di + 0] = raw[si + 0]
                cellRGB[di + 1] = raw[si + 1]
                cellRGB[di + 2] = raw[si + 2]
            }
        }

        @inline(__always)
        func maxRGB(_ dx: Int, _ dy: Int) -> Int {
            let di = (dy * cellW + dx) * 3
            return Int(max(cellRGB[di], cellRGB[di + 1], cellRGB[di + 2]))
        }

        var isBG = [Bool](repeating: false, count: cellW * cellH)
        var queue: [Int] = []
        queue.reserveCapacity(8192)

        func seed(_ dx: Int, _ dy: Int, threshold: Int) {
            guard dx >= 0 && dx < cellW && dy >= 0 && dy < cellH else { return }
            let idx = dy * cellW + dx
            if !isBG[idx] && maxRGB(dx, dy) <= threshold {
                isBG[idx] = true
                queue.append(idx)
            }
        }

        for dx in 0..<cellW {
            seed(dx, 0, threshold: 22)
            seed(dx, cellH - 1, threshold: 22)
        }
        for dy in 0..<cellH {
            seed(0, dy, threshold: 22)
            seed(cellW - 1, dy, threshold: 22)
        }
        if let extras = extraSeeds["\(r)_\(c)"] {
            for (sx, sy) in extras {
                seed(sx, sy, threshold: 16)
            }
        }

        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            let cx = cur % cellW
            let cy = cur / cellW
            if cx > 0 { seed(cx - 1, cy, threshold: 22) }
            if cx + 1 < cellW { seed(cx + 1, cy, threshold: 22) }
            if cy > 0 { seed(cx, cy - 1, threshold: 22) }
            if cy + 1 < cellH { seed(cx, cy + 1, threshold: 22) }
        }

        var distToBG = [Int](repeating: 99, count: cellW * cellH)
        for idx in 0..<(cellW * cellH) where isBG[idx] {
            distToBG[idx] = 0
        }
        for pass in 1...2 {
            let prevDist = distToBG
            for cy in 0..<cellH {
                for cx in 0..<cellW {
                    let idx = cy * cellW + cx
                    if prevDist[idx] <= pass - 1 { continue }
                    let nMin = min(
                        cx > 0 ? prevDist[idx - 1] : 99,
                        cx + 1 < cellW ? prevDist[idx + 1] : 99,
                        cy > 0 ? prevDist[idx - cellW] : 99,
                        cy + 1 < cellH ? prevDist[idx + cellW] : 99
                    )
                    if nMin == pass - 1 {
                        distToBG[idx] = pass
                    }
                }
            }
        }

        var outRGBA = [UInt8](repeating: 0, count: cellW * cellH * 4)
        var minX = cellW, maxX = -1, minY = cellH, maxY = -1
        var sumX = 0, countFG = 0

        for cy in 0..<cellH {
            for cx in 0..<cellW {
                let idx = cy * cellW + cx
                let si = idx * 3
                let oi = idx * 4
                let R = Double(cellRGB[si + 0])
                let G = Double(cellRGB[si + 1])
                let B = Double(cellRGB[si + 2])
                let m = max(R, G, B)

                if isBG[idx] {
                    outRGBA[oi + 0] = 0
                    outRGBA[oi + 1] = 0
                    outRGBA[oi + 2] = 0
                    outRGBA[oi + 3] = 0
                } else {
                    var alpha = 1.0
                    if distToBG[idx] == 1 {
                        if m < 38.0 {
                            alpha = max(0.0, min(1.0, (m - 12.0) / (38.0 - 12.0)))
                        }
                    } else if distToBG[idx] == 2 && m < 24.0 {
                        alpha = max(0.0, min(1.0, (m - 10.0) / (24.0 - 10.0)))
                    }

                    var outR = R
                    var outG = G
                    var outB = B
                    if alpha > 0.05 && alpha < 0.99 {
                        let boost = min(2.2, 1.0 / alpha)
                        outR = min(255.0, R * boost)
                        outG = min(255.0, G * boost)
                        outB = min(255.0, B * boost)
                    }

                    let aByte = UInt8(max(0, min(255, Int(round(alpha * 255.0)))))
                    outRGBA[oi + 0] = UInt8(max(0, min(255, Int(round(outR)))))
                    outRGBA[oi + 1] = UInt8(max(0, min(255, Int(round(outG)))))
                    outRGBA[oi + 2] = UInt8(max(0, min(255, Int(round(outB)))))
                    outRGBA[oi + 3] = aByte

                    if aByte > 40 {
                        minX = min(minX, cx)
                        maxX = max(maxX, cx)
                        minY = min(minY, cy)
                        maxY = max(maxY, cy)
                        sumX += cx
                        countFG += 1
                    }
                }

                let px = c * cellW + cx
                let py = r * cellH + cy
                let pi = (py * sheetW + px) * 4
                let a = Double(outRGBA[oi + 3]) / 255.0
                previewCanvas[pi + 0] = UInt8(Double(outRGBA[oi + 0]) * a + Double(previewCanvas[pi + 0]) * (1.0 - a))
                previewCanvas[pi + 1] = UInt8(Double(outRGBA[oi + 1]) * a + Double(previewCanvas[pi + 1]) * (1.0 - a))
                previewCanvas[pi + 2] = UInt8(Double(outRGBA[oi + 2]) * a + Double(previewCanvas[pi + 2]) * (1.0 - a))
            }
        }

        let filePath = "\(outDir)/r\(r)_c\(c).png"
        savePNG(outRGBA, width: cellW, height: cellH, to: filePath)

        let centerX = countFG > 0 ? Double(sumX) / Double(countFG) : 64.0
        allMetrics.append(FrameMetrics(
            row: r, col: c,
            minX: minX, maxX: maxX,
            minY: minY, maxY: maxY,
            centerX: (centerX * 10.0).rounded() / 10.0,
            footY: maxY
        ))
    }
}

let previewRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: sheetW, pixelsHigh: sheetH,
    bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: sheetW * 4, bitsPerPixel: 32
)!
let pData = previewRep.bitmapData!
memcpy(pData, previewCanvas, previewCanvas.count)
try previewRep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: previewPath))

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let jsonData = try encoder.encode(allMetrics)
try jsonData.write(to: URL(fileURLWithPath: "\(outDir)/frames.json"))

print("Extracted \(allMetrics.count) frames to \(outDir)")
print("Preview saved to \(previewPath)")
