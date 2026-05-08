import Foundation
import Darwin

final class NetworkSpeedManager: ObservableObject {
    static let shared = NetworkSpeedManager()

    @Published private(set) var uploadSpeed: Double = 0     // bytes/sec
    @Published private(set) var downloadSpeed: Double = 0   // bytes/sec

    private var timer: Timer?
    private var lastBytes: (up: UInt64, down: UInt64) = (0, 0)
    private var lastSample: Date = .distantPast

    private init() {
        let (up, down) = currentBytes()
        lastBytes = (up, down)
        lastSample = .now
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.sample()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    deinit { timer?.invalidate() }

    @MainActor
    private func sample() {
        let now = Date.now
        let interval = now.timeIntervalSince(lastSample)
        guard interval > 0 else { return }
        let (up, down) = currentBytes()
        let upDiff = up >= lastBytes.up ? up - lastBytes.up : 0
        let downDiff = down >= lastBytes.down ? down - lastBytes.down : 0
        uploadSpeed = Double(upDiff) / interval
        downloadSpeed = Double(downDiff) / interval
        lastBytes = (up, down)
        lastSample = now
    }

    private func currentBytes() -> (up: UInt64, down: UInt64) {
        var ifap: UnsafeMutablePointer<ifaddrs>? = nil
        guard getifaddrs(&ifap) == 0, let first = ifap else { return (0, 0) }
        defer { freeifaddrs(first) }
        var totalUp: UInt64 = 0
        var totalDown: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let iface = ptr {
            let name = String(cString: iface.pointee.ifa_name)
            // Only physical interfaces (en*, awdl* excluded); skip loopback
            if (name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("utun")) && iface.pointee.ifa_addr != nil {
                if iface.pointee.ifa_addr.pointee.sa_family == UInt8(AF_LINK) {
                    iface.pointee.ifa_data.map { ptr in
                        ptr.withMemoryRebound(to: if_data.self, capacity: 1) { data in
                            totalUp += UInt64(data.pointee.ifi_obytes)
                            totalDown += UInt64(data.pointee.ifi_ibytes)
                        }
                    }
                }
            }
            ptr = iface.pointee.ifa_next
        }
        return (totalUp, totalDown)
    }

    // Convenience: human-readable speed string
    static func format(_ bps: Double) -> String {
        switch bps {
        case ..<1_000:       return String(format: "%.0f B/s", bps)
        case ..<1_000_000:   return String(format: "%.1f KB/s", bps / 1_000)
        case ..<1_000_000_000: return String(format: "%.1f MB/s", bps / 1_000_000)
        default:             return String(format: "%.2f GB/s", bps / 1_000_000_000)
        }
    }
}
