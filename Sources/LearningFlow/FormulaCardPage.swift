import SwiftUI

// MARK: - 6 公式卡与单位校验器
//
// 物理 / 化学常用公式做成结构化卡片：变量有固定量纲与候选单位，
// 输入数值后本地换算到 SI、计算，再换算回所选结果单位。
// 单位不匹配会直接拒绝（例如把「分钟」填进长度），不静默出数。

enum LFUnitKind: String, CaseIterable, Hashable {
    case length, time, mass, speed, force, energy, power, pressure
    case area, volume, density, temperature, temperatureDelta
    case amount, concentration, molarMass, specificHeat
    case voltage, current, resistance, frequency, dimensionless

    var title: String {
        switch self {
        case .length: return "长度"
        case .time: return "时间"
        case .mass: return "质量"
        case .speed: return "速度"
        case .force: return "力"
        case .energy: return "能量"
        case .power: return "功率"
        case .pressure: return "压强"
        case .area: return "面积"
        case .volume: return "体积"
        case .density: return "密度"
        case .temperature: return "温度"
        case .temperatureDelta: return "温差"
        case .amount: return "物质的量"
        case .concentration: return "浓度"
        case .molarMass: return "摩尔质量"
        case .specificHeat: return "比热容"
        case .voltage: return "电压"
        case .current: return "电流"
        case .resistance: return "电阻"
        case .frequency: return "频率"
        case .dimensionless: return "无量纲"
        }
    }
}

struct LFUnit: Hashable {
    let symbol: String
    /// 换算到 SI 的倍率（SI 值 = 输入值 × factor）。
    let factor: Double
}

enum LFUnits {
    static let table: [LFUnitKind: [LFUnit]] = [
        .length: [LFUnit(symbol: "mm", factor: 0.001),
                  LFUnit(symbol: "cm", factor: 0.01),
                  LFUnit(symbol: "m", factor: 1),
                  LFUnit(symbol: "km", factor: 1000)],
        .time: [LFUnit(symbol: "s", factor: 1),
                LFUnit(symbol: "min", factor: 60),
                LFUnit(symbol: "h", factor: 3600)],
        .mass: [LFUnit(symbol: "g", factor: 0.001),
                LFUnit(symbol: "kg", factor: 1),
                LFUnit(symbol: "t", factor: 1000)],
        .speed: [LFUnit(symbol: "m/s", factor: 1),
                 LFUnit(symbol: "km/h", factor: 1 / 3.6)],
        .force: [LFUnit(symbol: "N", factor: 1),
                 LFUnit(symbol: "kN", factor: 1000)],
        .energy: [LFUnit(symbol: "J", factor: 1),
                  LFUnit(symbol: "kJ", factor: 1000)],
        .power: [LFUnit(symbol: "W", factor: 1),
                 LFUnit(symbol: "kW", factor: 1000)],
        .pressure: [LFUnit(symbol: "Pa", factor: 1),
                    LFUnit(symbol: "kPa", factor: 1000)],
        .area: [LFUnit(symbol: "cm²", factor: 0.0001),
                LFUnit(symbol: "m²", factor: 1)],
        .volume: [LFUnit(symbol: "cm³", factor: 0.000001),
                  LFUnit(symbol: "mL", factor: 0.000001),
                  LFUnit(symbol: "L", factor: 0.001),
                  LFUnit(symbol: "m³", factor: 1)],
        .density: [LFUnit(symbol: "g/cm³", factor: 1000),
                   LFUnit(symbol: "kg/m³", factor: 1)],
        .temperature: [LFUnit(symbol: "K", factor: 1)],
        .temperatureDelta: [LFUnit(symbol: "℃", factor: 1),
                            LFUnit(symbol: "K", factor: 1)],
        .amount: [LFUnit(symbol: "mmol", factor: 0.001),
                  LFUnit(symbol: "mol", factor: 1)],
        .concentration: [LFUnit(symbol: "mmol/L", factor: 1),
                         LFUnit(symbol: "mol/L", factor: 1000)],
        .molarMass: [LFUnit(symbol: "g/mol", factor: 0.001),
                     LFUnit(symbol: "kg/mol", factor: 1)],
        .specificHeat: [LFUnit(symbol: "J/(kg·℃)", factor: 1)],
        .voltage: [LFUnit(symbol: "mV", factor: 0.001),
                   LFUnit(symbol: "V", factor: 1)],
        .current: [LFUnit(symbol: "mA", factor: 0.001),
                   LFUnit(symbol: "A", factor: 1)],
        .resistance: [LFUnit(symbol: "Ω", factor: 1),
                      LFUnit(symbol: "kΩ", factor: 1000)],
        .frequency: [LFUnit(symbol: "Hz", factor: 1),
                     LFUnit(symbol: "kHz", factor: 1000)],
        .dimensionless: [LFUnit(symbol: "倍", factor: 1),
                         LFUnit(symbol: "%", factor: 1)]
    ]

