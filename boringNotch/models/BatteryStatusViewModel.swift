import Cocoa
import Defaults
import Foundation
import IOKit.ps
import SwiftUI

/// A view model that manages and monitors the battery status of the device
class BatteryStatusViewModel: ObservableObject {
    private struct EfficiencySnapshot: Codable {
        let timestamp: Date
        let efficiency: Float
    }

    private var wasCharging: Bool = false
    private var powerSourceChangedCallback: IOPowerSourceCallbackType?
    private var runLoopSource: Unmanaged<CFRunLoopSource>?

    @ObservedObject var coordinator = BoringViewCoordinator.shared

    @Published private(set) var levelBattery: Float = 0.0
    @Published private(set) var maxCapacity: Float = 0.0
    @Published private(set) var designCapacity: Float = 0.0
    @Published private(set) var fullChargeCapacity: Float = 0.0
    @Published private(set) var batteryHealthPercent: Float = 0.0
    @Published private(set) var isPluggedIn: Bool = false
    @Published private(set) var isCharging: Bool = false
    @Published private(set) var isInLowPowerMode: Bool = false
    @Published private(set) var isInitial: Bool = false
    @Published private(set) var timeToFullCharge: Int = 0
    @Published private(set) var statusText: String = ""
    @Published private(set) var todayEfficiencyAverage: Float = 0
    @Published private(set) var sevenDayEfficiencyAverage: Float = 0
    @Published private(set) var thirtyDayEfficiencyAverage: Float = 0

    private let managerBattery = BatteryActivityManager.shared
    private var managerBatteryId: Int?
    private var efficiencyHistory: [EfficiencySnapshot] = []

    static let shared = BatteryStatusViewModel()

    /// Initializes the view model with a given BoringViewModel instance
    /// - Parameter vm: The BoringViewModel instance
    private init() {
        loadEfficiencyHistory()
        setupPowerStatus()
        setupMonitor()
    }

    /// Sets up the initial power status by fetching battery information
    private func setupPowerStatus() {
        let batteryInfo = managerBattery.initializeBatteryInfo()
        updateBatteryInfo(batteryInfo)
    }

    /// Sets up the monitor to observe battery events
    private func setupMonitor() {
        managerBatteryId = managerBattery.addObserver { [weak self] event in
            guard let self = self else { return }
            self.handleBatteryEvent(event)
        }
    }

    /// Handles battery events and updates the corresponding properties
    /// - Parameter event: The battery event to handle
    private func handleBatteryEvent(_ event: BatteryActivityManager.BatteryEvent) {
        switch event {
        case .powerSourceChanged(let isPluggedIn):
            print("🔌 Power source: \(isPluggedIn ? "Connected" : "Disconnected")")
            withAnimation {
                self.isPluggedIn = isPluggedIn
                self.statusText = isPluggedIn ? "Plugged In" : "Unplugged"
                self.notifyImportanChangeStatus()
            }

        case .batteryLevelChanged(let level):
            print("🔋 Battery level: \(Int(level))%")
            withAnimation {
                self.levelBattery = level
            }

        case .lowPowerModeChanged(let isEnabled):
            print("⚡ Low power mode: \(isEnabled ? "Enabled" : "Disabled")")
            self.notifyImportanChangeStatus()
            withAnimation {
                self.isInLowPowerMode = isEnabled
                self.statusText = "Low Power: \(self.isInLowPowerMode ? "On" : "Off")"
            }

        case .isChargingChanged(let isCharging):
            print("🔌 Charging: \(isCharging ? "Yes" : "No")")
            print("maxCapacity: \(self.maxCapacity)")
            print("levelBattery: \(self.levelBattery)")
            self.notifyImportanChangeStatus()
            withAnimation {
                self.isCharging = isCharging
                self.statusText =
                    isCharging
                    ? "Charging battery"
                    : (self.levelBattery < self.maxCapacity ? "Not charging" : "Full charge")
            }

        case .timeToFullChargeChanged(let time):
            print("🕒 Time to full charge: \(time) minutes")
            withAnimation {
                self.timeToFullCharge = time
            }

        case .maxCapacityChanged(let capacity):
            print("🔋 Max capacity: \(capacity)")
            let snapshot = managerBattery.initializeBatteryInfo()
            withAnimation {
                self.maxCapacity = capacity
                self.designCapacity = snapshot.designCapacity
                self.fullChargeCapacity = snapshot.fullChargeCapacity
                self.batteryHealthPercent = snapshot.batteryHealthPercent
            }

        case .error(let description):
            print("⚠️ Error: \(description)")
        }
    }

