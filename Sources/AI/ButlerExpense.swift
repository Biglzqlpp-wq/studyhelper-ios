import Foundation

struct ButlerExpense:Equatable {
    let platform:String
    let cents:Int
    let category:String
    var label:String { platform+" · "+category+" "+String(format:"¥%.2f",Double(cents)/100) }

    // Only an explicit single-platform expense. Income, transfer, edits and multiple amounts open the ledger instead.
    static func parse(_ raw:String) -> Self? {
        let value=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let r=try? NSRegularExpression(pattern:#"^(?:记账|记一笔|支出)[ ：:，]*(微信|支付宝|现金|银行卡)[ ，]*(餐饮|早餐|午饭|晚饭|文具|交通|资料|零食|其他)?[ ，]*(?:花了|支出)?[ ¥￥]*([0-9]{1,6})(?:\.([0-9]{1,2}))?元?$"#),
              let m=r.firstMatch(in:value,range:NSRange(value.startIndex...,in:value)) else { return nil }
        func part(_ i:Int)->String {
            guard let range=Range(m.range(at:i),in:value) else {return ""}
            return String(value[range])
        }
        let n=(Int(part(3)) ?? 0)*100+(Int((part(4)+"00").prefix(2)) ?? 0)
        guard n>0 else {return nil}
        let groups=["早餐":"餐饮","午饭":"餐饮","晚饭":"餐饮","文具":"学习资料","资料":"学习资料","零食":"零食饮品","":"其他"]
        return ButlerExpense(platform:part(1),cents:n,category:groups[part(2)] ?? part(2))
    }
    static func note(_ text:String)->String? {
        let part=text.replacingOccurrences(of:#"^(?:记备忘|备忘录|帮我记下|记一条备忘|备忘)[：: ，]*"#,with:"",options:.regularExpression)
        return part==text || part.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? nil : part
    }
}
