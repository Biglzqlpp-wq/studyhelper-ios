import SwiftUI

struct TaskSubjectMenu:View {
    @EnvironmentObject private var store:LocalStore
    let task:PlanTask
    let owner:String
    private func color(_ s:String) -> Color {
        switch s {
        case "数学": return .blue
        case "英语": return .purple
        case "物理": return .orange
        case "地理": return .green
        case "语文": return .red
        case "化学": return .teal
        case "生物": return .mint
        case "历史": return .brown
        case "政治": return .pink
        default:return DS.Palette.brass
        }
    }
    private var tags:[String] {
        let payload:[String:Any]=["name":task.name,"subject":task.subject ?? "","subjectLocked":task.subjectLocked,"type":task.type ?? ""]
        return QuickWeekEngine.workload("classify",payload)?["tags"] as? [String] ?? [QuickWeekEngine.subject(for:task)]
    }
    var body:some View {
        let subjects=tags
        Menu {
            ForEach([""]+QuickWeekEngine.knownSubjects+["其他"],id:\.self) { value in
                Button {
                    do { try store.changeSubject(task,to:value,owner:owner) }
                    catch { GlobalToastCenter.shared.show(error.localizedDescription) }
                } label: {
                    let name=value.isEmpty ? "恢复自动识别" : value
                    if (task.subjectLocked && task.subject==value) || (!task.subjectLocked && value.isEmpty) {
                        Label(name,systemImage:"checkmark")
                    } else { Text(name) }
                }
            }
        } label: {
            HStack(spacing:DS.Spacing.xs) {
                ForEach(Array(subjects.prefix(3)),id:\.self) { name in
                    Rectangle().fill(color(name)).frame(width:5,height:11)
                    Text(name).lineLimit(1)
                }
                if subjects.count>3 {Text("+\(subjects.count-3)")}
                Image(systemName:"chevron.down").font(.caption2)
            }.font(.caption.bold()).foregroundStyle(DS.Palette.text2)
                .padding(.horizontal,DS.Spacing.tight).frame(minHeight:30).background(DS.Palette.card3)
                .contentShape(Rectangle())
        }.accessibilityLabel("更改科目，当前"+subjects.joined(separator:"、"))
        .accessibilityHint("修改后同时校正关联到这项任务的用时。")
    }
}

struct TaskDurationHint:View {
    @EnvironmentObject private var store:LocalStore
    let name:String
    let kind:String
    let subject:String
    let slot:String
    let day:String
    @Binding var minutes:String
    var longGoal = false
    @State private var hint=""
    @State private var estimate=0
    private var key:[String] {[store.spaceID,String(store.dataVersion),name,kind,subject,slot,day,String(longGoal)]}
    var body:some View {
        VStack(alignment:.leading,spacing:DS.Spacing.tight) {
            if !hint.isEmpty {
                Text(hint).font(DS.Typography.small).foregroundStyle(DS.Palette.text2)
                if estimate>0 {
                    Button(minutes==String(estimate) ? "已用建议时长 · \(estimate) 分钟" : "采用 \(estimate) 分钟") {
                        minutes=String(estimate)
                    }.buttonStyle(LSButtonStyle(kind:.ghost,compact:true))
                    .disabled(minutes==String(estimate))
                }
            }
        }
        .task(id:key) {
            hint="";estimate=0
            guard !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {return}
            do { try await Task.sleep(for:.milliseconds(200)) } catch {return}
            let task:[String:Any]=["name":name,"subject":subject,"subjectLocked":!subject.isEmpty,"type":kind,"slot":slot,"date":day,"longGoal":longGoal]
            let records=store.rawValue(forKey:"完成记录") as? [[String:Any]] ?? []
            let input:[String:Any]=["today":TaskDate.dayKey(for:Date()),"records":records,"task":task]
            guard let result=QuickWeekEngine.workload("suggest",input),
                  let reason=result["reason"] as? String,let value=result["minutes"] as? Int else {return}
            estimate=value
            if let tags=result["tags"] as? [String], tags.count>1 {
                hint=tags.joined(separator:" + ")+" · "+reason
            } else if let low=result["min"] as? Int,let high=result["max"] as? Int,low != high {
                hint="预计 \(low)–\(high) 分钟 · "+reason
            } else {hint=reason}
        }
    }
}
