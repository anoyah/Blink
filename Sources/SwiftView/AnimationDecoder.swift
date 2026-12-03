import Foundation
import ImageIO
import CoreGraphics

// One decoder per selected image; bounded per-session cache, not a full animation decode.
actor AnimationDecoder {
    private var source: CGImageSource?
    private var identity: String?
    private var cache: [Int:DecodedImage] = [:]
    private var order:[Int] = []
    private let maxBytes = 16 * 1024 * 1024
    func frame(_ url:URL,index:Int,limit:Int) -> DecodedImage? {
        guard !Task.isCancelled else { return nil }
        let key = "\(ImagePipeline.identity(url))|\(limit)"
        if identity != key {
            source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary)
            identity=key; cache.removeAll(); order.removeAll()
        }
        if let hit=cache[index] { return hit }
        guard let source, let value=ImagePipeline.decode(url,limit:limit,frame:index,existingSource:source), !Task.isCancelled else { return nil }
        let cost=value.image.bytesPerRow*value.image.height
        if cost <= maxBytes {
            while !order.isEmpty && (order.count >= 6 || cache.values.reduce(0,{$0+$1.image.bytesPerRow*$1.image.height}) + cost > maxBytes) {
                cache.removeValue(forKey:order.removeFirst())
            }
            order.append(index); cache[index]=value
        }
        return value
    }
}
