import Darwin
import Foundation
import Network

/// An optional dialing hint. A scanned address must be on a directly attached
/// private subnet. Authentication always uses the independent grant.
struct LocalRoute: Equatable, Sendable {
    let address: IPv4Address
    let port: NWEndpoint.Port

    var encoded: String {
        address.rawValue.map(String.init).joined(separator: ".") + ":" + String(port.rawValue)
    }

    init?(_ value: String) {
        let fields = value.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count == 2, let ip = IPv4Address(String(fields[0])), ip.interface == nil,
              let number = UInt16(fields[1]), number >= 49152,
              let port = NWEndpoint.Port(rawValue: number) else { return nil }
        let bytes = ip.rawValue
        guard bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168)
                || (bytes[0] == 172 && (16...31).contains(bytes[1])) else { return nil }
        address = ip
        self.port = port
        guard encoded == value else { return nil }
    }

    static func current(port: NWEndpoint.Port) -> Self? {
        for item in interfaces() {
            let host = item.ip.map(String.init).joined(separator: ".")
            if let route = Self(host + ":" + String(port.rawValue)) { return route }
        }
        return nil
    }

    var nearbyEndpoint: NWEndpoint? {
        for interface in Self.interfaces() where Self.sameSubnet(
            address.rawValue, interface.ip, mask: interface.mask
        ) {
            return .hostPort(host: .ipv4(address), port: port)
        }
        return nil
    }

    static func sameSubnet(_ address: Data, _ local: Data, mask: Data) -> Bool {
        guard address.count == 4, local.count == 4, mask.count == 4,
              address != local, mask.contains(where: { $0 != 0 }) else { return false }
        return (0..<4).allSatisfy { (address[$0] & mask[$0]) == (local[$0] & mask[$0]) }
    }

    private static func interfaces() -> [(ip: Data, mask: Data)] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        func bytes(_ ptr: UnsafeMutablePointer<sockaddr>) -> Data {
            ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { p in
                withUnsafeBytes(of: p.pointee.sin_addr.s_addr) { Data($0) }
            }
        }
        var result: [(Data, Data)] = []
        var next: UnsafeMutablePointer<ifaddrs>? = head
        while let item = next?.pointee {
            next = item.ifa_next
            guard item.ifa_flags & UInt32(IFF_UP) != 0, String(cString: item.ifa_name).hasPrefix("en"),
                  let addr = item.ifa_addr, Int32(addr.pointee.sa_family) == AF_INET,
                  let mask = item.ifa_netmask else { continue }
            result.append((bytes(addr), bytes(mask)))
        }
        return result
    }
}