    static func list(_ kind: LFUnitKind) -> [LFUnit] {
        table[kind] ?? [LFUnit(symbol: "—", factor: 1)]
    }

    static func unit(_ symbol: String, kind: LFUnitKind) -> LFUnit? {
        list(kind).first { $0.symbol == symbol }
    }
}

struct FormulaVariable: Identifiable, Hashable {
    let symbol: String
    let name: String
    let kind: LFUnitKind
    let defaultUnit: String

    var id: String { symbol }
}

struct FormulaCard: Identifiable {
    let id: String
    let subject: String
    let name: String
    let expression: String
    let note: String
    let resultKind: LFUnitKind
    let resultUnit: String
    let variables: [FormulaVariable]
    let sample: [String: Double]
    let compute: ([String: Double]) -> Double?
}

enum FormulaCatalog {
    static let cards: [FormulaCard] = [
        FormulaCard(
            id: "speed",
            subject: "物理",
            name: "速度",
            expression: "v = s / t",
            note: "匀速直线运动；s 是路程，t 是时间。",
            resultKind: .speed,
            resultUnit: "m/s",
            variables: [
                FormulaVariable(symbol: "s", name: "路程", kind: .length, defaultUnit: "m"),
                FormulaVariable(symbol: "t", name: "时间", kind: .time, defaultUnit: "s")
            ],
            sample: ["s": 100, "t": 20],
            compute: { input in
                guard let s = input["s"], let t = input["t"], t != 0 else { return nil }
                return s / t
            }
        ),
        FormulaCard(
            id: "density",
            subject: "物理",
            name: "密度",
            expression: "ρ = m / V",
            note: "质量除以体积；注意体积单位换算（1 cm³ = 1 mL）。",
            resultKind: .density,
            resultUnit: "g/cm³",
            variables: [
                FormulaVariable(symbol: "m", name: "质量", kind: .mass, defaultUnit: "g"),
                FormulaVariable(symbol: "V", name: "体积", kind: .volume, defaultUnit: "cm³")
            ],
            sample: ["m": 54, "V": 20],
            compute: { input in
                guard let m = input["m"], let v = input["V"], v != 0 else { return nil }
                return m / v
            }
        ),
        FormulaCard(
            id: "gravity",
            subject: "物理",
            name: "重力",
            expression: "G = m g",
            note: "g 取 9.8 N/kg；结果单位 N。",
            resultKind: .force,
            resultUnit: "N",
            variables: [FormulaVariable(symbol: "m", name: "质量", kind: .mass, defaultUnit: "kg")],
            sample: ["m": 5],
            compute: { input in input["m"].map { $0 * 9.8 } }
        ),
        FormulaCard(
            id: "pressure",
            subject: "物理",
            name: "压强",
            expression: "p = F / S",
            note: "F 是压力，S 是受力面积；面积先换算到 m²。",
            resultKind: .pressure,
            resultUnit: "Pa",
            variables: [
                FormulaVariable(symbol: "F", name: "压力", kind: .force, defaultUnit: "N"),
                FormulaVariable(symbol: "S", name: "面积", kind: .area, defaultUnit: "m²")
            ],
            sample: ["F": 200, "S": 0.5],
            compute: { input in
                guard let f = input["F"], let s = input["S"], s != 0 else { return nil }
                return f / s
            }
        ),
        FormulaCard(
            id: "work",
            subject: "物理",
            name: "功",
            expression: "W = F s",
            note: "力与沿力方向位移的乘积。",
            resultKind: .energy,
            resultUnit: "J",
            variables: [
                FormulaVariable(symbol: "F", name: "力", kind: .force, defaultUnit: "N"),
                FormulaVariable(symbol: "s", name: "位移", kind: .length, defaultUnit: "m")
            ],
            sample: ["F": 20, "s": 5],
            compute: { input in
                guard let f = input["F"], let s = input["s"] else { return nil }
                return f * s
            }
        ),
        FormulaCard(
            id: "power",
            subject: "物理",
            name: "功率",
            expression: "P = W / t",
            note: "功除以时间；1 kW = 1000 W。",
            resultKind: .power,
            resultUnit: "W",
            variables: [
                FormulaVariable(symbol: "W", name: "功", kind: .energy, defaultUnit: "J"),
                FormulaVariable(symbol: "t", name: "时间", kind: .time, defaultUnit: "s")
            ],
            sample: ["W": 600, "t": 10],
            compute: { input in
                guard let w = input["W"], let t = input["t"], t != 0 else { return nil }
                return w / t
            }
        ),
        FormulaCard(
            id: "efficiency",
            subject: "物理",
            name: "机械效率",
            expression: "η = W有用 / W总 × 100%",
            note: "结果按百分数显示，范围一般在 0–100%。",
            resultKind: .dimensionless,
            resultUnit: "%",
            variables: [
                FormulaVariable(symbol: "Wu", name: "有用功", kind: .energy, defaultUnit: "J"),
                FormulaVariable(symbol: "Wt", name: "总功", kind: .energy, defaultUnit: "J")
            ],
            sample: ["Wu": 400, "Wt": 500],
            compute: { input in
                guard let useful = input["Wu"], let total = input["Wt"], total != 0 else { return nil }
                return useful / total * 100
            }
        ),
        FormulaCard(
            id: "ohm",
            subject: "物理",
            name: "欧姆定律",
            expression: "I = U / R",
            note: "电压除以电阻。",
            resultKind: .current,
            resultUnit: "A",
            variables: [
                FormulaVariable(symbol: "U", name: "电压", kind: .voltage, defaultUnit: "V"),
                FormulaVariable(symbol: "R", name: "电阻", kind: .resistance, defaultUnit: "Ω")
            ],
            sample: ["U": 6, "R": 12],
            compute: { input in
                guard let u = input["U"], let r = input["R"], r != 0 else { return nil }
                return u / r
            }
        ),
        FormulaCard(
            id: "electricPower",
            subject: "物理",
            name: "电功率",
            expression: "P = U I",
            note: "电压乘电流。",
            resultKind: .power,
            resultUnit: "W",
            variables: [
                FormulaVariable(symbol: "U", name: "电压", kind: .voltage, defaultUnit: "V"),
                FormulaVariable(symbol: "I", name: "电流", kind: .current, defaultUnit: "A")
            ],
            sample: ["U": 220, "I": 0.5],
            compute: { input in
                guard let u = input["U"], let i = input["I"] else { return nil }
                return u * i
            }
        ),
        FormulaCard(
            id: "electricWork",
            subject: "物理",
            name: "电功",
            expression: "W = U I t",
            note: "电压 × 电流 × 时间。",
            resultKind: .energy,
            resultUnit: "J",
            variables: [
                FormulaVariable(symbol: "U", name: "电压", kind: .voltage, defaultUnit: "V"),
                FormulaVariable(symbol: "I", name: "电流", kind: .current, defaultUnit: "A"),
                FormulaVariable(symbol: "t", name: "时间", kind: .time, defaultUnit: "s")
            ],
            sample: ["U": 220, "I": 0.5, "t": 60],
            compute: { input in
                guard let u = input["U"], let i = input["I"], let t = input["t"] else { return nil }
                return u * i * t
            }
        ),
        FormulaCard(
            id: "buoyancy",
            subject: "物理",
            name: "浮力",
            expression: "F = ρ g V",
            note: "ρ 为液体密度，V 为排开液体体积，g 取 9.8。",
            resultKind: .force,
            resultUnit: "N",
            variables: [
                FormulaVariable(symbol: "ρ", name: "液体密度", kind: .density, defaultUnit: "kg/m³"),
                FormulaVariable(symbol: "V", name: "排开体积", kind: .volume, defaultUnit: "m³")
            ],
            sample: ["ρ": 1000, "V": 0.001],
            compute: { input in
                guard let rho = input["ρ"], let v = input["V"] else { return nil }
                return rho * 9.8 * v
            }
        ),
        FormulaCard(
            id: "heat",
            subject: "物理",
            name: "热量",
            expression: "Q = c m Δt",
            note: "c 为比热容，Δt 为温度变化量（温差，不带绝对温度换算）。",
            resultKind: .energy,
            resultUnit: "J",
            variables: [
                FormulaVariable(symbol: "c", name: "比热容", kind: .specificHeat, defaultUnit: "J/(kg·℃)"),
                FormulaVariable(symbol: "m", name: "质量", kind: .mass, defaultUnit: "kg"),
                FormulaVariable(symbol: "Δt", name: "温差", kind: .temperatureDelta, defaultUnit: "℃")
            ],
            sample: ["c": 4200, "m": 1, "Δt": 50],
            compute: { input in
                guard let c = input["c"], let m = input["m"], let dt = input["Δt"] else { return nil }
                return c * m * dt
            }
        ),
        FormulaCard(
            id: "wave",
            subject: "物理",
            name: "波速",
            expression: "v = λ f",
            note: "波长 × 频率。",
            resultKind: .speed,
            resultUnit: "m/s",
            variables: [
                FormulaVariable(symbol: "λ", name: "波长", kind: .length, defaultUnit: "m"),
                FormulaVariable(symbol: "f", name: "频率", kind: .frequency, defaultUnit: "Hz")
            ],
            sample: ["λ": 2, "f": 340],
            compute: { input in
                guard let l = input["λ"], let f = input["f"] else { return nil }
                return l * f
            }
        ),
        FormulaCard(
            id: "mole",
            subject: "化学",
            name: "物质的量",
            expression: "n = m / M",
            note: "m 为质量，M 为摩尔质量；结果单位 mol。",
            resultKind: .amount,
            resultUnit: "mol",
            variables: [
                FormulaVariable(symbol: "m", name: "质量", kind: .mass, defaultUnit: "g"),
                FormulaVariable(symbol: "M", name: "摩尔质量", kind: .molarMass, defaultUnit: "g/mol")
            ],
            sample: ["m": 36, "M": 18],
            compute: { input in
                guard let m = input["m"], let molar = input["M"], molar != 0 else { return nil }
                return m / molar
            }
        ),
        FormulaCard(
            id: "concentration",
            subject: "化学",
            name: "物质的量浓度",
            expression: "c = n / V",
            note: "n 为溶质物质的量，V 为溶液体积；结果默认 mol/L。",
            resultKind: .concentration,
            resultUnit: "mol/L",
            variables: [
                FormulaVariable(symbol: "n", name: "溶质物质的量", kind: .amount, defaultUnit: "mol"),
                FormulaVariable(symbol: "V", name: "溶液体积", kind: .volume, defaultUnit: "L")
            ],
            sample: ["n": 0.5, "V": 2],
            compute: { input in
                guard let n = input["n"], let v = input["V"], v != 0 else { return nil }
                return n / v
            }
        ),
        FormulaCard(
            id: "idealGas",
            subject: "化学",
            name: "理想气体状态方程",
            expression: "p = n R T / V",
            note: "R = 8.314 J/(mol·K)，T 必须用开尔文温度。",
            resultKind: .pressure,
            resultUnit: "Pa",
            variables: [
                FormulaVariable(symbol: "n", name: "物质的量", kind: .amount, defaultUnit: "mol"),
                FormulaVariable(symbol: "T", name: "温度", kind: .temperature, defaultUnit: "K"),
                FormulaVariable(symbol: "V", name: "体积", kind: .volume, defaultUnit: "m³")
            ],
            sample: ["n": 1, "T": 298, "V": 0.0245],
            compute: { input in
                guard let n = input["n"], let t = input["T"], let v = input["V"], v != 0 else { return nil }
                return n * 8.314 * t / v
            }
        )
    ]

