import SwiftUI

/// 首次启动引导（PRD §七「空状态 · 首次启动」）。
///
/// [!] 触发条件**不是**「第一次安装」，而是「从未展示过 && 当前没有 wallhaven Key」：
/// 老用户升级不该被拦一道向导，已经配过 Key 的人也不需要再听一遍 wallhaven 是什么。
/// 「已展示」标记放在 UserDefaults（`UserPreferenceKey.onboardingShown`），两条出口都写它，
/// 用户选「暂不配置」之后不再复现。
///
/// 本视图不认识主窗口导航状态：去设置 / 去导入都是闭包，由 `BrowseView` 决定落到哪个页签。
struct OnboardingView: View {
    let onConfigure: () -> Void
    let onSkip: () -> Void

    private static let keyPage = URL(string: "https://wallhaven.cc/settings/account")!

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s6.rawValue) {
            VStack(alignment: .leading, spacing: IHaven.Space.s3.rawValue) {
                Text("欢迎使用 IHaven")
                    .font(IHaven.Font.system(.xxl, IHaven.Font.weightAnnounce))
                    .foregroundStyle(IHaven.Color.fg)
                Text("先花一分钟接上壁纸来源，之后所有图片都能离线设成桌面。")
                    .font(IHaven.Font.system(.md))
                    .foregroundStyle(IHaven.Color.fg2)
            }

            VStack(alignment: .leading, spacing: IHaven.Space.s5.rawValue) {
                step("1", title: "wallhaven 是什么",
                     detail: "一个免费的高清壁纸社区。IHaven 用它作为网络壁纸的来源；不接也能用本地图片。")
                step("2", title: "去哪里申请 Key",
                     detail: "在 wallhaven.cc 注册账号，打开下面的链接，在 API Key 一栏复制你自己的 Key。")
                step("3", title: "Key 存在哪里",
                     detail: "只写进本机 ~/.ihaven/apikey 文件（权限 0600），不上传、不进日志，也不随应用备份一起走。")
            }

            Link("打开 wallhaven 的 Key 设置页", destination: Self.keyPage)
                .font(IHaven.Font.system(.sm))
                .foregroundStyle(IHaven.Color.focus)

            HStack(alignment: .top, spacing: IHaven.Space.s3.rawValue) {
                Image(systemName: "hand.raised.shield")
                    .font(.system(size: IHaven.Icon.sm))
                    .foregroundStyle(IHaven.Color.success)
                Text("隐私承诺：Key 只用于向 wallhaven 请求壁纸，IHaven 不会把它发到任何其它服务器。")
                    .font(IHaven.Font.system(.sm))
                    .foregroundStyle(IHaven.Color.fg2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(IHaven.Space.s4.rawValue)
            .background(IHaven.Color.surfaceSunken,
                        in: RoundedRectangle(cornerRadius: IHaven.Radius.md.rawValue, style: .continuous))

            Spacer(minLength: 0)

            HStack(spacing: IHaven.Space.s4.rawValue) {
                Button(action: onSkip) {
                    Text("暂不配置，先用本地图片")
                        .font(IHaven.Font.system(.md))
                        .foregroundStyle(IHaven.Color.fg)
                        .frame(maxWidth: .infinity)
                        .frame(height: IHaven.Layout.rowHeight)
                        .background(IHaven.Color.surface,
                                    in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous)
                            .stroke(IHaven.Color.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onConfigure) {
                    Text("去设置 Key")
                        .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                        .foregroundStyle(IHaven.Color.accentOn)
                        .frame(maxWidth: .infinity)
                        .frame(height: IHaven.Layout.rowHeight)
                        .background(IHaven.Color.accent,
                                    in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(IHaven.Space.s8.rawValue)
        .frame(width: 540)
        .background(IHaven.Color.bg)
    }

    private func step(_ number: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: IHaven.Space.s4.rawValue) {
            Text(verbatim: number)
                .font(IHaven.Font.system(.sm, IHaven.Font.weightAnnounce))
                .foregroundStyle(IHaven.Color.accentOn)
                .frame(width: 22, height: 22)
                .background(IHaven.Color.accent, in: Circle())
            VStack(alignment: .leading, spacing: IHaven.Space.s2.rawValue) {
                Text(title)
                    .font(IHaven.Font.system(.md, IHaven.Font.weightEmphasize))
                    .foregroundStyle(IHaven.Color.fg)
                Text(detail)
                    .font(IHaven.Font.system(.sm))
                    .foregroundStyle(IHaven.Color.fg2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
