import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ImageIO
import Vision

// Usage: render_intro <source_4k_blackbg_clip.mp4> <out_intro.mov> [debug_dir]
guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: render_intro <source_4k_blackbg.mp4> <out_intro.mov> [debug_dir]\n", stderr)
    exit(1)
}

let sourceClipPath = CommandLine.arguments[1]
let outIntroPath = CommandLine.arguments[2]
let debugDir = CommandLine.arguments.count >= 4 ? CommandLine.arguments[3] : nil

let superW = 3840
let superH = 2160
let outW = 2560
let outH = 1440
let outRect = CGRect(x: 0, y: 0, width: outW, height: outH)
let superRect = CGRect(x: 0, y: 0, width: superW, height: superH)

// Timeline:
// 0.00s -> 1.95s : Geodesic stroke-by-stroke single-line drawing on pure black
// 2.00s -> 2.75s : Smooth colorization into native 4K black-background characters
// 2.75s -> 6.84s : Complete playthrough of native 4K black-background 4s animation + AAC audio
// 6.84s -> 9.44s : 《萤火之森》(Hotarubi no Mori e) inherent-color firefly & bokeh light-orb dissolve into transparency!
let drawDuration = 1.95
let colorizeStart = 2.00
let colorizeDuration = 0.75
let prefixDuration = colorizeStart + colorizeDuration // 2.75s
let disperseDuration = 2.60

func easeOutCubic(_ t: Double) -> Double {
    let x = min(1, max(0, t))
    return 1 - pow(1 - x, 3)
}

func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - edge0) / max(1e-6, edge1 - edge0)))
    return t * t * (3 - 2 * t)
}

let cs = CGColorSpaceCreateDeviceRGB()
let ciCtx = CIContext(options: [.useSoftwareRenderer: false, .highQualityDownsample: true])

func downscale4kToQHD(_ cg: CGImage) -> CGImage {
    let base = CIImage(cgImage: cg)
    let scale = Double(outW) / Double(cg.width)
    let lanczos = CIFilter(name: "CILanczosScaleTransform")!
    lanczos.setValue(base, forKey: kCIInputImageKey)
    lanczos.setValue(scale, forKey: kCIInputScaleKey)
    lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
    let scaled = lanczos.outputImage!.cropped(to: outRect)
    return ciCtx.createCGImage(scaled, from: outRect)!
}