    static func list(in subject: String) -> [FormulaCard] {
        cards.filter { $0.subject == subject }
    }

    static let subjects = ["物理", "化学"]
}

// MARK: - 计算与单位校验

enum FormulaCalculator {
    struct Output {
        let valueText: String
        let unit: String
        let dimensionText: String
        let convertedText: String
    }

    enum Failure: LocalizedError {
        case missing(String)
        case badNumber(String)
        case badUnit(String, LFUnitKind)
        case zeroDenominator
        case badResultUnit(String, LFUnitKind)
        case notFinite

        var errorDescription: String? {
            switch self {
            case .missing(let name): return "还缺「\(name)」没有填。"
            case .badNumber(let name): return "「\(name)」不是有效数字。"
            case .badUnit(let symbol, let kind): return "单位 \(symbol) 不是\(kind.title)，已拒绝计算。"
            case .zeroDenominator: return "分母为 0，检查输入后再算。"
            case .badResultUnit(let symbol, let kind): return "结果单位 \(symbol) 不是\(kind.title)。"
            case .notFinite: return "结果不是有限数值，检查单位与输入。"
            }
        }
    }

    static func evaluate(card: FormulaCard,
                         values: [String: String],
                         units: [String: String],
                         resultUnit: String) -> Result<Output, Failure> {
        var si: [String: Double] = [:]
        var statements: [String] = []

        for variable in card.variables {
            let raw = (values[variable.symbol] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return .failure(.missing(variable.name)) }
            guard let number = Double(raw) else { return .failure(.badNumber(variable.name)) }
            let symbol = units[variable.symbol] ?? variable.defaultUnit
            guard let unit = LFUnits.unit(symbol, kind: variable.kind) else {
                return .failure(.badUnit(symbol, variable.kind))
            }
            let value = number * unit.factor
            si[variable.symbol] = value
            statements.append("\(variable.symbol) = \(format(number)) \(symbol) = \(format(value)) SI")
        }

        guard let resultSI = card.compute(si), resultSI.isFinite else {
            return .failure(.zeroDenominator)
        }
        guard let outputUnit = LFUnits.unit(resultUnit, kind: card.resultKind) else {
            return .failure(.badResultUnit(resultUnit, card.resultKind))
        }
        let value = resultSI / outputUnit.factor
        guard value.isFinite else { return .failure(.notFinite) }

        return .success(Output(valueText: format(value),
                               unit: outputUnit.symbol,
                               dimensionText: "量纲：\(card.resultKind.title) → \(outputUnit.symbol)",
                               convertedText: statements.joined(separator: "；")))
    }

