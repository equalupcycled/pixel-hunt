// App Review screen recording driver for Pixel Hunt (iOS, no ads / no IAP build).
// Runs in the iPhone Simulator on Codemagic (workflow ios-sim-recording) while `simctl io recordVideo` records.
// Plays the game like a person would: open it from its Home Screen icon, claim the daily reward (plain CLAIM),
// open HOW TO PLAY, start a run, aim at moving animals found from screenshots (leading them by their speed),
// pause/resume, let the run end, show the results briefly, then UPGRADES and Credits.
// Before recording: pre-warm launch + terminate (off camera), so the recorded launch from the icon is not the cold one.
// Before recording starts it hides the test-runner icon (Remove from Home Screen) and shows the Home Screen
// page with Pixel Hunt, then prints "PHREC ready" so run.sh starts recordVideo right then (no dead air).
import XCTest
import UIKit
import CoreGraphics
import ObjectiveC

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

    // ---- vision: find an animal in the sky from one small screenshot ----
    // Positions below (points, 402x874 iPhone) were measured on the build-6 recording frames.
    let CLAIM_PT = CGPoint(x: 183, y: 538)        // daily reward: plain CLAIM $N button
    let HOWTO_PT = CGPoint(x: 253, y: 740)        // title: HOW TO PLAY
    let PLAY_PT = CGPoint(x: 201, y: 518)         // title: PLAY
    let UPGRADES_PT = CGPoint(x: 138, y: 574)     // title: UPGRADES
    let CREDITS_PT = CGPoint(x: 266, y: 818)      // title footer: Credits
    let XCLOSE_PT = CGPoint(x: 376, y: 27)        // the X on Results / Upgrades / Credits
    let XHOW_PT = CGPoint(x: 376, y: 87)          // the X on How to Play (below the status bar / Dynamic Island)
    let PAUSE_PT = CGPoint(x: 375, y: 87)         // in-game pause button
    let RELOAD_PT = CGPoint(x: 330, y: 838)       // in-game RELOAD button
    let CONTINUE_PT = CGPoint(x: 201, y: 420)     // "OUT OF LUCK": CONTINUE THIS RUN (green)
    let NOTHANKS_PT = CGPoint(x: 201, y: 496)     // "OUT OF LUCK": NO THANKS (orange)

    struct Frame { let w: Int; let h: Int; let px: [UInt8]; let t: Date }
    let cell: CGFloat = 6

    func grab() -> Frame? {
        let t = Date()
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return nil }
        let w = Int(W / cell), h = Int(H / cell)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Frame(w: w, h: h, px: px, t: t) : nil
    }

    func pixel(_ f: Frame, _ pt: CGPoint) -> (Int, Int, Int) {
        let x = max(0, min(f.w - 1, Int(pt.x / cell))), y = max(0, min(f.h - 1, Int(pt.y / cell)))
        let i = (y * f.w + x) * 4
        return (Int(f.px[i]), Int(f.px[i+1]), Int(f.px[i+2]))
    }

    /// The "OUT OF LUCK" prompt has a green CONTINUE button above an orange NO THANKS button, mid-screen.
    /// Sampled at x=80 (left of the button text) on the build-6 frames: green (102,183,110), orange (214,73,27).
    func isContinuePrompt(_ f: Frame) -> Bool {
        let g = pixel(f, CGPoint(x: 80, y: 420)), o = pixel(f, CGPoint(x: 80, y: 496))
        return g.1 > 140 && g.1 > g.0 + 40 && g.1 > g.2 + 30 && o.0 > 170 && o.1 < 120 && o.2 < 80
    }

    // ---- screen recognition from the small screenshot (positions in points on the 402x874 screen) ----
    enum Scr: String { case daily, title, howto, game, cont, results, other }

    func isOrange(_ c: (Int, Int, Int)) -> Bool { c.0 > 170 && c.1 < 120 && c.2 < 80 }
    func isGreen(_ c: (Int, Int, Int)) -> Bool { c.1 > 140 && c.1 > c.0 + 40 && c.1 > c.2 + 30 }
    func isBlue(_ c: (Int, Int, Int)) -> Bool { c.2 > 140 && c.2 > c.0 + 40 }   // bright sky only: dimmed overlays are darker
    func isRed(_ c: (Int, Int, Int)) -> Bool { c.0 > 170 && c.1 < 90 && c.2 < 60 }

    /// Which screen is showing. Colours measured on the build 6 and build 7 recordings.
    func classify(_ f: Frame) -> Scr {
        if isGreen(pixel(f, CGPoint(x: 80, y: 420))) && isOrange(pixel(f, CGPoint(x: 80, y: 496))) { return .cont }
        if isOrange(pixel(f, CGPoint(x: 60, y: 160))) && isGreen(pixel(f, CGPoint(x: 60, y: 250))) { return .results }
        // build 9 layout: PLAY AGAIN at y~214, AUTO RELOAD at y~309 (panel sits lower than in build 6)
        if isOrange(pixel(f, CGPoint(x: 60, y: 214))) && isGreen(pixel(f, CGPoint(x: 60, y: 309))) { return .results }
        let skyBlue = isBlue(pixel(f, CGPoint(x: 370, y: 300))) || isBlue(pixel(f, CGPoint(x: 20, y: 450)))
        if isOrange(pixel(f, CGPoint(x: 60, y: 518))) {
            if skyBlue { return .title }
            return .daily   // CLAIM sits at y~511 or y~538 depending on the layout; (60,518) is on it in both
        }
        if isRed(pixel(f, CGPoint(x: 376, y: 80))) && !skyBlue { return .howto }   // top edge of the X, above the white glyph
        if skyBlue && isBlue(pixel(f, CGPoint(x: 60, y: 518))) { return .game }
        return .other
    }

    func currentScreen() -> Scr { guard let f = grab() else { return .other }; return classify(f) }

    /// Wait until the screen is one of `want`. Returns the screen seen, or .other on timeout.
    @discardableResult
    func waitFor(_ want: [Scr], timeout: Double) -> Scr {
        let end = Date().addingTimeInterval(timeout)
        var s = currentScreen()
        while !want.contains(s) && Date() < end { pause(0.3); s = currentScreen() }
        log("wait for \(want.map { $0.rawValue }.joined(separator: "/")) -> \(s.rawValue)")
        return s
    }

    /// Centre (points) of the red X close button, searched in the top-right corner (it sits at y~87 on How to Play and
    /// the daily popup, but at y~27 on Results/Upgrades/Credits). nil if not found.
    func findX(_ f: Frame) -> CGPoint? {
        var sx = 0, sy = 0, n = 0
        let x0 = Int(330 / cell)
        let y1 = min(f.h, Int(130 / cell))
        for y in 0..<y1 {
            for x in x0..<f.w {
                let i = (y * f.w + x) * 4
                if isRed((Int(f.px[i]), Int(f.px[i+1]), Int(f.px[i+2]))) { sx += x; sy += y; n += 1 }
            }
        }
        if n < 4 { return nil }
        return CGPoint(x: (CGFloat(sx) / CGFloat(n) + 0.5) * cell, y: (CGFloat(sy) / CGFloat(n) + 0.5) * cell)
    }

    /// Centre (points) of the largest orange button whose centre is inside the given box (points). nil if none.
    func findOrangeButton(_ f: Frame, x0: CGFloat, x1: CGFloat, y0: CGFloat, y1: CGFloat) -> CGPoint? {
        let cx0 = max(0, Int(x0 / cell)), cx1 = min(f.w, Int(x1 / cell))
        let cy0 = max(0, Int(y0 / cell)), cy1 = min(f.h, Int(y1 / cell))
        var seen = [Bool](repeating: false, count: f.w * f.h)
        func orangeAt(_ x: Int, _ y: Int) -> Bool {
            let i = (y * f.w + x) * 4
            return isOrange((Int(f.px[i]), Int(f.px[i+1]), Int(f.px[i+2])))
        }
        var best = 0
        var bestPt: CGPoint? = nil
        for y in cy0..<cy1 {
            for x in cx0..<cx1 where !seen[y * f.w + x] && orangeAt(x, y) {
                var stack = [(x, y)]
                seen[y * f.w + x] = true
                var n = 0, sx = 0, sy = 0
                var minx = x, maxx = x, miny = y, maxy = y
                while let (px, py) = stack.popLast() {
                    n += 1; sx += px; sy += py
                    minx = min(minx, px); maxx = max(maxx, px); miny = min(miny, py); maxy = max(maxy, py)
                    for (nx, ny) in [(px+1, py), (px-1, py), (px, py+1), (px, py-1)] {
                        if nx >= 0 && nx < f.w && ny >= 0 && ny < f.h && !seen[ny * f.w + nx] && orangeAt(nx, ny) {
                            seen[ny * f.w + nx] = true
                            stack.append((nx, ny))
                        }
                    }
                }
                let wpt = CGFloat(maxx - minx + 1) * cell, hpt = CGFloat(maxy - miny + 1) * cell
                if wpt >= 150 && hpt >= 25 && hpt <= 90 && n > best {
                    best = n
                    bestPt = CGPoint(x: (CGFloat(sx) / CGFloat(n) + 0.5) * cell, y: (CGFloat(sy) / CGFloat(n) + 0.5) * cell)
                }
            }
        }
        return bestPt
    }

    /// Tap the plain CLAIM button of the daily reward, located in the screenshot (its height differs between runs).
    func tapClaim() {
        if let f = grab(), let p = findOrangeButton(f, x0: 40, x1: 362, y0: 440, y1: 600) {
            tapPt(p.x, p.y); log("tap CLAIM (found) at \(Int(p.x)),\(Int(p.y))")
        } else {
            tapButtonAt("label BEGINSWITH 'CLAIM' AND NOT (label CONTAINS '2X')", CGPoint(x: 183, y: 520), timeout: 3)
        }
    }

    /// Tap the red X (found in the screenshot), falling back to `fallback`.
    func tapX(_ fallback: CGPoint, _ what: String) {
        if let f = grab(), let p = findX(f) { tapPt(p.x, p.y); log("tap X (\(what)) at \(Int(p.x)),\(Int(p.y))") }
        else { tapPt(fallback.x, fallback.y); log("tap X (\(what)) fallback \(Int(fallback.x)),\(Int(fallback.y))") }
    }

    /// Centroid (points) of the densest cluster of "animal coloured" pixels (not sky, cloud, text, ground) in the sky band.
    /// O(pixels): a coarse bucket histogram picks the densest 3x3 bucket neighbourhood, then a centroid of its pixels.
    func detect(_ f: Frame) -> CGPoint? {
        let y0 = Int(0.14 * CGFloat(f.h)), y1 = Int(0.71 * CGFloat(f.h))
        let B = 6, bw = f.w / B + 1, bh = f.h / B + 1
        var hist = [Int](repeating: 0, count: bw * bh)
        var total = 0
        for y in y0..<y1 {
            for x in 0..<f.w {
                let i = (y * f.w + x) * 4
                let r = Int(f.px[i]), g = Int(f.px[i+1]), b = Int(f.px[i+2])
                if b > r + 40 { continue }                 // blue sky (day, dusk, night)
                if r > 200 && g > 200 { continue }         // clouds, white text, muzzle flash, sun
                if CGFloat(x) * cell > 330 && CGFloat(y) * cell < 140 { continue }   // pause button
                hist[(y / B) * bw + x / B] += 1; total += 1
            }
        }
        if total < 5 || total > 1200 { return nil }         // nothing there, or a non-sky screen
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
        if best < 5 { return nil }
        var sx = 0, sy = 0, n = 0
        for y in max(y0, (bj - 1) * B)..<min(y1, (bj + 2) * B) {
            for x in max(0, (bi - 1) * B)..<min(f.w, (bi + 2) * B) {
                let i = (y * f.w + x) * 4
                let r = Int(f.px[i]), g = Int(f.px[i+1]), b = Int(f.px[i+2])
                if b > r + 40 || (r > 200 && g > 200) { continue }
                if CGFloat(x) * cell > 330 && CGFloat(y) * cell < 140 { continue }
                sx += x; sy += y; n += 1
            }
        }
        if n < 5 { return nil }
        return CGPoint(x: (CGFloat(sx) / CGFloat(n) + 0.5) * cell, y: (CGFloat(sy) / CGFloat(n) + 0.5) * cell)
    }

    /// Hunt for up to `seconds`: one small screenshot, one tap per cycle. The animal's velocity comes from the previous
    /// cycle's detection; the tap leads it by the measured screenshot+tap latency. RELOAD every second shot.
    /// Returns (shots, endedEarly): endedEarly is true as soon as the "OUT OF LUCK" prompt is on screen.
    func hunt(seconds: Double) -> (Int, Bool) {
        let end = Date().addingTimeInterval(seconds)
        var shots = 0, cycles = 0, seen = 0
        var tapDur = 0.35, grabDur = 0.5
        var last: (p: CGPoint, t: Date)? = nil
        while Date() < end {
            let tg = Date()
            guard let cur = grab() else { pause(0.1); continue }
            grabDur = 0.7 * grabDur + 0.3 * Date().timeIntervalSince(tg)
            cycles += 1
            let sc = classify(cur)
            if sc == .cont { log("continue prompt seen while hunting (shots \(shots))"); return (shots, true) }
            if sc != .game { log("hunt: screen is \(sc.rawValue), not shooting (shots \(shots))"); last = nil; continue }
            guard let p = detect(cur) else { last = nil; continue }
            seen += 1
            var target = p
            if let l = last {
                let dt = cur.t.timeIntervalSince(l.t)
                let dx = p.x - l.p.x, dy = p.y - l.p.y
                if dt > 0.08 && dt < 3.0 && abs(dx) < 260 && abs(dy) < 200 {
                    let lead = Date().timeIntervalSince(cur.t) + 0.8 * tapDur
                    target.x += max(-110, min(110, dx / CGFloat(dt) * CGFloat(lead)))
                    target.y += max(-70, min(70, dy / CGFloat(dt) * CGFloat(lead)))
                }
            }
            last = (p, cur.t)
            target.x = max(8, min(W - 8, target.x)); target.y = max(0.14 * H, min(0.74 * H, target.y))
            let ts = Date()
            tapPt(target.x, target.y); shots += 1
            tapDur = 0.7 * tapDur + 0.3 * min(1.0, Date().timeIntervalSince(ts))
            // The starting gun holds 1 shell, so reload after every shot (a no-op while the gun is full).
            tapPt(RELOAD_PT.x, RELOAD_PT.y)
            pause(0.9)   // reload takes a moment; shooting while reloading does nothing
        }
        log("hunt done: cycles \(cycles) seen \(seen) shots \(shots) grab \(String(format: "%.2f", grabDur))s tap \(String(format: "%.2f", tapDur))s")
        return (shots, false)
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
    func tapButtonAt(_ pred: String, _ pt: CGPoint, timeout: Double = 4) -> Bool {
        let b = btn(pred)
        if b.waitForExistence(timeout: timeout) {
            let f = b.frame
            if f.width > 0 && f.height > 0 && f.midY > 0 && f.midY < H && f.midX > 0 && f.midX < W {
                tapPt(f.midX, f.midY); log("tap [\(pred)] at \(Int(f.midX)),\(Int(f.midY))"); return true
            }
        }
        tapPt(pt.x, pt.y); log("tap [\(pred)] fallback \(Int(pt.x)),\(Int(pt.y))")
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
        var tapped = onHome && tapIfOnScreen(icon, "Pixel Hunt Home Screen icon")
        if tapped && !app.wait(for: .runningForeground, timeout: 12) { log("app not in foreground after Home Screen icon tap"); tapped = false }
        if !tapped { tapped = openViaSearch(sb); if tapped && !app.wait(for: .runningForeground, timeout: 12) { tapped = false } }
        if !tapped { tapped = openViaAppLibrary(sb); if tapped && !app.wait(for: .runningForeground, timeout: 12) { tapped = false } }
        if !tapped { XCTFail("Could not open Pixel Hunt by tapping its icon (Home Screen, search, App Library)"); return }
        log("app in foreground")

        // 2. Wait for the daily reward (or the title), then plain CLAIM (not CLAIM 2X). Verified by screenshot.
        var sc = waitFor([.daily, .title], timeout: 45)
        if sc == .daily {
            tapClaim()
            pause(1.5)
            // The claim can be slow to show (build 9: ~26 s, with a GPU-process restart that blanked the screen).
            // Wait for the title, and tap CLAIM again ONLY while the daily popup is still showing. Never tap blindly:
            // on the title screen the CLAIM position is on the PLAY button.
            sc = waitFor([.title, .game], timeout: 30)
            for _ in 0..<2 where sc != .title && sc != .game {
                if currentScreen() == .daily {
                    tapClaim(); log("tap CLAIM again")
                } else {
                    log("screen is \(currentScreen().rawValue) after CLAIM; waiting")
                }
                sc = waitFor([.title, .game], timeout: 20)
            }
        }
        pause(1.5)

        // 3. HOW TO PLAY for a few seconds, then close it with its X (found in the screenshot).
        if currentScreen() == .title {
            tapPt(HOWTO_PT.x, HOWTO_PT.y); log("tap HOW TO PLAY")
            if waitFor([.howto], timeout: 8) == .howto {
                pause(4.5)
                tapX(XHOW_PT, "how to play")
                waitFor([.title], timeout: 8)
            }
        }
        pause(1)

        // 4. PLAY (Auto Reload skipped; the run reloads by hand). Only if the title screen is showing.
        for attempt in 0..<3 {
            let s = currentScreen()
            if s == .game { break }
            if s == .howto { tapX(XHOW_PT, "how to play still open"); waitFor([.title], timeout: 6); continue }
            if s == .title { tapPt(PLAY_PT.x, PLAY_PT.y); log("tap PLAY") }
            if waitFor([.game], timeout: 8) == .game { break }
            log("PLAY attempt \(attempt) did not reach gameplay")
        }
        pause(1.5)

        // 5. Play: hunt until the run ends (the "OUT OF LUCK" prompt), at most 60 s.
        let (shots, endedHunt) = hunt(seconds: 60)
        var ended = endedHunt
        log("total shots \(shots) ended \(ended)")

        // 6. Stop shooting so animals get away and the run ends; decline the continue right away (by coordinate).
        let deadline = Date().addingTimeInterval(45)
        while !ended && Date() < deadline {
            if currentScreen() == .cont { ended = true } else { pause(0.3) }
        }
        log("run ended: \(ended)")
        if currentScreen() == .cont {
            tapPt(NOTHANKS_PT.x, NOTHANKS_PT.y); log("tap NO THANKS")
        }
        let rs = waitFor([.results], timeout: 10)
        // results (GAME OVER) for about 5 s
        pause(rs == .results ? 5 : 2)

        // 7. Close the results, then UPGRADES and Credits from the title screen.
        if currentScreen() == .results {
            tapX(XCLOSE_PT, "results")
            waitFor([.title], timeout: 8)
            if currentScreen() == .results { tapX(XCLOSE_PT, "results again"); waitFor([.title], timeout: 8) }
        }
        pause(1)
        if currentScreen() == .title {
            tapPt(UPGRADES_PT.x, UPGRADES_PT.y); log("tap UPGRADES")
            pause(4)
            tapX(XCLOSE_PT, "upgrades")
            waitFor([.title], timeout: 6)
            pause(1.5)
            tapPt(CREDITS_PT.x, CREDITS_PT.y); log("tap Credits")
            pause(4)
            tapX(XCLOSE_PT, "credits")
            pause(2)
        } else {
            log("not on the title screen (\(currentScreen().rawValue)); skipping UPGRADES and Credits")
        }
        log("done")
    }
}
