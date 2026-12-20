import Foundation

@main struct SleepXMLTest {
    static func main() throws {
        let flag = ImportCancelFlag()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xml")
        defer { try? FileManager.default.removeItem(at: url) }
        func parse(_ input: String) throws -> HealthXMLImportSummary {
            try ("<HealthData>" + input + "</HealthData>").write(to: url, atomically: true, encoding: .utf8)
            return try SleepXMLImporter.parse(url: url, cancelFlag: flag) { _, _, _ in }
        }
        let samples = """
        <Record type="HKCategoryTypeIdentifierSleepAnalysis" value="HKCategoryValueSleepAnalysisAsleepREM" startDate="2026-12-18 22:00:00 +0800" endDate="2026-12-18 23:30:00 +0800"/>
        <Record type="HKCategoryTypeIdentifierSleepAnalysis" value="HKCategoryValueSleepAnalysisAsleep" startDate="2026-12-18 22:30:00 +0800" endDate="2026-12-19 05:30:00 +0800"/>
        <Record type="HKCategoryTypeIdentifierSleepAnalysis" value="HKCategoryValueSleepAnalysisAwake" startDate="2026-12-19 05:30:00 +0800" endDate="2026-12-19 06:30:00 +0800"/>
        <Record type="HKCategoryTypeIdentifierSleepAnalysis" value="HKCategoryValueSleepAnalysisInBed" startDate="2026-12-18 19:00:00 +0800" endDate="2026-12-19 06:30:00 +0800"/>
        """
        let plain = try parse(samples + samples)
        precondition(plain.scores.isEmpty && plain.days.count == 1 && plain.days.values.first == 7.5)
        let explicit = """
        <SleepScore date="2026-12-19" sourceName="A" value="88"/>
        <SleepScore date="2026-12-19" sourceName="A" value="88"/>
        <Record type="SleepScore" date="2026-12-19" sourceName="B" value="0"/>
        <Record type="AppleSleepScore" date="2026-12-19" sourceName="C" value="100"/>
        <SleepScore date="2026-12-19" sourceName="X" value="77"/>
        <SleepScore date="2026-12-19" sourceName="X" value="99"/>
        <SleepScore date="2026-12-19" sourceName="A" value="95" creationDate="2026-12-20 00:10:00 +0800"/>
        <SleepScore date="2026-02-31" sourceName="Bad" value="91"/>
        <SleepScore date="2026-12-19" sourceName="Bad" value="101"/>
        <Record type="Energy" date="2026-12-19" sourceName="Bad" value="78"/>
        """
        let scores = try parse(explicit)
        precondition(scores.days.isEmpty && scores.scores.map(\.value) == [95,0,100])
        let all = try parse(String(repeating: "<Record type=\"Other\"/>", count: 50000) + samples + explicit)
        precondition(all.days == plain.days && all.totalRecords >= 50000 && all.scores.count == 3)
        flag.cancel()
        do { _ = try parse(samples); fatalError("cancel ignored") }
        catch HealthXMLImportError.cancelled {}
        print("Sleep XML regression passed")
    }
}