    static func format(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        if value == 0 { return "0" }
        let absValue = abs(value)
        if absValue >= 100_000 || absValue < 0.001 {
            return String(format: "%.4e", value)
        }
        var text = String(format: "%.4f", value)
        while text.contains(".") && (text.hasSuffix("0") || text.hasSuffix(".")) {
            text.removeLast()
        }
        return text
    }
}

// MARK: - 页面

struct FormulaCardPage: View {
    @State private var subject = "物理"
    @State private var selected: FormulaCard?

    private var cards: [FormulaCard] { FormulaCatalog.list(in: subject) }

    var body: some View {
        LSPage(no: "LF-06", en: "FORMULA",
               title: "公式卡",
               subtitle: "结构化验算：输入数值，自动换算并校验单位。",
               sideTop: "\(FormulaCatalog.cards.count) 张",
               sideBottom: "SI") {

            LFSegmented(items: FormulaCatalog.subjects, title: { $0 }, selection: $subject)

            ForEach(cards) { card in
                Button {
                    selected = card
                } label: {
                    formulaRow(card)
                }
                .buttonStyle(.plain)
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("单位校验怎么工作")
                        .font(DS.Typography.label)
                        .tracking(1.4)
                        .foregroundStyle(DS.Palette.text4)
                    Text("每个变量只给同量纲的单位（长度不会出现分钟）；计算前统一换算到 SI，算完再换算回你选的结果单位。单位不匹配会直接拒绝，而不是给出一个看起来对的数。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(3)
                }
            }
        }
        .sheet(item: $selected) { card in
            FormulaCalculatorSheet(card: card)
        }
    }

