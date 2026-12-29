import SwiftUI

/// 登录 / 注册。登录成功后会话进 Keychain，头像与进度跟随账号。
/// 不登录也能继续用「手填 token」的老通道，这里不做强制拦截。
struct LoginPage: View {
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var password = ""
    @State private var confirming = ""
    @State private var inviteCode = ""

    var body: some View {
        LSPage(no: "ME", en: "ACCOUNT", title: mode.title,
               subtitle: mode.subtitle,
               sideTop: "SERVER", sideBottom: auth.isSignedIn ? "SIGNED IN" : "OFFLINE OK") {

            if auth.isSignedIn {
                signedInCard
            } else {
                formCard
            }

            DSCard {
                VStack(alignment: .leading, spacing: DS.Spacing.tight) {
                    Text("说明")
                        .font(DS.Typography.label)
                        .tracking(1.1)
                        .foregroundStyle(DS.Palette.text4)
                    bullet("密码只在电脑端保存加盐哈希，手机上不存明文。")
                    bullet("登录失败不会提示账号是否存在，避免被用来试名字。")
                    bullet("不登录也能靠设置里的手填 token 同步，老流程照旧。")
                }
            }
        }
    }

    // MARK: - 已登录

    private var signedInCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                HStack(spacing: DS.Spacing.control) {
                    AvatarButton(size: 44)
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(auth.accountName)
                            .font(DS.Typography.body.weight(.bold))
                            .foregroundStyle(DS.Palette.text1)
                        Text("已登录 · 头像同步到云端")
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text4)
                    }
                    Spacer(minLength: 0)
                }

                if let message = auth.avatarMessage {
                    Text(message)
                        .font(DS.Typography.small)
                        .foregroundStyle(DS.Palette.success)
                }

                Button {
                    auth.logout()
                    dismiss()
                } label: {
                    Text("退出登录").frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle(kind: .danger))

                Text("只清这台手机的登录态，不会把电脑或其他设备踢下线。")
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(2)
            }
        }
    }

    // MARK: - 登录 / 注册表单

    private var formCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Spacing.control) {
                Picker("模式", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.pickerTitle).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if mode != .register, let recent = UserDefaults.standard.stringArray(forKey:"study.login.recent"), !recent.isEmpty {
                    Menu("切换最近使用的账号") {
                        ForEach(recent,id: \.self) { account in
                            Button(account) { username = account; password = ""; confirming = "" }
                        }
                    }
                }
                field("用户名", text: $username, placeholder: "2-20 位，字母数字下划线或中文")
                field("密码", text: $password, placeholder: "至少 4 位", secure: true)
                if mode == .register {
                    field("确认密码", text: $confirming, placeholder: "再输一遍", secure: true)
                    field("邀请码", text: $inviteCode, placeholder: "向管理员索取，8 位")
                }

                if let error = auth.lastError {
                    HStack(alignment: .top, spacing: DS.Spacing.tight) {
                        Rectangle().fill(DS.Palette.danger).frame(width: 2)
                        Text(error)
                            .font(DS.Typography.small)
                            .foregroundStyle(DS.Palette.text2)
                            .lineSpacing(2)
                        Spacer(minLength: 0)
                    }
                    .padding(DS.Spacing.sm)
                    .background(DS.Palette.card3.opacity(0.4))
                }

                Button {
                    submit()
                } label: {
                    HStack(spacing: DS.Spacing.tight) {
                        Text(mode.actionTitle)
                        if auth.busy { ProgressView().controlSize(.mini) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LSButtonStyle())
                .disabled(!canSubmit)

                Text(mode.footnote)
                    .font(DS.Typography.small)
                    .foregroundStyle(DS.Palette.text5)
                    .lineSpacing(2)
            }
        }
    }

    // MARK: - 表单状态

    private enum Mode: String, CaseIterable, Identifiable {
        case login, register

        var id: String { rawValue }

        var title: String { self == .login ? "登录账号" : "注册账号" }
        var pickerTitle: String { self == .login ? "登录" : "注册" }
        var actionTitle: String { self == .login ? "登录" : "注册并登录" }
        var subtitle: String {
            self == .login
                ? "登进自己的账号，头像和进度在各端一致。"
                : "注册需要管理员签发的邀请码，密码至少 4 位。"
        }
        var footnote: String {
            self == .login
                ? "手机和电脑要在同一网络，或电脑的公网地址可达。连接地址在设置里维护。"
                : "邀请码一次性使用、可设有效期；注册成功后自动登录，同一个名字只能注册一次。"
        }
    }

    @State private var mode: Mode = .login

    private var canSubmit: Bool {
        guard !auth.busy else { return false }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2, password.count >= 4 else { return false }
        if mode == .register {
            return password == confirming
                && !inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    private func submit() {
        auth.lastError = nil
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            if mode == .register {
                await auth.register(username: name, password: password, inviteCode: inviteCode)
            } else {
                await auth.login(username: name, password: password)
            }
            if auth.isSignedIn { dismiss() }
        }
    }

    // MARK: - 小部件

    private func field(_ label: String, text: Binding<String>,
                       placeholder: String, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(label)
                .font(DS.Typography.label)
                .tracking(1.1)
                .foregroundStyle(DS.Palette.text4)
            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .font(DS.Typography.small.monospaced())
            .foregroundStyle(DS.Palette.text1)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(DS.Spacing.control)
            .background(DS.Palette.card3.opacity(0.5))
            .overlay(Rectangle().stroke(DS.Palette.separator, lineWidth: 1))
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.tight) {
            Text("·")
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.accent)
            Text(text)
                .font(DS.Typography.small)
                .foregroundStyle(DS.Palette.text5)
                .lineSpacing(2)
            Spacer(minLength: 0)
        }
    }
}
