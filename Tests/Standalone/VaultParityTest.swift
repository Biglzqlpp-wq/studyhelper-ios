import Foundation

// 本进程只在内存中生成临时凭据和密文。这里没有网络、Keychain 或应用数据目录。
final class APIClient {
    var user = " School-TEST "
    let token: String? = nil
    var meta: [String: Any] = ["ok": true, "hasCanary": false, "namespaces": ["ledger": 0]]
    var rows = [[String: Any]]()
    var operations = [String]()
    var dropped = false
    var raced = false

    func getData(path: String, query: [URLQueryItem]) async throws -> Data {
        operations.append(path)
        if path.hasSuffix("/meta") { return try JSONSerialization.data(withJSONObject: meta) }
        precondition(path == "api/e2ee/pull" && query.first?.value == "ledger")
        return try JSONSerialization.data(withJSONObject: ["ok": true, "ns": "ledger", "items": rows, "count": rows.count])
    }

    func postData(path: String, body: [String: Any], timeout: TimeInterval) async throws -> Data {
        operations.append(path + ".write")
        if path.hasSuffix("/meta") {
            precondition(!operations.contains("api/e2ee/push.write"))
            meta["hasCanary"] = true
            meta["canary"] = body["canary"]
            if raced { return try JSONSerialization.data(withJSONObject: ["ok": false, "code": "CANARY_EXISTS", "canary": body["canary"]!]) }
            return try JSONSerialization.data(withJSONObject: meta)
        }
        guard let items = body["items"] as? [[String: Any]] else { fatalError("missing ledger items") }
        if !dropped {
            for item in items {
                let id = item["id"] as! String
                rows.removeAll { $0["id"] as? String == id }
                rows.append(item)
            }
        }
        return try JSONSerialization.data(withJSONObject: ["ok": true, "accepted": items.count])
    }
}

private struct Record: E2EESyncable, Equatable {
    var id: String
    var updatedAt: String
    var amount: Int
}

@main
struct VaultParityTest {
    static func main() async throws {
        let api = APIClient()
        let first = UUID().uuidString
        let second = UUID().uuidString + " "
        let one = Record(id: "acct.p0", updatedAt: "2026-12-26T10:00:00.000Z", amount: 1025)
        let two = Record(id: "acct.bank", updatedAt: "2026-12-26T11:00:00.000Z", amount: -525)
        func run(_ phrase: String, _ rows: [Record]) async throws -> [Record] {
            try await E2EEVaultClient.syncNamespace("ledger", localItems: rows, client: api, passphrase: phrase)
        }
        do { _ = try await run(first, [one]); fatalError("implicit initialization") }
        catch E2EEError.serverMessage { }
        precondition(api.operations == ["api/e2ee/meta"])
        api.operations = []
        _ = try await E2EEVaultClient.verifyOrInitCanary(client: api, passphrase: first)
        _ = try await run(first, [one])
        precondition(api.operations == ["api/e2ee/meta","api/e2ee/meta.write","api/e2ee/meta","api/e2ee/pull","api/e2ee/push.write","api/e2ee/pull"])
        let stale = api.rows
        api.user = "school-test"
        let fetched = try await run(first, [])
        precondition(fetched == [one])
        api.operations = []
        api.meta = ["ok": true, "hasCanary": false, "namespaces": ["ledger": 1]]
        do { _ = try await run(second, [two]); fatalError("initialized nonempty vault") }
        catch E2EEError.serverMessage { }
        precondition(api.operations == ["api/e2ee/meta"])
        api.meta = ["ok": true, "hasCanary": false, "namespaces": ["ledger": 0]]
        api.raced = true
        api.rows = []
        api.operations = []
        _ = try await E2EEVaultClient.verifyOrInitCanary(client: api, passphrase: second)
        let changed = try await run(second, [one, two])
        precondition(changed == [two, one])
        let saved = api.rows
        api.operations = []
        do { _ = try await run(first, [one]); fatalError("old credential accepted") }
        catch E2EEError.wrongPassphrase { }
        precondition(api.operations == ["api/e2ee/meta"])
        api.rows = stale
        do { _ = try await run(second, [one]); fatalError("unreadable rows overwritten") }
        catch E2EEError.serverMessage { }
        precondition(!api.operations.contains("api/e2ee/push.write"))
        api.rows = saved
        let again = try await run(second, [])
        precondition(again == [two, one])
        api.operations = []
        do {
            _ = try await E2EEVaultClient.syncNamespace("ledger", localItems: [one], client: api, passphrase: second) { false }
            fatalError("stale account accepted")
        } catch is CancellationError {}
        precondition(api.operations.isEmpty)
        api.dropped = true
        api.rows = []
        do { _ = try await run(second, [two]); fatalError("missing ack accepted") }
        catch E2EEError.serverMessage {}
        print("Vault parity PASS: empty, casing, key change, stale rows, races, missing ack")
    }
}
