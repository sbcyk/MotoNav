import SwiftUI

/// 腾讯红绿灯验证卡片（「我的 → 通用」里）。只做模拟导航验证，不接现有导航。
struct TencentProbeCard: View {
    @State private var keyIn = UserDefaults.standard.string(forKey: "key_tencent") ?? ""
    @State private var lines: [String] = []
    @State private var running = false

    var body: some View {
        CardView {
            Text("腾讯红绿灯验证").font(.headline).foregroundColor(AppTheme.text)
            Text("用腾讯导航 SDK 跑一段骑行模拟导航，看红绿灯倒计时回调会不会来。Key 只存在这台手机上。")
                .font(.caption).foregroundColor(AppTheme.sub)
            TextField("粘贴腾讯位置服务 Key", text: $keyIn)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.system(.footnote, design: .monospaced))
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.sunken))
                .foregroundColor(AppTheme.text)
            HStack(spacing: 10) {
                PillButton(title: running ? "运行中…" : "开始模拟导航", color: AppTheme.accent, enabled: !running) { start() }
                PillButton(title: "停止", color: AppTheme.orange, enabled: running) { stop() }
            }
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.suffix(60).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(AppTheme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(AppTheme.sunken))
            }
        }
        .onAppear { wire() }
    }

    private func wire() {
        running = TencentProbe.shared().running
        TencentProbe.shared().onLog = { line in
            DispatchQueue.main.async {
                lines.append(line)
                if lines.count > 200 { lines.removeFirst(lines.count - 200) }
                running = TencentProbe.shared().running
            }
        }
    }

    private func start() {
        let key = keyIn.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(key, forKey: "key_tencent")
        lines = []
        let probe = TencentProbe.shared()
        if let err = probe.prepare(key: key) {
            lines.append(err)
            return
        }
        running = true
        // 北京东单 → 国贸，约 2.9 km，建国门外大街一线，沿途多个红绿灯
        probe.start(fromLat: 39.91320, fromLng: 116.40280, toLat: 39.91310, toLng: 116.43760)
    }

    private func stop() {
        TencentProbe.shared().stop()
        running = false
    }
}
