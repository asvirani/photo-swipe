// Procedural vector artwork for the icon, welcome panel and offline demo.
import AppKit
import CoreGraphics

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
var c: CGContext!
var seed: UInt64 = 736251
func random() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1
    return CGFloat(seed >> 32) / CGFloat(UInt32.max)
}
func ink(_ n: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [CGFloat(n >> 16) / 255, CGFloat(n >> 8 & 255) / 255, CGFloat(n & 255) / 255, a])!
}
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}
func fill(_ path: CGPath, _ color: Int, _ a: CGFloat = 1) {
    c.addPath(path); c.setFillColor(ink(color, a)); c.fillPath()
}
func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ n: Int, _ a: CGFloat = 1) {
    c.setFillColor(ink(n, a)); c.fillEllipse(in: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
}
func gradient(_ colors: [Int], _ y: CGFloat, _ end: CGFloat, _ dx: CGFloat = 0) {
    let g = CGGradient(colorsSpace: sRGB, colors: colors.map {ink($0)} as CFArray, locations: nil)!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: y), end: CGPoint(x: dx, y: end), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func poly(_ pts: [(CGFloat, CGFloat)], _ n: Int, _ alpha: CGFloat = 1) {
    c.beginPath()
    c.addLines(between: pts.map {CGPoint(x: $0.0, y: $0.1)})
    c.closePath(); c.setFillColor(ink(n, alpha)); c.fillPath()
}
func render(_ w: Int, _ h: Int, _ path: String, grain: Bool = false, _ paint: (CGFloat, CGFloat) -> Void) {
    c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: sRGB,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
    paint(CGFloat(w), CGFloat(h))
    if grain {
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        for i in stride(from: 0, to: w*h*4, by: 4) {
            let delta = Int((random() + random() - 1) * 12)
            for j in 0..<3 { bytes[i+j] = UInt8(clamping: Int(bytes[i+j]) + delta) }
        }
    }
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func pine(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ n: Int) {
    fill(rect(x-h*0.012, y-h*0.85, h*0.024, h), n)
    for i in 0...8 {
        let level = y-h+CGFloat(i)*h*0.09
        let spread = (0.035 + CGFloat(i)*0.016)*h
        var pts = [(x,level)]
        for j in -6...6 {
            let off = CGFloat(j)/6
            pts.append((x + spread*off*(0.78+random()*0.42), level + h*(0.15 + 0.09*abs(off) + random()*0.05)))
        }
        poly(pts,n)
    }
}
func scene(_ width: CGFloat, _ height: CGFloat, _ version: Int) {
    let night = version == 1
    let k = width/1200, H = height/k
    c.scaleBy(x:k,y:k)
    let horizon = H*0.645, sy = H*0.30, sx: CGFloat = night ? 345 : 789
    let colors = [[0x81447C,0xF07571,0xFFAF72,0xFFE697,0xF48456,0xB1495C,0x713551,0x392947,0x1C1B33],
                  [0x10132F,0x362D79,0x7564BA,0xE1ACD0,0x736ABD,0x4C4594,0x31346D,0x191D48,0x0C112E],
                  [0x063D59,0x24869C,0x82D7CC,0xFFE6A1,0x5EA9AD,0x318596,0x156072,0x123B53,0x0D2038]][version]
    gradient(Array(colors.prefix(4)), -H*0.06, horizon*0.89)
    if night {
        for _ in 0..<380 { circle(random()*1200,random()*sy*1.45,random()*2.3,0xFFF8DB,0.25+random()*0.72) }
    }
    let r = min(H*0.144, 188)
    for j in stride(from: 50, through: 1, by: -1) { circle(sx,sy,r*(1+CGFloat(j)*0.023),0xFFF4BA,0.006) }
    circle(sx,sy,r,night ? 0xFFF8DC : 0xFFF3B3)
    for _ in 0..<26 {
        let x = random()*1450-220, y = random()*sy*1.35
        let w = 56+random()*420
        poly([(x,y),(x+w*0.6,y-3-random()*9),(x+w,y),(x+w*0.73,y+4),(x+w*0.3,y+6)],0xFFF3DD,0.05+random()*0.21)
    }
    for layer in 0..<4 {
        let base = horizon * (0.58 + CGFloat(layer)*0.108)
        var rough: CGFloat = 0
        var ridge: [(CGFloat,CGFloat)] = []
        for i in stride(from: -2, through: 1202, by: 2) {
            let x = CGFloat(i), phase = CGFloat(layer)*3.65 + CGFloat(version)*0.4
            rough = 0.95*rough + random()*6-3
            let side = (layer % 2 == 0 ? x/1200 : (1-x/1200))
            let wave = 29*sin(x/107+phase) + 12*cos(x/23+phase) + 7*sin(x/13)
            let y = base + wave + rough + (side-0.4)*H*0.31
            ridge.append((x,y))
        }
        poly(ridge + [(1204,horizon+90),(-4,horizon+90)],colors[4+layer])
        if layer >= 2 {
            for p in ridge where random() > 0.32 {
                pine(p.0, p.1+3, (random()*19+4)*CGFloat(layer-1), colors[4+layer])
            }
        }
    }
    c.saveGState(); c.addPath(rect(0,horizon,1200,H-horizon)); c.clip()
    gradient([colors[2],colors[5],colors[7],colors[8]],horizon,H)
    for _ in 0...1200 {
        let t=random(), y=horizon+(H-horizon)*t
        let x=random()*1200, w=random()*(27+145*t)
        fill(rect(x,y,w,random()*(2+t*4)), random()>0.48 ? colors[8] : 0xFFF5CA, 0.04+random()*0.13)
    }
    for _ in 0..<410 {
        let t=random(), dx: CGFloat=(random()+random()-1)*(r+t*96)
        fill(rect(sx+dx-random()*60,horizon+(H-horizon)*t,random()*100+3,random()*6,2),0xFFF0B1,(1-t)*0.69)
    }
    c.restoreGState()
    for j in 0...1 {
        c.saveGState()
        if j == 1 { c.translateBy(x:1200,y:0); c.scaleBy(x:-1,y:1) }
        let n=colors[8], reach: CGFloat=j==1 ? 395:570
        var pts: [(CGFloat,CGFloat)] = []
        for i in 0...300 {
            let t=CGFloat(i)/300, x=reach*t
            let y=H*(0.69+CGFloat(j)*0.07+t*0.19)+8*sin(t*28)+random()*8
            pts.append((x,y))
            if i%2 == 0 { pine(x,y, (1-t)*(random()*92+21)+4,n) }
        }
        poly(pts+[(reach+135,H*0.96),(1200,H*1.1),(0,H*1.1)],n)
        for _ in 0...10 {
            let t=random()
            pine(420*t, H*(0.77+t*0.15+CGFloat(j)*0.06), (1-t)*H*0.38*(0.38+random()*0.89)+22,n)
        }
        c.restoreGState()
    }
    for j in 0..<4 {
        let x = CGFloat(313+j*51), y = sy*0.78 + CGFloat(j%3)*24
        let d: CGFloat = 14+random()*15
        poly([(x-d,y-d*0.32),(x-d*0.4,y-d*0.27),(x,y),(x+d*0.5,y-d*0.4),(x+d,y-d*0.44),(x+d*0.4,y-d*0.18),(x,y+d*0.17)],colors[8])
    }
}
func icon(_ width: CGFloat, _ height: CGFloat) {
    c.scaleBy(x:width/1024,y:height/1024)
    let outer=rect(98,98,828,828,192)
    c.saveGState()
    c.setShadow(offset: CGSize(width:0,height:-18),blur:32,color:ink(0x000000,0.3))
    fill(outer,0x162631)
    c.restoreGState()
    c.addPath(outer); c.clip()
    gradient([0x35495A,0x182433,0x0E1320],98,920,450)
    for j in 0...1 {
        c.saveGState()
        c.translateBy(x:j==0 ? 447:562,y:j==0 ? 473:540)
        c.rotate(by:j==0 ? -0.23:0.16)
        let card=rect(-229,-277,458,554,71)
        c.saveGState()
        c.setShadow(offset: CGSize(width:0,height:-18),blur:27,color:ink(0x000000,0.38))
        fill(card,0xFFFFFF)
        c.restoreGState()
        c.addPath(card); c.clip()
        if j==0 { gradient([0xFFB587,0xFF526A],-280,220) }
        else {
            gradient([0xC6FFF5,0x45E4B7],-278,275)
            circle(84,-110,67,0xFAFFEB)
            poly([(-264,155),(-74,-48),(127,149),(238,83),(236,286),(-246,286)],0x20AB9A)
            poly([(-265,248),(109,14),(243,130),(244,300),(-264,300)],0x086574)
        }
        c.restoreGState()
    }
}
let out=CommandLine.arguments[1], icons=CommandLine.arguments[2]
for n in [16,32,128,256,512] {
    for scale in 1...2 {
        let suffix=scale==1 ? "" : "@2x"
        render(n*scale,n*scale,"\(icons)/icon_\(n)x\(n)\(suffix).png",icon)
    }
}
for (version,w,h) in [(0,1600,1140),(1,1000,1540),(2,1560,1060)] {
    render(w,h,"\(out)/Scene\(version).png",grain:true) { scene($0,$1,version) }
}

// Two fictional screen captures let the screenshot filter work without library access.
func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ n: Int, _ weight: NSFont.Weight = .medium) {
    let gc = NSGraphicsContext(cgContext: c, flipped: true)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    (text as NSString).draw(at: CGPoint(x:x,y:y), withAttributes: [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:NSColor(cgColor:ink(n))!])
    NSGraphicsContext.restoreGraphicsState()
}
for v in 3...4 {
    render(920,1640,"\(out)/Scene\(v).png") { w,h in
        let night=v==4, fg=night ? 0xFAF9FF : 0x252838
        let paper=night ? 0x16192A : 0xFFFAEE
        fill(rect(0,0,w,h),paper)
        label("9:41",62,34,32,fg,.bold)
        for i in 0...3 { fill(rect(735+CGFloat(i)*13,60-CGFloat(i)*6,9,8+CGFloat(i)*6,3),fg) }
        fill(rect(810,41,61,28,7),fg)
        label("‹   Lists",48,134,40,night ? 0x8EF1CA:0x59618A)
        label("•••",795,134,40,fg)
        label(night ? "Weekend trip" : "Market list",62,288,84,fg,.bold)
        let rows=night ? ["Camera","Walking shoes","Sunscreen","Raincoat","Travel mug","Sunglasses"] : ["Lemons","Sourdough","Peaches","Coffee beans","Sea salt","Fresh basil"]
        label("2 of 6 completed",66,418,36,fg,.regular)
        for (i,name) in rows.enumerated() {
            let y=CGFloat(i)*150+575
            let tint=night ? 0x8EF1CA:0xB34234
            circle(98,y,31,tint)
            circle(98,y,27,i<2 ? tint:paper)
            if i<2 { poly([(81,y),(87,y-5),(95,y+3),(110,y-12),(115,y-7),(95,y+13)],paper) }
            label(name,166,y-33,52,fg,.regular)
            fill(rect(165,y+73,689,2),fg,0.13)
        }
        fill(rect(290,h-41,340,14,7),fg)
    }
}