    /// Updates the battery information with the given BatteryInfo instance
    /// - Parameter batteryInfo: The BatteryInfo instance containing the battery data
    private func updateBatteryInfo(_ batteryInfo: BatteryInfo) {
        withAnimation {
            self.levelBattery = batteryInfo.currentCapacity
            self.isPluggedIn = batteryInfo.isPluggedIn
            self.isCharging = batteryInfo.isCharging
            self.isInLowPowerMode = batteryInfo.isInLowPowerMode
            self.timeToFullCharge = batteryInfo.timeToFullCharge
            self.maxCapacity = batteryInfo.maxCapacity
            self.designCapacity = batteryInfo.designCapacity
            self.fullChargeCapacity = batteryInfo.fullChargeCapacity
            self.batteryHealthPercent = batteryInfo.batteryHealthPercent
            self.statusText = batteryInfo.isPluggedIn ? "Plugged In" : "Unplugged"
        }
        appendEfficiencySnapshotIfNeeded()
    }

    private func appendEfficiencySnapshotIfNeeded() {
        guard batteryHealthPercent > 0 else { return }

        let now = Date()
        if let last = efficiencyHistory.last,
           Calendar.current.isDate(last.timestamp, inSameDayAs: now),
           abs(last.efficiency - batteryHealthPercent) < 0.2 {
            recalculateEfficiencyAverages()
            return
        }

        efficiencyHistory.append(EfficiencySnapshot(timestamp: now, efficiency: batteryHealthPercent))
        let cutoff = Calendar.current.date(byAdding: .day, value: -35, to: now) ?? now
        efficiencyHistory.removeAll { $0.timestamp < cutoff }
        saveEfficiencyHistory()
        recalculateEfficiencyAverages()
    }

    private func recalculateEfficiencyAverages() {
        let now = Date()
        todayEfficiencyAverage = averageEfficiency(since: Calendar.current.startOfDay(for: now))
        sevenDayEfficiencyAverage = averageEfficiency(since: Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now)
        thirtyDayEfficiencyAverage = averageEfficiency(since: Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now)
    }

    private func averageEfficiency(since startDate: Date) -> Float {
        let values = efficiencyHistory
            .filter { $0.timestamp >= startDate }
            .map { $0.efficiency }
        guard !values.isEmpty else { return batteryHealthPercent }
        let total = values.reduce(Float(0), +)
        return total / Float(values.count)
    }

    private func loadEfficiencyHistory() {
        let data = Defaults[.smartBatteryEfficiencyHistoryData]
        guard !data.isEmpty else {
            efficiencyHistory = []
            return
        }

        if let decoded = try? JSONDecoder().decode([EfficiencySnapshot].self, from: data) {
            efficiencyHistory = decoded
            recalculateEfficiencyAverages()
        } else {
            efficiencyHistory = []
        }
    }

    private func saveEfficiencyHistory() {
        guard let encoded = try? JSONEncoder().encode(efficiencyHistory) else { return }
        Defaults[.smartBatteryEfficiencyHistoryData] = encoded
    }

    /// Notifies important changes in the battery status with an optional delay
    /// - Parameter delay: The delay before notifying the change, default is 0.0
    private func notifyImportanChangeStatus(delay: Double = 0.0) {
        Task {
            try? await Task.sleep(for: .seconds(delay))
            self.coordinator.toggleExpandingView(status: true, type: .battery)
        }
    }

    deinit {
        print("🔌 Cleaning up battery monitoring...")
        if let managerBatteryId: Int = managerBatteryId {
            managerBattery.removeObserver(byId: managerBatteryId)
        }
    }

}
