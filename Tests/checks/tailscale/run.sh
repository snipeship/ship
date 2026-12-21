#!/bin/bash
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
swiftc Sources/StreamProtocol/Tailscale.swift "$here/main.swift" -o "$out/check"
"$out/check"
if grep -Ern --include='*.swift' 'URLSession|URLRequest|https?://|getaddrinfo\(|DNSServiceNATPortMappingCreate|NWBrowser\(|NWListener\.Service\(|NSUbiquitous|import (CloudKit|StoreKit|Firebase|PostHog|Sentry)' Sources iOSClient; then
    echo "Unexpected network or cloud integration in app sources." >&2
    exit 1
fi
echo "ok app source audit"
