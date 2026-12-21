import Foundation

for host in ["100.64.0.1", "100.101.102.103", "100.115.91.255", "100.115.94.1", "100.127.255.254"] {
    precondition(Tailscale.isDevice(host), "Refused device IP \(host)")
}
for host in ["", "localhost", "mac.example.net", "mac.tail123.ts.net", "100.64.1.2.example.net",
             "192.168.0.1", "127.0.0.1", "10.0.0.1", "8.8.8.8", "100.63.255.255", "100.128.0.0",
             "100.100.0.1", "100.100.100.100", "100.115.92.10", "100.115.93.255", "100.64.12.256",
             "100.64.2", "100.064.1.2", "100.64.1.2\0.example.net", "100.64.1.2:7455",
             "::1", "::ffff:100.64.1.2", "fd7a:115c:a1e0::1234"] {
    precondition(!Tailscale.isDevice(host), "Accepted non-device address \(host)")
}
print("ok Tailscale IPv4 address policy")