    private func formulaRow(_ card: FormulaCard) -> some View {
        DSCard {
            HStack(alignment: .top, spacing: DS.Spacing.control) {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text(card.name)
                        .font(DS.Typography.bodyStrong)
                        .foregroundStyle(DS.Palette.text1)
                    Text(card.expression)
                        .font(DS.Typography.body.monospaced().weight(.semibold))
                        .foregroundStyle(DS.Palette.brass)
                    Text(card.variables.map { "\($0.symbol) \($0.kind.title)" }.joined(separator: " · "))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.text5)
                }
                Spacer(minLength: 0)
                Text("计算 ›")
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text4)
                    .padding(.top, DS.Spacing.xs)
            }
        }
    }
}

private struct FormulaCalculatorSheet: View {
    let card: FormulaCard
    @Environment(\.dismiss) private var dismiss

    @State private var values: [String: String] = [:]
    @State private var units: [String: String] = [:]
    @State private var resultUnit = ""

    var body: some View {
        NavigationStack {
            ZStack {
                LSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.md) {
                        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                            Text(card.name)
                                .font(DS.Typography.pageTitle)
                                .foregroundStyle(DS.Palette.text1)
                            Text(card.expression)
                                .font(DS.Typography.headline.monospaced().weight(.semibold))
                                .foregroundStyle(DS.Palette.brass)
                            Text(card.note)
                                .font(DS.Typography.small)
                                .foregroundStyle(DS.Palette.text4)
                                .lineSpacing(3)
                        }

                        DSCard {
                            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                                LSCardHeader(kicker: "INPUT / 输入", tag: card.subject)
                                ForEach(card.variables) { variable in
                                    inputRow(variable)
                                }
                                HStack(spacing: DS.Spacing.sm) {
                                    Text("结果单位")
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.text4)
                                    Menu {
                                        ForEach(LFUnits.list(card.resultKind), id: \.self) { unit in
                                            Button(unit.symbol) { resultUnit = unit.symbol }
                                        }
                                    } label: {
                                        Text(resultUnit)
                                            .font(DS.Typography.bodyStrong)
                                            .foregroundStyle(DS.Palette.text1)
                                            .padding(.horizontal, DS.Spacing.sm)
                                            .padding(.vertical, DS.Spacing.tight)
                                            .background(DS.Palette.card3)
                                    }
                                    Spacer()
                                    Button("用示例值") { fillSample() }
                                        .font(DS.Typography.label)
                                        .foregroundStyle(DS.Palette.accent)
                                        .buttonStyle(.plain)
                                }
                            }
                        }

