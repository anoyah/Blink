import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SQLite3

// All database and filesystem mutations are serialized on a background queue.
final class ThumbnailDisk: @unchecked Sendable {
    static let shared = ThumbnailDisk()
    private let queue = DispatchQueue(label:"swiftview.thumbnail.disk",qos:.utility)
    private let lock = NSLock()
    private var queued = 0
    private var db: OpaquePointer?
    private var lastTrim = Date.distantPast
    private var folder: URL { ImagePipeline.diskDirectory.appendingPathComponent("v3",isDirectory:true) }
    private func openDB() -> Bool {
        if db != nil { return true }
        do { try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true) } catch { return false }
        let path = folder.appendingPathComponent("index.sqlite")
        func connect() -> Bool {
            guard sqlite3_open(path.path,&db) == SQLITE_OK else { sqlite3_close(db); db=nil; return false }
            sqlite3_busy_timeout(db, 1000)
            guard sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS entries (key TEXT PRIMARY KEY, ext TEXT NOT NULL, bytes INTEGER NOT NULL, touched REAL NOT NULL)",nil,nil,nil) == SQLITE_OK else {
                sqlite3_close(db); db=nil; return false
            }
            return true
        }
        guard connect() else { return false }
        reconcile()
        trim()
        return true
    }
    // Repair missing rows and recover orphaned cache files. Never touch source images.
    private func reconcile() {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey,.contentModificationDateKey,.isRegularFileKey]
        guard let files = try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles]) else { return }
        var present = Set<String>()
        sqlite3_exec(db,"BEGIN IMMEDIATE",nil,nil,nil)
        for file in files {
            let key = file.deletingPathExtension().lastPathComponent
            let ext = file.pathExtension
            guard Self.validKey(key), ["jpg","png"].contains(ext), let v = try? file.resourceValues(forKeys:keys), v.isRegularFile == true else { continue }
            present.insert(key+"."+ext)
            sqlite3_exec(db,"INSERT OR IGNORE INTO entries VALUES ('\(key)','\(ext)',\(v.fileSize ?? 0),\(v.contentModificationDate?.timeIntervalSince1970 ?? 0))",nil,nil,nil)
        }
        var stmt: OpaquePointer?
        var missing: [String] = []
        if sqlite3_prepare_v2(db,"SELECT key,ext FROM entries",-1,&stmt,nil)==SQLITE_OK {
            while sqlite3_step(stmt)==SQLITE_ROW {
                guard let k=sqlite3_column_text(stmt,0),let e=sqlite3_column_text(stmt,1) else { continue }
                let key=String(cString:k), ext=String(cString:e)
                if Self.validKey(key), !present.contains(key+"."+ext) { missing.append(key) }
            }
        }
        sqlite3_finalize(stmt)
        for key in missing { sqlite3_exec(db,"DELETE FROM entries WHERE key='\(key)'",nil,nil,nil) }
        sqlite3_exec(db,"COMMIT",nil,nil,nil)
    }
    private static func validKey(_ key:String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    // key is a SHA256 hex digest, extension is selected internally.
    func read(_ key:String) -> CGImage? {
        guard Self.validKey(key) else { return nil }
        for ext in ["jpg","png"] {
            let url=folder.appendingPathComponent(key+"."+ext)
            if let source=CGImageSourceCreateWithURL(url as CFURL,nil), let image=CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary) {
                queue.async { [self] in if openDB() { sqlite3_exec(db,"UPDATE entries SET touched=\(Date().timeIntervalSince1970) WHERE key='\(key)'",nil,nil,nil) } }
                return image
            }
        }
        return nil
    }
    func write(_ key:String,image:CGImage,jpegQuality:Double? = nil) {
        guard Self.validKey(key) else { return }
        lock.lock(); guard queued < 32 else { lock.unlock(); return }; queued += 1; lock.unlock()
        queue.async { [self] in
            defer { lock.lock(); queued -= 1; lock.unlock() }
            guard openDB() else { return }
            let useJPEG = jpegQuality != nil || [CGImageAlphaInfo.none,.noneSkipFirst,.noneSkipLast].contains(image.alphaInfo)
            let ext = useJPEG ? "jpg" : "png"
            let data=NSMutableData()
            guard let dest=CGImageDestinationCreateWithData(data,(useJPEG ? UTType.jpeg : UTType.png).identifier as CFString,1,nil) else { return }
            CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:jpegQuality ?? 0.86] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return }
            let target=folder.appendingPathComponent(key+"."+ext)
            do { try (data as Data).write(to:target,options:.atomic) } catch { return }
            sqlite3_exec(db,"INSERT OR REPLACE INTO entries VALUES ('\(key)','\(ext)',\(data.length),\(Date().timeIntervalSince1970))",nil,nil,nil)
            if Date().timeIntervalSince(lastTrim)>30 { lastTrim=Date(); trim() }
        }
    }
    private func trim() {
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,"SELECT COALESCE(SUM(bytes),0) FROM entries",-1,&stmt,nil)==SQLITE_OK else { return }
        var total:Int64=0
        if sqlite3_step(stmt)==SQLITE_ROW { total=sqlite3_column_int64(stmt,0) }
        sqlite3_finalize(stmt)
        guard total>256*1024*1024 else { return }
        stmt=nil
        guard sqlite3_prepare_v2(db,"SELECT key,ext,bytes FROM entries ORDER BY touched ASC",-1,&stmt,nil)==SQLITE_OK else { return }
        var victims:[(String,String,Int64)]=[]
        while total>192*1024*1024, sqlite3_step(stmt)==SQLITE_ROW {
            guard let k=sqlite3_column_text(stmt,0),let e=sqlite3_column_text(stmt,1) else { continue }
            let bytes=sqlite3_column_int64(stmt,2); victims.append((String(cString:k),String(cString:e),bytes)); total -= bytes
        }
        sqlite3_finalize(stmt)
        for (key,ext,_) in victims {
            guard Self.validKey(key), ["jpg","png"].contains(ext) else { continue }
            let url=folder.appendingPathComponent(key+"."+ext)
            do { if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }; sqlite3_exec(db,"DELETE FROM entries WHERE key='\(key)'",nil,nil,nil) } catch { continue }
        }
    }
    func clear() async {
        await withCheckedContinuation { (continuation:CheckedContinuation<Void,Never>) in
            queue.async { [self] in sqlite3_close(db); db=nil; try? FileManager.default.removeItem(at:ImagePipeline.diskDirectory); lastTrim = .distantPast; continuation.resume() }
        }
    }
}
