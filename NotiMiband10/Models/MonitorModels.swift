import Foundation

enum MonitorMode: String, CaseIterable, Identifiable, Codable {
    case dailyLowPowerLocation
    case heartRateWakeup

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .dailyLowPowerLocation:
            return "24/7 (Tiết kiệm Band)"
        case .heartRateWakeup:
            return "Nhịp tim 180D"
        }
    }

    var title: String {
        switch self {
        case .dailyLowPowerLocation:
            return "24/7 Tiết kiệm pin Mi Band 10"
        case .heartRateWakeup:
            return "Nhịp tim 180D (Chuẩn iOS)"
        }
    }

    var subtitle: String {
        switch self {
        case .dailyLowPowerLocation:
            return "Không cần bật chia sẻ nhịp tim trên vòng. Dùng Vị trí mức thấp (3 km) để giữ app sống ngầm và đọc RSSI định kỳ."
        case .heartRateWakeup:
            return "Không cần quyền Vị trí. Bật 'Chia sẻ nhịp tim' trên Mi Band 10 để gói 2A37 tự đánh thức app đọc RSSI (tốn pin Band hơn)."
        }
    }
}

enum ConnectionState: Equatable {
    case bluetoothOff
    case unauthorized
    case idle
    case searching
    case connecting
    case connected
    case reconnecting

    var label: String {
        switch self {
        case .bluetoothOff:
            return "Bluetooth đang tắt"
        case .unauthorized:
            return "Chưa cấp quyền BT"
        case .idle:
            return "Chưa chọn vòng"
        case .searching:
            return "Đang tìm Mi Band 10..."
        case .connecting:
            return "Đang kết nối..."
        case .connected:
            return "Đã kết nối"
        case .reconnecting:
            return "Đang chờ kết nối lại"
        }
    }
}

struct DiscoveredBand: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int?
    var isSystemConnected: Bool
    var isLikelyXiaomi: Bool
}

struct BandEvent: Identifiable {
    let id = UUID()
    let timestamp: Date
    let icon: String
    let message: String
    let isAlert: Bool
}

struct RSSISample: Identifiable {
    let id = UUID()
    let timestamp: Date
    let value: Int
}

struct MonitorSettings: Codable, Equatable {
    var mode: MonitorMode = .dailyLowPowerLocation
    var rssiThreshold: Int = -82
    var pollIntervalSeconds: Int = 3
    var requiredWeakSamples: Int = 3
    var cooldownSeconds: Int = 45
    var notifyOnDisconnect: Bool = true
    var savedPeripheralUUID: String?
    var savedPeripheralName: String?

    private static let storageKey = "com.local.notimiband10.settings.v1"

    static func load() -> MonitorSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(MonitorSettings.self, from: data) else {
            return MonitorSettings()
        }
        return decoded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}
