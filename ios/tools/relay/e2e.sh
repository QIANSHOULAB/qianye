#!/bin/bash
# quick388：只在这个临时分支上用。看 iOS 26 SDK 里翻译、认字四个角、粘贴按钮长什么样；画一张歪 3 度的图试认一遍，看四个角准不准。
set -u
SDK=$(xcrun --sdk iphoneos --show-sdk-path); echo "SDK=$SDK"
F="$SDK/System/Library/Frameworks"
si() { find "$F/$1.framework" -name "*.swiftinterface" 2>/dev/null | grep -E "arm64e?-apple-ios\.swiftinterface$" | head -1; }
block() { awk -v key="$2" 'index($0,key){p=1;d=0} p{print; o=gsub(/\{/,"{"); c=gsub(/\}/,"}"); d+=o-c; if(d<=0 && (o>0||c>0)){p=0; n++; if(n>=3) exit}}' "$1" | head -90; }
T=$(si Translation); echo "=== Translation $T"
for k in 'class TranslationSession' 'struct TranslationSession' 'extension Translation.TranslationSession' 'class LanguageAvailability' 'struct TranslationError' 'func translationTask'; do echo "--- $k"; block "$T" "$k"; done
grep -n "installedSource" "$T" | head
V=$(si Vision); echo "=== Vision $V"
for k in 'struct RecognizedTextObservation' 'protocol QuadrilateralProviding' 'protocol BoundingBoxProviding' 'struct NormalizedPoint' 'struct Text :' 'struct Text:'; do echo "--- $k"; block "$V" "$k"; done
grep -n "RecognizedTextObservation" "$V" | head -40
S=$(find "$SDK/System/Library/Frameworks/_PasteButton_SwiftUI.framework" "$F/SwiftUI.framework" "$F/SwiftUICore.framework" -name "*.swiftinterface" 2>/dev/null | grep -E "arm64e?-apple-ios\.swiftinterface$")
echo "=== PasteButton $S"
for s in $S; do grep -n "struct PasteButton" -A 30 "$s" | head -50; done

mkdir -p /tmp/q388 && cd /tmp/q388
cat > probe.swift <<'EOF'
import Foundation
import AppKit
import Vision

func sheet(_ degrees: CGFloat) -> CGImage {
    let w = 1200, h = 900
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.92, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.translateBy(x: 600, y: 450); ctx.rotate(by: degrees * .pi / 180); ctx.translateBy(x: -600, y: -450)
    let g = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let rows = ["O1234 (BRACKET LH OP10)", "T5 M06 (12MM EM ROUGH OD)", "G54 G90 G0 X-25.0 Y0 S4500 M03", "T8 M06 (8.5 DRILL ID)", "G81 Z-22.0 R2.0 F350", "CHECK TOOL WEAR EVERY 20 PCS"]
    for (n, r) in rows.enumerated() {
        (r as NSString).draw(at: NSPoint(x: 90, y: 760 - n * 110), withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 40, weight: .medium), .foregroundColor: NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()!
}

for d in [0.0, 3.0, -4.0] {
    var req = RecognizeDocumentsRequest()
    req.textRecognitionOptions.recognitionLanguages = [Locale.Language(identifier: "zh-Hans"), Locale.Language(identifier: "en-US")]
    req.textRecognitionOptions.useLanguageCorrection = true
    let t0 = Date()
    let obs = try await req.perform(on: sheet(CGFloat(d)))
    print("==== 歪 \(d) 度，\(Date().timeIntervalSince(t0)) 秒，文档 \(obs.count) 个")
    guard let doc = obs.first?.document else { continue }
    for l in doc.text.lines {
        let b = l.boundingBox.cgRect
        print(l.topCandidates(1).first?.string ?? "-", "框", b.minX, b.minY, b.width, b.height, "角", l.topLeft, l.topRight, l.bottomRight, l.bottomLeft)
    }
}
EOF
swiftc -o probe probe.swift 2>&1 | head -60
[ -x probe ] && ./probe
exit 0
