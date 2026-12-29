import SwiftUI

/// 管理员控制台。
/// 入口显隐由 AuthStore 从服务端拉到的身份决定；每个子页面调用的接口也都会在服务端
/// 逐项校验管理员身份，所以非 fxerly 账号即使拿到路径也拿不到数据。
struct AdminPage: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var status: AdminStatus?
    @State private var phase: AdminPhase = .idle

    var body: some View {
        LSPage(no: "AD", en: "ADMIN", title: "管理员控制台",
               subtitle: "服务端逐项校验管理员身份。",
               sideTop: "ROOT", sideBottom: auth.isAdmin ? "FXERLY" : "LOCKED") {
            switch phase {
            case .idle, .loading:
                AdminLoadingCard(text: "正在向服务端确认管理员身份…")
            case .failed(let message):
                AdminErrorCard(text: message, retry: { Task { await load() } })
            case .ready:
                if let status, status.admin == true {
                    content(status)
                } else {
                    AdminErrorCard(text: "服务端未确认管理员身份：仅 fxerly 账号可用。",
                                   retry: { Task { await load() } })
                }
            }
        }
        .task { await load() }
    }

    private func content(_ status: AdminStatus) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                    HStack(spacing: DS.Spacing.sm) {
                        Rectangle()
                            .fill(DS.Palette.success)
                            .frame(width: 5, height: 5)
                            .rotationEffect(.degrees(45))
                        Text("服务端已确认管理员")
                            .font(DS.Typography.label)
                            .tracking(1.4)
                            .foregroundStyle(DS.Palette.success)
                        Spacer(minLength: 0)
                    }
                    Text(status.user ?? auth.accountName)
                        .font(DS.Typography.body.monospaced().weight(.bold))
                        .foregroundStyle(DS.Palette.text1)
                    Text("下面的能力按服务端现有管理接口接入；切换账号后入口与接口都会失效。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text4)
                        .lineSpacing(2)
                }
            }

            LSSection(index: "01", title: "审核与题库", trailing: "CONTENT")
                .padding(.top, DS.Layout.gutter)

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: 0) {
                    LSRouteRow(title: "审核入库",
                               subtitle: "AI 初稿与待审条目的人工复核",
                               value: "进入", icon: "tray.and.arrow.down") {
                        AdminReviewView()
                    }
                    adminDivider
                    LSRouteRow(title: "题库导入",
                               subtitle: "粘贴题目文本，写入管理员题库",
                               value: "进入", icon: "square.and.arrow.down") {
                        AdminExamView()
                    }
                }
            }

            LSSection(index: "02", title: "账号与资源", trailing: "OPS")
                .padding(.top, DS.Layout.gutter)

            DSCard(padding: DS.Spacing.md) {
                VStack(alignment: .leading, spacing: 0) {
                    LSRouteRow(title: "成员管理",
                               subtitle: "查看账号、移除成员、清理过期访客",
                               value: "进入", icon: "person.2") {
                        AdminMembersView()
                    }
                    adminDivider
                    LSRouteRow(title: "云盘清理",
                               subtitle: "用量统计、临时残留、孤儿文件、过期分享",
                               value: "进入", icon: "externaldrive") {
                        AdminDriveView()
                    }
                    adminDivider
                    LSRouteRow(title: "热更新发布",
                               subtitle: "查看内容数据集版本并刷新发布缓存",
                               value: "进入", icon: "arrow.triangle.2.circlepath") {
                        AdminContentView()
                    }
                    adminDivider
                    LSRouteRow(title: "更新日志",
                               subtitle: "查看已发布日志，追加新的版本记录",
                               value: "进入", icon: "clock.arrow.circlepath") {
                        AdminChangelogView()
                    }
                }
            }

            LSSection(index: "03", title: "邀请码", trailing: "INVITE")
                .padding(.top, DS.Layout.gutter)

            DSCard(padding: DS.Spacing.md) {
                LSRouteRow(title: "邀请码管理",
                           subtitle: "生成、查看已用次数与有效期、吊销",
                           value: "进入", icon: "ticket") {
                    AdminInvitesView()
                }
            }
        }
    }

    private func load() async {
        phase = .loading
        await auth.refreshAdminStatus()
        guard auth.isAdmin else {
            phase = .failed("服务端未确认管理员身份：仅 fxerly 账号可用。")
            return
        }
        guard let client = await sync.activeClient() else {
            phase = .failed("连不上电脑端服务，先确认同步地址与网络。")
            return
        }
        do {
            status = try await client.adminStatus()
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

// MARK: - 共用小部件

enum AdminPhase: Equatable {
    case idle
    case loading
    case ready
    case failed(String)
}

/// 模块内的分隔线，与设置页行分隔保持一致。
var adminDivider: some View {
    Rectangle()
        .fill(DS.Palette.separator)
        .frame(height: 1)
}

struct AdminLoadingCard: View {
    let text: String

    var body: some View {
        DSCard {
            HStack(spacing: DS.Spacing.sm) {
                ProgressView().controlSize(.small)
                Text(text)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                Spacer(minLength: 0)
            }
        }
    }
}

struct AdminErrorCard: View {
    let text: String
    var retry: (() -> Void)?

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.tight) {
                    Rectangle()
                        .fill(DS.Palette.danger)
                        .frame(width: 2)
                    Text(text)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text2)
                        .lineSpacing(2)
                    Spacer(minLength: 0)
                }
                if let retry {
                    Button {
                        retry()
                    } label: {
                        Text("重试").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                }
            }
        }
    }
}

struct AdminNotice: View {
    let text: String
    var tint: Color = DS.Palette.success

    var body: some View {
        HStack(alignment: .top, spacing: DS.Spacing.tight) {
            Rectangle()
                .fill(tint)
                .frame(width: 2)
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text2)
                .lineSpacing(2)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.sm)
        .background(DS.Palette.card3.opacity(0.4))
    }
}

struct AdminKVRow: View {
    let label: String
    let value: String
    var tint: Color = DS.Palette.text2
    var last: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: DS.Spacing.control) {
                Text(label)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text4)
                Spacer(minLength: 6)
                Text(value)
                    .font(DS.Typography.small.monospaced().weight(.medium))
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, DS.Spacing.tight)
            if !last {
                Rectangle()
                    .fill(DS.Palette.separator)
                    .frame(height: 1)
            }
        }
    }
}

/// 模块内的小标签。
struct AdminTag: View {
    let text: String
    var tint: Color = DS.Palette.text3

    var body: some View {
        Text(text)
            .font(DS.Typography.label)
            .tracking(0.6)
            .foregroundStyle(tint)
            .padding(.horizontal, DS.Spacing.tight)
            .padding(.vertical, DS.Spacing.xxs)
            .background(tint.opacity(0.10))
            .overlay(Rectangle().stroke(tint.opacity(0.28), lineWidth: 1))
    }
}
