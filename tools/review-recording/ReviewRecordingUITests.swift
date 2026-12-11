// App Review screen recording driver for Pixel Hunt (iOS, no ads / no IAP build).
// Runs in the iPhone Simulator on Codemagic (workflow ios-sim-recording) while `simctl io recordVideo` records.
// Plays the game like a person would: open it from its Home Screen icon, claim the daily reward (plain CLAIM),
// open HOW TO PLAY, start a run, aim at moving animals found from screenshots (leading them by their speed),
// pause/resume, let the run end, show the results briefly, then UPGRADES and Credits.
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

    // ---- vision: find a moving animal in the sky from two screenshots ----
    struct Frame { let w: Int; let h: Int; let px: [UInt8]; let t: Date }
    let cell: CGFloat = 4

    func grab() -> Frame? {
        let t = Date()
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return nil }
        let w = Int(W / cell), h = Int(H / cell)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = px.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? Frame(w: w, h: h, px: px, t: t) : nil
    }

    /// Centroid (points) of the biggest cluster of pixels that changed between a and b and are not sky/cloud in `cur`.
    func blob(_ a: Frame, _ b: Frame, cur: Frame) -> CGPoint? {
        let y0 = Int(0.12 * CGFloat(a.h)), y1 = Int(0.80 * CGFloat(a.h))
        var xs: [Int] = [], ys: [Int] = []
        for y in y0..<y1 {
            for x in 0..<a.w {
                let i = (y * a.w + x) * 4
                let d = abs(Int(a.px[i]) - Int(b.px[i])) + abs(Int(a.px[i+1]) - Int(b.px[i+1])) + abs(Int(a.px[i+2]) - Int(b.px[i+2]))
                if d <= 60 { continue }
                let r = Int(cur.px[i]), g = Int(cur.px[i+1]), bl = Int(cur.px[i+2])
                if bl > r + 40 { continue }                 // sky
                if r > 190 && g > 190 && bl > 120 { continue } // cloud / white text / muzzle flash
                xs.append(x); ys.append(y)
            }
        }
        if xs.count < 3 { return nil }
        var best = (0, 0, 0)
        for i in 0..<xs.count {
            var n = 0
            for j in 0..<xs.count where abs(xs[j] - xs[i]) < 8 && abs(ys[j] - ys[i]) < 8 { n += 1 }
            if n > best.0 { best = (n, xs[i], ys[i]) }
        }
        if best.0 < 3 { return nil }
        var sx = 0, sy = 0, n = 0
        for j in 0..<xs.count where abs(xs[j] - best.1) < 10 && abs(ys[j] - best.2) < 10 { sx += xs[j]; sy += ys[j]; n += 1 }
        return CGPoint(x: (CGFloat(sx) / CGFloat(n) + 0.5) * cell, y: (CGFloat(sy) / CGFloat(n) + 0.5) * cell)
    }

    /// Hunt for `seconds`: one screenshot per shot; the animal's position in the newest frame plus its velocity
    /// (from the previous frame) is led by the measured screenshot+tap latency. Taps RELOAD every few shots.
    func hunt(seconds: Double) -> Int {
        let end = Date().addingTimeInterval(seconds)
        var shots = 0, tapDur = 0.35
        var prev: Frame? = nil
        while Date() < end {
            guard let cur = grab() else { pause(0.1); continue }
            guard let p = prev else { prev = cur; continue }
            prev = cur
            guard let pc = blob(p, cur, cur: cur) else { continue }
            var target = pc
            if let pp = blob(cur, p, cur: p) {
                let dt = max(0.05, cur.t.timeIntervalSince(p.t))
                let dx = pc.x - pp.x, dy = pc.y - pp.y
                if abs(dx) < 120 && abs(dy) < 120 {
                    let lead = Date().timeIntervalSince(cur.t) + 0.8 * tapDur
                    target.x += max(-90, min(90, dx / CGFloat(dt) * CGFloat(lead)))
                    target.y += max(-60, min(60, dy / CGFloat(dt) * CGFloat(lead)))
                }
            }
            target.x = max(8, min(W - 8, target.x)); target.y = max(0.12 * H, min(0.80 * H, target.y))
            let ts = Date()
            tapPt(target.x, target.y); shots += 1
            tapDur = 0.7 * tapDur + 0.3 * min(1.0, Date().timeIntervalSince(ts))
            if shots % 2 == 0 { tapPt(0.82 * W, 0.957 * H) }   // RELOAD button (no-op when the gun is full)
            prev = nil       // the shot flash and crosshair change the frame: start a fresh pair
            pause(0.15)
        }
        return shots
    }

    /// Best effort: hide the UI-test runner's icon (long-press > Remove App > Remove from Home Screen).
    /// Every step is skipped with a log line if the element is missing or off screen; never fails the test.
    func hideRunnerIcon(_ sb: XCUIApplication) {
        let runner = sb.icons.matching(NSPredicate(format: "label BEGINSWITH 'AppUITests'")).firstMatch
        guard runner.waitForExistence(timeout: 3) else { log("runner icon not found; leaving it"); return }
        guard onScreen(runner) else { log("runner icon off screen \(runner.frame); leaving it"); return }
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

    /// Look for the Pixel Hunt icon on the Home Screen pages (swipe left, then right). Returns true if it is on screen.
    func findOnHomePages(_ sb: XCUIApplication, _ icon: XCUIElement) -> Bool {
        if onScreen(icon) { return true }
        for _ in 0..<3 { sb.swipeLeft(); pause(1.5); if onScreen(icon) { return true } }
        for _ in 0..<6 { sb.swipeRight(); pause(1.2); if onScreen(icon) { return true } }
        return onScreen(icon)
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

    override func setUp() {
        continueAfterFailure = true
        Self.disableQuiescence()
    }

    func testReviewRecording() throws {
        executionTimeAllowance = 600
        t0 = Date()
        let screen = XCUIScreen.main.screenshot().image
        W = min(screen.size.width, screen.size.height); H = max(screen.size.width, screen.size.height)
        log("screen \(W)x\(H) scale \(screen.scale)")

        // 0. Not recorded yet: settle on Home Screen page 1, hide the runner icon, find the Pixel Hunt icon.
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<2 { XCUIDevice.shared.press(.home); pause(1.5) }
        hideRunnerIcon(sb)
        for _ in 0..<2 { XCUIDevice.shared.press(.home); pause(1.5) }
        let icon = sb.icons["Pixel Hunt"]
        _ = icon.waitForExistence(timeout: 10)
        let onHome = findOnHomePages(sb, icon)
        log("Pixel Hunt icon exists \(icon.exists) onScreen \(onHome)")
        log("ready")
        FileManager.default.createFile(atPath: "/tmp/phrec_ready", contents: Data("1".utf8), attributes: nil)
        pause(6)   // run.sh starts recordVideo now; the video opens on the Home Screen

        // 1. Open Pixel Hunt by tapping its icon: Home Screen, else search, else App Library. Never app.launch().
        var tapped = onHome && tapIfOnScreen(icon, "Pixel Hunt Home Screen icon")
        if tapped && !app.wait(for: .runningForeground, timeout: 12) { log("app not in foreground after Home Screen icon tap"); tapped = false }
        if !tapped { tapped = openViaSearch(sb); if tapped && !app.wait(for: .runningForeground, timeout: 12) { tapped = false } }
        if !tapped { tapped = openViaAppLibrary(sb); if tapped && !app.wait(for: .runningForeground, timeout: 12) { tapped = false } }
        if !tapped { XCTFail("Could not open Pixel Hunt by tapping its icon (Home Screen, search, App Library)"); return }
        pause(6)   // launch screen + web view load
        // 2. Daily reward: plain CLAIM (not the 2X button).
        tapButton("label BEGINSWITH 'CLAIM $'", 0.46, 0.58, timeout: 6)
        pause(2.5)

        // 3. HOW TO PLAY, then close it.
        if tapButton("label CONTAINS 'HOW TO PLAY'", 0.534, 0.839) {
            pause(4)
            tapButton("label == 'Close'", 0.93, 0.06)
            pause(1.5)
        }

        // 4. Free Auto Reload boost (no ad in this build), then PLAY.
        tapButton("label CONTAINS 'AUTO RELOAD'", 0.5, 0.71)
        pause(2)
        tapButton("label == 'PLAY'", 0.5, 0.592)
        pause(2)

        // 5. Play: hunt, show the pause menu briefly, hunt again.
        var shots = hunt(seconds: 28)
        log("shots so far \(shots)")
        if tapButton("label == 'Pause'", 0.93, 0.12, timeout: 2) {
            pause(2.5)
            tapButton("label == 'RESUME'", 0.5, 0.45)
            pause(1)
        }
        shots += hunt(seconds: 28)
        log("total shots \(shots)")

        // 6. Stop shooting so three animals get away and the run ends; decline the continue right away.
        let deadline = Date().addingTimeInterval(90)
        var ended = false
        while Date() < deadline {
            pause(1)
            if exists("label BEGINSWITH 'NO THANKS'") || exists("label == 'PLAY AGAIN'") { ended = true; break }
        }
        log("run ended: \(ended)")
        if exists("label BEGINSWITH 'NO THANKS'") { tapButton("label BEGINSWITH 'NO THANKS'"); }
        if btn("label == 'SAVE SCORE'").waitForExistence(timeout: 2) { tapButton("label == 'SAVE SCORE'") }
        pause(5)   // results screen, briefly

        // 7. Close the results, then UPGRADES and Credits from the title screen.
        tapButton("label == 'Close'", 0.93, 0.03, timeout: 3)
        pause(2)
        if tapButton("label == 'UPGRADES'", 0.34, 0.66, timeout: 3) {
            pause(4)
            tapButton("label == 'Close'", 0.93, 0.06)
            pause(2)
        }
        if tapButton("label == 'Credits'", 0.661, 0.925, timeout: 3) {
            pause(4)
            tapButton("label == 'Close'", 0.93, 0.06)
        }
        pause(2)
        log("done")
    }
}