// MARK: - 1. Load native 4K black-background video & extract frame 0
let sourceURL = URL(fileURLWithPath: sourceClipPath)
let sourceAsset = AVURLAsset(url: sourceURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
guard let srcVideoTrack = sourceAsset.tracks(withMediaType: .video).first else {
    fputs("No video track in source clip\n", stderr)
    exit(1)
}
let nominalFPS = Double(srcVideoTrack.nominalFrameRate > 0 ? srcVideoTrack.nominalFrameRate : 24.0)
let fpsTimescale: Int32 = 24000
let frameStepValue = Int64((Double(fpsTimescale) / nominalFPS).rounded())
let prefixFrames = Int((prefixDuration * nominalFPS).rounded())
let disperseFrames = Int((disperseDuration * nominalFPS).rounded())

let gen = AVAssetImageGenerator(asset: sourceAsset)
gen.appliesPreferredTrackTransform = true
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero
let frame0Raw4K = try gen.copyCGImage(at: .zero, actualTime: nil)
let frame0QHD = downscale4kToQHD(frame0Raw4K)

// MARK: - 2. Native 4K Single-Line Extraction + Geodesic Stroke-Graph Tracing
// Because frame0Raw4K has a pure black RGB(0,0,0) exterior background, flood-fill exterior black -> white ONLY on a temporary buffer
// for DoG valley detection so outer character silhouettes extract as crisp 1.5px strokes with ZERO outer halo!
var raw4k = [UInt8](repeating: 0, count: superW * superH * 4)
CGContext(data: &raw4k, width: superW, height: superH, bitsPerComponent: 8, bytesPerRow: superW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(frame0Raw4K, in: superRect)

@inline(__always)
func isPureBlack4k(_ idx: Int) -> Bool {
    let p = idx * 4
    return raw4k[p] <= 12 && raw4k[p + 1] <= 12 && raw4k[p + 2] <= 12
}

var extBlack4k = [Bool](repeating: false, count: superW * superH)
do {
    var q = [Int]()
    q.reserveCapacity(superW * superH / 2)
    for x in 0..<superW {
        let t = x, b = (superH - 1) * superW + x
        if isPureBlack4k(t) { extBlack4k[t] = true; q.append(t) }
        if isPureBlack4k(b) { extBlack4k[b] = true; q.append(b) }
    }
    for y in 0..<superH {
        let l = y * superW, r = y * superW + (superW - 1)
        if !extBlack4k[l] && isPureBlack4k(l) { extBlack4k[l] = true; q.append(l) }
        if !extBlack4k[r] && isPureBlack4k(r) { extBlack4k[r] = true; q.append(r) }
    }
    var head = 0
    while head < q.count {
        let cur = q[head]; head += 1
        let cx = cur % superW, cy = cur / superW
        if cx > 0          { let n = cur - 1;      if !extBlack4k[n] && isPureBlack4k(n) { extBlack4k[n] = true; q.append(n) } }
        if cx < superW - 1 { let n = cur + 1;      if !extBlack4k[n] && isPureBlack4k(n) { extBlack4k[n] = true; q.append(n) } }
        if cy > 0          { let n = cur - superW; if !extBlack4k[n] && isPureBlack4k(n) { extBlack4k[n] = true; q.append(n) } }
        if cy < superH - 1 { let n = cur + superW; if !extBlack4k[n] && isPureBlack4k(n) { extBlack4k[n] = true; q.append(n) } }
    }
}

var whiteStage4k = raw4k
for i in 0..<(superW * superH) where extBlack4k[i] {
    let p = i * 4
    whiteStage4k[p] = 250; whiteStage4k[p + 1] = 250; whiteStage4k[p + 2] = 252; whiteStage4k[p + 3] = 255
}
let whiteStageCG = CGContext(data: &whiteStage4k, width: superW, height: superH, bitsPerComponent: 8, bytesPerRow: superW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
let whiteStageCI = CIImage(cgImage: whiteStageCG)

let gSmallCI = whiteStageCI.clampedToExtent().applyingGaussianBlur(sigma: 0.90).cropped(to: superRect)
let gWideCI  = whiteStageCI.clampedToExtent().applyingGaussianBlur(sigma: 3.30).cropped(to: superRect)
let cgSmall = ciCtx.createCGImage(gSmallCI, from: superRect)!
let cgWide  = ciCtx.createCGImage(gWideCI,  from: superRect)!

var pSmall = [UInt8](repeating: 0, count: superW * superH * 4)
var pWide  = [UInt8](repeating: 0, count: superW * superH * 4)
CGContext(data: &pSmall, width: superW, height: superH, bitsPerComponent: 8, bytesPerRow: superW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(cgSmall, in: superRect)
CGContext(data: &pWide,  width: superW, height: superH, bitsPerComponent: 8, bytesPerRow: superW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(cgWide,  in: superRect)

struct Anchor { let x, y, rx, ry, r, g, b: Double; let seedX, seedY, stagger: Double }
// 6 characters' inherent signature colors & stroke drawing origin seeds:
let anchors = [
    Anchor(x: 0.25, y: 0.58, rx: 0.10, ry: 0.32, r: 92,  g: 184, b: 255, seedX: 0.30, seedY: 0.24, stagger: 0.16), // DeepSeek sapphire blue
    Anchor(x: 0.36, y: 0.26, rx: 0.09, ry: 0.26, r: 238, g: 245, b: 255, seedX: 0.36, seedY: 0.14, stagger: 0.08), // White dragon moonlight ice-silver
    Anchor(x: 0.44, y: 0.62, rx: 0.08, ry: 0.28, r: 204, g: 142, b: 255, seedX: 0.43, seedY: 0.33, stagger: 0.00), // Gemini starlight violet
    Anchor(x: 0.51, y: 0.30, rx: 0.08, ry: 0.26, r: 255, g: 162, b: 84,  seedX: 0.51, seedY: 0.17, stagger: 0.02), // Claude warm amber-orange
    Anchor(x: 0.61, y: 0.58, rx: 0.09, ry: 0.30, r: 255, g: 222, b: 118, seedX: 0.59, seedY: 0.31, stagger: 0.10), // Blonde champagne firefly gold
    Anchor(x: 0.75, y: 0.52, rx: 0.11, ry: 0.32, r: 192, g: 226, b: 255, seedX: 0.70, seedY: 0.21, stagger: 0.18), // Kimi moonlight silver-cyan
]

func sampleAnchorRGB(_ nx: Double, _ ny: Double) -> (Double, Double, Double) {
    var ar = 0.0, ag = 0.0, ab = 0.0, ws = 0.0
    for anc in anchors {
        let dx = (nx - anc.x) / anc.rx, dy = (ny - anc.y) / anc.ry
        let wt = exp(-0.5 * (dx * dx + dy * dy))
        ar += anc.r * wt; ag += anc.g * wt; ab += anc.b * wt; ws += wt
    }
    if ws > 1e-6 { return (ar / ws, ag / ws, ab / ws) }
    return (220, 234, 255)
}

func rgbToHsl(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
    let rn = r / 255, gn = g / 255, bn = b / 255
    let mx = max(rn, gn, bn), mn = min(rn, gn, bn), l = (mx + mn) / 2
    if mx == mn { return (0, 0, l) }
    let d = mx - mn, s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
    var hh = 0.0
    if mx == rn { hh = (gn - bn) / d + (gn < bn ? 6 : 0) }
    else if mx == gn { hh = (bn - rn) / d + 2 }
    else { hh = (rn - gn) / d + 4 }
    return (hh / 6, s, l)
}
func hue2rgb(_ p: Double, _ q: Double, _ t: Double) -> Double {
    var tn = t; if tn < 0 { tn += 1 }; if tn > 1 { tn -= 1 }
    if tn < 1/6 { return p + (q - p) * 6 * tn }
    if tn < 1/2 { return q }
    if tn < 2/3 { return p + (q - p) * (2/3 - tn) * 6 }
    return p
}
func hslToRgb(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
    if s == 0 { let v = l * 255; return (v, v, v) }
    let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
    return (hue2rgb(p, q, h + 1/3) * 255, hue2rgb(p, q, h) * 255, hue2rgb(p, q, h - 1/3) * 255)
}

/// Strict inherent-color extractor (NO random hue shift!):
/// Uses the character's boosted true hue for saturated hair/clothes, and their character anchor color for neutral/white/black/skin areas.
func extractInherentColor(nx: Double, ny: Double, r: Double, g: Double, b: Double) -> (Double, Double, Double) {
    let (ar, ag, ab) = sampleAnchorRGB(nx, ny)
    let (hh, s, l) = rgbToHsl(r, g, b)
    let isSkin = hh > 0.02 && hh < 0.10 && s < 0.50 && l > 0.60
    let cw = (isSkin || l < 0.08) ? 0.0 : min(1.0, max(0.0, (s - 0.15) / 0.30))
    if cw > 0.01 {
        let (pr, pg, pb) = hslToRgb(hh, min(1.0, s * 1.28 + 0.20), min(0.90, max(0.74, l * 0.38 + 0.53)))
        return (ar * (1 - cw) + pr * cw, ag * (1 - cw) + pg * cw, ab * (1 - cw) + pb * cw)
    } else {
        return (min(255, ar * 0.90 + 26), min(255, ag * 0.90 + 26), min(255, ab * 0.90 + 26))
    }
}

var line4k = [UInt8](repeating: 0, count: superW * superH * 4)
for y in 1..<(superH - 1) {
    let ny = Double(y) / Double(superH)
    let row = y * superW
    for x in 1..<(superW - 1) {
        let idx = row + x
        if extBlack4k[idx] { continue } // Zero pixels outside silhouette -> zero outer halo!
        let p = idx * 4
        let wr = Double(pWide[p]), wg = Double(pWide[p+1]), wb = Double(pWide[p+2])
        let sr = Double(pSmall[p]), sg = Double(pSmall[p+1]), sb = Double(pSmall[p+2])
        let lWide  = 0.299 * wr + 0.587 * wg + 0.114 * wb
        let lSmall = 0.299 * sr + 0.587 * sg + 0.114 * sb
        let diff = lWide - lSmall
        let normDiff = diff / max(0.42, (lWide / 255.0) * 0.65 + 0.35)
        if normDiff <= 10.2 { continue }
        let v = min(1.0, (normDiff - 10.2) / 9.5)
        let a = v * v * (3.0 - 2.0 * v)
        if a <= 0.02 { continue }

        let origR = Double(raw4k[p]), origG = Double(raw4k[p+1]), origB = Double(raw4k[p+2])
        let (fr, fg, fb) = extractInherentColor(nx: Double(x) / Double(superW), ny: ny, r: origR, g: origG, b: origB)
        line4k[p]   = UInt8(min(255, max(0, Int((fr * a).rounded()))))
        line4k[p+1] = UInt8(min(255, max(0, Int((fg * a).rounded()))))
        line4k[p+2] = UInt8(min(255, max(0, Int((fb * a).rounded()))))
        line4k[p+3] = UInt8(min(255, max(0, Int((a * 255).rounded()))))
    }
}

let line4kCG = CGContext(data: &line4k, width: superW, height: superH, bitsPerComponent: 8, bytesPerRow: superW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
let lineQHDCG = downscale4kToQHD(line4kCG)

var lineQHD = [UInt8](repeating: 0, count: outW * outH * 4)
CGContext(data: &lineQHD, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(lineQHDCG, in: outRect)

// Geodesic stroke-graph tracing at 2560x1440
let nPixels = outW * outH
var isInk = [Bool](repeating: false, count: nPixels)
for i in 0..<nPixels where lineQHD[i * 4 + 3] >= 10 { isInk[i] = true }

var compID = [Int32](repeating: -1, count: nPixels)
var compMembers: [[Int]] = []
var bfsQueue = [Int]()
bfsQueue.reserveCapacity(65536)

var neighborOffsets: [(dx: Int, dy: Int, cost: Float)] = []
for dy in -2...2 {
    for dx in -2...2 {
        if dx == 0 && dy == 0 { continue }
        let dist = Float(hypot(Double(dx), Double(dy)))
        let jumpPenalty: Float = (abs(dx) == 2 || abs(dy) == 2) ? 1.45 : 1.0
        neighborOffsets.append((dx, dy, dist * jumpPenalty))
    }
}

for y in 2..<(outH - 2) {
    let row = y * outW
    for x in 2..<(outW - 2) {
        let startIdx = row + x
        if !isInk[startIdx] || compID[startIdx] != -1 { continue }
        let cid = Int32(compMembers.count)
        bfsQueue.removeAll(keepingCapacity: true)
        bfsQueue.append(startIdx)
        compID[startIdx] = cid
        var head = 0
        while head < bfsQueue.count {
            let cur = bfsQueue[head]; head += 1
            let cx = cur % outW, cy = cur / outW
            for nb in neighborOffsets {
                let nx = cx + nb.dx, ny = cy + nb.dy
                if nx < 0 || nx >= outW || ny < 0 || ny >= outH { continue }
                let nIdx = ny * outW + nx
                if isInk[nIdx] && compID[nIdx] == -1 {
                    compID[nIdx] = cid; bfsQueue.append(nIdx)
                }
            }
        }
        if bfsQueue.count < 16 {
            for idx in bfsQueue {
                isInk[idx] = false; compID[idx] = -1
                let p = idx * 4
                lineQHD[p] = 0; lineQHD[p+1] = 0; lineQHD[p+2] = 0; lineQHD[p+3] = 0
            }
        } else {
            compMembers.append(bfsQueue)
        }
    }
}

struct HeapNode { let idx: Int; let dist: Float }
struct MinHeap {
    var nodes: [HeapNode] = []
    mutating func push(_ node: HeapNode) {
        nodes.append(node)
        var i = nodes.count - 1
        while i > 0 {
            let p = (i - 1) >> 1
            if nodes[i].dist < nodes[p].dist { nodes.swapAt(i, p); i = p } else { break }
        }
    }
    mutating func pop() -> HeapNode? {
        guard !nodes.isEmpty else { return nil }
        if nodes.count == 1 { return nodes.removeLast() }
        let top = nodes[0]; nodes[0] = nodes.removeLast()
        var i = 0; let n = nodes.count
        while true {
            let l = (i << 1) + 1, r = l + 1; var s = i
            if l < n && nodes[l].dist < nodes[s].dist { s = l }
            if r < n && nodes[r].dist < nodes[s].dist { s = r }
            if s != i { nodes.swapAt(i, s); i = s } else { break }
        }
        return top
    }
}

var geoDist = [Float](repeating: .infinity, count: nPixels)
var heap = MinHeap()

for anc in anchors {
    let sx = Int(anc.seedX * Double(outW)), sy = Int(anc.seedY * Double(outH))
    var bestIdx = -1, bestD2 = Int.max
    for yy in max(0, sy - 140)...min(outH - 1, sy + 140) {
        let row = yy * outW
        for xx in max(0, sx - 140)...min(outW - 1, sx + 140) {
            let idx = row + xx
            if isInk[idx] {
                let d2 = (xx - sx) * (xx - sx) + (yy - sy) * (yy - sy)
                if d2 < bestD2 { bestD2 = d2; bestIdx = idx }
            }
        }
    }
    if bestIdx >= 0 {
        let initCost = Float(anc.stagger * 900.0)
        if initCost < geoDist[bestIdx] {
            geoDist[bestIdx] = initCost; heap.push(HeapNode(idx: bestIdx, dist: initCost))
        }
    }
}

var compHasSeed = [Bool](repeating: false, count: compMembers.count)
for i in 0..<nPixels where geoDist[i] < .infinity {
    let cid = Int(compID[i]); if cid >= 0 { compHasSeed[cid] = true }
}
for (cid, members) in compMembers.enumerated() where !compHasSeed[cid] {
    var bestPixel = members[0], bestScore = Double.infinity, chosenStagger = 0.0
    let strideStep = max(1, members.count / 600)
    var k = 0
    while k < members.count {
        let idx = members[k]
        let nx = Double(idx % outW) / Double(outW), ny = Double(idx / outW) / Double(outH)
        for anc in anchors {
            let d = hypot(nx - anc.seedX, (ny - anc.seedY) * 0.85) + anc.stagger * 0.35
            if d < bestScore { bestScore = d; bestPixel = idx; chosenStagger = anc.stagger }
        }
        k += strideStep
    }
    let jitter = Double((cid * 73) % 29) / 29.0 * 110.0
    let startCost = Float(chosenStagger * 900.0 + bestScore * 1450.0 + jitter)
    geoDist[bestPixel] = startCost; heap.push(HeapNode(idx: bestPixel, dist: startCost))
}

while let cur = heap.pop() {
    if cur.dist > geoDist[cur.idx] { continue }
    let cx = cur.idx % outW, cy = cur.idx / outW
    for nb in neighborOffsets {
        let nx = cx + nb.dx, ny = cy + nb.dy
        if nx < 0 || nx >= outW || ny < 0 || ny >= outH { continue }
        let nIdx = ny * outW + nx
        if !isInk[nIdx] { continue }
        let alphaNorm = Float(lineQHD[nIdx * 4 + 3]) / 255.0
        let nd = cur.dist + nb.cost * (1.32 - 0.52 * alphaNorm)
        if nd < geoDist[nIdx] { geoDist[nIdx] = nd; heap.push(HeapNode(idx: nIdx, dist: nd)) }
    }
}

var validDists: [Float] = []
validDists.reserveCapacity(nPixels / 8)
for i in 0..<nPixels where isInk[i] && geoDist[i] < .infinity { validDists.append(geoDist[i]) }
validDists.sort()

var drawTime = [Float](repeating: -1, count: nPixels)
let activeSpan = Float(drawDuration - 0.14)
if !validDists.isEmpty {
    let totalValid = validDists.count, bins = 1024
    var quantiles = [Float](repeating: 0, count: bins)
    for b in 0..<bins { quantiles[b] = validDists[min(totalValid - 1, (b * (totalValid - 1)) / (bins - 1))] }
    for i in 0..<nPixels where isInk[i] && geoDist[i] < .infinity {
        let d = geoDist[i]
        var lo = 0, hi = bins - 1
        while lo < hi { let mid = (lo + hi) >> 1; if quantiles[mid] < d { lo = mid + 1 } else { hi = mid } }
        let rank: Float = lo == 0 ? 0 : {
            let d0 = quantiles[lo - 1], d1 = quantiles[lo]
            return (Float(lo - 1) + (d1 > d0 ? (d - d0) / (d1 - d0) : 0)) / Float(bins - 1)
        }()
        drawTime[i] = rank * activeSpan
    }
}

struct InkPixel { let idx: Int; let r, g, b, a: UInt8; let tDraw: Float }
var inkList: [InkPixel] = []
inkList.reserveCapacity(validDists.count)
for i in 0..<nPixels where drawTime[i] >= 0 {
    let p = i * 4
    inkList.append(InkPixel(idx: i, r: lineQHD[p], g: lineQHD[p+1], b: lineQHD[p+2], a: lineQHD[p+3], tDraw: drawTime[i]))
}

var dynamicBuf = [UInt8](repeating: 0, count: outW * outH * 4)
func renderStrokeLayer(at t: Double) -> CGImage {
    dynamicBuf.withUnsafeMutableBytes { memset($0.baseAddress!, 0, $0.count) }
    let tf = Float(t)
    var hotTips: [(x: Int, y: Int, strength: Float, r: Float, g: Float, b: Float)] = []
    hotTips.reserveCapacity(2048)

    for px in inkList {
        let age = tf - px.tDraw
        if age < 0 { continue }
        let appear = age < 0.03 ? (age / 0.03) : 1.0
        let tipHeat: Float = age < 0.11 ? exp(-age / 0.032) : 0.0
        let baseA = (Float(px.a) / 255.0) * appear
        let finalA = min(1.0, baseA * (1.0 + 0.35 * tipHeat))
        let invOrigA: Float = px.a > 0 ? (255.0 / Float(px.a)) : 1.0
        let rawR = min(255.0, Float(px.r) * invOrigA)
        let rawG = min(255.0, Float(px.g) * invOrigA)
        let rawB = min(255.0, Float(px.b) * invOrigA)
        let litR = rawR + (255.0 - rawR) * tipHeat * 0.85
        let litG = rawG + (255.0 - rawG) * tipHeat * 0.85
        let litB = rawB + (255.0 - rawB) * tipHeat * 0.85
        let p = px.idx * 4
        dynamicBuf[p]     = UInt8(min(255, Int((litR * finalA).rounded())))
        dynamicBuf[p + 1] = UInt8(min(255, Int((litG * finalA).rounded())))
        dynamicBuf[p + 2] = UInt8(min(255, Int((litB * finalA).rounded())))
        dynamicBuf[p + 3] = UInt8(min(255, Int((finalA * 255.0).rounded())))
        if age < 0.035 && px.a > 150 && (px.idx & 3) == 0 {
            hotTips.append((px.idx % outW, px.idx / outW, (1.0 - age / 0.035) * 0.55, rawR, rawG, rawB))
        }
    }
    for tip in hotTips {
        for dy in -2...2 {
            let yy = tip.y + dy; if yy < 0 || yy >= outH { continue }
            for dx in -2...2 {
                if dx == 0 && dy == 0 { continue }
                let xx = tip.x + dx; if xx < 0 || xx >= outW { continue }
                let d2 = Float(dx * dx + dy * dy); if d2 > 5.0 { continue }
                let glowA = tip.strength * exp(-d2 * 0.48)
                let p = (yy * outW + xx) * 4
                if glowA > Float(dynamicBuf[p + 3]) / 255.0 {
                    let gr = tip.r * 0.5 + 127.0, gg = tip.g * 0.5 + 127.0, gb = tip.b * 0.5 + 127.0
                    dynamicBuf[p]     = UInt8(min(255, max(Int(dynamicBuf[p]), Int((gr * glowA).rounded()))))
                    dynamicBuf[p + 1] = UInt8(min(255, max(Int(dynamicBuf[p + 1]), Int((gg * glowA).rounded()))))
                    dynamicBuf[p + 2] = UInt8(min(255, max(Int(dynamicBuf[p + 2]), Int((gb * glowA).rounded()))))
                    dynamicBuf[p + 3] = UInt8(min(255, Int((glowA * 255.0).rounded())))
                }
            }
        }
    }
    return CGContext(data: &dynamicBuf, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

// MARK: - 3. Decode all native 4K black-background frames -> downscale cleanly to 2560x1440 QHD (ZERO matting needed during playback!)
var clipFrames: [(cg: CGImage, ptsOffset: CMTime)] = []
do {
    let reader = try AVAssetReader(asset: sourceAsset)
    let readerOut = AVAssetReaderTrackOutput(
        track: srcVideoTrack,
        outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    )
    reader.add(readerOut)
    reader.startReading()
    while let sb = readerOut.copyNextSampleBuffer(), let ib = CMSampleBufferGetImageBuffer(sb) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sb)
        let ci = CIImage(cvPixelBuffer: ib)
        let scale = Double(outW) / Double(CVPixelBufferGetWidth(ib))
        let lanczos = CIFilter(name: "CILanczosScaleTransform")!
        lanczos.setValue(ci, forKey: kCIInputImageKey)
        lanczos.setValue(scale, forKey: kCIInputScaleKey)
        lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
        let scaled = lanczos.outputImage!.cropped(to: outRect)
        let cg = ciCtx.createCGImage(scaled, from: outRect)!
        clipFrames.append((cg, pts))
    }
}
print("Decoded \(clipFrames.count) native 4K black-bg frames to 2560x1440 QHD")

// MARK: - 4. 《萤火之森》(Hotarubi no Mori e) Inherent-Color Firefly & Bokeh Light-Orb Dissolve Engine!
// Extract clean foreground silhouette from the native black-background last frame (for per-pixel alpha dissolve over Orca UI!)
let lastFrameCG = clipFrames.last!.cg
var lastRaw = [UInt8](repeating: 0, count: outW * outH * 4)
CGContext(data: &lastRaw, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(lastFrameCG, in: outRect)

@inline(__always)
func isBlackQHD(_ idx: Int) -> Bool {
    let p = idx * 4
    return lastRaw[p] <= 10 && lastRaw[p + 1] <= 10 && lastRaw[p + 2] <= 10
}

var extBlackQHD = [Bool](repeating: false, count: outW * outH)
do {
    var q = [Int]()
    q.reserveCapacity(outW * outH / 2)
    for x in 0..<outW {
        let t = x, b = (outH - 1) * outW + x
        if isBlackQHD(t) { extBlackQHD[t] = true; q.append(t) }
        if isBlackQHD(b) { extBlackQHD[b] = true; q.append(b) }
    }
    for y in 0..<outH {
        let l = y * outW, r = y * outW + (outW - 1)
        if !extBlackQHD[l] && isBlackQHD(l) { extBlackQHD[l] = true; q.append(l) }
        if !extBlackQHD[r] && isBlackQHD(r) { extBlackQHD[r] = true; q.append(r) }
    }
    var head = 0
    while head < q.count {
        let cur = q[head]; head += 1
        let cx = cur % outW, cy = cur / outW
        if cx > 0        { let n = cur - 1;    if !extBlackQHD[n] && isBlackQHD(n) { extBlackQHD[n] = true; q.append(n) } }
        if cx < outW - 1 { let n = cur + 1;    if !extBlackQHD[n] && isBlackQHD(n) { extBlackQHD[n] = true; q.append(n) } }
        if cy > 0        { let n = cur - outW; if !extBlackQHD[n] && isBlackQHD(n) { extBlackQHD[n] = true; q.append(n) } }
        if cy < outH - 1 { let n = cur + outW; if !extBlackQHD[n] && isBlackQHD(n) { extBlackQHD[n] = true; q.append(n) } }
    }
}

// Compute clean character foreground alpha using Vision subject mask + soft edge feathering
// (eliminates both enclosed black background gaps between heads/wings AND any faint dark vignette around hair!)
var vMaskQHD = [UInt8](repeating: 255, count: outW * outH)
if #available(macOS 14.0, *) {
    let req = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: lastFrameCG, options: [:])
    try? handler.perform([req])
    if let obs = req.results?.first,
       let mpb = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) {
        let mCI = CIImage(cvPixelBuffer: mpb)
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 1.4)
            .cropped(to: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(mpb), height: CVPixelBufferGetHeight(mpb)))
        let scale = Double(outW) / Double(CVPixelBufferGetWidth(mpb))
        let lanczos = CIFilter(name: "CILanczosScaleTransform")!
        lanczos.setValue(mCI, forKey: kCIInputImageKey)
        lanczos.setValue(scale, forKey: kCIInputScaleKey)
        lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
        if let mcg = ciCtx.createCGImage(lanczos.outputImage!.cropped(to: outRect), from: outRect) {
            let mCtx = CGContext(data: &vMaskQHD, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            mCtx.draw(mcg, in: outRect)
        }
    }
}

var fgAlpha = [Float](repeating: 0, count: outW * outH)
for i in 0..<(outW * outH) {
    if extBlackQHD[i] { continue }
    let vm = Float(vMaskQHD[i]) / 255.0
    if vm <= 0.04 { continue }
    let p = i * 4
    let mx = Float(max(lastRaw[p], max(lastRaw[p + 1], lastRaw[p + 2])))
    // Outside strong Vision mask, suppress faint dark AI-video background glow (RGB < 28)
    let darkClean: Float = vm < 0.75 ? min(1.0, max(0.0, (mx - 16.0) / 28.0)) : 1.0
    fgAlpha[i] = min(1.0, vm * 1.08) * darkClean
}

@inline(__always)
func hash2D(_ ix: Int, _ iy: Int) -> Float {
    var n = ix &* 374761393 &+ iy &* 668265263
    n = (n ^ (n >> 13)) &* 1274126177
    return Float((n ^ (n >> 16)) & 0x7fffffff) / Float(0x7fffffff)
}

func smoothNoise(_ x: Float, _ y: Float) -> Float {
    let ix = Int(floor(x)), iy = Int(floor(y))
    let fx = x - Float(ix), fy = y - Float(iy)
    let ux = fx * fx * (3.0 - 2.0 * fx)
    let uy = fy * fy * (3.0 - 2.0 * fy)
    let a = hash2D(ix, iy), b = hash2D(ix + 1, iy)
    let c = hash2D(ix, iy + 1), d = hash2D(ix + 1, iy + 1)
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy
}

// Gentle poetic erosion schedule (0.04s -> 1.25s):
// Starts from lower skirt hems, whale tail, hands, and outer hair tips, rising softly upward to faces & crowns!
var erodeTime = [Float](repeating: 0, count: outW * outH)
var inherentRGB = [UInt8](repeating: 0, count: outW * outH * 3)

for y in 0..<outH {
    let ny = Float(y) / Float(outH) // 0 at top, 1 at bottom in pixel buffer
    let row = y * outW
    for x in 0..<outW {
        let idx = row + x
        if fgAlpha[idx] <= 0.01 { continue }
        let nx = Float(x) / Float(outW)
        // Multi-octave organic breakup so the dissolving edge flakes off into natural firefly clusters rather than a uniform band!
        let horizOut = abs(nx - 0.50) * 1.25
        let bottomNess = ny
        let wave = smoothNoise(nx * 4.5, ny * 4.5) * 0.26
                 + smoothNoise(nx * 13.0, ny * 13.0) * 0.20
                 + smoothNoise(nx * 30.0, ny * 30.0) * 0.12
        let surviveScore = (1.0 - bottomNess) * 0.56 + (1.0 - min(1.0, horizOut)) * 0.34 + (wave - 0.26)
        erodeTime[idx] = 0.04 + max(0.0, min(1.0, surviveScore)) * 1.18

        let p = idx * 4
        let (ir, ig, ib) = extractInherentColor(
            nx: Double(nx), ny: Double(ny),
            r: Double(lastRaw[p]), g: Double(lastRaw[p + 1]), b: Double(lastRaw[p + 2])
        )
        inherentRGB[idx * 3]     = UInt8(min(255, max(0, Int(ir.rounded()))))
        inherentRGB[idx * 3 + 1] = UInt8(min(255, max(0, Int(ig.rounded()))))
        inherentRGB[idx * 3 + 2] = UInt8(min(255, max(0, Int(ib.rounded()))))
    }
}

enum OrbKind { case spark, firefly, bokeh }

struct FireflyOrb {
    let x0: Float       // pixel X at birth
    let y0: Float       // pixel Y at birth
    let vx: Float       // gentle horizontal breeze drift (px/s)
    let vy: Float       // serene upward float (px/s, negative = up in top-down buffer)
    let swayAmp: Float  // horizontal sinusoidal sway amplitude (px)
    let swayFreq: Float // sway frequency (rad/s)
    let phase: Float    // random phase
    let twinkleFreq: Float
    let spawnT: Float
    let life: Float
    let radius: Float
    let peakAlpha: Float
    let r: Float        // strict inherent R (0..255)
    let g: Float        // strict inherent G (0..255)
    let b: Float        // strict inherent B (0..255)
    let kind: OrbKind
}

var rngState: UInt64 = 0x517CC1B727220A95
@inline(__always)
func nextRand() -> Float {
    rngState ^= rngState >> 12
    rngState ^= rngState << 25
    rngState ^= rngState >> 27
    return Float((rngState &* 2685821657736338717) >> 40) / Float(1 << 24)
}

// Collect foreground candidate indices to spawn clean, airy 《萤火之森》 firefly orbs & dreamy bokeh circles
var fgCandidates: [Int] = []
fgCandidates.reserveCapacity(120_000)
for y in stride(from: 2, to: outH - 2, by: 4) {
    let row = y * outW
    for x in stride(from: 2, to: outW - 2, by: 4) {
        let idx = row + x
        if fgAlpha[idx] > 0.5 { fgCandidates.append(idx) }
    }
}

var orbs: [FireflyOrb] = []
orbs.reserveCapacity(3200)

if !fgCandidates.isEmpty {
    let totalOrbs = 2900
    for k in 0..<totalOrbs {
        // Stratified sampling across all characters so every character releases a balanced cloud of inherent-color fireflies!
        let pickIdx = fgCandidates[(k * 9973 + Int(nextRand() * 37)) % fgCandidates.count]
        let px = Float(pickIdx % outW) + (nextRand() - 0.5) * 6.0
        let py = Float(pickIdx / outW) + (nextRand() - 0.5) * 6.0
        let nx = px / Float(outW)

        let ir = Float(inherentRGB[pickIdx * 3])
        let ig = Float(inherentRGB[pickIdx * 3 + 1])
        let ib = Float(inherentRGB[pickIdx * 3 + 2])

        let roll = nextRand()
        let kind: OrbKind
        let radius: Float
        let peakAlpha: Float
        let vy: Float
        let life: Float

        if roll < 0.065 {
            // Tier 2: Dreamy shallow-DOF 《萤火之森》 circular lens bokeh (~185 soft bokeh circles)
            kind = .bokeh
            radius = 18.0 + nextRand() * 24.0
            peakAlpha = 0.13 + nextRand() * 0.14
            vy = -(65.0 + nextRand() * 95.0)
            life = 1.25 + nextRand() * 0.55
        } else if roll < 0.55 {
            // Tier 1: Signature glowing firefly light orbs with white-hot core & inherent-color aura (~1,400 orbs)
            kind = .firefly
            radius = 5.5 + nextRand() * 8.5
            peakAlpha = 0.72 + nextRand() * 0.26
            vy = -(95.0 + nextRand() * 145.0)
            life = 1.05 + nextRand() * 0.55
        } else {
            // Tier 3: Delicate twinkling micro-firefly sparks (~1,300 sparks)
            kind = .spark
            radius = 2.4 + nextRand() * 2.6
            peakAlpha = 0.65 + nextRand() * 0.32
            vy = -(110.0 + nextRand() * 165.0)
            life = 0.85 + nextRand() * 0.50
        }

        // Spawn right as the glowing erosion wave reaches this pixel!
        let spawnT = max(0.0, erodeTime[pickIdx] - 0.03 + (nextRand() - 0.3) * 0.10)
        // Gentle outward fan + serene forest-breeze drift
        let vx = (nx - 0.50) * (75.0 + nextRand() * 85.0) + (nextRand() - 0.5) * 55.0
        let swayAmp = 10.0 + nextRand() * 24.0
        let swayFreq = 2.2 + nextRand() * 2.6
        let phase = nextRand() * (.pi * 2.0)
        let twinkleFreq = 4.5 + nextRand() * 5.5

        orbs.append(FireflyOrb(
            x0: px, y0: py, vx: vx, vy: vy,
            swayAmp: swayAmp, swayFreq: swayFreq, phase: phase,
            twinkleFreq: twinkleFreq, spawnT: spawnT, life: life,
            radius: radius, peakAlpha: peakAlpha,
            r: ir, g: ig, b: ib, kind: kind
        ))
    }
}
print("Prepared \(orbs.count) Hotarubi no Mori e inherent-color firefly & bokeh orbs")

var stage4Buf = [UInt8](repeating: 0, count: outW * outH * 4)

func renderHotarubiDisperseFrame(dt: Float) -> CGImage {
    // 1. Dissolving black stage backdrop (fades cleanly from alpha=1 -> 0 over first 1.05s to unveil live Orca UI!)
    let bgAlpha = Float(max(0.0, 1.0 - smoothstep(0.0, 1.05, Double(dt))))
    let bgA8 = UInt8((bgAlpha * 255.0).rounded())

    for i in 0..<(outW * outH) {
        let p = i * 4
        stage4Buf[p] = 0
        stage4Buf[p + 1] = 0
        stage4Buf[p + 2] = 0
        stage4Buf[p + 3] = bgA8
    }

    // 2. Remaining character artwork with glowing inherent-color dissolving rim!
    if dt < 1.42 {
        for i in 0..<(outW * outH) {
            let fga = fgAlpha[i]
            if fga <= 0.01 { continue }
            let et = erodeTime[i]
            if dt >= et + 0.11 { continue }

            // Smooth fade across the 0.11s erosion front
            let fade: Float = dt <= et ? 1.0 : max(0.0, 1.0 - (dt - et) / 0.11)
            let charA = fga * fade
            if charA <= 0.005 { continue }

            // Delicate sparkling inherent-color glow right at the flaking firefly boundary!
            let distToEdge = abs(dt - et)
            let rimGlow: Float = distToEdge < 0.048 ? pow(1.0 - distToEdge / 0.048, 1.8) * 0.72 : 0.0

            let p = i * 4
            let ir = Float(inherentRGB[i * 3])
            let ig = Float(inherentRGB[i * 3 + 1])
            let ib = Float(inherentRGB[i * 3 + 2])

            let glowR = ir * 0.65 + 255.0 * 0.35
            let glowG = ig * 0.65 + 255.0 * 0.35
            let glowB = ib * 0.65 + 255.0 * 0.35

            let cr = Float(lastRaw[p]) * (1.0 - rimGlow * 0.85) + glowR * (rimGlow * 0.85)
            let cg = Float(lastRaw[p + 1]) * (1.0 - rimGlow * 0.85) + glowG * (rimGlow * 0.85)
            let cb = Float(lastRaw[p + 2]) * (1.0 - rimGlow * 0.85) + glowB * (rimGlow * 0.85)

            // Source-over onto dissolving black backdrop in premultiplied RGBA
            let outA = charA + bgAlpha * (1.0 - charA)
            stage4Buf[p]     = UInt8(min(255, max(0, Int((cr * charA).rounded()))))
            stage4Buf[p + 1] = UInt8(min(255, max(0, Int((cg * charA).rounded()))))
            stage4Buf[p + 2] = UInt8(min(255, max(0, Int((cb * charA).rounded()))))
            stage4Buf[p + 3] = UInt8(min(255, max(0, Int((outA * 255.0).rounded()))))
        }
    }

    // 3. Render floating 《萤火之森》 bokeh circles & glowing inherent-color fireflies (additive-screen luminous blend!)
    for orb in orbs {
        if dt < orb.spawnT { continue }
        let age = dt - orb.spawnT
        if age >= orb.life { continue }

        let lifeFrac = age / orb.life
        let birth = min(1.0, age / 0.10)
        let decay = pow(max(0.0, 1.0 - lifeFrac), 1.35)
        let twinkle: Float = orb.kind == .bokeh
            ? (0.85 + 0.15 * sin(age * 2.5 + orb.phase))
            : (0.72 + 0.28 * sin(age * orb.twinkleFreq + orb.phase))
        let masterAlpha = orb.peakAlpha * birth * decay * twinkle
        if masterAlpha <= 0.01 { continue }

        // Serene upward float with gentle acceleration & soft sinusoidal breeze sway
        let cx = orb.x0 + orb.vx * age + orb.swayAmp * sin(age * orb.swayFreq + orb.phase) - orb.swayAmp * sin(orb.phase)
        let cy = orb.y0 + orb.vy * age - 18.0 * age * age

        // Gently shrink fireflies slightly at the very end of their life
        let curR = orb.kind == .bokeh ? orb.radius * (0.92 + 0.15 * lifeFrac) : orb.radius * (1.0 - 0.25 * lifeFrac)
        if curR < 0.8 { continue }

        let xMin = max(0, Int(floor(cx - curR - 1)))
        let xMax = min(outW - 1, Int(ceil(cx + curR + 1)))
        let yMin = max(0, Int(floor(cy - curR - 1)))
        let yMax = min(outH - 1, Int(ceil(cy + curR + 1)))
        if xMin > xMax || yMin > yMax { continue }

        let invR = 1.0 / curR

        for yy in yMin...yMax {
            let dy = (Float(yy) - cy) * invR
            let dy2 = dy * dy
            if dy2 > 1.05 { continue }
            let row = yy * outW
            for xx in xMin...xMax {
                let dx = (Float(xx) - cx) * invR
                let r2 = dx * dx + dy2
                if r2 > 1.0 { continue }

                var w: Float = 0
                var coreWhite: Float = 0

                switch orb.kind {
                case .bokeh:
                    // Soft anime camera lens bokeh disc: translucent fill + delicate brighter ring near rim + feathered edge
                    let r = sqrt(r2)
                    let edgeFeather: Float = r > 0.86 ? max(0.0, (1.0 - r) / 0.14) : 1.0
                    let ringBoost: Float = (r > 0.68 && r < 0.90) ? 1.24 : 0.92
                    w = masterAlpha * edgeFeather * ringBoost
                    coreWhite = 0.12
                case .firefly:
                    // Classic Hotarubi firefly orb: bright white-hot star core + silky inherent-color Gaussian halo
                    let halo = exp(-3.4 * r2) * (1.0 - r2 * r2)
                    let core = r2 < 0.14 ? (1.0 - r2 / 0.14) : 0.0
                    w = masterAlpha * min(1.0, halo + core * 0.45)
                    coreWhite = min(0.88, core * 0.88 + halo * 0.14)
                case .spark:
                    let halo = (1.0 - r2) * (1.0 - r2)
                    w = masterAlpha * halo
                    coreWhite = r2 < 0.25 ? 0.65 : 0.15
                }

                if w <= 0.004 { continue }

                let orR = orb.r * (1.0 - coreWhite) + 255.0 * coreWhite
                let orG = orb.g * (1.0 - coreWhite) + 255.0 * coreWhite
                let orB = orb.b * (1.0 - coreWhite) + 255.0 * coreWhite

                let dst = (row + xx) * 4
                // Screen/plus-lighter glow accumulation with valid premultiplied alpha invariant (RGB <= A)
                let addR = Int((orR * w).rounded())
                let addG = Int((orG * w).rounded())
                let addB = Int((orB * w).rounded())
                let nr = min(255, Int(stage4Buf[dst])     + addR)
                let ng = min(255, Int(stage4Buf[dst + 1]) + addG)
                let nb = min(255, Int(stage4Buf[dst + 2]) + addB)
                let curA = Float(stage4Buf[dst + 3]) / 255.0
                let nextA = curA + w * (1.0 - curA)
                let na = min(255, max(Int((nextA * 255.0).rounded()), max(nr, max(ng, nb))))
                stage4Buf[dst]     = UInt8(nr)
                stage4Buf[dst + 1] = UInt8(ng)
                stage4Buf[dst + 2] = UInt8(nb)
                stage4Buf[dst + 3] = UInt8(na)
            }
        }
    }

    return CGContext(data: &stage4Buf, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

var disperseCGFrames: [CGImage] = []
disperseCGFrames.reserveCapacity(disperseFrames)
let dtStep = Float(1.0 / nominalFPS)
for f in 0..<disperseFrames {
    disperseCGFrames.append(renderHotarubiDisperseFrame(dt: Float(f) * dtStep))
}
print("Rendered \(disperseCGFrames.count) Hotarubi no Mori e firefly dissolve frames")

if let debugDir {
    try? FileManager.default.createDirectory(atPath: debugDir, withIntermediateDirectories: true)
    let finishedLine = renderStrokeLayer(at: drawDuration + 0.2)
    let samples: [(String, CGImage, Bool)] = [
        ("lineart-from-4k.png", finishedLine, true),
        ("hotarubi-0.55s.png", disperseCGFrames[min(disperseCGFrames.count - 1, Int(0.55 * nominalFPS))], false),
        ("hotarubi-1.15s.png", disperseCGFrames[min(disperseCGFrames.count - 1, Int(1.15 * nominalFPS))], false),
        ("hotarubi-1.80s.png", disperseCGFrames[min(disperseCGFrames.count - 1, Int(1.80 * nominalFPS))], false),
    ]
    for (name, img, solidBlack) in samples {
        let dCtx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: outW * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if solidBlack {
            dCtx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            dCtx.fill(outRect)
        } else {
            // Mock dark Orca workspace behind transparent video to verify per-pixel transparency & firefly glow!
            dCtx.setFillColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1)
            dCtx.fill(outRect)
            dCtx.setFillColor(red: 0.15, green: 0.17, blue: 0.21, alpha: 1)
            dCtx.fill(CGRect(x: 0, y: 0, width: 360, height: outH))
        }
        dCtx.draw(img, in: outRect)
        if let outImg = dCtx.makeImage() {
            let url = URL(fileURLWithPath: debugDir).appendingPathComponent(name)
            let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, outImg, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}

// MARK: - 5. Encode single-pass 2560x1440 HEVC-With-Alpha (.mov) + AAC Audio
let introURL = URL(fileURLWithPath: outIntroPath)
try? FileManager.default.removeItem(at: introURL)
let introWriter = try AVAssetWriter(outputURL: introURL, fileType: .mov)
let hevcAlphaSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.hevcWithAlpha,
    AVVideoWidthKey: outW,
    AVVideoHeightKey: outH,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 36_000_000,
        AVVideoMaxKeyFrameIntervalKey: 24,
    ],
]
let introVIn = AVAssetWriterInput(mediaType: .video, outputSettings: hevcAlphaSettings)
let pbAttrs: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: outW,
    kCVPixelBufferHeightKey as String: outH,
]
let introAdaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: introVIn, sourcePixelBufferAttributes: pbAttrs)
introWriter.add(introVIn)

let srcAudioTrack = sourceAsset.tracks(withMediaType: .audio).first
var introAIn: AVAssetWriterInput?
if srcAudioTrack != nil {
    let aSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: 2,
        AVSampleRateKey: 44100,
        AVEncoderBitRateKey: 192_000,
    ]
    let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: aSettings)
    introWriter.add(aIn)
    introAIn = aIn
}

introWriter.startWriting()
introWriter.startSession(atSourceTime: .zero)

let prefixOffsetTime = CMTime(value: Int64(prefixFrames) * frameStepValue, timescale: fpsTimescale)
let lastClipOffset = clipFrames.last?.ptsOffset ?? .zero
let disperseStartTime = prefixOffsetTime + lastClipOffset + CMTime(value: frameStepValue, timescale: fpsTimescale)

let ioGroup = DispatchGroup()

if let srcAudioTrack, let introAIn {
    ioGroup.enter()
    let audioQueue = DispatchQueue(label: "orca.audio.writer")
    let aReader = try AVAssetReader(asset: sourceAsset)
    let aOut = AVAssetReaderTrackOutput(
        track: srcAudioTrack,
        outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
    )
    aReader.add(aOut)
    aReader.startReading()
    var audioDone = false
    introAIn.requestMediaDataWhenReady(on: audioQueue) {
        if audioDone { return }
        while introAIn.isReadyForMoreMediaData && !audioDone {
            if let sb = aOut.copyNextSampleBuffer() {
                var timing = CMSampleTimingInfo(
                    duration: CMSampleBufferGetDuration(sb),
                    presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb) + prefixOffsetTime,
                    decodeTimeStamp: .invalid
                )
                var shiftedSB: CMSampleBuffer?
                CMSampleBufferCreateCopyWithNewTiming(
                    allocator: kCFAllocatorDefault, sampleBuffer: sb,
                    sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &shiftedSB
                )
                if let shiftedSB { introAIn.append(shiftedSB) }
            } else {
                audioDone = true
                introAIn.markAsFinished()
                ioGroup.leave()
            }
        }
    }
}

