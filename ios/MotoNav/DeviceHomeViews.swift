import Foundation
import SwiftUI
import UIKit

/// 设备 Tab：当前连接状态、产品正视图和圆屏设置入口 / 同步时间入口。
struct DeviceConnectionCard<DisplayDest: View, SystemDest: View>: View {
    @ObservedObject var ble = BleLink.shared
    @ObservedObject private var connectAnim = ConnectAnimationCoordinator.shared
    /// 同步时间的结果只到这里为止：蓝牙写入成功不等于圆屏已经改表，所以只说「已发送」。 // v1.6
    private enum SyncState: Equatable { case idle, sending, sent, failed }
    @State private var syncState: SyncState = .idle
    @State private var syncReset: DispatchWorkItem?
    @ViewBuilder var displayDestination: () -> DisplayDest
    @ViewBuilder var systemDestination: () -> SystemDest

    var body: some View {
        CardView {
            if #available(iOS 16.0, *) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        deviceInfo
                        Spacer(minLength: 4)
                        deviceArtwork
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        HStack { Spacer(minLength: 0); deviceArtwork; Spacer(minLength: 0) }
                        deviceInfo
                    }
                }
            } else {
                // iOS 15 没有 ViewThatFits，固定上下排布避免窄屏横向溢出。
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Spacer(minLength: 0); deviceArtwork; Spacer(minLength: 0) }
                    deviceInfo
                }
            }
            Divider().opacity(0.35)
            HStack(spacing: 0) {
                NavigationLink(destination: displayDestination()) { deviceQuickLinkLabel("导航与地图", "sun.max") }.buttonStyle(PressableButtonStyle())
                Divider().frame(height: 30).opacity(0.35)
                NavigationLink(destination: systemDestination()) { deviceQuickLinkLabel("圆屏与音乐", "gearshape") }.buttonStyle(PressableButtonStyle())
                Divider().frame(height: 30).opacity(0.35)
                Button {                     // 连上就能点，放在连接卡片里，不再单独占一行
                    syncState = .sending
                    ble.syncPhoneClock(force: true, completion: { ok in
                        syncState = ok ? .sent : .failed
                        // 播报直接用字面量，不回头读 syncTitle：那条路要靠 @State 刚写完就能读到，绕了一层
                        UIAccessibility.post(notification: .announcement, argument: ok ? "已发送" : "发送失败")
                        // 连续点时只保留最后一次的复位，避免先前的定时器提前改掉结果
                        syncReset?.cancel()
                        let work = DispatchWorkItem { syncState = .idle }
                        syncReset = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
                    })
                } label: {
                    // 反馈落在按钮自己身上，不额外加行，卡片高度不变、页面就不会被迫滚动 // v1.6
                    deviceQuickLinkLabel(syncTitle, syncIcon,
                                         enabled: ble.isReady && ble.verified && syncState != .sending,
                                         tint: syncState == .failed ? AppTheme.red : AppTheme.accent)
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(!ble.isReady || !ble.verified || syncState == .sending)
            }
        }
        .onChange(of: ble.isReady) { ready in
            if !ready {
                syncReset?.cancel()
                syncState = .idle
            }
        }
        .onDisappear { syncReset?.cancel() }
    }

    private var syncTitle: String {
        switch syncState {
        case .idle: return "同步时间"
        case .sending: return "发送中…"
        case .sent: return "已发送"
        case .failed: return "发送失败"
        }
    }

    private var syncIcon: String {
        switch syncState {
        case .idle: return "clock"
        case .sending: return "hourglass"
        case .sent: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var deviceInfo: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("圆屏").font(.footnote.weight(.medium)).foregroundColor(AppTheme.sub)
            Text(ble.screenName.isEmpty ? "MotoNav" : ble.screenName)
                .font(.system(size: 24, weight: .bold)).foregroundColor(AppTheme.text).lineLimit(2).minimumScaleFactor(0.8)
            HStack(spacing: 7) {
                Circle().fill(ble.isReady ? AppTheme.green : AppTheme.amber).frame(width: 9, height: 9)
                Text(ble.connectionSummary).font(.subheadline.weight(.medium))
                    .foregroundColor(ble.isReady ? AppTheme.green : AppTheme.sub).lineLimit(2)
            }
            HStack(spacing: 8) {
                BatteryGauge(percent: ble.screenBattery, charging: ble.screenCharging, width: 30, height: 15)
                Text(ble.screenBattery.map { "\($0)%" } ?? "电量未知")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundColor(AppTheme.sub)
                if ble.screenCharging {
                    Text("充电中").font(.footnote.weight(.medium)).foregroundColor(AppTheme.green)
                }
            }
            // 电量图标本身已经会读「电量 x%」，数字和「充电中」不再重复读
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ble.screenBattery.map { "电量 \($0)%" + (ble.screenCharging ? "，充电中" : "") } ?? "电量未知")
            GlassButton(title: ble.isReady ? "断开连接" : "连接圆屏", icon: ble.isReady ? "bolt.slash" : "bolt.fill", style: .tinted) {
                if ble.isReady { ble.disconnect() } else { connectAnim.connectManually() }
            }
            .padding(.top, 2)
        }
    }

    private var deviceArtwork: some View {
        ZStack(alignment: .bottom) {
            Image("GroundShadow").resizable().scaledToFit().frame(width: 120, height: 26).offset(y: 6).opacity(0.7)
            Image("DevicePuckHero").resizable().scaledToFit().frame(width: 120, height: 134)
        }
        .frame(width: 126, height: 146).accessibilityHidden(true)
    }

    /// 三个入口共用的小标签。`tint` 留给结果态：发送失败要一眼看出和成功不一样，不能只靠图标。 // v1.6
    private func deviceQuickLinkLabel(_ title: String, _ icon: String, enabled: Bool = true, tint: Color = AppTheme.accent) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundColor(enabled ? tint : AppTheme.sub)
        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.45)
    }
}
