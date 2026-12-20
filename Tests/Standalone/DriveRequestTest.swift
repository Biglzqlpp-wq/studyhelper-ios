import Foundation

// The executable builds the actual drive client and models without UI or account storage.
enum APIError: Error {
    case badURL, badPayload, forbidden, unauthorized, http(Int), server(String)
}
enum APIClient {
    static func classify(_ error: NSError) -> (title: String, advice: String) {
        return (error.localizedDescription, "")
    }
}
struct StudyReaderInput { let name: String; let content: String }

@main
struct DriveRequestTest {
    static func main() throws {
        let client = DriveService(baseURL: URL(string: "https://school.invalid/")!,
                                  user: "测试同学", token: "example-only")
        let fileID = "0040aa734ffe"
        func items(_ url: URL) -> [String: String] {
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            precondition(parts.path == "/api/drive/file")
            return Dictionary(uniqueKeysWithValues: parts.queryItems!.map { ($0.name, $0.value!) })
        }
        for download in [false, true] {
            let req = try client.fileRequest(id: fileID, download: download)
            let q = items(req.url!)
            precondition(q["id"] == fileID && q["user"] == "测试同学" && q["token"] == nil)
            precondition(q["download"] == (download ? "1" : nil))
            precondition(req.value(forHTTPHeaderField: "X-Study-Token") == "example-only")
            precondition(!req.httpShouldHandleCookies)
        }
        precondition(items(client.streamURL(id: fileID)!)["id"] == fileID)
        precondition(client.streamURL(id: "") == nil)
        do {
            _ = try client.fileRequest(id: "", download: true)
            fatalError("empty id")
        } catch APIError.badURL {}
        let req = try client.fileRequest(id: fileID, download: true)
        func check(_ status: Int, _ length: Int64) throws {
            let response = HTTPURLResponse(url: req.url!, statusCode: status,
                                           httpVersion: nil, headerFields: nil)!
            try DriveService.verifyFile(response, bytes: length, expected: 100)
        }
        try check(200, 100)
        for (status, length) in [(200, 99), (200, 101), (206, 100), (401, 100), (404, 100)] {
            do {
                try check(status, Int64(length))
                fatalError("invalid download accepted")
            } catch is APIError {}
        }
        print("Drive request tests passed")
    }
}
