import Cocoa
import CoreGraphics
import ImageIO

func load(_ path: String) -> (Int, Int, [Double])? {
    guard let src=CGImageSourceCreateWithURL(URL(fileURLWithPath:path) as CFURL,nil),let img=CGImageSourceCreateImageAtIndex(src,0,nil) else { return nil }
    let w=img.width, h=img.height
    guard w>0,h>0,w*h<200000 else { return nil }
    var bytes=[UInt8](repeating:0,count:w*h)
    let success=bytes.withUnsafeMutableBytes { ptr -> Bool in
        guard let c=CGContext(data:ptr.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
        c.draw(img,in:CGRect(x:0,y:0,width:w,height:h)); return true
    }
    return success ? (w,h,bytes.map(Double.init)) : nil
}
if CommandLine.arguments.count==2 && CommandLine.arguments[1]=="region" {
    let b=CGDisplayBounds(CGMainDisplayID())
    guard b.width >= 620, b.minX == 0, b.minY == 0 else { exit(2) }
    print("\(Int(b.width)-620),0,620,34"); exit(0)
}
guard CommandLine.arguments.count==3, let (tw,th,template)=load(CommandLine.arguments[1]),let (w,h,screen)=load(CommandLine.arguments[2]),w>=tw,h>=th else { exit(2) }
let n=Double(tw*th), tm=template.reduce(0,+)/n, norm=template.map{$0-tm}, tv=norm.reduce(0){$0+$1*$1}
guard tv>0 else { exit(2) }
var matches:[(Double,Int,Int)]=[]
for y in 1..<(h-th) { for x in 0..<(w-tw) {
    var sum=0.0, sq=0.0, dot=0.0
    for dy in 0..<th { for dx in 0..<tw {
        let p=screen[(y+dy)*w+x+dx]; sum+=p; sq+=p*p; dot+=p*norm[dy*tw+dx]
    }}
    let variance=sq-sum*sum/n
    if variance>600 { matches.append((abs(dot)/sqrt(tv*variance),x,y)) }
}}
matches.sort{$0.0>$1.0}
guard let best=matches.first,best.0>=0.94 else { exit(3) }
guard !matches.contains(where:{$0.0>best.0-0.08 && (abs($0.1-best.1)>5 || abs($0.2-best.2)>5)}) else { exit(4) }
print("\(best.1+tw/2),\(best.2+th/2)")
