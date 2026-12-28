import SwiftUI

struct DevicePickerSheet: View {
    @ObservedObject var monitor: BandMonitorManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if monitor.isScanning {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Đang tìm thiết bị xung quanh và đã kết nối sẵn...")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Thiết bị đang kết nối sẵn với Mi Fitness sẽ tự hiện ở đầu danh sách (nhãn \"Đã ghép iOS\").")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Thiết bị phát hiện (\(monitor.discoveredBands.count))") {
                    if monitor.discoveredBands.isEmpty {
                        Text("Chưa tìm thấy vòng đeo. Bấm \"Quét lại\" hoặc đặt Mi Band 10 gần iPhone.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(monitor.discoveredBands) { band in
                            Button {
                                monitor.selectAndConnect(peripheralID: band.id)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: band.isLikelyXiaomi ? "applewatch.radiowaves.left.and.right" : "dot.radiowaves.left.and.right")
                                        .font(.title3)
                                        .foregroundStyle(band.isLikelyXiaomi ? Color.accentColor : Color.secondary)
                                        .frame(width: 28)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(band.name)
                                            .font(.body.weight(band.isLikelyXiaomi ? .semibold : .regular))
                                            .foregroundStyle(.primary)

                                        HStack(spacing: 6) {
                                            if band.isLikelyXiaomi {
                                                Text("Gợi ý Xiaomi")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.accentColor.opacity(0.18))
                                                    .foregroundStyle(Color.accentColor)
                                                    .clipShape(Capsule())
                                            }
                                            if band.isSystemConnected {
                                                Text("Đã ghép iOS")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.green.opacity(0.18))
                                                    .foregroundStyle(Color.green)
                                                    .clipShape(Capsule())
                                            }
                                            if let rssi = band.rssi {
                                                Text("\(rssi) dBm")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chọn Mi Band 10")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") {
                        monitor.stopScan()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Quét lại") {
                        monitor.refreshDevices()
                    }
                    .disabled(monitor.isScanning)
                }
            }
            .onAppear {
                monitor.refreshDevices()
            }
            .onDisappear {
                monitor.stopScan()
            }
        }
    }
}
