// Renders the LidAwake pixel-art app icon.
// Usage: swift scripts/make-icon.swift <output.png>
//
// A closed laptop at night, eyes peeking out of the lid seam because it's still awake,
// with a steaming mug on the lid. 32x32 grid scaled to 1024x1024. Every pixel is opaque:
// macOS 26+ only clips full-bleed opaque icons to its squircle; anything with
// transparent edges gets shrunk into a gray frame.

import AppKit

let grid = 32
let cell = 32

struct RGB { let r, g, b: UInt8 }
func hex(_ v: UInt32) -> RGB { RGB(r: UInt8(v >> 16 & 0xFF), g: UInt8(v >> 8 & 0xFF), b: UInt8(v & 0xFF)) }

// Palette
let sky = [hex(0x0D0A24), hex(0x181240), hex(0x261A5C), hex(0x3A2275)]
let star = hex(0xFFFFFF), starDim = hex(0x9FB2FF)
let moon = hex(0xFFE6A3), moonShade = hex(0xE5B95E)
let deskTop = hex(0x4A2C3A), deskFront = hex(0x2A1724), deskEdge = hex(0x6B3F4C)
let lidHi = hex(0xE4E7F0), lid = hex(0xC2C7D6), lidMid = hex(0xA3A9BC), lidEdge = hex(0x6E7489)
let base = hex(0x9097AB), baseDark = hex(0x5F657A), seam = hex(0x0A0812)
let eyeCore = hex(0xFFF6C2), eye = hex(0xFFC93D), eyeGlow = hex(0x8A4A1A)
let mugHi = hex(0xFFFFFF), mugBody = hex(0xE86A7C), mugDark = hex(0xB0465C), coffee = hex(0x5A3320)
let steam = hex(0xB9B0F0), steamDim = hex(0x6F62B8)
let shadow = hex(0x2A1622)

var px = Array(repeating: Array(repeating: sky[0], count: grid), count: grid)
func put(_ x: Int, _ y: Int, _ c: RGB) {
    guard (0..<grid).contains(x), (0..<grid).contains(y) else { return }
    px[y][x] = c
}
func hline(_ x0: Int, _ x1: Int, _ y: Int, _ c: RGB) { for x in x0...x1 { put(x, y, c) } }

// Sky: four bands, each fading in over two rows of 50% then 25% dithering.
let horizon = 20
for y in 0..<horizon {
    let band = y * 4 / horizon, row = y % (horizon / 4)
    for x in 0..<grid {
        var c = sky[band]
        if band > 0 && row == 0 && (x + y) % 2 == 0 { c = sky[band - 1] }
        if band > 0 && row == 1 && x % 4 == (y % 2) * 2 { c = sky[band - 1] }
        px[y][x] = c
    }
}

// Stars: a few singles and two twinkles.
for (x, y, c) in [(4, 10, starDim), (10, 3, star), (17, 2, starDim), (29, 12, starDim), (2, 16, starDim), (12, 8, starDim)] {
    put(x, y, c)
}
for (cx, cy) in [(6, 5), (27, 15)] {
    put(cx, cy, star); put(cx - 1, cy, starDim); put(cx + 1, cy, starDim); put(cx, cy - 1, starDim); put(cx, cy + 1, starDim)
}

// Sprites: one character per pixel, "." is transparent.
func sprite(_ rows: [String], at ox: Int, _ oy: Int, _ colors: [Character: RGB]) {
    for (dy, row) in rows.enumerated() {
        for (dx, ch) in row.enumerated() { if let c = colors[ch] { put(ox + dx, oy + dy, c) } }
    }
}

sprite([
    "..sMM.",
    ".sMM..",
    "sMM...",
    "sMM...",
    "sMM...",
    ".sMM..",
    "..sMM.",
], at: 21, 3, ["M": moon, "s": moonShade])

// Desk: surface behind and under the laptop, darker front face at the bottom.
for y in horizon..<grid {
    for x in 0..<grid {
        let c: RGB
        switch y {
        case horizon: c = deskEdge
        case 21...27: c = deskTop
        case 28: c = deskEdge
        default: c = deskFront
        }
        put(x, y, c)
    }
}

// Laptop (closed). The lid top is a shallow trapezoid seen from slightly above.
for (y, inset) in [(16, 2), (17, 1), (18, 0), (19, 0)] {
    hline(5 + inset, 26 - inset, y, y == 16 ? lidHi : lid)
    put(5 + inset, y, lidMid); put(26 - inset, y, lidMid)
}
for (x, y) in [(9, 17), (10, 17), (8, 18)] { put(x, y, lidHi) } // sheen
hline(5, 26, 20, lidEdge)                       // lid front edge
hline(5, 26, 21, seam); hline(5, 26, 22, seam)  // the gap the eyes peek through
hline(5, 26, 23, base)
hline(5, 26, 24, baseDark)
hline(14, 17, 23, baseDark)                     // thumb notch
hline(4, 27, 25, shadow)                        // shadow on the desk
put(4, 24, shadow); put(27, 24, shadow)

// Eyes peeking out of the seam, with a little glow spilling on the base.
for ex in [10, 20] {
    sprite([
        "gCEg",
        "gEEg",
    ], at: ex - 1, 21, ["C": eyeCore, "E": eye, "g": eyeGlow])
}

// Mug on the lid, with its handle on the right.
sprite([
    "HHHH..",
    "BccB..",
    "HBBDDD",
    "HBBD.D",
    "HBBDDD",
    "DDDD..",
    "SSSSSS",
], at: 14, 12, ["H": mugHi, "B": mugBody, "D": mugDark, "c": coffee, "S": lidMid])

// Steam: two wavy wisps.
sprite([
    "..s.",
    ".s.d",
    ".s.S",
    "S..S",
    ".S..",
], at: 14, 7, ["S": steam, "s": steamDim, "d": steamDim])

// Render at 1024x1024, nearest-neighbor by construction (solid cells).
let size = grid * cell
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
let data = rep.bitmapData!
for y in 0..<size {
    for x in 0..<size {
        let c = px[y / cell][x / cell]
        let i = (y * rep.bytesPerRow) + x * 4
        data[i] = c.r; data[i + 1] = c.g; data[i + 2] = c.b; data[i + 3] = 255
    }
}
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png")
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")
