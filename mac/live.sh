#!/bin/bash
# Runs the finished app on this Mac's desktop for a moment and takes pictures, for the build machine.
[ -n "$CI" ] || { echo "This moves the mouse, closes apps and replaces the installed copy: for the build machine only"; exit 1; }
cd "$(dirname "$0")/../build/mac" || exit 1
mkdir -p shots t; rm -rf "/Applications/Particle Wallpaper.app"
ditto -x -k Particle-Wallpaper-Mac.zip t && ditto "t/Particle Wallpaper.app" "/Applications/Particle Wallpaper.app"
id=io.github.lesterbark.particle-wallpaper
cat > t/go.swift <<'S'
import AppKit
let a = CommandLine.arguments, b = CGDisplayBounds(CGMainDisplayID())
func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: b.width * x, y: b.height * y) }
func post(_ t: CGEventType, _ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
switch a[1] {
case "hover": for i in 0..<180 { CGWarpMouseCursorPosition(at(0.5 + 0.08 * sin(Double(i) / 9), 0.5)); usleep(16000) }
case "hold": post(.leftMouseDown, at(0.5, 0.5)); sleep(3)
case "release": post(.leftMouseUp, at(0.5, 0.5)); usleep(300000)
case "click":
    let r = a[2].split(separator: " ").map { Double($0)! }, p = CGPoint(x: r[0] + r[2] * Double(a[3])!, y: r[1] + r[3] * Double(a[4])!)
    CGWarpMouseCursorPosition(p); usleep(200000); post(.leftMouseDown, p); usleep(80000); post(.leftMouseUp, p)
case "escape", "close":
    let k: CGKeyCode = a[1] == "close" ? 13 : 53
    for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: k, keyDown: d)!; if k == 13 { e.flags = .maskCommand }; e.post(tap: .cghidEventTap) }
case "window":
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] where w[kCGWindowOwnerName as String] as? String == "Particle Wallpaper" && w[kCGWindowLayer as String] as? Int == Int(a[2]) {
        let b = w[kCGWindowBounds as String] as! [String: Any]; print(b["X"]!, b["Y"]!, b["Width"]!, b["Height"]!); break
    }
case "owner":
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] where w[kCGWindowOwnerName as String] as? String == a[2] && (w[kCGWindowLayer as String] as! Int) < 20 {
        let b = w[kCGWindowBounds as String] as! [String: Any]; print(b["X"]!, b["Y"]!, b["Width"]!, b["Height"]!); break
    }
case "scroll":
    let r = a[2].split(separator: " ").map { Double($0)! }; CGWarpMouseCursorPosition(CGPoint(x: r[0] + r[2] * 0.7, y: r[1] + r[3] * 0.6)); usleep(200000)
    for _ in 0..<40 { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -200, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap); usleep(20000) }
case "list":
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]] { print(w[kCGWindowLayer as String]!, w[kCGWindowOwnerName as String] ?? "?", (w[kCGWindowBounds as String] as! [String: Any]).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")) }
default: break
}
S
swiftc -O t/go.swift -o t/go
shot() { screencapture -x "shots/live-$1.png" && echo "picture: $1"; }
app="/Applications/Particle Wallpaper.app"
xattr -cr "$app"; open "$app"; sleep 5; shot welcome
t/go click "$(t/go window 8)" 0.13 0.79; sleep 1; shot ticked              # start with the Mac: on
t/go click "$(t/go window 8)" 0.5 0.9; sleep 7; shot desktop
echo "welcomed: $(defaults read $id Welcomed)"
pid=$(pgrep -x "Particle Wallpaper"); echo "running: ${pid:-NO}"
secs() { ps -o time= -p "$1" | awk -F: '{ t = 0; for (i = 1; i <= NF; i++) t = t * 60 + $i; print t }'; }
use() {     # processor time over 10 seconds, in percent of one core: this app, and the system's own drawing
    local ws a b c d; ws=$(pgrep -x WindowServer); a=$(secs "$pid"); c=$(secs "$ws"); sleep 10; b=$(secs "$pid"); d=$(secs "$ws")
    echo "use, $1: $(echo "($b - $a) * 10" | bc)%   WindowServer $(echo "($d - $c) * 10" | bc)%"
}
restart() { pkill -x "Particle Wallpaper"; sleep 1; open "$app"; sleep 5; pid=$(pgrep -x "Particle Wallpaper"); }
use "running"
sample "$pid" 4 -mayDie > t/sample.txt 2>/dev/null; cp t/sample.txt shots/sample.txt
# record the screen: how many different pictures a second?
cat > t/fps.swift <<'F'
import AppKit
import ScreenCaptureKit
final class Out: NSObject, SCStreamOutput {
    var times: [Double] = [], last = 0
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard let i = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              i[.status] as? Int == SCFrameStatus.complete.rawValue, let p = b.imageBuffer, let at = i[.displayTime] as? UInt64 else { return }
        CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        let n = CVPixelBufferGetBytesPerRow(p) * CVPixelBufferGetHeight(p); var h = Hasher()
        h.combine(bytes: UnsafeRawBufferPointer(start: CVPixelBufferGetBaseAddress(p), count: n)); let v = h.finalize()
        if v != last { last = v; var tb = mach_timebase_info(); mach_timebase_info(&tb); times.append(Double(at) * Double(tb.numer) / Double(tb.denom) / 1e6) }
    }
}
let o = Out()
Task {
    do {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true), d = c.displays[0]
        let f = SCStreamConfiguration(); f.width = 512; f.height = 384; f.minimumFrameInterval = CMTime(value: 1, timescale: 120); f.queueDepth = 8; f.showsCursor = false
        let s = SCStream(filter: SCContentFilter(display: d, excludingWindows: []), configuration: f, delegate: nil)
        try s.addStreamOutput(o, type: .screen, sampleHandlerQueue: DispatchQueue(label: "q"))
        try await s.startCapture(); try await Task.sleep(nanoseconds: 8_000_000_000); try await s.stopCapture()
        let t = Array(o.times.dropFirst(30)), g = zip(t.dropFirst(), t).map { $0 - $1 }
        func share(_ a: Double, _ b: Double) -> Int { Int((Double(g.filter { $0 >= a && $0 < b }.count) / Double(max(g.count, 1)) * 100).rounded()) }
        print(String(format: "shown: %.1f different pictures a second; gaps: 12-21 ms %d%%, 21-38 ms %d%%, longer %d%%, shorter %d%%", Double(g.count) / (t.last! - t[0]) * 1000, share(12, 21), share(21, 38), share(38, 1e9), share(-1, 12)))
    } catch { print("shown: error \(error)") }
    exit(0)
}
NSApplication.shared.setActivationPolicy(.accessory); NSApplication.shared.run()
F
swiftc -O t/fps.swift -o t/fps; t/fps
defaults write $id "Smooth motion" -bool false; restart; use "smooth motion off"
defaults write $id "Smooth motion" -bool true; defaults write $id Membranes -bool true; restart; use "membranes on"
defaults write $id Membranes -bool false; restart
if [ -n "${OLD:-}" ]; then      # a released version, for comparison
    curl -sL -o t/old.zip "$OLD"; mkdir -p t/old; ditto -x -k t/old.zip t/old; pkill -x "Particle Wallpaper"; sleep 1
    open "t/old/Particle Wallpaper.app"; sleep 6; pid=$(pgrep -x "Particle Wallpaper"); use "OLD VERSION"; t/fps; restart; use "running again"
