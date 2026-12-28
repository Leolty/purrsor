import AppKit
import CatKit

// Developer tool. Draws the cat offline, without opening a window.
//   catshot sheet out.png --items walk:0.25:135:black,sit:0:135:orange --cell 400 --ppu 100 --columns 4
//   catshot character fox out.png     everything one character does, for whoever is making a new one
//   catshot icon AppIcon.iconset      every size of the app icon, for iconutil
//   catshot banner frames             the frames of the animation on top of the README
//   catshot gallery folder            the other pictures in the README and on the project page
//   catshot backdrop folder           the picture behind the icons in the disk image
//   catshot web docs/page/data.js     what the project page needs to draw the same cat
//   catshot bench
let args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String, _ fallback: String) -> String {
    guard let i = args.firstIndex(of: "--" + name), i + 1 < args.count else { return fallback }
    return args[i + 1]
}

/// Lets shader edits be tried without rebuilding: reads the text between the raw string quotes of a Swift file.
var body: String?
let file = option("shader", "")
if !file.isEmpty {
    let text = try String(contentsOfFile: file, encoding: .utf8)
    body = String(text[text.range(of: "#\"\"\"")!.upperBound..<text.range(of: "\"\"\"#", options: .backwards)!.lowerBound])
}
let renderer = try CatRenderer(shader: body)

switch args.first {
case "bench":
    for clip in [Clip.idle, .sit, .run, .sleep] {
        for pet in Pet.all {
            let f = CatFrame(pet, clip, at: 0.3)
            print(clip.title, pet.id, String(format: "%.3f ms on a Retina screen", renderer.benchmark(f, size: 300, scale: 81) * 1000))
        }
    }
case "sheet":
    let cell = Int(option("cell", "400"))!, ppu = Float(option("ppu", "100"))!, columns = Int(option("columns", "4"))!, ground = Float(option("ground", "0.75"))!
    let items = option("items", "idle:0:135:black").split(separator: ",").map { $0.split(separator: ":").map(String.init) }
    let rows = (items.count + columns - 1) / columns, w = cell * columns, h = cell * rows
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(option("bg", "light") == "dark" ? CGColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 1) : CGColor(srgbRed: 0.918, green: 0.918, blue: 0.918, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    for (i, item) in items.enumerated() {
        let clip = Clip(rawValue: item[0])!, u = Float(item[1])!
        let image = renderer.portrait(clip, at: u, heading: Float(item[2])!, pet: Pet.named(item.count > 3 ? item[3] : nil), width: cell, height: cell, scale: ppu,
                                      origin: Vec2(Float(cell) * Float(option("x", "0.5"))!, Float(cell) * ground), effects: option("effects", "on") == "on")!
        c.draw(image, in: CGRect(x: (i % columns) * cell, y: h - (i / columns + 1) * cell, width: cell, height: cell))
    }
    try save(c.makeImage(), to: URL(fileURLWithPath: args[1]))
case "icon" where args.count > 1: try Icon.write(renderer, to: URL(fileURLWithPath: args[1]))
case "backdrop" where args.count > 1: try Backdrop.write(renderer, to: URL(fileURLWithPath: args[1]))
case "banner" where args.count > 1: try Banner.shoot(renderer, to: URL(fileURLWithPath: args[1]))
case "gallery" where args.count > 1:
    let folder = URL(fileURLWithPath: args[1])
    try Gallery.shootTricks(renderer, to: folder.appendingPathComponent("tricks"))
    try Gallery.shootDrag(renderer, to: folder.appendingPathComponent("tricks/drag"))
    try Gallery.drawMarks(to: folder)
    try save(Gallery.drawLooks(renderer), to: folder.appendingPathComponent("looks.png"))
    try save(Gallery.drawButton("DOWNLOAD FOR MAC", isMain: true), to: folder.appendingPathComponent("download.png"))
    try save(Gallery.drawButton("PLAY WITH THE CAT", isMain: false), to: folder.appendingPathComponent("play.png"))
    try save(Gallery.drawCard(renderer), to: folder.appendingPathComponent("card.png"))
case "character" where args.count > 2:
    guard let pet = Pet.all.first(where: { $0.id == args[1] }) else { print("There is no character called \(args[1]). Put it into Pet.all in Sources/CatKit/Pet.swift."); exit(1) }
    try save(CharacterSheet.draw(pet, renderer), to: URL(fileURLWithPath: args[2]))
case "web" where args.count > 1: try Web.module().write(toFile: args[1], atomically: true, encoding: .utf8)
default:
    print("usage: catshot sheet <out.png> [options] | icon <folder> | banner <folder> | gallery <folder> | backdrop <folder> | web <data.js> | bench | character <id> <out.png>")
}
