import SwiftUI

extension Notification.Name {
    static let verifiedVaultChanged = Notification.Name("todayos.vault.verified")
}

/// 端到端加密同步密钥管理页（挂在「我的」与「体验与生活」页）
struct E2EEKeySettingsPage: View {
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var sync: SyncEngine

    @State private var passphrase = ""
    @State private var showPlain = false
    @State private var busy = false
    @State private var statusText: String?

    var body: some View {
        LSPage(no: "KEY", en: "E2EE VAULT", title: "端到端同步密钥",
               subtitle: "同一账号在 iPhone 与 Windows 端输入同一密钥，内容先加密再上传，服务端永远不可读。",
               sideTop: "AES-256", sideBottom: "GCM") {
            DSCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    LSCardHeader(kicker: "PASSPHRASE · 账号专属密钥", tag: auth.effectiveUser)
                    HStack(spacing: 8) {
                        Group {
                            if showPlain {
                                TextField("输入或生成同步密钥", text: $passphrase)
                            } else {
                                SecureField("输入或生成同步密钥", text: $passphrase)
                            }
                        }
                        .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .font(DS.Typography.body)
                        .foregroundStyle(DS.Palette.text1)
                        .padding(10)
                        .background(DS.Palette.card3)
                        .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))

                        Button {
                            showPlain.toggle()
                        } label: {
                            Image(systemName: showPlain ? "eye.slash" : "eye")
                                .foregroundStyle(DS.Palette.text2)
                                .padding(10)
                                .background(DS.Palette.card3)
                                .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Button {
                            passphrase = E2EEKeychain.generateRecoveryPassphrase()
                            showPlain = true
                            statusText = "已生成 20 位高强度恢复密钥，请抄录并在 Windows 端输入同一密钥。"
                        } label: {
                            Text("一键生成密钥").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))

                        Button {
                            UIPasteboard.general.string = passphrase
                            statusText = "已复制同步密钥到剪贴板。"
                        } label: {
                            Text("复制密钥").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(LSButtonStyle(kind: .ghost, compact: true))
                        .disabled(passphrase.isEmpty)
                    }

                    Button {
                        Task { await saveAndVerify() }
                    } label: {
                        Text(busy ? "正在校验…" : "验证并保存")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LSButtonStyle())
                    .disabled(busy || passphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let statusText {
                        Text(statusText)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.brass)
                            .lineSpacing(3)
                    }
                }
            }

            DSCard(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("安全边界").font(DS.Typography.label).foregroundStyle(DS.Palette.brass)
                    Text("账本等数据在设备上加密。验证成功后才会替换本机密钥，不会重置云端。")
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.text3)
                        .lineSpacing(4)
                }
            }
        }
        .disabled(busy)
        .task(id: auth.effectiveUser) {
            passphrase = E2EEKeychain.load(user: auth.effectiveUser)
            showPlain = false
            statusText = nil
        }
    }

    @MainActor
    private func saveAndVerify() async {
        // Windows 按原始 UTF-8 使用口令，前后空格也可能是已设口令的一部分。
        let candidate = passphrase
        let owner = auth.effectiveUser.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !busy, !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !owner.isEmpty else { return }
        let original = E2EEKeychain.load(user: owner)
        busy = true
        showPlain = false
        statusText = nil
        defer { busy = false }
        guard let client = await sync.activeClient(),
              client.user.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == owner,
              auth.effectiveUser.lowercased() == owner else {
            statusText = "请连接同一账号的同步服务后重试。原密钥已保留。"
            return
        }
        do {
            _ = try await E2EEVaultClient.verifyOrInitCanary(client: client, passphrase: candidate)
            try Task.checkCancellation()
            guard auth.effectiveUser.lowercased() == owner else { return }
            guard original.utf8.elementsEqual(E2EEKeychain.load(user: owner).utf8) else {
                statusText = "另一窗口更新了密钥，请重新打开此页。"
                return
            }
            try E2EEKeychain.saveVerified(candidate, user: owner)
            passphrase = candidate
            statusText = "已验证并保存。打开记账本即可同步。"
            NotificationCenter.default.post(name: .verifiedVaultChanged, object: owner)
        } catch {
            guard auth.effectiveUser.lowercased() == owner else { return }
            statusText = (error as? E2EEError)?.errorDescription ?? "校验服务暂不可用，请检查网络或登录状态。原密钥已保留。"
        }
    }
}
