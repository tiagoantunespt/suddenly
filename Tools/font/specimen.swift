// Draws a specimen sheet of the fonts: swiftc specimen.swift -o /tmp/specimen && /tmp/specimen <fonts folder> <out.png>
import AppKit

let args = CommandLine.arguments
let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: args[1]), includingPropertiesForKeys: nil).filter {
    $0.pathExtension == "ttf"
}
for f in files {
    var e: Unmanaged<CFError>?
    if !CTFontManagerRegisterFontsForURL(f as CFURL, .process, &e) { print("could not load", f.lastPathComponent, e!.takeRetainedValue()) }
}
let size = CGSize(width: 1500, height: 1180)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1500, pixelsHigh: 1180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill()
CGRect(origin: .zero, size: size).fill()
var y = size.height - 70
func line(_ s: String, _ font: String, _ pt: CGFloat) {
    guard let f = NSFont(name: font, size: pt) else {
        print("missing font", font)
        return
    }
    s.draw(at: CGPoint(x: 40, y: y - pt * 0.25), withAttributes: [.font: f, .foregroundColor: NSColor.black])
    y -= pt * 1.42
}
line("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "SuddenlyLetters-Regular", 62)
line("abcdefghijklmnopqrstuvwxyz 0123456789", "SuddenlyLetters-Regular", 56)
line(".,!?'\":;-()/&*#%+=$€£@… “OH” ‘NO’ — ¡¿ ♥ ♪ ★", "SuddenlyLetters-Regular", 50)
line("Ããoõ ÇÉÊÍÓÚ àâêô ÑÖÜ ŁŠŽĘ Æ Œ Ø", "SuddenlyLetters-Regular", 50)
line("WE WeRE NeVeR GoiNG To LaND THiS THiNG aNYWaY!", "SuddenlyLetters-Regular", 46)
line("I THoUGHT YoU SaiD YoU CoULD FLY. AVATAR LOYALTY.", "SuddenlyLetters-Regular", 40)
line("WE'RE NOT DONE YET, BUDDY! ABCDEFGHIJKLM", "SuddenlyLetters-BoldItalic", 46)
line("BOLD ABCDEFGHIJKLMNOPQRSTUVWXYZ", "SuddenlyLetters-Bold", 46)
line("ITALIC: MEANWHILE, ACROSS TOWN…", "SuddenlyLetters-Italic", 46)
line("KABOOM! WHOOSH CRASH", "SuddenlyBoom", 108)
line("ABCDEFGHIJKLMNOPQRSTUVWXYZ!?", "SuddenlyBoom", 72)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
