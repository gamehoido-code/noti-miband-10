import Combine
import CoreBluetooth
import Foundation

final class BandMonitorManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    // Verified GATT UUIDs from Xiaomi Smart Band 10 (0522)
    static let serviceXiaomiTransport = CBUUID(string: "FDAB")
    static let serviceXiaomiMiBeacon = CBUUID(string: "FE95")
    static let serviceBattery = CBUUID(string: "180F")
    static let charBatteryLevel = CBUUID(string: "2A19")
    static let serviceHeartRate = CBUUID(string: "180D")
    static let charHeartRateMeasurement = CBUUID(string: "2A37")

    let notificationManager = NotificationManager()
    let keepAliveManager = BackgroundKeepAliveManager()

    @Published var settings: MonitorSettings {
        didSet {
            settings.save()
            guard oldValue != settings else { return }
            if isMonitoring {
                if oldValue.mode != settings.mode || oldValue.pollIntervalSeconds != settings.pollIntervalSeconds {
                    reconfigureMonitoringRuntime()
                }
            }
            if oldValue.requiredWeakSamples != settings.requiredWeakSamples {
                recalculateAverageRSSI()
            }
        }
    }

    @Published private(set) var connectionState: ConnectionState = .idle
    @Published private(set) var isMonitoring: Bool = false
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var discoveredBands: [DiscoveredBand] = []
    @Published private(set) var activeBandName: String = "Chưa chọn vòng"
    @Published private(set) var latestRSSI: Int?
    @Published private(set) var averageRSSI: Int?
    @Published private(set) var rssiHistory: [RSSISample] = []
    @Published private(set) var batteryLevel: Int?
    @Published private(set) var heartRateBPM: Int?
    @Published private(set) var hasHeartRateService: Bool = false
    @Published private(set) var weakStreak: Int = 0
    @Published private(set) var events: [BandEvent] = []
    @Published private(set) var testCountdown: Int?

    private var centralManager: CBCentralManager!
    private var activePeripheral: CBPeripheral?
    private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
    private var pollTimer: Timer?
    private var scanStopTimer: Timer?
    private var countdownTimer: Timer?
    private var lastAlertDate: Date = .distantPast
    private var lastRSSIRequestDate: Date = .distantPast
    private var isArmed: Bool = true
    private var cancellables = Set<AnyCancellable>()

    override init() {
        let loaded = MonitorSettings.load()
        self.settings = loaded
        if let savedName = loaded.savedPeripheralName, !savedName.isEmpty {
            self.activeBandName = savedName
        }
        super.init()

        self.centralManager = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: "com.local.notimiband10.central",
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
        )

        // Forward nested observable objects so SwiftUI updates when permissions/status change.
        notificationManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        keepAliveManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        keepAliveManager.onBackgroundTick = { [weak self] in
            self?.requestRSSIIfThrottled(minInterval: 2.0)
        }
    }

    deinit {
        pollTimer?.invalidate()
        scanStopTimer?.invalidate()
        countdownTimer?.invalidate()
    }

    // MARK: - Public Controls

    func handleAppLaunch() {
        notificationManager.refreshAuthorizationStatus()
        if !notificationManager.isAuthorized {
            notificationManager.requestAuthorization()
        }
    }

    func toggleMonitoring() {
        if isMonitoring {
            stopMonitoring()
        } else {
            startMonitoring()
        }
    }

    func startMonitoring() {
        if !notificationManager.isAuthorized {
            notificationManager.requestAuthorization()
        }
        isMonitoring = true
        weakStreak = 0
        isArmed = true

        if activePeripheral == nil {
            autoConnectSavedOrKnownBand()
        } else if activePeripheral?.state == .disconnected {
            connectionState = .connecting
            centralManager.connect(activePeripheral!, options: [
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
            ])
        }

        reconfigureMonitoringRuntime()
        logEvent(icon: "shield.checkmark", message: "Đã bật theo dõi (\(settings.mode.shortTitle)).", isAlert: false)
    }

    func stopMonitoring() {
        isMonitoring = false
        pollTimer?.invalidate()
        pollTimer = nil
        keepAliveManager.stop()
        weakStreak = 0
        isArmed = true
        logEvent(icon: "pause.circle", message: "Đã tạm dừng theo dõi chống quên.", isAlert: false)
    }

    func refreshDevices() {
        guard centralManager.state == .poweredOn else {
            logEvent(icon: "bolt.slash", message: "Hãy bật Bluetooth trên iPhone trước khi quét.", isAlert: true)
            return
        }

        discoveredBands.removeAll()

        let knownServices: [CBUUID] = [
            Self.serviceXiaomiTransport,
            Self.serviceXiaomiMiBeacon,
            Self.serviceBattery,
            Self.serviceHeartRate
        ]
        let connected = centralManager.retrieveConnectedPeripherals(withServices: knownServices)
        for peripheral in connected {
            upsertDiscovered(peripheral: peripheral, rssi: nil, isSystemConnected: true)
        }

        stopScan()
        isScanning = true
        centralManager.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false
        ])

        scanStopTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { [weak self] _ in
            self?.stopScan()
        }
    }

    func stopScan() {
        scanStopTimer?.invalidate()
        scanStopTimer = nil
        if isScanning {
            centralManager.stopScan()
            isScanning = false
        }
    }

    func selectAndConnect(peripheralID: UUID) {
        guard let peripheral = discoveredPeripherals[peripheralID] else { return }
        stopScan()

        if let previous = activePeripheral, previous.identifier != peripheral.identifier {
            centralManager.cancelPeripheralConnection(previous)
        }

        activePeripheral = peripheral
        activePeripheral?.delegate = self

        let resolvedName = resolvedPeripheralName(peripheral)
        activeBandName = resolvedName
        settings.savedPeripheralUUID = peripheral.identifier.uuidString
        settings.savedPeripheralName = resolvedName

        latestRSSI = nil
        averageRSSI = nil
        rssiHistory.removeAll()
        batteryLevel = nil
        heartRateBPM = nil
        hasHeartRateService = false
        weakStreak = 0
        isArmed = true

        connectionState = .connecting
        centralManager.connect(peripheral, options: [
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
        ])
        logEvent(icon: "link", message: "Đang kết nối song song tới \(resolvedName).", isAlert: false)
    }

    func readRSSINow() {
        requestRSSIIfThrottled(minInterval: 0.5)
    }

    func calibrateThresholdToCurrentRSSI() {
        guard let avg = averageRSSI ?? latestRSSI else {
            logEvent(icon: "waveform.path.ecg", message: "Chưa có dữ liệu sóng để cân chỉnh.", isAlert: true)
            return
        }
        let clamped = min(max(avg, -95), -60)
        settings.rssiThreshold = clamped
        logEvent(icon: "slider.horizontal.3", message: "Đã đặt ngưỡng cảnh báo theo sóng hiện tại: \(clamped) dBm.", isAlert: false)
    }

    func clearEvents() {
        events.removeAll()
    }

    func triggerImmediateTestNotification() {
        notificationManager.sendTestNotification(delaySeconds: 0)
        logEvent(icon: "bell.badge", message: "Đã gửi thông báo thử ngay lập tức.", isAlert: false)
    }

    func triggerDelayedTestNotification(seconds: Int = 5) {
        countdownTimer?.invalidate()
        notificationManager.sendTestNotification(delaySeconds: TimeInterval(seconds))
        testCountdown = seconds
        logEvent(icon: "lock.fill", message: "Đã hẹn gửi sau \(seconds)s — hãy khóa màn hình iPhone ngay!", isAlert: false)

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if let current = self.testCountdown, current > 1 {
                self.testCountdown = current - 1
            } else {
                self.testCountdown = nil
                timer.invalidate()
            }
        }
    }

    // MARK: - Signal Helpers

    var signalLabel: String {
        guard let rssi = averageRSSI ?? latestRSSI else { return "Chưa có tín hiệu" }
        if rssi <= settings.rssiThreshold {
            return "Nguy cơ mất sóng"
        } else if rssi <= settings.rssiThreshold + 8 {
            return "Bắt đầu xa"
        } else if rssi >= -65 {
            return "Rất gần"
        } else {
            return "An toàn"
        }
    }

    // MARK: - Runtime Configuration

    private func reconfigureMonitoringRuntime() {
        pollTimer?.invalidate()
        pollTimer = nil

        guard isMonitoring else {
            keepAliveManager.stop()
            return
        }

        switch settings.mode {
        case .dailyLowPowerLocation:
            keepAliveManager.start()
            let interval = TimeInterval(max(settings.pollIntervalSeconds, 2))
            pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.requestRSSIIfThrottled(minInterval: 1.5)
            }
            requestRSSIIfThrottled(minInterval: 0.5)

        case .heartRateWakeup:
            keepAliveManager.stop()
            // Foreground timer keeps live UI fresh while screen is open; in background 2A37 wakes the app.
            let interval = TimeInterval(max(settings.pollIntervalSeconds, 2))
            pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.requestRSSIIfThrottled(minInterval: 1.5)
            }
            if let peripheral = activePeripheral, peripheral.state == .connected {
                peripheral.discoverServices([Self.serviceHeartRate, Self.serviceBattery])
            }
        }
    }

    private func autoConnectSavedOrKnownBand() {
        guard centralManager.state == .poweredOn else { return }

        if let uuidString = settings.savedPeripheralUUID,
           let savedUUID = UUID(uuidString: uuidString),
           let retrieved = centralManager.retrievePeripherals(withIdentifiers: [savedUUID]).first {
            discoveredPeripherals[retrieved.identifier] = retrieved
            selectAndConnect(peripheralID: retrieved.identifier)
            return
        }

        let knownServices: [CBUUID] = [
            Self.serviceXiaomiTransport,
            Self.serviceXiaomiMiBeacon,
            Self.serviceBattery,
            Self.serviceHeartRate
        ]
        let connected = centralManager.retrieveConnectedPeripherals(withServices: knownServices)
        if let xiaomi = connected.first(where: { isLikelyXiaomiName($0.name) }) {
            discoveredPeripherals[xiaomi.identifier] = xiaomi
            selectAndConnect(peripheralID: xiaomi.identifier)
        }
    }

    private func requestRSSIIfThrottled(minInterval: TimeInterval) {
        guard let peripheral = activePeripheral, peripheral.state == .connected else { return }
        let now = Date()
        guard now.timeIntervalSince(lastRSSIRequestDate) >= minInterval else { return }
        lastRSSIRequestDate = now
        peripheral.readRSSI()
    }

    private func upsertDiscovered(peripheral: CBPeripheral, rssi: Int?, isSystemConnected: Bool) {
        discoveredPeripherals[peripheral.identifier] = peripheral
        let name = resolvedPeripheralName(peripheral)
        let likelyXiaomi = isLikelyXiaomiName(peripheral.name)

        if let idx = discoveredBands.firstIndex(where: { $0.id == peripheral.identifier }) {
            discoveredBands[idx].name = name
            if let rssi, rssi < 0 && rssi != 127 {
                discoveredBands[idx].rssi = rssi
            }
            if isSystemConnected {
                discoveredBands[idx].isSystemConnected = true
            }
            if likelyXiaomi {
                discoveredBands[idx].isLikelyXiaomi = true
            }
        } else {
            let validRSSI: Int? = {
                guard let rssi, rssi < 0 && rssi != 127 else { return nil }
                return rssi
            }()
            discoveredBands.append(
                DiscoveredBand(
                    id: peripheral.identifier,
                    name: name,
                    rssi: validRSSI,
                    isSystemConnected: isSystemConnected,
                    isLikelyXiaomi: likelyXiaomi
                )
            )
        }

        discoveredBands.sort { lhs, rhs in
            if lhs.isLikelyXiaomi != rhs.isLikelyXiaomi { return lhs.isLikelyXiaomi }
            if lhs.isSystemConnected != rhs.isSystemConnected { return lhs.isSystemConnected }
            return (lhs.rssi ?? -999) > (rhs.rssi ?? -999)
        }
    }

    private func resolvedPeripheralName(_ peripheral: CBPeripheral) -> String {
        if let name = peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        return "Thiết bị BLE (\(peripheral.identifier.uuidString.prefix(6)))"
    }

    private func isLikelyXiaomiName(_ rawName: String?) -> Bool {
        guard let lower = rawName?.lowercased() else { return false }
        return lower.contains("xiaomi") || lower.contains("band") || lower.contains("mi smart") || lower.contains("miband")
    }

    private func recalculateAverageRSSI() {
        let count = max(settings.requiredWeakSamples, 1)
        let slice = rssiHistory.suffix(count)
        guard !slice.isEmpty else {
            averageRSSI = nil
            return
        }
        let sum = slice.reduce(0) { $0 + $1.value }
        averageRSSI = Int((Double(sum) / Double(slice.count)).rounded())
    }

    private func evaluateRSSIAlert(with avg: Int) {
        guard isMonitoring else { return }

        let hysteresisResetLevel = settings.rssiThreshold + 6
        if avg >= hysteresisResetLevel {
            if weakStreak > 0 || !isArmed {
                weakStreak = 0
                isArmed = true
            }
            return
        }

        if avg <= settings.rssiThreshold {
            weakStreak += 1
            let cooldownElapsed = Date().timeIntervalSince(lastAlertDate) >= Double(settings.cooldownSeconds)
            if weakStreak >= settings.requiredWeakSamples && (isArmed || cooldownElapsed) {
                lastAlertDate = Date()
                isArmed = false
                notificationManager.sendProximityWarning(
                    bandName: activeBandName,
                    avgRSSI: avg,
                    threshold: settings.rssiThreshold
                )
                logEvent(
                    icon: "exclamationmark.triangle.fill",
                    message: "Cảnh báo sóng yếu: TB \(avg) dBm (ngưỡng \(settings.rssiThreshold) dBm).",
                    isAlert: true
                )
            }
        }
    }

    private func logEvent(icon: String, message: String, isAlert: Bool) {
        let event = BandEvent(timestamp: Date(), icon: icon, message: message, isAlert: isAlert)
        events.insert(event, at: 0)
        if events.count > 40 {
            events.removeLast(events.count - 40)
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if activePeripheral?.state == .connected {
                connectionState = .connected
            } else if activePeripheral != nil {
                connectionState = .reconnecting
                central.connect(activePeripheral!, options: [
                    CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
                ])
            } else {
                connectionState = .idle
                autoConnectSavedOrKnownBand()
            }
        case .poweredOff:
            connectionState = .bluetoothOff
            logEvent(icon: "bolt.slash", message: "Bluetooth trên iPhone đã bị tắt.", isAlert: true)
        case .unauthorized:
            connectionState = .unauthorized
            logEvent(icon: "lock.slash", message: "App chưa được cấp quyền Bluetooth.", isAlert: true)
        default:
            connectionState = .idle
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
              let restored = peripherals.first else {
            return
        }
        activePeripheral = restored
        activePeripheral?.delegate = self
        activeBandName = resolvedPeripheralName(restored)
        discoveredPeripherals[restored.identifier] = restored

        if restored.state == .connected {
            connectionState = .connected
            restored.discoverServices([Self.serviceBattery, Self.serviceHeartRate])
        } else {
            connectionState = .reconnecting
            central.connect(restored, options: [
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
            ])
        }
        logEvent(icon: "arrow.clockwise", message: "iOS đã khôi phục kết nối với \(activeBandName).", isAlert: false)
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advServices = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let matchesXiaomiUUID = advServices.contains(Self.serviceXiaomiTransport)
            || advServices.contains(Self.serviceXiaomiMiBeacon)
            || advServices.contains(Self.serviceHeartRate)

        let rssiVal = RSSI.intValue
        upsertDiscovered(peripheral: peripheral, rssi: rssiVal, isSystemConnected: false)

        if matchesXiaomiUUID,
           let idx = discoveredBands.firstIndex(where: { $0.id == peripheral.identifier }) {
            discoveredBands[idx].isLikelyXiaomi = true
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        activePeripheral = peripheral
        peripheral.delegate = self
        activeBandName = resolvedPeripheralName(peripheral)
        connectionState = .connected
        weakStreak = 0
        isArmed = true

        peripheral.discoverServices([Self.serviceBattery, Self.serviceHeartRate])
        requestRSSIIfThrottled(minInterval: 0.2)
        logEvent(icon: "checkmark.circle.fill", message: "Đã kết nối song song với \(activeBandName).", isAlert: false)

        if isMonitoring {
            reconfigureMonitoringRuntime()
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionState = .reconnecting
        logEvent(icon: "xmark.circle", message: "Kết nối thất bại, sẽ thử lại khi vòng sẵn sàng.", isAlert: true)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        latestRSSI = nil
        averageRSSI = nil
        heartRateBPM = nil
        connectionState = .reconnecting

        logEvent(icon: "wifi.slash", message: "Đã mất kết nối với \(activeBandName).", isAlert: true)

        if isMonitoring && settings.notifyOnDisconnect {
            notificationManager.sendDisconnectAlert(bandName: activeBandName)
        }

        // Ask iOS to automatically reconnect when the band comes back in range.
        central.connect(peripheral, options: [
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
        ])
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        hasHeartRateService = services.contains(where: { $0.uuid == Self.serviceHeartRate })

        for service in services {
            if service.uuid == Self.serviceBattery {
                peripheral.discoverCharacteristics([Self.charBatteryLevel], for: service)
            } else if service.uuid == Self.serviceHeartRate {
                peripheral.discoverCharacteristics([Self.charHeartRateMeasurement], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristics = service.characteristics else { return }
        for characteristic in characteristics {
            if characteristic.uuid == Self.charBatteryLevel {
                peripheral.readValue(for: characteristic)
                if characteristic.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            } else if characteristic.uuid == Self.charHeartRateMeasurement {
                if characteristic.properties.contains(.notify) {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }

        if characteristic.uuid == Self.charBatteryLevel {
            let bytes = [UInt8](data)
            batteryLevel = Int(bytes[0])
        } else if characteristic.uuid == Self.charHeartRateMeasurement {
            let bytes = [UInt8](data)
            let is16Bit = (bytes[0] & 0x01) != 0
            if is16Bit && bytes.count >= 3 {
                heartRateBPM = Int(bytes[1]) | (Int(bytes[2]) << 8)
            } else if bytes.count >= 2 {
                heartRateBPM = Int(bytes[1])
            }
            // In 180D mode (or whenever HR broadcast is active), this callback wakes iOS in background.
            requestRSSIIfThrottled(minInterval: 1.5)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        let value = RSSI.intValue
        // Guard against invalid CoreBluetooth sentinel readings (127 or non-negative values).
        guard error == nil, value < 0, value != 127 else { return }

        latestRSSI = value
        rssiHistory.append(RSSISample(timestamp: Date(), value: value))
        if rssiHistory.count > 30 {
            rssiHistory.removeFirst(rssiHistory.count - 30)
        }

        recalculateAverageRSSI()
        if let avg = averageRSSI {
            evaluateRSSIAlert(with: avg)
        }
    }
}
