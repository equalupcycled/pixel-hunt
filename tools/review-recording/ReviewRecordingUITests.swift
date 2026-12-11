// App Review screen recording driver for Pixel Hunt (iOS, no ads / no IAP build).
// Runs in the iPhone Simulator on Codemagic (workflow ios-sim-recording) while `simctl io recordVideo` records.
// Plays the game like a person would: open it from its Home Screen icon, claim the daily reward (plain CLAIM),
// open HOW TO PLAY, start a run, aim at moving animals found from screenshots, reload by hand, let the run end,
// show the results briefly, then UPGRADES and Credits.
//
// Robustness design (review-recording-next):
//  * Screens are recognised from a 67x145 colour grid by region/blob features, not by single pixels, so layout shifts
//    between runs (CLAIM y 511 vs 538, results panel y 160 vs 214, X at y 27 vs 88) do not matter.
//  * Buttons are located by searching the screenshot for their colour blob; fixed points are only a last-resort fallback.
//  * The vision code (between the VISION BEGIN/END markers) is pure computation; tools/review-recording/harness compiles
//    that exact block on Linux and scores it against labelled frames from four real recordings.
//  * Time budget: gameplay gets 50 s counted from its start; results, Upgrades and Credits follow right after (about 45 s). Every wait has a timeout and a fallback that moves the flow forward.
//  * The starting gun holds 1 shell and reloads in 1.4 s: the RELOAD button colour (orange = empty, green = reloading,
//    slate = loaded) is read from the screenshot and drives the shoot/reload cycle.
// Before recording: pre-warm launch + terminate (off camera), so the recorded launch from the icon is not the cold one.
// Before recording starts it hides the test-runner icon (Remove from Home Screen) and shows the Home Screen
// page with Pixel Hunt, then prints "PHREC ready" so run.sh starts recordVideo right then (no dead air).
import XCTest
import UIKit
import CoreGraphics
import ObjectiveC

// MARK: VISION BEGIN (pure computation on a 67x145 RGBA grid; compiled and scored offline on Linux by tools/review-recording/harness)
enum Scr: String { case home, blank, daily, title, panel, game, cont, results, other }
enum ReloadState: String { case need, reloading, full, unknown }

let CELL: Double = 6            // one grid cell = 6 pt on the 402x874 pt screen
let SCR_W: Double = 402
let SCR_H: Double = 874

struct PHFrame { let w: Int; let h: Int; let px: [UInt8]; let t: Double }
struct PHPoint { var x: Double; var y: Double }
struct Blob { var x: Double; var y: Double; var w: Double; var h: Double; var n: Int; var fill: Double }

@inline(__always) func rgbAt(_ f: PHFrame, _ x: Int, _ y: Int) -> (Int, Int, Int) {
    let i = (y * f.w + x) * 4
    return (Int(f.px[i]), Int(f.px[i + 1]), Int(f.px[i + 2]))
}

// ---- colour classes (measured on the b6/b7/b9/b10 frames; tolerant of box-averaged edges) ----
func cOrange(_ c: (Int, Int, Int)) -> Bool { c.0 > 150 && c.0 - c.1 > 80 && c.1 > 30 && c.2 < 90 && c.0 - c.2 > 110 }
func cGreen(_ c: (Int, Int, Int)) -> Bool { c.1 > 110 && c.1 - c.0 > 40 && c.1 - c.2 > 35 }
func cBlueBtn(_ c: (Int, Int, Int)) -> Bool { c.2 > 110 && c.2 < 190 && c.2 - c.0 > 60 && c.0 < 90 && c.1 > 55 && c.1 < 125 }
func cSky(_ c: (Int, Int, Int)) -> Bool { c.2 > 170 && c.2 - c.0 > 70 && c.1 > 100 }

enum Kind { case orange, green, blue }
func kindMask(_ k: Kind, _ c: (Int, Int, Int)) -> Bool {
    switch k { case .orange: return cOrange(c); case .green: return cGreen(c); case .blue: return cBlueBtn(c) }
}

/// Connected blobs of one colour class. Cells within `gap` (Chebyshev) are joined, so text inside a button does not split it.
func findBlobs(_ f: PHFrame, _ k: Kind, gap: Int = 1) -> [Blob] {
    var seen = [Bool](repeating: false, count: f.w * f.h)
    var mask = [Bool](repeating: false, count: f.w * f.h)
    for y in 0..<f.h { for x in 0..<f.w { mask[y * f.w + x] = kindMask(k, rgbAt(f, x, y)) } }
    var out: [Blob] = []
    for y in 0..<f.h {
        for x in 0..<f.w where mask[y * f.w + x] && !seen[y * f.w + x] {
            var stack = [(x, y)]
            seen[y * f.w + x] = true
            var n = 0, sx = 0, sy = 0, minx = x, maxx = x, miny = y, maxy = y
            while let (px, py) = stack.popLast() {
                n += 1; sx += px; sy += py
                if px < minx { minx = px }; if px > maxx { maxx = px }
                if py < miny { miny = py }; if py > maxy { maxy = py }
                for dy in -gap...gap {
                    for dx in -gap...gap {
                        let nx = px + dx, ny = py + dy
                        if nx >= 0 && nx < f.w && ny >= 0 && ny < f.h && !seen[ny * f.w + nx] && mask[ny * f.w + nx] {
                            seen[ny * f.w + nx] = true
                            stack.append((nx, ny))
                        }
                    }
                }
            }
            let bw = maxx - minx + 1, bh = maxy - miny + 1
            out.append(Blob(x: Double(minx + maxx + 1) / 2 * CELL, y: Double(miny + maxy + 1) / 2 * CELL,
                            w: Double(bw) * CELL, h: Double(bh) * CELL, n: n, fill: Double(n) / Double(bw * bh)))
        }
    }
    return out
}

