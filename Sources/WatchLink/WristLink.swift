import SwiftUI
import Security
import CryptoKit

private enum WristProblem: Error { case invalid, expired, storage, changed }

private final class WristNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

private struct WristRoom: Codable {
    let id: String
    let device: String
    let secret: Data

    private static func query(_ account:String)->[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"TodayOS.watch.v5",
         kSecAttrAccount as String:account]
    }
    func save(owner:String) throws {
        let q=Self.query(owner)
        let values:[String:Any]=[kSecValueData as String:try JSONEncoder().encode(self),
                                  kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(q as CFDictionary,values as CFDictionary)
        if status==errSecItemNotFound {status=SecItemAdd(q.merging(values){_,v in v} as CFDictionary,nil)}
        guard status==errSecSuccess else {throw WristProblem.storage}
    }
    static func load(_ owner:String) throws->Self? {
        var q=query(owner)
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var object:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&object)
        if status==errSecItemNotFound{return nil}
        guard status==errSecSuccess,let raw=object as? Data else{throw WristProblem.storage}
        return try JSONDecoder().decode(Self.self,from:raw)
    }
    static func clear(_ owner:String) throws {
        let result=SecItemDelete(query(owner) as CFDictionary)
        guard result==errSecSuccess || result==errSecItemNotFound else {throw WristProblem.storage}
    }
    func packet(_ data:Data) throws -> String {
        let box=try AES.GCM.seal(data,using:SymmetricKey(data:secret),authenticating:Data((id+"|summary").utf8))
        guard let raw=box.combined else {throw WristProblem.invalid}
        return raw.base64EncodedString()
    }
    func open(_ packet:WristPacket) throws -> WristEvent {
        guard let raw=Data(base64Encoded:packet.packet),raw.count<=5400 else{throw WristProblem.invalid}
        let data=try AES.GCM.open(AES.GCM.SealedBox(combined:raw),using:SymmetricKey(data:secret),
                                  authenticating:Data((id+"|"+packet.id).utf8))
        let x=try JSONDecoder().decode(WristEvent.self,from:data)
        guard x.valid(id:packet.id,now:Int(Date().timeIntervalSince1970*1000)) else{throw WristProblem.invalid}
        return x
    }
}

