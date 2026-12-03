import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers
import Darwin

// Real codec benchmark, not a GUI benchmark. Generate a deterministic JPEG fixture if no input is supplied.
let arguments = Array(CommandLine.arguments.dropFirst())
let fm = FileManager.default
let temporary = fm.temporaryDirectory.appendingPathComponent("swiftview-bench-\(UUID().uuidString)",isDirectory:true)
try fm.createDirectory(at:temporary,withIntermediateDirectories:true)
defer { try? fm.removeItem(at:temporary) }
var inputs = arguments.map { URL(fileURLWithPath:$0) }
if inputs.isEmpty {
    let w=6000,h=4000
    guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("Fixture allocation failed") }
    for y in stride(from:0,to:h,by:40) {
        for x in stride(from:0,to:w,by:40) {
            ctx.setFillColor(red:CGFloat((x*13+y*7)%255)/255,green:CGFloat((x+y*11)%255)/255,blue:CGFloat((x*3+y)%255)/255,alpha:1)
            ctx.fill(CGRect(x:x,y:y,width:40,height:40))
        }
    }
    let url=temporary.appendingPathComponent("fixture.jpg")
    guard let image=ctx.makeImage(),let dest=CGImageDestinationCreateWithURL(url as CFURL,UTType.jpeg.identifier as CFString,1,nil) else { fatalError("Fixture failed") }
    CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:0.9] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { fatalError("Fixture write failed") }
    inputs=[url]
}
print("ImageIO benchmark; warm filesystem cache may affect results; peak RSS includes fixture generation")
var failed=false
for url in inputs {
    for limit in [1024,2048,4096,8192] {
        var timings:[Double]=[]
        for _ in 0..<10 {
            let elapsed:Double? = autoreleasepool {
                let start=ProcessInfo.processInfo.systemUptime
                guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary), let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:limit,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary) else { return nil }
                _ = image.bytesPerRow * image.height
                return (ProcessInfo.processInfo.systemUptime-start)*1000
            }
            if let elapsed { timings.append(elapsed) }
        }
        timings.sort()
        guard timings.count == 10 else { print("FAIL \(url.lastPathComponent) limit=\(limit): \(timings.count)/10"); failed=true; continue }
        print(String(format:"%@ limit=%d n=%d median=%.2f ms p95=%.2f ms max=%.2f ms",url.lastPathComponent,limit,timings.count,(timings[4]+timings[5])/2,timings[9],timings[9]))
    }
}
var usage=rusage()
if getrusage(RUSAGE_SELF,&usage)==0 { print(String(format:"Process peak RSS %.2f MiB",Double(usage.ru_maxrss)/1048576)) }
if failed { exit(1) }