/// Everything the driver needs from one screenshot, computed once.
struct Analysis {
    var skyFrac = 0.0, darkFrac = 0.0, mean = 0.0
    var orange: [Blob] = [], green: [Blob] = [], blue: [Blob] = []
    var xBtn: PHPoint? = nil
    var scr: Scr = .other
    var reload: ReloadState = .unknown
}

func isWideBtn(_ b: Blob, minW: Double = 150) -> Bool { b.w >= minW && b.h >= 24 && b.h <= 80 && b.fill >= 0.4 }

func findXButton(_ orange: [Blob]) -> PHPoint? {
    var best: Blob? = nil
    for b in orange where b.w >= 18 && b.w <= 54 && b.h >= 18 && b.h <= 54 && b.x > 300 && b.y < 150 && b.fill >= 0.3 {
        if best == nil || b.n > best!.n { best = b }
    }
    if let b = best { return PHPoint(x: b.x, y: b.y) }
    return nil
}

func reloadState(_ f: PHFrame) -> ReloadState {
    // RELOAD button: ~129x51 pt at the bottom right. Orange = empty (needs reload), green fill = reloading, slate = loaded.
    let x0 = Int(270 / CELL), x1 = min(f.w, Int(392 / CELL)), y0 = Int(816 / CELL), y1 = min(f.h, Int(862 / CELL))
    if x1 <= x0 || y1 <= y0 { return .unknown }
    var nO = 0, nG = 0, nS = 0, total = 0
    for y in y0..<y1 {
        for x in x0..<x1 {
            let c = rgbAt(f, x, y); total += 1
            if c.0 > 150 && c.0 - c.1 > 60 && c.0 - c.2 > 80 { nO += 1 }
            else if c.1 > 100 && c.1 - c.0 > 25 && c.1 - c.2 > 15 { nG += 1 }
            else if c.0 < 110 && c.1 > 45 && c.1 < 120 && c.2 > c.0 + 10 { nS += 1 }
        }
    }
    if total == 0 { return .unknown }
    if Double(nO) >= 0.3 * Double(total) { return .need }
    if nG >= 2 { return .reloading }
    if Double(nS) >= 0.25 * Double(total) { return .full }
    return .unknown
}

func analyze(_ f: PHFrame) -> Analysis {
    var a = Analysis()
    let total = f.w * f.h
    var sky = 0, dark = 0, sum = 0
    for y in 0..<f.h {
        for x in 0..<f.w {
            let c = rgbAt(f, x, y)
            if cSky(c) { sky += 1 }
            if max(c.0, max(c.1, c.2)) < 80 { dark += 1 }
            sum += c.0 + c.1 + c.2
        }
    }
    a.skyFrac = Double(sky) / Double(total); a.darkFrac = Double(dark) / Double(total); a.mean = Double(sum) / Double(total * 3)
    if a.darkFrac >= 0.9 { a.scr = .blank; return a }
    a.orange = findBlobs(f, .orange, gap: 2)
    a.green = findBlobs(f, .green, gap: 1)
    a.blue = findBlobs(f, .blue, gap: 1)
    a.xBtn = findXButton(a.orange)
    a.reload = reloadState(f)
    let wideO = a.orange.filter { isWideBtn($0) }
    let wideG = a.green.filter { isWideBtn($0) }
    if a.skyFrac >= 0.12 {
        // bright backdrop: the title (PLAY button) or the game
        if wideO.contains(where: { $0.w >= 250 && $0.y > 350 && $0.y < 720 }) { a.scr = .title } else { a.scr = .game }
        return a
    }
    // dimmed backdrop: a popup is open
    if let g = wideG.filter({ $0.w >= 250 && $0.h >= 48 }).max(by: { $0.n < $1.n }),
       wideO.contains(where: { $0.w >= 250 && $0.y > g.y + 40 && $0.y < g.y + 110 }) {
        a.scr = .cont; return a
    }
    if let o = wideO.min(by: { $0.y < $1.y }) {
        let below = wideG.filter { $0.y > o.y && $0.y - o.y < 130 }.min(by: { $0.y < $1.y })
        if let g = below { a.scr = (g.y - o.y) <= 75 ? .daily : .results } else { a.scr = o.y < 380 ? .results : .daily }
        return a
    }
    if a.xBtn != nil { a.scr = .panel; return a }
    if a.mean > 90 && a.darkFrac < 0.3 { a.scr = .home; return a }
    // a dark game scene (later rounds are dusk/night): big green ground blob at the bottom, no popup
    if a.green.contains(where: { $0.w >= 300 && $0.h >= 100 }) { a.scr = .game; return a }
    a.scr = .other
    return a
}

func classify(_ f: PHFrame) -> Scr { analyze(f).scr }

