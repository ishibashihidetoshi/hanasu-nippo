// App Store 用：撮ったスクリーンショットから、見出しなし（no_headline）と見出しあり（with_headline）の画像を作る。
// どちらも 1320×2868、透明の部分なし（App Store Connect は透明を含む画像を受け付けないため）
//   swift integration_test/frame_screenshots.swift <raw のフォルダ> <出力フォルダ>
import AppKit
import CoreText

let args = CommandLine.arguments
let (src, dst) = (URL(fileURLWithPath: args[1]), URL(fileURLWithPath: args[2]))
for d in ["no_headline", "with_headline"] {
  try FileManager.default.createDirectory(at: dst.appendingPathComponent(d), withIntermediateDirectories: true)
}
let font = URL(fileURLWithPath: "assets/fonts/ZenKakuGothicNew-Bold.ttf")
CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)

let headlines: [(String, String, String)] = [
  ("1_home", "仕事終わりに、話すだけ", "メモも入力もいりません"),
  ("2_recording", "60秒ほど話せば、OK", "話す順番の目安も出ます"),
  ("3_report", "AIが、日報の形に整理", "違うところは、すぐ直せます"),
  ("4_list", "売上も予定も、ひと目で", "月ごとの合計も自動で"),
  ("5_guide", "ログインなしで、すぐ使える", "日報は PDF・CSV で書き出せます"),
]
let (W, H) = (1320.0, 2868.0)
let navy = NSColor(red: 0x17 / 255, green: 0x50 / 255, blue: 0x7F / 255, alpha: 1)

func draw(_ text: String, size: CGFloat, color: NSColor, y: CGFloat) {
  let p = NSMutableParagraphStyle(); p.alignment = .center
  let a: [NSAttributedString.Key: Any] = [.font: NSFont(name: "ZenKakuGothicNew-Bold", size: size)!, .foregroundColor: color, .paragraphStyle: p]
  NSAttributedString(string: text, attributes: a).draw(in: NSRect(x: 40, y: y, width: W - 80, height: size * 1.5))
}

func canvas() -> CGContext {
  let c = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
  return c
}

func save(_ c: CGContext, _ dir: String, _ name: String) {
  NSGraphicsContext.current = nil
  let url = dst.appendingPathComponent("\(dir)/\(name).png") as CFURL
  let d = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(d, c.makeImage()!, nil)
  CGImageDestinationFinalize(d)
}

for (name, title, sub) in headlines {
  let shot = NSImage(contentsOf: src.appendingPathComponent("\(name).png"))!
  let plain = canvas()
  NSColor.white.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
  shot.draw(in: NSRect(x: 0, y: 0, width: W, height: H))
  save(plain, "no_headline", name)

  let rep = canvas()
  NSColor(red: 0.93, green: 0.95, blue: 0.97, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
  draw(title, size: 92, color: navy, y: H - 260)
  draw(sub, size: 52, color: NSColor(white: 0.35, alpha: 1), y: H - 370)
  let h = H - 520, w = W * h / H, r = NSRect(x: (W - w) / 2, y: 60, width: w, height: h)
  let clip = NSBezierPath(roundedRect: r, xRadius: 56, yRadius: 56)
  NSGraphicsContext.saveGraphicsState(); clip.addClip(); shot.draw(in: r); NSGraphicsContext.restoreGraphicsState()
  NSColor(white: 0.8, alpha: 1).setStroke(); clip.lineWidth = 4; clip.stroke()
  save(rep, "with_headline", name)
}
