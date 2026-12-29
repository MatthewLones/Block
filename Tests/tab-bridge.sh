#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Supply fabricated resolver entries only. No system settings or real sites.
{
  sed '/^TabBridge.run()$/d' Browser/TabBridge.swift
  cat <<'SWIFT'
let example: [String: Any] = [
  "ServerAddresses": ["127.0.0.1"],
  "ServerPort": 54084,
  "SupplementalMatchDomainsNoSearch": 1,
  "SupplementalMatchDomains": ["youtube.com","instagram.com","x.com","example.org","x.com.example.org"]
]
precondition(TabBridge.domains(example) == ["instagram.com","youtube.com","x.com"])
for key in example.keys {
    var missing = example
    missing.removeValue(forKey:key)
    precondition(TabBridge.domains(missing).isEmpty)
}
var normal = example
normal["ServerPort"] = 53
precondition(TabBridge.domains(normal).isEmpty)
var remote = example
remote["ServerAddresses"] = ["192.0.2.1"]
precondition(TabBridge.domains(remote).isEmpty)
print("Local focus rules, unrelated domains, standard ports and missing keys passed.")
SWIFT
} | xcrun swift -
