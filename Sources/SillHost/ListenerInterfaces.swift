import Foundation
import Network

enum ListenerInterfaces {
    /// The home listener's interfaces: loopback on a test host (SILL_TEST_LOOPBACK), else an
    /// opt-in Ethernet restriction for Macs with more than one active interface. Direct Wireless
    /// (peer-to-peer) suspends the restriction while it is offered.
    static func configureHome(_ params: NWParameters, port: NWEndpoint.Port?, loopback: Bool, wiredHomeOnly: Bool) {
        if loopback {
            bindToLoopback(params, port: port)
        } else if wiredHomeOnly && !params.includePeerToPeer {
            params.requiredInterfaceType = .wiredEthernet
        }
    }

    /// TEST ONLY (SILL_TEST_LOOPBACK): `params` accept only on the loopback interface, bound to
    /// 127.0.0.1 on `port` (any when nil), or, while lo0 stands in for the USB cable (SILL_TEST_CABLE_INTERFACE=lo0,
    /// CableLink), to lo0's own link-local address: this Mac alone either way. Both doors' listeners.
    static func bindToLoopback(_ params: NWParameters, port: NWEndpoint.Port?) {
        params.requiredInterfaceType = .loopback
        var host = NWEndpoint.Host.ipv4(.loopback)
        if ProcessInfo.processInfo.environment["SILL_TEST_CABLE_INTERFACE"] == "lo0", let a = IPv6Address("fe80::1%lo0") { host = .ipv6(a) }
        params.requiredLocalEndpoint = .hostPort(host: host, port: port ?? .any)
    }
}
