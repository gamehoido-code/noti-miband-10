import CoreLocation
import SwiftUI
import UIKit

struct ContentView: View {
    @ObservedObject var monitor: BandMonitorManager
    @State private var showDevicePicker = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    statusHeroCard
                    primaryControlsCard
                    modeCard
                    thresholdCard
                    testAlertCard
                    eventLogCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Noti MiBand 10")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showDevicePicker = true
                    } label: {
                        Label("Chọn vòng", systemImage: "dot.radiowaves.left.and.right")
                    }
                }
            }
            .sheet(isPresented: $showDevicePicker) {
                DevicePickerSheet(monitor: monitor)
            }
        }
    }

    // MARK: - Cards

    private var statusHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(monitor.activeBandName)
                        .font(.headline)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(connectionColor)
                            .frame(width: 8, height: 8)
                        Text(monitor.connectionState.label)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if let battery = monitor.batteryLevel {
                        Label("\(battery)%", systemImage: batteryIcon(level: battery))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(battery <= 20 ? .red : .secondary)
                    }
                    if let bpm = monitor.heartRateBPM {
                        Label("\(bpm) BPM", systemImage: "heart.fill")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.pink)
                    }
                }
            }

            Divider()

            HStack(alignment: .firstTextBaseline) {
                if let displayRSSI = monitor.averageRSSI ?? monitor.latestRSSI {
                    Text("\(displayRSSI)")
                        .font(.system(size: 48, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(signalColor)
                    Text("dBm")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                } else {
                    Text("--")
                        .font(.system(size: 48, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("dBm")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text(monitor.signalLabel)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(signalColor.opacity(0.16))
                        .foregroundStyle(signalColor)
                        .clipShape(Capsule())

                    Text("Ngưỡng: \(monitor.settings.rssiThreshold) dBm")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            rssiMiniChart
                .frame(height: 64)

            if monitor.connectionState == .connected {
                HStack {
                    Text("Mẫu yếu liên tiếp: \(monitor.weakStreak)/\(monitor.settings.requiredWeakSamples)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Đo ngay") {
                        monitor.readRSSINow()
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var rssiMiniChart: some View {
        GeometryReader { geometry in
            let samples = Array(monitor.rssiHistory.suffix(24))
            let minRSSI: Double = -100
            let maxRSSI: Double = -35
            let thresholdRatio = normalized(Double(monitor.settings.rssiThreshold), min: minRSSI, max: maxRSSI)
            let thresholdY = geometry.size.height * (1.0 - thresholdRatio)

            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(.tertiarySystemGroupedBackground))

                Path { path in
                    path.move(to: CGPoint(x: 0, y: thresholdY))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: thresholdY))
                }
                .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color.orange.opacity(0.85))

                if samples.isEmpty {
                    Text("Biểu đồ sóng RSSI sẽ hiện khi kết nối")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(samples) { sample in
                            let ratio = normalized(Double(sample.value), min: minRSSI, max: maxRSSI)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(sample.value <= monitor.settings.rssiThreshold ? Color.red : Color.accentColor)
                                .frame(height: max(4, geometry.size.height * ratio))
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
        }
    }

    private var primaryControlsCard: some View {
        VStack(spacing: 12) {
            Toggle(isOn: Binding(
                get: { monitor.isMonitoring },
                set: { enabled in
                    if enabled {
                        monitor.startMonitoring()
                    } else {
                        monitor.stopMonitoring()
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bật theo dõi chống quên")
                        .font(.headline)
                    Text(monitor.isMonitoring ? "Đang giám sát sóng và sẵn sàng cảnh báo" : "Đang tạm dừng")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                showDevicePicker = true
            } label: {
                Label("Chọn / Quét lại Mi Band 10", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chế độ chạy nền")
                .font(.headline)

            Picker("Chế độ chạy nền", selection: $monitor.settings.mode) {
                ForEach(MonitorMode.allCases) { mode in
                    Text(mode.shortTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(monitor.settings.mode.subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if !monitor.notificationManager.isAuthorized {
                permissionBanner(
                    icon: "bell.slash.fill",
                    text: "Chưa cấp quyền Thông báo — vòng đeo sẽ không nhận được cảnh báo.",
                    buttonTitle: "Cấp quyền"
                ) {
                    monitor.notificationManager.requestAuthorization()
                }
            }

            if monitor.settings.mode == .dailyLowPowerLocation && !monitor.keepAliveManager.hasAlwaysPermission {
                let status = monitor.keepAliveManager.authorizationStatus
                if status == .denied || status == .restricted {
                    permissionBanner(
                        icon: "location.slash.fill",
                        text: "Quyền Vị trí bị từ chối. Mở Cài đặt iPhone → Vị trí → Luôn luôn.",
                        buttonTitle: "Mở Cài đặt"
                    ) {
                        openAppSettings()
                    }
                } else {
                    permissionBanner(
                        icon: "location.circle.fill",
                        text: status == .authorizedWhenInUse
                            ? "Đang ở mức 'Khi dùng app'. Cần chọn 'Luôn cho phép' để không bị iOS đóng băng khi tắt màn hình."
                            : "Cần quyền Vị trí mức thấp (3 km) để giữ chế độ 24/7 hoạt động ngầm.",
                        buttonTitle: "Cấp quyền"
                    ) {
                        monitor.keepAliveManager.requestAlwaysPermission()
                    }
                }
            }

            if monitor.settings.mode == .heartRateWakeup && !monitor.hasHeartRateService {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                    Text("Hãy bật 'Chia sẻ nhịp tim' trên Mi Band 10 để kích hoạt dịch vụ 180D / 2A37.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var thresholdCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cân chỉnh ngưỡng sóng")
                    .font(.headline)
                Spacer()
                Text("\(monitor.settings.rssiThreshold) dBm")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.accentColor)
            }

            Slider(
                value: Binding(
                    get: { Double(monitor.settings.rssiThreshold) },
                    set: { monitor.settings.rssiThreshold = Int($0.rounded()) }
                ),
                in: -95 ... -60,
                step: 1
            )

            HStack {
                Text("-95 dBm (rất xa)")
                Spacer()
                Text("-60 dBm (rất gần)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            Button {
                monitor.calibrateThresholdToCurrentRSSI()
            } label: {
                Label("Lấy sóng hiện tại làm ngưỡng", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled((monitor.averageRSSI ?? monitor.latestRSSI) == nil)

            Divider()

            Stepper(
                "Mẫu yếu liên tiếp: \(monitor.settings.requiredWeakSamples)",
                value: $monitor.settings.requiredWeakSamples,
                in: 2 ... 5
            )
            Stepper(
                "Chu kỳ đo: \(monitor.settings.pollIntervalSeconds)s",
                value: $monitor.settings.pollIntervalSeconds,
                in: 2 ... 10
            )
            Stepper(
                "Nhắc lại sau: \(monitor.settings.cooldownSeconds)s",
                value: $monitor.settings.cooldownSeconds,
                in: 15 ... 180,
                step: 15
            )
            Toggle("Báo trên iPhone khi đứt hẳn", isOn: $monitor.settings.notifyOnDisconnect)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var testAlertCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Kiểm tra đẩy rung ANCS")
                .font(.headline)

            Text("Nhớ bật thông báo cho 'Noti MiBand 10' (hoặc 'Khác') trong Mi Fitness. ANCS chỉ đẩy sang vòng khi màn hình iPhone đang khóa.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    monitor.triggerImmediateTestNotification()
                } label: {
                    Label("Test ngay", systemImage: "bell.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    monitor.triggerDelayedTestNotification(seconds: 5)
                } label: {
                    if let countdown = monitor.testCountdown {
                        Label("Khóa máy (\(countdown)s)", systemImage: "lock.fill")
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("Test sau 5s", systemImage: "lock.fill")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var eventLogCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nhật ký hoạt động")
                    .font(.headline)
                Spacer()
                if !monitor.events.isEmpty {
                    Button("Xóa") {
                        monitor.clearEvents()
                    }
                    .font(.subheadline)
                }
            }

            if monitor.events.isEmpty {
                Text("Chưa có sự kiện nào.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(monitor.events.prefix(12)) { event in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: event.icon)
                            .foregroundStyle(event.isAlert ? .red : Color.accentColor)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.message)
                                .font(.footnote)
                            Text(Self.timeFormatter.string(from: event.timestamp))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func permissionBanner(
        icon: String,
        text: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.orange)
            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer()
            Button(buttonTitle, action: action)
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Helpers

    private var connectionColor: Color {
        switch monitor.connectionState {
        case .connected: return .green
        case .connecting, .searching, .reconnecting: return .orange
        case .bluetoothOff, .unauthorized: return .red
        case .idle: return .secondary
        }
    }

    private var signalColor: Color {
        guard let rssi = monitor.averageRSSI ?? monitor.latestRSSI else { return .secondary }
        if rssi <= monitor.settings.rssiThreshold {
            return .red
        } else if rssi <= monitor.settings.rssiThreshold + 8 {
            return .orange
        } else {
            return .green
        }
    }

    private func batteryIcon(level: Int) -> String {
        switch level {
        case 0...15: return "battery.0"
        case 16...35: return "battery.25"
        case 36...60: return "battery.50"
        case 61...85: return "battery.75"
        default: return "battery.100"
        }
    }

    private func normalized(_ value: Double, min: Double, max: Double) -> CGFloat {
        let clamped = Swift.min(Swift.max(value, min), max)
        return CGFloat((clamped - min) / (max - min))
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
