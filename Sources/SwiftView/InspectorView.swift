import SwiftUI
import ImageIO
import AppKit

struct MetadataRow: Identifiable, Sendable { let key:String; let value:String; var id:String {key} }
struct InspectorView: View {
    @ObservedObject var model:ViewerModel
    @State private var rows:[MetadataRow]=[]
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {Text("图片信息").font(.headline);Spacer();Button { model.showInfo=false } label:{Image(systemName:"xmark.circle")}.buttonStyle(.plain)}
            ScrollView { VStack(alignment:.leading,spacing:10) { ForEach(rows) {row in VStack(alignment:.leading,spacing:3){Text(row.key).font(.caption).foregroundStyle(.secondary);Text(row.value).font(.callout).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)};Divider()} } }
            Button("复制全部信息") {NSPasteboard.general.clearContents();NSPasteboard.general.setString(rows.map{"\($0.key): \($0.value)"}.joined(separator:"\n"),forType:.string)}
        }.padding(14).task(id:model.currentURL) { rows=[]; guard let url=model.currentURL else{return}; let result=await Task.detached(priority:.utility){ Self.read(url) }.value; if !Task.isCancelled { rows=result } }
    }
    nonisolated static func read(_ url:URL) -> [MetadataRow] {
        var result=[MetadataRow(key:"文件名",value:url.lastPathComponent),MetadataRow(key:"路径",value:url.path)]
        let v=try? url.resourceValues(forKeys:[.fileSizeKey,.creationDateKey,.contentModificationDateKey]); if let size=v?.fileSize {result.append(.init(key:"大小",value:ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)))}
        if let date=v?.creationDate {result.append(.init(key:"创建时间",value:date.formatted()))};if let date=v?.contentModificationDate {result.append(.init(key:"修改时间",value:date.formatted()))}
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),let p=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any] else{return result}
        for (name,key) in [("宽度",kCGImagePropertyPixelWidth),("高度",kCGImagePropertyPixelHeight),("位深",kCGImagePropertyDepth),("色彩模型",kCGImagePropertyColorModel),("ICC",kCGImagePropertyProfileName),("透明通道",kCGImagePropertyHasAlpha)] {if let value=p[key as String] {result.append(.init(key:name,value:String(describing:value)))}}
        for (name,key) in [("EXIF",kCGImagePropertyExifDictionary),("TIFF",kCGImagePropertyTIFFDictionary),("GPS",kCGImagePropertyGPSDictionary)] {if let dict=p[key as String] as? [String:Any] { for k in dict.keys.sorted() {result.append(.init(key:"\(name) · \(k)",value:String(describing:dict[k]!)))}}}
        result.append(.init(key:"图像数量",value:String(CGImageSourceGetCount(source))))
        return result
    }
}
