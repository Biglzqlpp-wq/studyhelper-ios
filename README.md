# Hello 骨架

目的只有一个：**验证 iOS 27 + 免费 Apple ID + AltStore 能否装上一个带 HealthKit entitlement 的 App。**

- `Sources/StudyHelperApp.swift`：计数器（验证覆盖安装不丢数据）+ HealthKit 可用性/授权探测
- `StudyHelper.entitlements`：`com.apple.developer.healthkit = true`
- `.github/workflows/build.yml`：`xcode-27` runner 出未签名 IPA

验收：安装成功 → 计数 +1 后杀进程重开仍在 → 点「检查/请求健康授权」弹出系统面板。

失败处置见 `../../02-自签链路-Hello-IPA-实操.md` 第 6 节。