fi
t/go hover; shot hover
t/go hold; shot hold
t/go release; shot release
t/go click "769 0 38 30" 0.5 0.5; sleep 2; shot menu; for i in 1 2 3; do t/go escape; sleep 1; done
slots() { t/go click "769 0 38 30" 0.5 0.5; sleep 2; t/go click "740 180 60 20" 0.5 0.5; sleep 2; shot "$1"; for i in 1 2 3; do t/go escape; sleep 1; done; }
slots slots-custom
t/go click "769 0 38 30" 0.5 0.5; sleep 2; t/go click "760 121 100 20" 0.5 0.5; sleep 2; slots slots-random
t/go click "769 0 38 30" 0.5 0.5; sleep 2; t/go click "760 145 60 20" 0.5 0.5; sleep 2; slots slots-back
open "$app"; sleep 3; shot settings; echo "settings window: $(t/go window 0)"
for p in 0.3 0.5 0.7 0.9; do t/go click "$(t/go window 0)" $p 0.09; sleep 1; shot "page-$p"; done
t/go close; sleep 1
# a window over the whole screen: it has to sleep
cat > t/cover.swift <<'C'
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.regular)
let big = CommandLine.arguments.count > 1, w = NSWindow(contentRect: big ? NSScreen.screens[0].visibleFrame.insetBy(dx: 8, dy: 8) : NSScreen.screens[0].frame, styleMask: .borderless, backing: .buffered, defer: false)
w.backgroundColor = .gray; w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); DispatchQueue.main.asyncAfter(deadline: .now() + 16) { exit(0) }; app.run()
C
swiftc t/cover.swift -o t/cover; t/cover & sleep 2; use "covered by a window"; wait; t/cover max & sleep 2; use "maximized window, dock showing"; wait; sleep 2; use "uncovered again"
ls ~/Library/Application\ Support/Particle\ Wallpaper
open -a TextEdit; open -a "System Settings"; sleep 5
pgrep -x "Particle Wallpaper" >/dev/null && echo "still running: ok" || { echo "FAIL: it stopped"; ls ~/Library/Logs/DiagnosticReports; exit 1; }
# what someone sees who downloaded it
pkill -x "Particle Wallpaper"; pkill -x TextEdit; sleep 1; spctl --status
mkdir -p t/dl && ditto -x -k Particle-Wallpaper-Mac.zip t/dl
xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;$(uuidgen)" "t/dl/Particle Wallpaper.app"
spctl -a -vv "t/dl/Particle Wallpaper.app"
rm -rf "$app"; mv "t/dl/Particle Wallpaper.app" /Applications/; (open "$app" &) ; sleep 6; shot warning
t/go click "$(t/go owner CoreServicesUIAgent)" 0.5 0.9; sleep 1
open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"; sleep 6; b=$(t/go owner "System Settings"); t/go scroll "$b"; sleep 2; shot privacy
true
