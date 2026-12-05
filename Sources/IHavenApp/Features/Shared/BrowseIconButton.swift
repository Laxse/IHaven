import SwiftUI

/// 工具栏图标按钮：28×28 + 圆角 6 + 1px 描边，hover 补 `void` 底（工具栏、详情页页头条、
/// 导入/动态壁纸卡片浮层共用）。放在 Shared 的理由同 `MasonryView`：跨 Feature 复用，
/// 且 `Features/DynamicWallpaper` 不得出现 `Features/Browse` 字样（convention-gate F9 规则）。
/// 提成类型而不是函数：hover / focus 态要 `@State`，函数返回值里挂不住。
///
/// 状态矩阵（DESIGN §6.5）：Default / Hover / Focus-visible(3px 环) / Active(下沉 1px) /
/// Disabled(38% + 无 pointer) / Loading(spinner) / Success(200ms 勾)。Error/Empty 不适用。
/// 新增参数全部有默认值，现有 `BrowseIconButton(systemName:help:action:)` 调用点零改动。
struct BrowseIconButton: View {
    let systemName: String
    var help: LocalizedStringKey = ""
    var action: () -> Void
    /// 外部强制按下/选中态（工具条开关类按钮）；普通点击态由 ButtonStyle 自动给出。
    var active: Bool = false
    var disabled: Bool = false
    var loading: Bool = false
    /// 置 true 触发一次 200ms 对勾脉冲，随后自动恢复原图标。
    var success: Bool = false
    /// 显式无障碍标签；缺省回退到符号名，避免 VoiceOver 读出无意义的空标签。
    var a11yLabel: LocalizedStringKey? = nil

    @State private var hovered = false
    @State private var showCheck = false
    @FocusState private var keyboardFocused: Bool

    var body: some View {
        Button(action: action) {
            ZStack {
                if loading {
                    ProgressView().controlSize(.small).scaleEffect(0.7)
                } else if showCheck {
                    Image(systemName: "checkmark")
                } else {
                    Image(systemName: systemName)
                }
            }
            .font(.system(size: IHaven.Icon.sm))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(IconPressStyle(hovered: hovered, active: active))
        .disabled(disabled)
        .opacity(disabled ? 0.38 : 1)
        // 自绘 3px 焦点环：先关系统环，避免两圈叠加；边框在 Default 仍是 1px。
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue)
            .stroke(keyboardFocused ? IHaven.Color.focus : IHaven.Color.border,
                    lineWidth: keyboardFocused ? 3 : 1))
        .focusable()
        .focused($keyboardFocused)
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(a11yLabel ?? LocalizedStringKey(systemName))
        .accessibilityHint(loading ? LocalizedStringKey("正在处理") : help)
        .onHover { hovered = $0 }
        .animation(IHaven.Motion.fast, value: hovered)
        // `.task(id:)` 在 id 变化时取消上一轮：连续 success 翻转不会留下过期计时器。
        .task(id: success) {
            guard success else { showCheck = false; return }
            showCheck = true
            try? await Task.sleep(for: .milliseconds(200))
            showCheck = false
        }
    }
}

/// 按下态：1px 下沉 + `accentActive` 底；`active` 让开关类按钮保持同一视觉。
private struct IconPressStyle: ButtonStyle {
    let hovered: Bool
    let active: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed || active
        return configuration.label
            .background(pressed
                        ? IHaven.Color.accentActive.opacity(0.28)
                        : (hovered ? IHaven.Color.void : SwiftUI.Color.clear),
                        in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue))
            .offset(y: pressed ? 1 : 0)
            .animation(IHaven.Motion.fast, value: pressed)
    }
}
