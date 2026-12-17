import AppKit
import Foundation

// QuietTodo • Lift. All coordinates in a top-left 1024 × 1024 artboard.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let fm = FileManager.default, cs = CGColorSpace(name: CGColorSpace.sRGB)!
func rgba(_ value: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  let c = [CGFloat(value >> 16)/255, CGFloat(value >> 8 & 255)/255, CGFloat(value & 255)/255, alpha]
  return CGColor(colorSpace: cs, components: c)!
}
func v(_ x: CGFloat,_ y: CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
func bitmap(_ w:Int,_ h:Int)->CGContext {
  let c=CGContext(data:nil, width:w, height:h, bitsPerComponent:8, bytesPerRow:w*4, space:cs, bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.translateBy(x:0, y:CGFloat(h)); c.scaleBy(x:1,y:-1)
  c.interpolationQuality = .high
  c.setAllowsAntialiasing(true); c.setShouldAntialias(true)
  return c
}
func save(_ image: CGImage, _ path: String) throws {
  try NSBitmapImageRep(cgImage:image).representation(using:.png, properties:[:])!.write(to:root.appendingPathComponent(path))
}
func draw(_ c:CGContext, _ image:CGImage, _ x:CGFloat, _ y:CGFloat, _ n:CGFloat) {
  c.saveGState(); c.translateBy(x:x,y:y+n); c.scaleBy(x:1,y:-1)
  c.draw(image,in:CGRect(x:0,y:0,width:n,height:n)); c.restoreGState()
}
func tilePath()->CGPath {
  // Continuous curvature and a transparent macOS canvas, not a corner-to-corner square.
  let p=CGMutablePath()
  p.move(to:v(512,100))
  for i in 0..<4 {
    func q(_ x:CGFloat,_ y:CGFloat)->CGPoint {
      switch i { case 0: return v(x,y); case 1:return v(1024-y,x); case 2:return v(1024-x,1024-y); default:return v(y,1024-x) }
    }
    p.addCurve(to:q(817,130), control1:q(688,100), control2:q(755,100))
    p.addCurve(to:q(894,207), control1:q(850,146), control2:q(878,174))
    p.addCurve(to:q(924,512), control1:q(924,269), control2:q(924,336))
  }
  p.closeSubpath(); return p
}
func tile(_ c:CGContext, small: Bool, px: CGFloat) {
  let p = tilePath()
  c.saveGState()
  if !small {c.setShadow(offset:CGSize(width:0,height:-11*px),blur:22*px,color:rgba(0x061A17,0.23))}
  c.addPath(p); c.setFillColor(rgba(0x195D50)); c.fillPath(); c.restoreGState()
  c.saveGState()
  c.addPath(p); c.clip()
  let grad = CGGradient(colorsSpace:cs, colors:[rgba(0x227466),rgba(0x125449)] as CFArray, locations:[0,1])!
  c.drawLinearGradient(grad, start:v(484,85),end:v(550,927),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
  if !small {
    c.addPath(p); c.setStrokeColor(rgba(0xE4FFF6,0.15)); c.setLineWidth(8); c.strokePath()
  }
  c.restoreGState()
}
func mark(_ c:CGContext, black:Bool, small:Bool) {
  c.saveGState()
  c.translateBy(x:512,y:512)
  let scale:CGFloat = black ? 1.42 : (small ? 1.055 : 1)
  c.scaleBy(x:scale,y:scale); c.translateBy(x:-512,y:-512)
  c.setLineCap(.round); c.setLineJoin(.round)
  let ring=CGMutablePath(), check=CGMutablePath()
  let start:CGFloat = small ? 0 : -6
  let end:CGFloat = small ? 284 : 290
  ring.addArc(center:v(490,522), radius:233, startAngle:start*CGFloat.pi/180, endAngle:end*CGFloat.pi/180, clockwise:false)
  check.move(to:v(382,502))
  check.addLine(to:v(470,592))
  check.addLine(to:v(766,297))
  c.addPath(ring); c.setLineWidth(small ? 82 : 71)
  c.setStrokeColor(black ? rgba(0x000000) : rgba(0xA1E5CD)); c.strokePath()
  c.addPath(check); c.setLineWidth(small ? 88 : 84)
  c.setStrokeColor(black ? rgba(0x000000) : rgba(0xFAFFF8)); c.strokePath()
  c.restoreGState()
}
func image(_ n:Int, menu:Bool=false) -> CGImage {
  let c=bitmap(n,n)
  c.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
  if !menu {tile(c,small:n<=32,px:CGFloat(n)/1024)}
  mark(c,black:menu,small:menu || n<=32)
  return c.makeImage()!
}
try fm.createDirectory(at:root.appendingPathComponent("AppIcon.iconset"),withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
  for m in 1...2 {
    let file = "AppIcon.iconset/icon_\(n)x\(n)\(m == 1 ? "" : "@2x").png"
    try save(image(n*m),file)
  }
}
for m in [1,2] {
  try save(image(m*18,menu:true),"QuietMarkTemplate\(m == 1 ? "" : "@2x").png")
}
try save(image(1024),"QuietTodo.png")
let preview = bitmap(800,444)
preview.setFillColor(rgba(0xFAFAF8)); preview.fill(CGRect(x:0,y:0,width:800,height:444))
preview.setFillColor(rgba(0x222A29)); preview.fill(CGRect(x:400,y:0,width:400,height:444))
for pos:CGFloat in [0,400] {
  draw(preview,image(256),pos+72,41,256)
  draw(preview,image(64),pos+68,330,64)
  draw(preview,image(32),pos+165,346,32)
  draw(preview,image(16),pos+236,354,16)
  let rect=CGRect(x:pos+301,y:353,width:18,height:18)
  preview.saveGState()
  preview.translateBy(x:rect.minX,y:rect.maxY); preview.scaleBy(x:1,y:-1)
  let local=CGRect(x:0,y:0,width:18,height:18)
  preview.clip(to:local,mask:image(18,menu:true)); preview.setFillColor(pos==0 ? rgba(0x191919) : rgba(0xFFFFFF))
  preview.fill(local); preview.restoreGState()
}
try save(preview.makeImage()!,"QuietTodo-Preview.png")

