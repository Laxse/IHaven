import SwiftUI

/// 传输面板：下载队列的任务列表与操作。由设置页签挂载，本身不持有队列生命周期。
/// 只依赖 Core 的 `DownloadQueueing` 协议，不见 Infrastructure 的具体类型。
struct DownloadQueueView<Queue: DownloadQueueing>: View {
    let queue: Queue

    var body: some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s5.rawValue) {
            HStack(spacing: IHaven.Space.s4.rawValue) {
                Text("下载队列")
                    .font(IHaven.Font.system(.lg, IHaven.Font.weightEmphasize))
                    .foregroundStyle(IHaven.Color.fg)
                Spacer(minLength: 0)
                if queue.isActive {
                    Text("进行中")
                        .font(IHaven.Font.system(.xs))
                        .foregroundStyle(IHaven.Color.accent)
                }
                Button("清除已完成") { queue.clearCompleted() }
                    .buttonStyle(.borderless)
                    .font(IHaven.Font.system(.sm))
                    .disabled(!queue.tasks.contains { $0.state == .completed })
                    .accessibilityLabel("清除已完成的任务")
            }

            if queue.tasks.isEmpty {
                Text("暂无下载任务")
                    .font(IHaven.Font.system(.sm))
                    .foregroundStyle(IHaven.Color.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, IHaven.Space.s8.rawValue)
                    .accessibilityLabel("暂无下载任务")
            } else {
                VStack(spacing: IHaven.Space.s3.rawValue) {
                    ForEach(queue.tasks) { task in
                        row(task)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ task: DownloadTask) -> some View {
        VStack(alignment: .leading, spacing: IHaven.Space.s3.rawValue) {
            HStack(spacing: IHaven.Space.s3.rawValue) {
                statusIcon(task.state)
                Text(task.fileName)
                    .font(IHaven.Font.system(.md))
                    .foregroundStyle(IHaven.Color.fg)
                    .lineLimit(1)
                    .accessibilityLabel("文件名 \(task.fileName)")
                Spacer(minLength: 0)
                Text(statusText(task.state))
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(statusColor(task.state))
            }

            if task.state == .queued || task.state == .downloading {
                ProgressView(value: task.progress)
                    .progressViewStyle(.linear)
                    .tint(IHaven.Color.accent)
                    .accessibilityLabel("下载进度")
                    .accessibilityValue("\(Int(task.progress * 100))%")
            }

            if let message = task.errorMessage {
                Text(message)
                    .font(IHaven.Font.system(.xs))
                    .foregroundStyle(IHaven.Color.danger)
                    .lineLimit(2)
                    .accessibilityLabel("失败原因：\(message)")
            }

            HStack(spacing: IHaven.Space.s4.rawValue) {
                if task.state == .failed || task.state == .cancelled {
                    Button("重试") { Task { await queue.retry(id: task.id) } }
                        .accessibilityLabel("重试下载 \(task.fileName)")
                }
                if task.state == .queued || task.state == .downloading {
                    Button("取消") { queue.cancel(id: task.id) }
                        .accessibilityLabel("取消下载 \(task.fileName)")
                }
                if task.state == .completed {
                    Button("在 Finder 中显示") { queue.revealInFinder(id: task.id) }
                        .accessibilityLabel("在 Finder 中显示 \(task.fileName)")
                }
            }
            .buttonStyle(.borderless)
            .font(IHaven.Font.system(.sm))
        }
        .padding(IHaven.Space.s4.rawValue)
        .background(IHaven.Color.surface,
                    in: RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: IHaven.Radius.sm.rawValue, style: .continuous)
            .stroke(IHaven.Color.border, lineWidth: 1))
    }

    @ViewBuilder
    private func statusIcon(_ state: DownloadTask.State) -> some View {
        switch state {
        case .queued:
            Image(systemName: "clock").foregroundStyle(IHaven.Color.muted)
                .accessibilityLabel("排队中")
        case .downloading:
            ProgressView().controlSize(.small).accessibilityLabel("下载中")
        case .completed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(IHaven.Color.success)
                .accessibilityLabel("已完成")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(IHaven.Color.danger)
                .accessibilityLabel("失败")
        case .cancelled:
            Image(systemName: "xmark.circle").foregroundStyle(IHaven.Color.muted)
                .accessibilityLabel("已取消")
        }
    }

    private func statusText(_ state: DownloadTask.State) -> String {
        switch state {
        case .queued: "排队中"
        case .downloading: "下载中"
        case .completed: "已完成"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }

    private func statusColor(_ state: DownloadTask.State) -> SwiftUI.Color {
        switch state {
        case .queued, .cancelled: IHaven.Color.muted
        case .downloading: IHaven.Color.accent
        case .completed: IHaven.Color.success
        case .failed: IHaven.Color.danger
        }
    }
}