// ---- button finders (points) ----
func findPlay(_ a: Analysis) -> PHPoint? {
    let c = a.orange.filter { isWideBtn($0, minW: 250) && $0.y > 350 && $0.y < 720 }.max(by: { $0.w < $1.w })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
func findUpgrades(_ a: Analysis) -> PHPoint? {
    guard let p = findPlay(a) else { return nil }
    let c = a.orange.filter { $0.w >= 60 && $0.w <= 150 && $0.h >= 18 && $0.h <= 50 && $0.y > p.y + 20 && $0.y < p.y + 110 }.min(by: { $0.x < $1.x })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
func findHowTo(_ a: Analysis) -> PHPoint? {
    guard let p = findPlay(a) else { return nil }
    let c = a.blue.filter { $0.w >= 80 && $0.w <= 150 && $0.h >= 18 && $0.h <= 50 && $0.y > p.y + 120 }.max(by: { $0.y < $1.y })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
/// The "Credits" link is plain footer text; it sits at a fixed offset below/right of HOW TO PLAY (measured: +13, +79 pt).
func findCredits(_ a: Analysis) -> PHPoint? {
    guard let h = findHowTo(a) else { return nil }
    return PHPoint(x: h.x + 13, y: h.y + 79)
}
func findClaim(_ a: Analysis) -> PHPoint? {
    let c = a.orange.filter { isWideBtn($0) && $0.y > 300 && $0.y < 700 }.max(by: { $0.n < $1.n })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
func findNoThanks(_ a: Analysis) -> PHPoint? {
    guard let g = a.green.filter({ isWideBtn($0) && $0.w >= 250 && $0.h >= 48 }).max(by: { $0.n < $1.n }) else { return nil }
    let c = a.orange.filter { isWideBtn($0) && $0.y > g.y + 40 && $0.y < g.y + 110 }.min(by: { $0.y < $1.y })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
func findContinue(_ a: Analysis) -> PHPoint? {
    let c = a.green.filter { isWideBtn($0) && $0.w >= 250 && $0.h >= 48 }.max(by: { $0.n < $1.n })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
/// Lowest wide orange button on a popup (QUIT TO TITLE on the pause menu).
func findLowestWideOrange(_ a: Analysis) -> PHPoint? {
    let c = a.orange.filter { isWideBtn($0) }.max(by: { $0.y < $1.y })
    return c.map { PHPoint(x: $0.x, y: $0.y) }
}
func findReload(_ a: Analysis) -> PHPoint {
    let c = a.orange.filter { $0.w >= 90 && $0.w <= 170 && $0.h >= 30 && $0.h <= 66 && $0.x > 250 && $0.y > 780 }.max(by: { $0.n < $1.n })
    if let b = c { return PHPoint(x: b.x, y: b.y) }
    return PHPoint(x: 330, y: 838)
}

// ---- animal detection ----
/// Centroid (points) and mass (cells) of the densest cluster of animal-coloured cells in the sky band.
func detectBird(_ f: PHFrame) -> (p: PHPoint, mass: Int)? {
    let y0 = Int(64 / CELL), y1 = Int(0.69 * SCR_H / CELL)
    let B = 6, bw = f.w / B + 1, bh = f.h / B + 1
    var hist = [Int](repeating: 0, count: bw * bh)
    var total = 0
    func animal(_ x: Int, _ y: Int) -> Bool {
        let c = rgbAt(f, x, y)
        if c.2 > c.0 + 40 { return false }                       // sky
        if c.0 > 200 && c.1 > 200 { return false }                // cloud, sun, text
        if Double(x) * CELL > 340 && Double(y) * CELL < 118 { return false }   // pause button
        return true
    }
    for y in y0..<y1 { for x in 0..<f.w where animal(x, y) { hist[(y / B) * bw + x / B] += 1; total += 1 } }
    if total < 4 || total > 1200 { return nil }
    var best = -1, bi = 0, bj = 0
    for j in 0..<bh {
        for i in 0..<bw {
            var s = 0
            for dj in -1...1 { for di in -1...1 {
                let jj = j + dj, ii = i + di
                if jj >= 0 && jj < bh && ii >= 0 && ii < bw { s += hist[jj * bw + ii] }
            } }
            if s > best { best = s; bi = i; bj = j }
        }
    }
    if best < 4 { return nil }
    var sx = 0, sy = 0, n = 0
    for y in max(y0, (bj - 1) * B)..<min(y1, (bj + 2) * B) {
        for x in max(0, (bi - 1) * B)..<min(f.w, (bi + 2) * B) where animal(x, y) { sx += x; sy += y; n += 1 }
    }
    if n < 4 { return nil }
    return (PHPoint(x: (Double(sx) / Double(n) + 0.5) * CELL, y: (Double(sy) / Double(n) + 0.5) * CELL), n)
}

/// Where to tap: the detection, moved along the velocity measured since the previous detection by the time
/// until the tap lands (`latency`). `prev` is the previous cycle's (position, time).
func aimPoint(cur: PHPoint, curT: Double, prev: (p: PHPoint, t: Double)?, latency: Double, leadScale: Double = 0.6) -> PHPoint {
    var t = cur
    if let l = prev {
        let dt = curT - l.t
        let dx = cur.x - l.p.x, dy = cur.y - l.p.y
        if dt > 0.08 && dt < 2.5 && abs(dx) < 220 && abs(dy) < 160 {
            t.x += max(-90, min(90, dx / dt * latency * leadScale))
            t.y += max(-60, min(60, dy / dt * latency * leadScale))
        }
    }
    t.x = max(8, min(SCR_W - 8, t.x)); t.y = max(0.10 * SCR_H, min(0.69 * SCR_H, t.y))
    return t
}
// MARK: VISION END

final class ReviewRecordingUITests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.cachebrands.pixelhunt")
    var W: CGFloat = 402, H: CGFloat = 874
    var t0 = Date()

    func log(_ s: String) { NSLog("PHREC %.1fs %@", Date().timeIntervalSince(t0), s) }

    // Don't let XCTest wait for "app idle" before every tap: the game canvas animates forever.
    // Proven swizzle (Stack Overflow 41277026): swap the quiescence wait for a no-op @objc method.
    static var swizzledOutIdle = false

    @objc func phNoOpQuiescence(_ includingAnimations: Bool) {
    }

    @objc func phNoOpQuiescencePreEvent(_ includingAnimations: Bool, _ isPreEvent: Bool) {
    }

    static func disableQuiescence() {
        if swizzledOutIdle { return }
        guard let cls: AnyClass = NSClassFromString("XCUIApplicationProcess") else { NSLog("PHREC no XCUIApplicationProcess"); return }
        let pairs: [(String, Selector)] = [
            ("waitForQuiescenceIncludingAnimationsIdle:", #selector(ReviewRecordingUITests.phNoOpQuiescence(_:))),
            ("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:", #selector(ReviewRecordingUITests.phNoOpQuiescencePreEvent(_:_:))),
        ]
        for (orig, repl) in pairs {
            if let o = class_getInstanceMethod(cls, NSSelectorFromString(orig)),
               let r = class_getInstanceMethod(ReviewRecordingUITests.self, repl) {
                method_exchangeImplementations(o, r)
                NSLog("PHREC swizzled %@", orig)
            }
        }
        swizzledOutIdle = true
    }

    func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    /// Coordinate taps only: element.tap()/press() fail the whole test when the element is "not hittable".
    func tapPt(_ x: CGFloat, _ y: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: x, dy: y)).tap()
    }
    func sbPt(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: x, dy: y))
    }
    /// True if the element's centre is well inside the visible screen.
    func onScreen(_ el: XCUIElement) -> Bool {
        guard el.exists else { return false }
        let f = el.frame
        return f.width > 0 && f.height > 0 && f.midX > 10 && f.midX < W - 10 && f.midY > 40 && f.midY < H - 60
    }
    /// Tap an element by its centre coordinate if it is on screen. Never records a test failure.
    @discardableResult
    func tapIfOnScreen(_ el: XCUIElement, _ what: String) -> Bool {
        guard onScreen(el) else { log("skip \(what): exists=\(el.exists)"); return false }
        let f = el.frame
        sbPt(f.midX, f.midY).tap(); log("tapped \(what) at \(Int(f.midX)),\(Int(f.midY))"); return true
    }

    func btn(_ pred: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: pred)).firstMatch }

    @discardableResult
    func tapButton(_ pred: String, _ fx: CGFloat? = nil, _ fy: CGFloat? = nil, timeout: Double = 4) -> Bool {
        let b = btn(pred)
        if b.waitForExistence(timeout: timeout) {
            let f = b.frame
            if f.width > 0 && f.height > 0 && f.midY > 0 && f.midY < H {
                tapPt(f.midX, f.midY); log("tap [\(pred)] at \(Int(f.midX)),\(Int(f.midY))"); return true
            }
        }
        if let fx = fx, let fy = fy { tapPt(fx * W, fy * H); log("tap [\(pred)] fallback \(fx),\(fy)") }
        else { log("missing [\(pred)]") }
        return false
    }

    func exists(_ pred: String) -> Bool { btn(pred).exists }


    // ---- fallback points (points, 402x874 screen); only used when a blob search finds nothing ----
    let HOWTO_PT = PHPoint(x: 253, y: 740)        // title: HOW TO PLAY
    let PLAY_PT = PHPoint(x: 201, y: 518)         // title: PLAY
    let UPGRADES_PT = PHPoint(x: 138, y: 574)     // title: UPGRADES
    let CREDITS_PT = PHPoint(x: 266, y: 818)      // title footer: Credits link
    let CLAIM_PT = PHPoint(x: 183, y: 525)        // daily reward CLAIM (y is 511 or 538 depending on the run)
    let PAUSE_PT = PHPoint(x: 375, y: 87)         // in-game pause button
    let RELOAD_PT = PHPoint(x: 330, y: 838)       // in-game RELOAD button
    let NOTHANKS_PT = PHPoint(x: 201, y: 496)     // "OUT OF LUCK": NO THANKS
    let XTOP_PTS = [PHPoint(x: 376, y: 27), PHPoint(x: 376, y: 88)]   // the X is at y~27 or y~88 depending on the screen

    var launchT = Date()                          // the Home Screen icon tap; the global time budget counts from here
    func el() -> Double { Date().timeIntervalSince(launchT) }

    // ---- screenshots ----
    /// One small screenshot as a 67x145 grid (6 pt cells). High-quality downscale = area average (the harness scored both).
    func grab() -> PHFrame? {
        let t = ProcessInfo.processInfo.systemUptime
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return nil }
        let w = Int(W / CGFloat(CELL)), h = Int(H / CGFloat(CELL))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        let t1 = ProcessInfo.processInfo.systemUptime
        return ok ? PHFrame(w: w, h: h, px: px, t: (t + t1) / 2) : nil
    }
    func look() -> (f: PHFrame, a: Analysis)? { guard let f = grab() else { return nil }; return (f, analyze(f)) }
    func currentScreen() -> Scr { look()?.a.scr ?? .other }

    func isPopup(_ s: Scr) -> Bool { s == .panel || s == .results || s == .daily || s == .cont }

    /// Wait until the screen is one of `want`, at most `timeout` s. Returns the last analysis (nil if no screenshot at all).
    @discardableResult
    func waitFor(_ want: [Scr], timeout: Double, tag: String = "") -> Analysis? {
        let end = Date().addingTimeInterval(timeout)
        var lastA: Analysis? = nil
        var lastLogged: Scr? = nil
        repeat {
            if let (_, a) = look() {
                lastA = a
                if a.scr != lastLogged { log("  [\(tag)] screen \(a.scr.rawValue)"); lastLogged = a.scr }
                if want.contains(a.scr) { return a }
            }
            pause(0.25)
        } while Date() < end
        log("wait for \(want.map { $0.rawValue }.joined(separator: "/")) timed out after \(Int(timeout)) s (last \(lastA?.scr.rawValue ?? "none"))")
        return lastA
    }

    // ---- taps ----
    // The game canvas makes XCUIApplication coordinate taps slow (hierarchy snapshot, 1-5 s on a heavy page). A coordinate on the
    // (tiny) SpringBoard app lands on the same screen point much faster. Use whichever measures faster; fall back to the app
    // coordinate if SpringBoard taps do not seem to register (checked via the RELOAD button state in hunt()).
    var sbN = 0, sbSum = 0.0, appN = 0, appSum = 0.0
    var sbBroken = false
    func tapMethod() -> String {
        if sbBroken { return "app" }
        if sbN < 3 { return "sb" }
        let sbMean = sbSum / Double(sbN)
        if appN < 3 { return sbMean > 1.2 ? "app" : "sb" }
        return sbMean <= appSum / Double(appN) ? "sb" : "app"
    }
    /// Tap a point (points); returns how long the tap call took.
    @discardableResult
    func tapFast(_ p: PHPoint, forceApp: Bool = false) -> Double {
        let m = forceApp ? "app" : tapMethod()
        let ts = Date()
        if m == "sb" { sbPt(CGFloat(p.x), CGFloat(p.y)).tap() } else { tapPt(CGFloat(p.x), CGFloat(p.y)) }
        let d = Date().timeIntervalSince(ts)
        if m == "sb" { sbN += 1; sbSum += d } else { appN += 1; appSum += d }
        return d
    }
    /// Navigation taps use the fast SpringBoard route too (app-coordinate taps took 5-20 s each in build 12); `navViaApp` switches a
    /// retry to the app route, so a route that does not register is not repeated forever.
    var navViaApp = false
    func tapAt(_ p: PHPoint, _ what: String, found: Bool) {
        let ts = Date()
        tapFast(p, forceApp: navViaApp)
        log("tap \(what) at \(Int(p.x)),\(Int(p.y)) (\(found ? "found" : "fallback"), \(navViaApp || sbBroken ? "app" : "sb") \(String(format: "%.1f", Date().timeIntervalSince(ts)))s)")
    }
    /// Tap the X close button (found as a small orange square top right; falls back to the two known positions).
    var xTry = 0
    func tapX(_ a: Analysis?, _ what: String) {
        if let p = a?.xBtn { tapAt(p, "X (\(what))", found: true); return }
        let p = XTOP_PTS[xTry % XTOP_PTS.count]; xTry += 1
        tapAt(p, "X (\(what))", found: false)
    }

    // ---- navigation helpers: every step verifies by screenshot and has a fallback ----
    /// Tap `pt` until the screen satisfies `want` (max `tries`, each waiting up to `wait` s). Re-searches the button each try.
    @discardableResult
    func tapUntil(_ what: String, want: (Scr) -> Bool, tries: Int, wait: Double, locate: (Analysis?) -> (PHPoint, Bool)) -> Bool {
        for k in 0..<tries {
            let a = look()?.a
            if let a = a, want(a.scr), k > 0 { return true }
            let (p, found) = locate(a)
            navViaApp = (k % 2 == 1); defer { navViaApp = false }
            tapAt(p, "\(what) [try \(k + 1)]", found: found)
            let end = Date().addingTimeInterval(wait)
            repeat {
                pause(0.3)
                if let s = look()?.a.scr, want(s) { return true }
            } while Date() < end
        }
        log("\(what): screen did not change after \(tries) tries")
        return false
    }

    /// From any popup / prompt, get back to the title screen (or the game). Used as the "move on" fallback everywhere.
    @discardableResult
    func goToTitle(maxSeconds: Double, tag: String) -> Bool {
        let end = Date().addingTimeInterval(maxSeconds)
        var iter = 0
        defer { navViaApp = false }
        while Date() < end {
            guard let (_, a) = look() else { pause(0.5); continue }
            navViaApp = (iter % 3 == 2); iter += 1   // every third attempt goes through the app route
            switch a.scr {
            case .title: return true
            case .daily:
                let p = findClaim(a) ?? CLAIM_PT; tapAt(p, "CLAIM (\(tag))", found: findClaim(a) != nil)
            case .cont:
                let p = findNoThanks(a) ?? NOTHANKS_PT; tapAt(p, "NO THANKS (\(tag))", found: findNoThanks(a) != nil)
            case .results, .panel:
                tapX(a, tag)
            case .game, .blank, .home, .other:
                break
            }
            pause(1.6)
        }
        return currentScreen() == .title
    }

    enum HuntEnd: String { case cont, popup, timeout, lost }

    /// Shoot / reload loop until `end`. Closed loop on what the screenshot shows:
    ///  RELOAD orange (empty) -> tap RELOAD; green (reloading) -> wait; slate (loaded) -> find the animal and shoot.
    /// The aim point uses the velocity between two consecutive detections (always <1 s apart) and the time until the tap lands.
    func hunt(until end: Date) -> (HuntEnd, Int) {
        var shots = 0, cycles = 0, seen = 0, reloadTaps = 0
        var tapDur = 0.4
        var last: (p: PHPoint, t: Double)? = nil
        var nonGame = 0
        var needSince: Date? = nil          // RELOAD has been orange since then (taps not registering?)
        var lastReloadViaSB = false
        while Date() < end {
            guard let f = grab() else { pause(0.1); continue }
            cycles += 1
            let a = analyze(f)
            switch a.scr {
            case .game: nonGame = 0
            case .cont: log("hunt: continue prompt (shots \(shots), cycles \(cycles), seen \(seen))"); return (.cont, shots)
            case .results, .panel, .daily: log("hunt: popup \(a.scr.rawValue) (shots \(shots))"); return (.popup, shots)
            default:
                nonGame += 1; last = nil
                if nonGame > 60 { log("hunt: lost the game screen (\(a.scr.rawValue))"); return (.lost, shots) }
                pause(0.25); continue
            }
            // Track the animal on EVERY game frame (also while the gun is empty or reloading), so velocity is known the moment the gun is loaded.
            let bird = detectBird(f)
            let prev = last
            if let b = bird { last = (b.p, f.t); seen += 1 }
            switch a.reload {
            case .need:
                // Empty gun: tap RELOAD. If it stays orange for 2 s after SpringBoard taps, those taps do not register: switch to app taps.
                let now = Date()
                if let ns = needSince {
                    if now.timeIntervalSince(ns) > 2.0 && lastReloadViaSB && !sbBroken {
                        sbBroken = true; log("RELOAD still orange 2 s after SpringBoard taps: using app taps from now on")
                        needSince = now
                    }
                } else { needSince = now }
                lastReloadViaSB = tapMethod() == "sb"
                tapDur = 0.7 * tapDur + 0.3 * min(2.0, tapFast(findReload(a))); reloadTaps += 1
                pause(0.1); continue
            case .reloading:
                needSince = nil; pause(0.05); continue
            default:
                needSince = nil
            }
            guard let b = bird else { continue }
            let now = ProcessInfo.processInfo.systemUptime
            guard let l = prev, f.t - l.t > 0.08, f.t - l.t < 1.5 else { continue }   // need an earlier sighting to know which way it moves
            let latency = (now - f.t) + 0.6 * tapDur
            let target = aimPoint(cur: b.p, curT: f.t, prev: l, latency: latency)
            tapDur = 0.7 * tapDur + 0.3 * min(2.0, tapFast(target)); shots += 1
            if shots <= 3 || shots % 5 == 0 { log("shot \(shots) at \(Int(target.x)),\(Int(target.y)) (seen \(b.p.x.rounded()),\(b.p.y.rounded()) mass \(b.mass) latency \(String(format: "%.2f", latency)))") }
            // The starting gun holds 1 shell: reload right away (does nothing if it is somehow still loaded).
            lastReloadViaSB = tapMethod() == "sb"
            tapFast(findReload(a)); reloadTaps += 1
        }
        log("hunt done: cycles \(cycles) seen \(seen) shots \(shots) reload taps \(reloadTaps) tap \(String(format: "%.2f", tapDur))s (sb \(sbN) app \(appN))")
        return (.timeout, shots)
    }

    /// Leave a run that is still going: PAUSE, then QUIT TO TITLE. On the pause menu RESUME is the top orange button and QUIT TO TITLE
    /// the lowest one, so with two or more wide orange buttons showing, tap the lowest. Never taps a lone button (it could be RESUME).
    func quitRun() {
        tapAt(PAUSE_PT, "PAUSE", found: false)
        pause(1.2)
        for k in 0..<4 {
            if let (_, a) = look(), a.scr != .title {
                let wide = a.orange.filter { isWideBtn($0) }
                if wide.count >= 2, let q = findLowestWideOrange(a) { tapAt(q, "QUIT TO TITLE", found: true); return }
                if k == 1 { if tapButtonAt("label CONTAINS[c] 'QUIT'", PHPoint(x: -1, y: -1), timeout: 2) { return } }
            }
            pause(0.8)
        }
        log("pause menu: no QUIT button found")
    }

    /// True when the element is fully inside the visible Home Screen grid (not in the status bar or the dock).
    func fullyOnScreen(_ el: XCUIElement) -> Bool {
        guard el.exists else { return false }
        let f = el.frame
        return f.width > 20 && f.height > 20 && f.minX >= 4 && f.maxX <= W - 4 && f.minY >= 50 && f.maxY <= H - 130
    }

    /// Wait (re-reading the frame) up to `timeout` s until the element is fully on screen.
    func waitOnScreen(_ el: XCUIElement, timeout: Double) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if fullyOnScreen(el) { return true }
            pause(0.7)
        } while Date() < end
        return fullyOnScreen(el)
    }

    /// Best effort: hide the UI-test runner's icon (long-press > Remove App > Remove from Home Screen) wherever it is
    /// (Home Screen page 1 or a later page). Runs before the recording starts. Skips with a log line on any problem;
    /// never fails the test. Always ends back on page 1 (Home press).
    func hideRunnerIcon(_ sb: XCUIApplication) {
        let runner = sb.icons.matching(NSPredicate(format: "label BEGINSWITH 'AppUITests'")).firstMatch
        guard runner.waitForExistence(timeout: 3) else { log("runner icon not found; leaving it"); return }
        var swipes = 0
        while !fullyOnScreen(runner) && swipes < 3 {
            log("runner icon frame \(runner.frame): paging to it")
            sb.swipeLeft(); swipes += 1; pause(1.5)
        }
        guard fullyOnScreen(runner) else {
            log("runner icon not reachable \(runner.frame); leaving it")
            XCUIDevice.shared.press(.home); pause(1); return
        }
        let f = runner.frame
        sbPt(f.midX, f.midY).press(forDuration: 1.3)
        pause(1)
        let remove = sb.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Remove App'")).firstMatch
        guard remove.waitForExistence(timeout: 3), tapIfOnScreen(remove, "'Remove App'") else {
            log("no 'Remove App' menu; leaving the runner icon"); XCUIDevice.shared.press(.home); pause(1); return
        }
        pause(1)
        let fromHome = sb.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Remove from Home Screen'")).firstMatch
        if fromHome.waitForExistence(timeout: 3), tapIfOnScreen(fromHome, "'Remove from Home Screen'") {
            log("runner icon removed from Home Screen")
        } else {
            log("no 'Remove from Home Screen' button; cancelling")
            let cancel = sb.buttons.matching(NSPredicate(format: "label ==[c] 'Cancel'")).firstMatch
            if cancel.exists { tapIfOnScreen(cancel, "Cancel") }
            XCUIDevice.shared.press(.home)
        }
        pause(1.5)
    }

    /// Last resort, still before "ready": page through the Home Screen for the Pixel Hunt icon, then press Home.
    func findOnHomePages(_ sb: XCUIApplication, _ icon: XCUIElement) -> Bool {
        for _ in 0..<3 { sb.swipeLeft(); pause(1.5); if fullyOnScreen(icon) { return true } }
        for _ in 0..<6 { sb.swipeRight(); pause(1.2); if fullyOnScreen(icon) { return true } }
        return fullyOnScreen(icon)
    }

    /// Fallback: Spotlight search (swipe down on the Home Screen), type the name, tap the app result.
    func openViaSearch(_ sb: XCUIApplication) -> Bool {
        XCUIDevice.shared.press(.home); pause(1.5)
        sbPt(W * 0.5, H * 0.45).press(forDuration: 0.05, thenDragTo: sbPt(W * 0.5, H * 0.75))
        pause(2)
        let field = sb.searchFields.firstMatch.exists ? sb.searchFields.firstMatch : sb.textFields.firstMatch
        if field.exists { tapIfOnScreen(field, "search field"); pause(0.5) }
        if field.exists && onScreen(field) { field.typeText("Pixel Hunt") } else { log("no usable search field; skipping typing") }
        pause(2.5)
        let res = sb.icons["Pixel Hunt"].exists ? sb.icons["Pixel Hunt"]
            : sb.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Pixel Hunt'")).firstMatch
        if res.waitForExistence(timeout: 4), tapIfOnScreen(res, "Pixel Hunt search result") {
            log("opened Pixel Hunt from search"); return true
        }
        log("search fallback did not find a tappable Pixel Hunt result")
        XCUIDevice.shared.press(.home); pause(1)
        return false
    }

    /// Fallback: App Library (keep swiping left past the last Home Screen page), tap the Pixel Hunt icon there.
    func openViaAppLibrary(_ sb: XCUIApplication) -> Bool {
        XCUIDevice.shared.press(.home); pause(1.5)
        for _ in 0..<6 {
            sb.swipeLeft(); pause(1.5)
            let ic = sb.icons["Pixel Hunt"]
            if ic.exists && onScreen(ic) && tapIfOnScreen(ic, "Pixel Hunt in App Library") { log("opened Pixel Hunt from App Library"); return true }
        }
        log("App Library fallback did not find Pixel Hunt")
        XCUIDevice.shared.press(.home)
        return false
    }

    /// Like tapButton but the fallback is an absolute point (points, 402x874 screen).
    @discardableResult
    func tapButtonAt(_ pred: String, _ pt: PHPoint, timeout: Double = 4) -> Bool {
        let b = btn(pred)
        if b.waitForExistence(timeout: timeout) {
            let f = b.frame
            if f.width > 0 && f.height > 0 && f.midY > 0 && f.midY < H && f.midX > 0 && f.midX < W {
                tapPt(f.midX, f.midY); log("tap [\(pred)] at \(Int(f.midX)),\(Int(f.midY))"); return true
            }
        }
        if pt.x >= 0 { tapPt(CGFloat(pt.x), CGFloat(pt.y)); log("tap [\(pred)] fallback \(Int(pt.x)),\(Int(pt.y))") }
        else { log("missing [\(pred)]") }
        return false
    }

    override func setUp() {
        continueAfterFailure = true
        Self.disableQuiescence()
    }

    func testReviewRecording() throws {
        executionTimeAllowance = 900
        t0 = Date()
        let screen = XCUIScreen.main.screenshot().image
        W = min(screen.size.width, screen.size.height); H = max(screen.size.width, screen.size.height)
        log("screen \(W)x\(H) scale \(screen.scale)")
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        // 0a. Not recorded: warm up. Launch the app once and terminate it, so the recorded launch is not the cold one
        //     (first web view start, caches). The recorded launch below is still a tap on the Home Screen icon.
        app.launch()
        pause(14)
        log("pre-warm launch done, state \(app.state.rawValue)")
        app.terminate()
        pause(1.5)

        // 0b. Not recorded: Home Screen page 1, runner icon removed (best effort), Pixel Hunt icon fully visible. No swiping
        //     unless the icon cannot be found otherwise.
        for _ in 0..<2 { XCUIDevice.shared.press(.home); pause(1.5) }
        hideRunnerIcon(sb)
        for _ in 0..<2 { XCUIDevice.shared.press(.home); pause(1.5) }
        let icon = sb.icons["Pixel Hunt"]
        _ = icon.waitForExistence(timeout: 10)
        var onHome = waitOnScreen(icon, timeout: 8)
        if !onHome {
            log("icon not on this page (frame \(icon.frame)); paging for it")
            onHome = findOnHomePages(sb, icon)
            if !onHome { XCUIDevice.shared.press(.home); pause(1.5); onHome = waitOnScreen(icon, timeout: 4) }
        }
        log("Pixel Hunt icon exists \(icon.exists) frame \(icon.frame) fullyOnScreen \(onHome)")
        pause(1)
        log("ready")
        FileManager.default.createFile(atPath: "/tmp/phrec_ready", contents: Data("1".utf8), attributes: nil)
        pause(3.5)   // run.sh starts recordVideo right now; ~1 s recorder start-up, then ~2 s of Home Screen before the tap

        // 1. Open Pixel Hunt by tapping its icon: Home Screen, else search, else App Library. Never app.launch().
        launchT = Date()
        var tapped = onHome && tapIfOnScreen(icon, "Pixel Hunt Home Screen icon")
        if tapped && !app.wait(for: .runningForeground, timeout: 12) { log("app not in foreground after Home Screen icon tap"); tapped = false }
        if !tapped { tapped = openViaSearch(sb); if tapped && !app.wait(for: .runningForeground, timeout: 12) { tapped = false } }
        if !tapped { tapped = openViaAppLibrary(sb); if tapped && !app.wait(for: .runningForeground, timeout: 12) { tapped = false } }
        if !tapped { XCTFail("Could not open Pixel Hunt by tapping its icon (Home Screen, search, App Library)"); return }
        log("app in foreground (budget clock starts: \(String(format: "%.1f", el()))s)")

        // 2. Daily reward (plain CLAIM, not CLAIM 2X) if it shows. The simulator can take 15-40 s to draw the first frame.
        var a = waitFor([.daily, .title, .game], timeout: 75, tag: "launch")
        if a?.scr == .daily {
            var tries = 0
            while tries < 4, let cur = look()?.a, cur.scr == .daily {
                let p = findClaim(cur)
                navViaApp = (tries % 2 == 1)
                tapAt(p ?? CLAIM_PT, "CLAIM [try \(tries + 1)]", found: p != nil)
                navViaApp = false
                tries += 1
                a = waitFor([.title, .game], timeout: 14, tag: "after CLAIM")
                if a?.scr == .title || a?.scr == .game { break }
            }
        }
        log("after daily: \(currentScreen().rawValue) at \(String(format: "%.0f", el()))s")
        pause(1.0)

        // 3. HOW TO PLAY for a few seconds, then close it with its X. Skipped when the launch already used up the budget.
        if el() < 85, currentScreen() == .title {
            let opened = tapUntil("HOW TO PLAY", want: { isPopup($0) }, tries: 2, wait: 5) { a in
                if let a = a, let p = findHowTo(a) { return (p, true) }
                return (self.HOWTO_PT, false)
            }
            if opened {
                pause(3.5)
                goToTitle(maxSeconds: 14, tag: "how to play")
            }
        }
        pause(0.8)

        // 4. PLAY (Auto Reload skipped; the run reloads by hand).
        var inGame = currentScreen() == .game
        if !inGame {
            if currentScreen() != .title { goToTitle(maxSeconds: 12, tag: "before PLAY") }
            inGame = tapUntil("PLAY", want: { $0 == .game }, tries: 3, wait: 8) { a in
                if let a = a, let p = findPlay(a) { return (p, true) }
                return (self.PLAY_PT, false)
            }
        }
        let gameStart = Date()
        log("gameplay begins at \(String(format: "%.0f", el()))s (in game: \(inGame))")
        pause(1.0)

        // 5. Play until the run ends: 50 s of play counted from the start of gameplay (not from launch), so a slow launch
        //    does not eat the gameplay. The run can also end earlier (OUT OF LUCK prompt).
        var huntEnd = HuntEnd.lost
        var shots = 0
        if inGame {
            (huntEnd, shots) = hunt(until: gameStart.addingTimeInterval(50))
        }
        log("hunt ended: \(huntEnd.rawValue), shots \(shots), at \(String(format: "%.0f", el()))s")

        // 6. Make sure the run is over: continue prompt -> NO THANKS; still playing -> pause menu > QUIT TO TITLE.
        for _ in 0..<3 {
            guard let cur = look()?.a else { pause(0.5); continue }
            if cur.scr == .cont {
                let p = findNoThanks(cur)
                tapAt(p ?? NOTHANKS_PT, "NO THANKS", found: p != nil)
                break
            } else if cur.scr == .game {
                quitRun(); pause(1.5)
            } else { break }
        }
        let rs = waitFor([.results, .title, .cont], timeout: 10, tag: "after run")
        if rs?.scr == .cont {
            let p = findNoThanks(rs!)
            tapAt(p ?? NOTHANKS_PT, "NO THANKS (late)", found: p != nil)
            _ = waitFor([.results, .title], timeout: 10, tag: "after NO THANKS")
        }
        let late = el() > 200
        if currentScreen() == .results { pause(late ? 2.5 : 5) }   // results (GAME OVER) for a few seconds

        // 7. Close the results, then UPGRADES and Credits from the title screen.
        goToTitle(maxSeconds: 16, tag: "results")
        pause(0.8)
        if currentScreen() == .title {
            let shown = tapUntil("UPGRADES", want: { isPopup($0) }, tries: 2, wait: 5) { a in
                if let a = a, let p = findUpgrades(a) { return (p, true) }
                return (self.UPGRADES_PT, false)
            }
            if shown { pause(late ? 2.5 : 3.5); goToTitle(maxSeconds: 14, tag: "upgrades") }
            pause(0.8)
        } else {
            log("not on the title screen (\(currentScreen().rawValue)); skipping UPGRADES")
        }
        if currentScreen() == .title {
            var attempt = 0
            let shown = tapUntil("Credits", want: { isPopup($0) }, tries: 3, wait: 4) { a in
                attempt += 1
                if attempt == 2 {   // accessibility fallback for the footer link
                    let l = self.app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Credits'")).firstMatch
                    if l.waitForExistence(timeout: 1.5), self.onScreen(l) { return (PHPoint(x: Double(l.frame.midX), y: Double(l.frame.midY)), true) }
                }
                if let a = a, let p = findCredits(a) { return (PHPoint(x: p.x, y: p.y + (attempt == 3 ? -8 : 0)), true) }
                return (self.CREDITS_PT, false)
            }
            if shown { pause(late ? 2.5 : 3.5); goToTitle(maxSeconds: 14, tag: "credits") }
            pause(1.5)
        } else {
            log("not on the title screen (\(currentScreen().rawValue)); skipping Credits")
        }
        log("done at \(String(format: "%.0f", el()))s after launch")
    }
}
