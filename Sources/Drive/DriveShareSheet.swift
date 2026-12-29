import SwiftUI
import UIKit

/// 下载得到的本地文件，用于弹系统分享面板。
struct DriveShareFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// UIActivityViewController 的 SwiftUI 包装（系统分享面板）。
struct DriveActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - 生成分享链接

/// 选择有效期 → 调用 /api/drive/share → 展示可复制 / 可系统分享的链接。
struct DriveShareCreateSheet: View {
    let file: DriveFile
    let service: DriveService
    var onShared: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var days = 7
    @State private var busy = false
    @State private var linkText: String?
    @State private var expiresText: String?
    @State private var errorText: String?
    @State private var copied = false

    private struct ShareOption: Identifiable {
        let title: String
        let days: Int
        var id: Int { days }
    }

    private let options: [ShareOption] = [
        ShareOption(title: "1 天", days: 1),
        ShareOption(title: "7 天", days: 7),
        ShareOption(title: "30 天", days: 30),
        ShareOption(title: "永久", days: 0)
    ]

    var body: some View {
        LSPage(no: "SHARE",
               en: "LINK",
               title: "生成分享链接",
               subtitle: file.name,
               sideTop: file.kind.label,
               sideBottom: file.sizeText) {
            if let errorText {
                ErrorBanner(message: errorText)
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    LSCardHeader(kicker: "VALIDITY / 有效期")
                    HStack(spacing: DS.Spacing.tight) {
                        ForEach(options) { option in
                            Button {
                                days = option.days
                                copied = false
                            } label: {
                                Text(option.title)
                                    .font(DS.Typography.small)
                                    .foregroundStyle(days == option.days
                                                     ? DS.Palette.text1
                                                     : DS.Palette.text3)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, DS.Spacing.sm)
                                    .background(days == option.days
                                                ? DS.Palette.accentSoft
                                                : Color.white.opacity(0.02))
                                    .overlay {
                                        Rectangle().stroke(days == option.days
                                                           ? DS.Palette.accent.opacity(0.55)
                                                           : DS.Palette.separator,
                                                           lineWidth: 1)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("链接指向服务端 /s/<id> 页面；到期或手动撤销后立即失效。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text5)
                        .lineSpacing(3)
                }
            }

            if let linkText {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Spacing.control) {
                        LSCardHeader(kicker: "LINK / 分享地址",
                                     tag: expiresText.map { "EXP \($0)" })
                        Text(linkText)
                            .font(DS.Typography.micro.monospaced())
                            .foregroundStyle(DS.Palette.text2)
                            .textSelection(.enabled)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(DS.Spacing.control)
                            .background(Color.white.opacity(0.025))
                            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        HStack(spacing: DS.Spacing.sm) {
                            Button {
                                UIPasteboard.general.string = linkText
                                copied = true
                            } label: {
                                Text(copied ? "已复制" : "复制链接")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                            if let url = URL(string: linkText) {
                                ShareLink(item: url) {
                                    Text("系统分享")
                                        .frame(maxWidth: .infinity)
                                        .font(DS.Typography.micro.weight(.semibold))
                                        .foregroundStyle(DS.Palette.text2)
                                        .padding(.horizontal, DS.Spacing.control)
                                        .padding(.vertical, DS.Spacing.sm)
                                        .background {
                                            CutCornerShape(cut: DS.Radius.cutSmall)
                                                .stroke(DS.Palette.hairline, lineWidth: 1)
                                        }
                                        .clipShape(CutCornerShape(cut: DS.Radius.cutSmall))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if let expiresText {
                            Text("有效期至：\(expiresText)")
                                .font(DS.Typography.label)
                                .foregroundStyle(DS.Palette.text4)
                        }
                    }
                }
            }

            Button {
                Task { await create() }
            } label: {
                HStack(spacing: DS.Spacing.tight) {
                    if busy {
                        ProgressView().tint(DS.Palette.text2)
                    } else {
                        Image(systemName: "link")
                            .font(DS.Typography.micro)
                    }
                    Text(busy ? "正在生成…" : (linkText == nil ? "生成链接" : "重新生成"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(LSButtonStyle(kind: .primary))
            .disabled(busy)
            .opacity(busy ? 0.5 : 1)

            Text("提示：分享链接不需要登录，拿到链接的人都能在有效期内访问；请勿把私密资料分享到公开场合。")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(3)
                .padding(.horizontal, DS.Spacing.xxs)
        }
        .studyToneColorScheme()
    }

    @MainActor
    private func create() async {
        guard !busy else { return }
        busy = true
        errorText = nil
        copied = false
        do {
            let response = try await service.share(id: file.id, days: days)
            guard let raw = response.url, !raw.isEmpty else {
                throw APIError.server("服务端没有返回分享地址")
            }
            linkText = service.absoluteURL(raw)?.absoluteString ?? raw
            if response.expiresTs > 0 {
                expiresText = DriveFormat.dateTime(Date(timeIntervalSince1970: TimeInterval(response.expiresTs)))
            } else if let expiresAt = response.expiresAt, let date = DriveFormat.date(expiresAt) {
                expiresText = DriveFormat.dateTime(date)
            } else {
                expiresText = "永久"
            }
            onShared()
        } catch {
            errorText = "生成分享失败：\(DriveErrorText.describe(error))"
        }
        busy = false
    }
}

// MARK: - 分享管理行

/// 分享管理里的一行：复制 / 打开 / 阅读（文本）/ 撤销。
struct DriveShareRow: View {
    let share: DriveShare
    let urlText: String
    let canRead: Bool
    var onCopy: () -> Void
    var onOpen: () -> Void
    var onRead: () -> Void
    var onRevoke: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.tight) {
            HStack(spacing: DS.Spacing.tight) {
                Image(systemName: share.isExpired ? "link.badge.plus" : "link")
                    .font(DS.Typography.micro)
                    .foregroundStyle(share.isExpired ? DS.Palette.text5 : DS.Palette.accent)
                Text(share.name)
                    .font(DS.Typography.bodyStrong)
                    .foregroundStyle(DS.Palette.text2)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if share.isExpired {
                    Chip(text: "已过期", tint: DS.Palette.text4)
                } else {
                    Chip(text: share.views > 0 ? "\(share.views) 次" : "有效",
                         tint: DS.Palette.success)
                }
            }

            Text(urlText)
                .font(DS.Typography.micro.monospaced())
                .foregroundStyle(DS.Palette.text4)
                .lineLimit(1)
                .textSelection(.enabled)

            HStack(spacing: DS.Spacing.tight) {
                smallButton("复制", action: onCopy)
                smallButton("打开", action: onOpen)
                if canRead {
                    smallButton("阅读", action: onRead)
                }
                Spacer(minLength: 4)
                Button(action: onRevoke) {
                    Text("撤销")
                        .font(DS.Typography.micro.weight(.semibold))
                        .foregroundStyle(DS.Palette.danger)
                        .padding(.horizontal, DS.Spacing.sm)
                        .padding(.vertical, DS.Spacing.xs)
                        .overlay(Rectangle().stroke(DS.Palette.danger.opacity(0.40), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Text("到期：\(share.expiresLabel)")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.text5)
        }
        .padding(.vertical, DS.Spacing.control)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.separator).frame(height: 1)
        }
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Typography.micro.weight(.semibold))
                .foregroundStyle(DS.Palette.text3)
                .padding(.horizontal, DS.Spacing.sm)
                .padding(.vertical, DS.Spacing.xs)
                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
