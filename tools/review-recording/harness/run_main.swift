import Foundation
// usage: run <frames.bin> <count> ; prints one line per frame
let args = CommandLine.arguments
let data = FileManager.default.contents(atPath: args[1])!
let n = Int(args[2])!
let W = 67, H = 145
let sz = W * H * 4
func pt(_ p: PHPoint?) -> String { guard let p = p else { return "-" }; return String(format: "%.0f:%.0f", p.x, p.y) }
data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
    for i in 0..<n {
        let px = Array(raw[(i * sz)..<((i + 1) * sz)])
        let f = PHFrame(w: W, h: H, px: px, t: 0)
        let a = analyze(f)
        var bird = "-"
        if let b = detectBird(f) { bird = String(format: "%.0f:%.0f:%d", b.p.x, b.p.y, b.mass) }
        print("\(i) \(a.scr.rawValue) x=\(pt(a.xBtn)) play=\(pt(findPlay(a))) up=\(pt(findUpgrades(a))) how=\(pt(findHowTo(a))) cred=\(pt(findCredits(a))) claim=\(pt(findClaim(a))) no=\(pt(findNoThanks(a))) cont=\(pt(findContinue(a))) low=\(pt(findLowestWideOrange(a))) rel=\(a.reload.rawValue) bird=\(bird)")
    }
}
