import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let n = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("icon context") }
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red:r, green:g, blue:b, alpha:1) }
let gradient = CGGradient(colorsSpace: cs, colors: [color(0.025,0.48,0.32),color(0.015,0.18,0.16)] as CFArray, locations: [0,1])!
c.drawLinearGradient(gradient, start: CGPoint(x:0,y:1024), end: CGPoint(x:1024,y:0), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
let center = CGPoint(x:512,y:512)
c.setFillColor(color(0.10,0.48,0.34))
c.move(to:center); c.addArc(center:center,radius:350,startAngle:0.35,endAngle:1.05,clockwise:false); c.closePath(); c.fillPath()
c.setStrokeColor(color(0.32,0.68,0.51)); c.setLineWidth(13)
for radius in [CGFloat(125),245,350] { c.strokeEllipse(in:CGRect(x:512-radius,y:512-radius,width:2*radius,height:2*radius)) }
c.setStrokeColor(color(0.75,1,0.85)); c.setLineWidth(20); c.setLineCap(.round)
c.move(to:center); c.addLine(to:CGPoint(x:512+350*cos(0.35),y:512+350*sin(0.35))); c.strokePath()
c.setFillColor(color(0.87,1,0.91)); c.fillEllipse(in:CGRect(x:488,y:488,width:48,height:48)); c.fillEllipse(in:CGRect(x:709,y:650,width:45,height:45))
let url = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
guard let image = c.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString,1,nil) else { fatalError("icon output") }
CGImageDestinationAddImage(dest,image,nil)
guard CGImageDestinationFinalize(dest) else { fatalError("icon write") }
