import SwiftUI
import PhotosUI
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// Never use a process-random hash or a task's display title as a file name.
enum CompletionPhoto {
    static let limit = 4 * 1024 * 1024
    static func sha(_ data: Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    static func valid(_ hash:String) -> Bool {
        hash.utf8.count == 64 && hash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func directory(_ owner:String) -> URL {
        FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("CompletionPhotosV2",isDirectory:true)
            .appendingPathComponent(sha(Data(owner.utf8)),isDirectory:true)
    }
    static func cache(_ owner:String, _ hash:String) -> URL {
        directory(owner).appendingPathComponent("proof-"+hash+".jpg")
    }
    static func pending(_ owner:String, _ id:String) -> URL {
        directory(owner).appendingPathComponent("pending-"+sha(Data(id.utf8))+".jpg")
    }
    static func write(_ bytes: Data, _ url: URL) throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
    static func prepare(_ input: Data) throws -> Data {
        guard input.count <= 36*1024*1024, let source = CGImageSourceCreateWithData(input as CFData,nil) else { throw APIError.badPayload }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:1920
        ]
        let out = NSMutableData()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              let dst = CGImageDestinationCreateWithData(out,UTType.jpeg.identifier as CFString,1,nil) else { throw APIError.badPayload }
        CGImageDestinationAddImage(dst,image,[kCGImageDestinationLossyCompressionQuality:0.82] as CFDictionary)
        guard CGImageDestinationFinalize(dst),out.length > 0,out.length <= limit else { throw APIError.badPayload }
        return out as Data
    }

    /// A retry after a lost response must not create another copy.
    static func transfer(_ service:DriveService, hash:String, upload:Data? = nil,
                         current:@MainActor () -> Bool) async throws -> Data {
        guard valid(hash), await current() else { throw LocalStore.StudyChangeError.stale }
        let name = "proof-"+hash+".jpg"
        var files = try await service.list().files
        if let upload, !files.contains(where:{$0.name == name}) {
            guard await current(), upload.count <= limit, sha(upload)==hash else { throw LocalStore.StudyChangeError.stale }
            let start = try await service.uploadInit(name:name,size:Int64(upload.count),mime:"image/jpeg",folder:"")
            guard let uploadID=start.uploadId, !uploadID.isEmpty else { throw APIError.badPayload }
            do {
                guard start.chunkBytes>0,start.chunks>0,start.chunks==(upload.count-1)/start.chunkBytes+1 else { throw APIError.badPayload }
                for i in 0..<start.chunks {
                    try Task.checkCancellation()
                    guard await current() else { throw LocalStore.StudyChangeError.stale }
                    let lo=i*start.chunkBytes,hi=lo+min(start.chunkBytes,upload.count-lo)
                    _ = try await service.uploadChunk(uploadId:uploadID,index:i,data:upload.subdata(in:lo..<hi))
                }
                guard await current() else { throw LocalStore.StudyChangeError.stale }
                _ = try await service.uploadFinish(uploadId:uploadID)
            } catch {
                try? await service.uploadAbort(uploadId:uploadID)
                throw error
            }
            guard await current() else { throw LocalStore.StudyChangeError.stale }
            files = try await service.list().files
        }
        guard await current(), let file=files.first(where:{$0.name == name}),
              file.size>0,file.size<=Int64(limit) else { throw APIError.badPayload }
        let bytes = try await service.fileBytes(file, limit: limit)
        guard sha(bytes)==hash,
              bytes.starts(with:[0xff,0xd8]), await current() else { throw APIError.badPayload }
        return bytes
    }
}

extension CompletionHistory.Entry {
    var recordKey:String { SyncEntityCodec.recordID(record) }
    var photoHash:String? {
        guard let hash=record["proofSha256"] as? String,CompletionPhoto.valid(hash) else { return nil }
        return hash
    }
}

@MainActor
extension LocalStore {
    func markPhoto(_ item:CompletionHistory.Entry, hash:String) throws {
        guard item.owner==spaceFileToken, CompletionPhoto.valid(hash) else { throw StudyChangeError.stale }
        try commitStudyEdit(owner:spaceID,version:dataVersion,keys:["完成记录"]) { root in
            guard var rows=root["完成记录"] as? [[String:Any]] else { throw StudyChangeError.stale }
            let matches=rows.indices.filter { SyncEntityCodec.recordID(rows[$0])==item.recordKey }
            guard matches.count==1,let index=matches.first,
                  rows[index]["proofSha256"] as? String == item.record["proofSha256"] as? String else { throw StudyChangeError.stale }
            rows[index]["proofSha256"]=hash
            root["完成记录"]=rows
        }
    }
}

struct CompletionPhotoTarget {
    let entry:CompletionHistory.Entry?
    let owner:String
    let recordKey:String
    let photoHash:String?
    init(_ item:CompletionHistory.Entry) {
        entry=item; owner=item.owner; recordKey=item.recordKey; photoHash=item.photoHash
    }
    init(owner:String,unit:String,day:String) {
        entry=nil; self.owner=owner; recordKey="practice/"+day+"/"+unit
        photoHash=UserDefaults.standard.string(forKey:Self.practiceKey(owner,recordKey)).flatMap { CompletionPhoto.valid($0) ? $0 : nil }
    }
    static func practiceKey(_ owner:String,_ key:String) -> String {
        "todayos.vocab.photo."+CompletionPhoto.sha(Data((owner+"|"+key).utf8))
    }
}

struct CompletionPhotoRow: View {
    @EnvironmentObject private var store:LocalStore
    @EnvironmentObject private var sync:SyncEngine
    let item:CompletionPhotoTarget
    let preview:(UIImage)->Void
    @State private var picker:PhotosPickerItem?
    @State private var sending=false
    @State private var notice=""
    @State private var localHash:String?
    private var activeHash:String? { item.entry == nil ? (localHash ?? item.photoHash) : item.photoHash }
    @State private var hasPending=false
    @State private var differentPhoto=false
    @State private var confirmReplace=false
    private var pendingBaseKey:String {
        "todayos.photo.base."+CompletionPhoto.sha(Data((item.owner+"|"+item.recordKey).utf8))
    }
    @State private var hasCache=false
    private var pending:URL { CompletionPhoto.pending(item.owner,item.recordKey) }
    private func refresh() {
        hasPending=FileManager.default.fileExists(atPath:pending.path)
        let base = UserDefaults.standard.string(forKey: pendingBaseKey)
        differentPhoto = hasPending && (base ?? "") != (activeHash ?? "")
        if differentPhoto { notice = "另一端已换图，请核对本机和云盘照片。" }
        hasCache=activeHash.map { FileManager.default.fileExists(atPath:CompletionPhoto.cache(item.owner,$0).path) } ?? false
    }
    var body:some View {
        VStack(alignment:.leading,spacing:DS.Spacing.tight) {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:DS.Spacing.md) { controls }
                VStack(alignment:.leading,spacing:DS.Spacing.sm) { controls }
            }.disabled(sending)
            if sending { ProgressView("正在核对完成照片…").font(.caption) }
            else if !notice.isEmpty || hasPending {
                Text(notice.isEmpty ? "本机已保存，云盘待同步。" : notice).font(.caption).foregroundStyle(DS.Palette.brass)
            }
        }
        .onAppear { refresh() }
        .onChange(of:item.photoHash) { _,_ in
            confirmReplace=false
            notice=""
            refresh()
        }
        .confirmationDialog("用本机草稿替换完成记录中的照片？",isPresented:$confirmReplace,titleVisibility:.visible) {
            Button("改用本机照片") { send(nil) }
            Button("取消",role:.cancel) {}
        } message: {
            Text("原图仍保留在个人云盘。")
        }
        .onChange(of:picker) { _,candidate in
            guard let candidate,!sending else { return }
            picker=nil
            send(candidate)
        }
    }
    @ViewBuilder private var controls:some View {
        if hasPending || activeHash != nil {
            Button(hasPending ? "查看本机照片" : (hasCache ? "查看完成照片" : "取回云盘照片")) {
                Task { await openPhoto() }
            }.buttonStyle(.plain).foregroundStyle(DS.Palette.brass).font(.caption.bold())
        }
        PhotosPicker(selection:$picker,matching:.images) {
            Label(hasPending || activeHash != nil ? "更换并同步" : "选照片并同步至个人云盘",systemImage:"photo.badge.plus")
                .font(.caption.bold()).foregroundStyle(DS.Palette.text2)
        }.buttonStyle(.plain)
        if hasPending {
            if activeHash != nil {
                Button("看云盘照片") { Task { await openPhoto(cloudOnly:true) } }
                    .buttonStyle(.plain).font(.caption.bold()).foregroundStyle(DS.Palette.brass)
            }
            Button(differentPhoto ? "改用本机照片" : "重试同步") {
                if differentPhoto { confirmReplace=true } else { send(nil) }
            }.buttonStyle(.plain).font(.caption.bold()).foregroundStyle(DS.Palette.brass)
        }
    }

    @MainActor private func connected() async throws -> DriveService {
        guard item.owner==store.spaceFileToken, let ep=await sync.examEndpoint(),!ep.token.isEmpty,
              item.owner==store.spaceFileToken, store.matchesAccount(ep.user) else { throw LocalStore.StudyChangeError.stale }
        return DriveService(baseURL:ep.baseURL,user:ep.user,token:ep.token)
    }
    @MainActor private func send(_ chosen:PhotosPickerItem?) {
        guard !sending,store.spaceFileToken==item.owner else {return}
        sending=true
        notice=""
        Task {
            defer { sending=false;refresh() }
            var local=false
            var stage="读取"
            do {
                let jpg:Data
                if let chosen {
                    guard let data=try await chosen.loadTransferable(type:Data.self) else { throw APIError.badPayload }
                    jpg=try await Task.detached(priority:.userInitiated) { try CompletionPhoto.prepare(data) }.value
                    guard store.spaceFileToken==item.owner else { return }
                    stage="保存"
                    try CompletionPhoto.write(jpg,pending)
                    UserDefaults.standard.set(activeHash ?? "", forKey:pendingBaseKey)
                } else { jpg=try Data(contentsOf:pending) }
                local=true
                let hash=CompletionPhoto.sha(jpg)
                let svc=try await connected()
                let bytes=try await CompletionPhoto.transfer(svc,hash:hash,upload:jpg) { store.spaceFileToken==item.owner }
                guard store.spaceFileToken==item.owner, (try? Data(contentsOf:pending))==jpg else { throw LocalStore.StudyChangeError.stale }
                try CompletionPhoto.write(bytes,CompletionPhoto.cache(item.owner,hash))
                if let entry=item.entry {
                    if entry.photoHash != hash { try store.markPhoto(entry,hash:hash) }
                }
                else {
                    UserDefaults.standard.set(hash,forKey:CompletionPhotoTarget.practiceKey(item.owner,item.recordKey))
                    localHash=hash
                }
                // The only removed file is a verified, byte-identical temporary duplicate.
                try FileManager.default.removeItem(at:pending)
                UserDefaults.standard.removeObject(forKey:pendingBaseKey)
                notice = item.entry == nil ? "照片已存入个人云盘。" : "照片已上传，另一端同步计划后可查看。"
            } catch {
                if store.spaceFileToken==item.owner {
                    if local {
                        if let api = error as? APIError, case .unauthorized = api {
                            notice="照片已存本机。请在设置中重新登录当前账号，再点重试同步。"
                        } else if let api = error as? APIError, case .server(let reason) = api {
                            notice="照片已存本机。"+String(reason.prefix(85))
                        } else {
                            notice="照片已存本机。核对账号和连接后重试同步。"
                        }
                    } else {
                        notice = stage=="读取" ? "无法读取照片，请下载原图或改选 36 MB 以内的照片。" : "照片未保存，请检查设备空间后重试。"
                    }
                }
            }
        }
    }
    @MainActor private func openPhoto(cloudOnly:Bool=false) async {
        guard !sending,item.owner==store.spaceFileToken else {return}
        sending=true
        defer {sending=false;refresh()}
        do {
            let bytes:Data
            if hasPending && !cloudOnly { bytes=try Data(contentsOf:pending) }
            else if let h=activeHash {
                let local=CompletionPhoto.cache(item.owner,h)
                if let data=try? Data(contentsOf:local), CompletionPhoto.sha(data)==h {bytes=data}
                else {
                    let svc=try await connected()
                    bytes=try await CompletionPhoto.transfer(svc,hash:h) { store.spaceFileToken==item.owner }
                    try? CompletionPhoto.write(bytes,local)
                }
            } else {throw APIError.badPayload}
            guard item.owner==store.spaceFileToken, let image=UIImage(data:bytes) else {throw APIError.badPayload}
            notice=""
            preview(image)
        } catch {notice="未能打开照片，请检查云盘连接，或重新选择。"}
    }
}
