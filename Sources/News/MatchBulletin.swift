import Foundation

// Seconds since Unix epoch. A transport timestamp never replaces the upstream observation time.
struct MatchBulletin: Decodable, Sendable {
    let version: Int
    let updated: Double
    let source: String
    let matches: [Row]

    struct Row: Decodable, Sendable {
        let id, tournament, status, home, away: String
        let start: Double
        let homeScore, awayScore, room: Int?
        let format, stage: String?
    }

    static func parse(_ data:Data, now:Date) -> (rows:[CS2MatchItem], date:Date, origin:String)? {
        guard data.count<=512_000, let doc=try? JSONDecoder().decode(Self.self,from:data),
              doc.version==1, (1...200).contains(doc.matches.count), !doc.source.isEmpty, doc.source.count<=40 else {return nil}
        let time=Date(timeIntervalSince1970:doc.updated)
        guard (-120...172800).contains(now.timeIntervalSince(time)) else {return nil}
        var ids=Set<String>()
        var rows=[CS2MatchItem]()
        for r in doc.matches {
            guard r.start>0, abs(r.start-doc.updated)<60*86400, ["live","finished","upcoming"].contains(r.status),
                  !r.id.isEmpty,r.id.count<=80,!r.home.isEmpty,!r.away.isEmpty,
                  r.home.count<=72,r.away.count<=72, r.tournament.count<=160,ids.insert(r.id).inserted else { continue }
            let done=r.status=="finished"
            let hs=r.homeScore ?? -1, ascore=r.awayScore ?? -1
            let known=r.status != "upcoming" && (0...99).contains(hs) && (0...99).contains(ascore)
            func team(_ name:String, _ score:Int, _ other:Int)->CS2TeamSide {
                CS2TeamSide(name:name,shortName:name,logoURL:nil,score:known ? String(score) : "–",isWinner:done && known && score>other)
            }
            rows.append(CS2MatchItem(id:r.id,timestamp:Date(timeIntervalSince1970:r.start),format:r.format ?? "",
                stage:r.stage ?? "",tournament:r.tournament,isHighlighted:r.status=="live",
                left:team(r.home,hs,ascore),right:team(r.away,ascore,hs),isMarkedFinished:done,
                isMarkedLive:r.status=="live",biliLiveRoomID:r.room.flatMap { $0 > 0 ? $0 : nil }))
        }
        return rows.isEmpty ? nil : (rows,time,doc.source)
    }
}
