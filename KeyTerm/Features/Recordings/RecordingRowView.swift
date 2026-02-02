//
//  RecordingRowView.swift
//  KeyTerm
//
//  Created by xxf on 2026/1/30.
//

// ============================================================
// 录制行视图
//
// 本文件实现录制列表中单个条目的行视图组件。
// 每行显示录制图标、标题、主机名、时长、创建日期、文件大小等信息。
// 支持悬停高亮和选中状态指示。
//
// 使用场景：
// - 嵌入 RecordingListView 的列表中
//
// 依赖关系：
// - SessionRecording：录制数据模型
// ============================================================

import SwiftUI

/// 录制列表行视图
///
/// 显示单个录制记录的摘要信息，包括图标、标题、主机名、时长、
/// 创建日期和文件大小。支持鼠标悬停高亮和选中状态视觉反馈。
///
/// 布局结构：
/// ```
/// [图标] [标题           ] [日期   ]
///        [主机名 · 时长  ] [文件大小] [>]
/// ```
struct RecordingRowView: View {
    /// 要显示的录制数据模型
    let recording: SessionRecording

    /// 当前行是否被选中
    var isSelected: Bool = false

    /// 鼠标是否悬停在当前行上
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            // 左侧图标区：波形图标 + 橙色圆角矩形背景
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.orange.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: "waveform")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.orange)
            }

            // 中间信息区：标题 + 主机名和时长
            VStack(alignment: .leading, spacing: 4) {
                // 录制标题（单行截断）
                Text(recording.displayTitle)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)

                // 主机名 · 时长（等宽字体）
                HStack(spacing: 8) {
                    Text(recording.hostname)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Text("·")
                        .foregroundStyle(.quaternary)

                    Text(recording.formattedDuration)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // 右侧信息区：创建日期 + 文件大小
            VStack(alignment: .trailing, spacing: 4) {
                // 创建日期（简短格式：月 日）
                Text(recording.createdAt.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)

                // 文件大小（等宽字体）
                Text(recording.formattedFileSize)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.quaternary)
            }

            // 右箭头指示（选中时橙色，未选中时灰色）
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSelected ? Color.orange : Color.gray.opacity(0.4))
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        // 悬停时显示半透明背景
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? Color(nsColor: .controlBackgroundColor).opacity(0.5) : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }
}