ioGroup.enter()
let videoQueue = DispatchQueue(label: "orca.video.writer")
var vCursor = 0
var videoDone = false
let totalFrames = prefixFrames + clipFrames.count + disperseCGFrames.count
let finishedStrokeCG = renderStrokeLayer(at: drawDuration + 0.5)

introVIn.requestMediaDataWhenReady(on: videoQueue) {
    if videoDone { return }
    while introVIn.isReadyForMoreMediaData && vCursor < totalFrames {
        var pbOpt: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, introAdaptor.pixelBufferPool!, &pbOpt)
        guard let pb = pbOpt else { vCursor += 1; continue }
        CVPixelBufferLockBaseAddress(pb, [])
        let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: outW, height: outH, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )!

        let pts: CMTime
        if vCursor < prefixFrames {
            let t = Double(vCursor) / nominalFPS
            let colorize = easeOutCubic((t - colorizeStart) / colorizeDuration)
            let lineAlpha = 1.0 - colorize

            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            ctx.fill(outRect)

            if colorize > 0.003 {
                ctx.saveGState()
                ctx.setAlpha(smoothstep(0.0, 1.0, colorize))
                ctx.draw(frame0QHD, in: outRect)
                ctx.restoreGState()
            }
            if lineAlpha > 0.003 {
                let strokeCG = t <= (drawDuration + 0.12) ? renderStrokeLayer(at: t) : finishedStrokeCG
                ctx.saveGState()
                ctx.setBlendMode(.screen)
                ctx.setAlpha(lineAlpha)
                ctx.draw(strokeCG, in: outRect)
                ctx.restoreGState()
            }
            pts = CMTime(value: Int64(vCursor) * frameStepValue, timescale: fpsTimescale)
        } else if vCursor < prefixFrames + clipFrames.count {
            // Stage 3: Untouched native 4K black-background frames downscaled cleanly to 2.5K!
            let (cg, ptsOffset) = clipFrames[vCursor - prefixFrames]
            ctx.draw(cg, in: outRect)
            pts = prefixOffsetTime + ptsOffset
        } else {
            // Stage 4: 《萤火之森》 Firefly & Bokeh Light-Orb Dissolve into true alpha transparency!
            let dIdx = vCursor - prefixFrames - clipFrames.count
            ctx.clear(outRect)
            ctx.draw(disperseCGFrames[dIdx], in: outRect)
            pts = disperseStartTime + CMTime(value: Int64(dIdx) * frameStepValue, timescale: fpsTimescale)
        }

        CVPixelBufferUnlockBaseAddress(pb, [])
        introAdaptor.append(pb, withPresentationTime: pts)
        vCursor += 1
    }
    if vCursor >= totalFrames && !videoDone {
        videoDone = true
        introVIn.markAsFinished()
        ioGroup.leave()
    }
}

ioGroup.wait()
let introSem = DispatchSemaphore(value: 0)
introWriter.finishWriting { introSem.signal() }
introSem.wait()

let disperseStartSec = CMTimeGetSeconds(disperseStartTime)
let totalSec = CMTimeGetSeconds(disperseStartTime) + Double(disperseCGFrames.count) / nominalFPS
print(String(format: "HOTARUBI_HEVC_ALPHA_OK status=%d disperseAt=%.3fs total=%.3fs", introWriter.status.rawValue, disperseStartSec, totalSec))