                        resultCard

                        Button {
                            dismiss()
                        } label: {
                            Text("完成")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle())
                    }
                    .padding(DS.Spacing.lg)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(DS.Palette.text3)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            guard values.isEmpty else { return }
            for variable in card.variables {
                units[variable.symbol] = variable.defaultUnit
            }
            resultUnit = card.resultUnit
            fillSample()
        }
    }

    private func inputRow(_ variable: FormulaVariable) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text("\(variable.symbol) · \(variable.name)")
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.text2)
                Text(variable.kind.title)
                    .font(DS.Typography.tag)
                    .foregroundStyle(DS.Palette.text5)
            }
            .frame(width: 112, alignment: .leading)

            TextField("数值", text: Binding(
                get: { values[variable.symbol] ?? "" },
                set: { values[variable.symbol] = $0 }
            ))
            .textFieldStyle(.plain)
            .font(DS.Typography.caption.monospaced().weight(.semibold))
            .keyboardType(.decimalPad)
            .padding(DS.Spacing.sm)
            .background(DS.Palette.card3.opacity(0.45))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

            Menu {
                ForEach(LFUnits.list(variable.kind), id: \.self) { unit in
                    Button(unit.symbol) {
                        units[variable.symbol] = unit.symbol
                    }
                }
            } label: {
                Text(units[variable.symbol] ?? variable.defaultUnit)
                    .font(DS.Typography.label)
                    .foregroundStyle(DS.Palette.text2)
                    .padding(.horizontal, DS.Spacing.sm)
                    .padding(.vertical, DS.Spacing.tight)
                    .background(DS.Palette.card3.opacity(0.45))
                    .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
            }
        }
    }

    private var resultCard: some View {
        let outcome = FormulaCalculator.evaluate(card: card,
                                                 values: values,
                                                 units: units,
                                                 resultUnit: resultUnit)
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                LSCardHeader(kicker: "RESULT / 结果", tag: card.resultKind.title)
                switch outcome {
                case .success(let output):
                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                        Text(output.valueText)
                            .font(DS.Typography.numeric)
                            .foregroundStyle(DS.Palette.success)
                        Text(output.unit)
                            .font(DS.Typography.label)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Text(output.dimensionText)
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.success)
                    Text(output.convertedText)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(3)
                case .failure(let error):
                    Text(error.localizedDescription)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.warning)
                        .lineSpacing(3)
                }
            }
        }
    }

    private func fillSample() {
        for variable in card.variables {
            if let sample = card.sample[variable.symbol] {
                values[variable.symbol] = FormulaCalculator.format(sample)
            }
        }
    }
}