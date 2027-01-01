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
use() { top -l 3 -s 4 -pid "$pid" -stats cpu,mem | tail -1 | sed "s/^/use, $1: /"; }
use "running"
sample "$pid" 4 -mayDie > t/sample.txt 2>/dev/null; sed -n '/Sort by top of stack/,/Binary Images/p' t/sample.txt | head -25; sed -n '/Call graph/,/Total number/p' t/sample.txt | grep -E "^ {0,40}[+!:| ]*[0-9]+ " | head -90 > shots/sample.txt
t/go hover; shot hover
t/go hold; shot hold
t/go release; shot release
t/go click "769 0 38 30" 0.5 0.5; sleep 2; shot menu; t/go escape; sleep 1
open "$app"; sleep 3; shot settings; echo "settings window: $(t/go window 0)"
for p in 0.3 0.5 0.7 0.9; do t/go click "$(t/go window 0)" $p 0.09; sleep 1; shot "page-$p"; done
t/go close; sleep 1
# a window over the whole screen: it has to sleep
cat > t/cover.swift <<'C'
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSScreen.screens[0].frame, styleMask: .borderless, backing: .buffered, defer: false)
w.backgroundColor = .gray; w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); DispatchQueue.main.asyncAfter(deadline: .now() + 14) { exit(0) }; app.run()
C
swiftc t/cover.swift -o t/cover; t/cover & sleep 2; use "covered by a window"; wait; sleep 2; use "uncovered again"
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
