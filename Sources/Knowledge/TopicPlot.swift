import Foundation

/// A highlighted sample is always recomputed from the same function as the curve.
struct TopicPlot {
    let name:String
    let values:[Double]
    let cursor:Int
    let reading:String
    static func make(_ id:String, _ position:Int)->Self? {
        let i=min(8,max(1,position))
        func plot(_ text:String,_ unit:String,_ value:(Double)->Double)->Self {
            let samples=(1...8).map {value(Double($0))}
            let reading=String(format:"%.3g",samples[i-1])+" "+unit
            return Self(name:text,values:samples,cursor:i-1,reading:reading)
        }
        switch id {
        case "impulse": return plot("反弹 \(i) m/s · 合冲量","N·s") { -1-0.2*$0 }
        case "sequence":return plot("aₙ = 3n − 1 · 前 \(i) 项和","") { $0*(3*$0+1)/2 }
        case "ratio":return plot("首项 3，公比 2 · 前 \(i) 项和","") { 3*(pow(2,$0)-1) }
        case "circuit":return plot("E = 6 V，r = 1 Ω · R = \(i) Ω 的路端电压","V") {6*$0/($0+1)}
        case "zone":return plot("120°E 为 10 时 · 向西 \(15*i)°","时") {10-$0}
        case "sun":return plot("春分 · 北纬 \(10*i)° 的正午太阳高度","°") {90-10*$0}
        case "crystal":return plot("\(i) 个顶点各放一粒 · 晶胞实际占有","粒") {$0/8}
        case "ellipse":return plot("a = 10，c = \(i) · 离心率","") {$0/10}
        case "capacitor":return plot("平行板断电 · 板距增至 \(i) 倍时的电容","倍") {1/$0}
        case "jet":return plot("垂直撞墙 · 水速 \(i) m/s 时的冲力","N") {0.2*$0*$0}
        case "power":return plot("E = 6 V，r = 2 Ω · R = \(i) Ω 的输出功率","W") {36*$0/(($0+2)*($0+2))}
        case "induction":return plot("50 匝，每匝变化 8 mWb · 用时 0.\(i) s","V") {4/$0}
        case "density":return plot("组成不变 · 边长增至 \(i) 倍时的密度","倍") {1/($0*$0*$0)}
        case "affine":return plot("a₁ = 1，aₙ₊₁ = 2aₙ + 3 · 第 \(i) 项","") {4*pow(2,$0-1)-3}
        case "shift":return plot("首项 1 · 错位相减求前 \(i) 项和","") {($0-1)*pow(2,$0)+1}
        case "parabola":return plot("y² = 8x，x = \(i) · 到焦点的距离","") {$0+2}
        case "daylight":return plot("昼弧 \(90+15*i)° · 昼长","小时") {6+$0}
        case "charge":return plot("同一正点电荷 · 距离 \(i) 倍时场强","倍") {1/($0*$0)}
        case "electro":return plot("0.\(i) mol 电子 · Cu²⁺ 完全利用电流析铜","mol") {$0/20}
        case "spring":return plot("两滑块各 1 kg，初速 \(i) 和 0 m/s · 最高弹性势能","J") {$0*$0/4}
        case "titrate":return plot("同浓度，20 mL 醋酸 · 加入 \(i*2) mL NaOH，已中和","%") {$0*10}
        default: return nil
        }
    }
}