private struct WristPending {
    let id,device,code:String
    let deadline:Date
    let identity:P256.KeyAgreement.PrivateKey
    func accept(_ other:String) throws -> (WristRoom,String) {
        guard let raw=Data(base64Encoded:other) else{throw WristProblem.invalid}
        let peer=try P256.KeyAgreement.PublicKey(x963Representation:raw)
        let shared=try identity.sharedSecretFromKeyAgreement(with:peer)
        let pub=identity.publicKey.x963Representation.base64EncodedString()
        let salt=Data(("TodayOS Watch v5|"+id+"|"+pub+"|"+other).utf8)
        func derive(_ label:String,_ bytes:Int)->Data {
            let key=shared.hkdfDerivedSymmetricKey(using:SHA256.self,salt:salt,sharedInfo:Data(label.utf8),outputByteCount:bytes)
            return key.withUnsafeBytes{ Data($0) }
        }
        let n=derive("compare",4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        return (WristRoom(id:id,device:device,secret:derive("mailbox",32)),String(format:"%06u",n%1000000))
    }
}

@MainActor
final class WristLink: ObservableObject {
    static let shared=WristLink()
    @Published private(set) var paired=false
    @Published private(set) var code=""
    @Published private(set) var check=""
    @Published private(set) var status=""
    @Published private(set) var busy=false
    @Published private(set) var blocked=false
    private var generation=0
    private var owner=""
    private var room:WristRoom?
    private var pending:WristPending?
    private var candidate:WristRoom?
    private var last:Data?
    private var unhandled=""
    private let session:URLSession = {
        let cfg=URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest=12;cfg.timeoutIntervalForResource=24
        cfg.httpCookieStorage=nil;cfg.urlCredentialStorage=nil;cfg.urlCache=nil
        return URLSession(configuration:cfg,delegate:WristNoRedirect(),delegateQueue:nil)
    }()
    func activate(_ store:LocalStore) {
        if owner==store.spaceID && !blocked {return}
        generation += 1;owner=store.spaceID;busy=false;paired=false;room=nil
        resetPending();last=nil;unhandled="";status="";blocked=false
        guard !owner.isEmpty,owner != LocalStore.anonymousSpace else {blocked=true;status="请先登录学习账号。";return}
        do {room=try WristRoom.load(owner);paired=room != nil}
        catch {blocked=true;status="请解锁设备后重试。"}
    }
    private func resetPending(){pending=nil;candidate=nil;check="";code=""}
    private func post(_ op:String,_ obj:[String:Any],device:String?=nil) async throws -> WristReply {
        guard let url=URL(string:"https://fxerly.asia:8443/api/watch-v5/owner/"+op) else {throw WristProblem.invalid}
        var req=URLRequest(url:url)
        req.httpMethod="POST";req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if let device{req.setValue(device,forHTTPHeaderField:"X-Watch-Device")}
        req.httpBody=try JSONSerialization.data(withJSONObject:obj)
        let (raw,response)=try await session.data(for:req)
        guard let r=response as? HTTPURLResponse,r.url==url,raw.count<220000 else{throw WristProblem.invalid}
        if r.statusCode==401 {throw WristProblem.expired}
        guard r.statusCode==200 else{throw WristProblem.invalid}
        return try JSONDecoder().decode(WristReply.self,from:raw)
    }
    func run(_ action:String,store:LocalStore) async {
        activate(store)
        guard !busy,!blocked else{return}
        if action=="poll" && (pending==nil || (!check.isEmpty && (pending?.deadline ?? .distantPast)>Date())) {return}
        if action=="auto" && room==nil {return}
        let gen=generation
        func verify() throws {
            guard gen==generation,owner==store.spaceID,!Task.isCancelled else{throw WristProblem.changed}
        }
        busy=true
        defer {if generation==gen {busy=false}}
        do {
            try verify()
            switch action {
            case "start" where room==nil && pending==nil:
                let key=P256.KeyAgreement.PrivateKey()
                let x=try await post("start",["pub":key.publicKey.x963Representation.base64EncodedString()])
                try verify()
                guard let id=x.id,let d=x.device,let c=x.code,c.count==6,c.allSatisfy({$0.isNumber}) else{throw WristProblem.invalid}
                pending=WristPending(id:id,device:d,code:c,deadline:Date().addingTimeInterval(180),identity:key)
                code=c;status="请在 3 分钟内输入。"
            case "poll","confirm":
                guard let p=pending else{return}
                guard p.deadline>Date() else{resetPending();status="配对码已过期。";return}
                if action=="poll" {
                    let x=try await post("status",["id":p.id],device:p.device)
                    try verify()
                    if let peer=x.pub {
                        let (r,s)=try p.accept(peer)
                        candidate=r;check=s;status="请与手表核对数字。"
                    }
                } else if let m=candidate,!check.isEmpty {
                    let x=try await post("approve",["id":p.id],device:p.device)
                    try verify()
                    guard x.ready==true else{throw WristProblem.invalid}
                    try m.save(owner:owner);room=m;paired=true;resetPending()
                    try await exchange(m,store:store,manual:true,verify:verify)
                }
            case "stop":
                var remoteCleared=true
                if let id=room?.id ?? pending?.id,let d=room?.device ?? pending?.device {
                    do {_=try await post("stop",["id":id],device:d)}
                    catch WristProblem.expired {}
                    catch {remoteCleared=false}
                }
                try verify()
                try WristRoom.clear(owner)
                resetPending();room=nil;last=nil;paired=false;unhandled=""
                status=remoteCleared ? "已断开，请清除手表上的本机内容。":"已从本机移除，服务器尚未确认。请在手表上断开并清除记录。"
            case "sync","auto","ignore":
                if let m=room {try await exchange(m,store:store,manual:action != "auto",ignore:action=="ignore",verify:verify)}
            default:break
            }
        }catch{
            guard gen==generation,owner==store.spaceID,!Task.isCancelled else{return}
            if case WristProblem.expired=error {resetPending();status="连接已失效，请断开后重配。"}
            else {status="未同步，记录已保留。请检查网络后重试。"}
        }
    }
    var needsReview:Bool{!unhandled.isEmpty}
    private func exchange(_ m:WristRoom,store:LocalStore,manual:Bool,ignore:Bool=false,verify:() throws->Void) async throws {
        func send(_ receipts:[String]) async throws -> [WristPacket] {
            try verify()
            let current=try WristData.snapshot(store)
            var body:[String:Any]=["id":m.id,"ack":receipts]
            if manual || last != current {body["packet"]=try m.packet(current)}
            let response=try await post("sync",body,device:m.device)
            try verify()
            guard response.ready==true,let q=response.queue else {throw WristProblem.invalid}
            last=current;return q
        }
        let queue=try await send([])
        let k="watch5.receipts."+store.spaceFileToken
        var seen=UserDefaults.standard.stringArray(forKey:k) ?? [],ack=[String](),failed=""
        for packet in queue {
            try verify()
            if seen.contains(packet.id) || (ignore && packet.id==unhandled){ack.append(packet.id);continue}
            do {
                guard try WristData.apply(m.open(packet),store) else{throw WristProblem.invalid}
                seen.append(packet.id);ack.append(packet.id);UserDefaults.standard.set(Array(seen.suffix(512)),forKey:k)
            }catch{if failed.isEmpty{failed=packet.id}}
        }
        if !ack.isEmpty {_=try await send(ack)}
        try verify();unhandled=failed
        status=failed.isEmpty ? "已更新 · "+Date().formatted(date:.omitted,time:.shortened):"有待核对记录，请检查计划或账本后重试。"
    }
}

struct WristPairSection:View {
    @EnvironmentObject private var store:LocalStore
    @ObservedObject private var link=WristLink.shared
    @State private var askIgnore=false
    var body:some View {
        Section {
            Link("fxerly.asia:8443/watch",destination:URL(string:"https://fxerly.asia:8443/watch")!)
            Group {
                if link.paired {
                    Button("立即同步"){act("sync")}
                    if link.needsReview {
                        Button(askIgnore ? "确认忽略，不写入":"忽略这条回传",role:.destructive){
                            if askIgnore {act("ignore")} else {askIgnore=true}
                        }
                    }
                    Button("解除配对",role:.destructive){act("stop")}
                }else if !link.code.isEmpty {
                    Text(link.check.isEmpty ? "配对码":"核对数字").font(.caption)
                    Text(link.check.isEmpty ? link.code:link.check).font(.title.monospacedDigit().bold()).privacySensitive()
                    if !link.check.isEmpty {Button("数字一致，允许配对"){act("confirm")}}
                    Button("取消配对",role:.cancel){act("stop")}
                }else{Button("生成配对码"){act("start")}}
            }
            .disabled(link.busy || link.blocked)
            if !link.status.isEmpty{Text(link.status).font(.footnote).foregroundStyle(.secondary)}
        }header:{Text("腕上 Today OS")}footer:{
            Text("核对数字后共享今日任务、日程、错题、消息和校园卡日均余额。手表操作会回传本账号。")
        }
        .task(id:store.spaceID){
            askIgnore=false
            link.activate(store)
            while !Task.isCancelled {
                await link.run("poll",store:store)
                do{try await Task.sleep(nanoseconds:2_500_000_000)}catch{return}
            }
        }
    }
    private func act(_ v:String){askIgnore=false;Task{await link.run(v,store:store)}}
}
