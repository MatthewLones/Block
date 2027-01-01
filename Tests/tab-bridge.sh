#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d /tmp/block-relay.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
xcrun clang -DBLOCK_TEST=1 -Wall -Wextra -Werror Browser/TabBridge.c -o "$tmp/host"
cat >"$tmp/Start.swift" <<'SWIFT'
import Foundation
@main struct Start {
    @MainActor static func main() async throws {
        let relay = TabRelay(directory:URL(fileURLWithPath:CommandLine.arguments[1]))
        precondition(relay.problem == nil)
        for try await command in FileHandle.standardInput.bytes.lines {
            switch command {
            case "configure": relay.update([],selected:["new.example.org","*.com"])
            case "lock": relay.update(["instagram.com","x.com","youtube.com","private.example.com"])
            case "unlock": relay.update([])
            default: return
            }
        }
    }
}
SWIFT
xcrun swiftc -D RELAY_TEST -swift-version 5 -parse-as-library Mac/Rules.swift Mac/TabRelay.swift "$tmp/Start.swift" -o "$tmp/relay"
python3 - "$tmp" <<'PY'
import sys, os, subprocess as sp, struct, select, json, time, statistics
root=sys.argv[1]
os.environ['BLOCK_TEST_PATH']=root
children=[]
def launch(program,*args):
    p=sp.Popen([root+'/'+program,*args],stdin=sp.PIPE,stdout=sp.PIPE,bufsize=0)
    children.append(p)
    return p
def receive(p,expected,selected=[]):
    assert select.select([p.stdout],[],[],3)[0], 'Timed out awaiting browser'
    header=p.stdout.read(4)
    assert len(header)==4, (p.poll(),header)
    size=struct.unpack('<I',header)[0]
    assert 0 < size < 1024
    assert json.loads(p.stdout.read(size))=={'blocked':expected,'selected':selected}
try:
    first=launch('host')
    time.sleep(0.1)
    assert first.poll() is None
    app=launch('relay',root)
    receive(first,[])
    assert os.stat(root+'/tabs.sock').st_mode & 0o777 == 0o600
    web=['instagram.com','private.example.com','x.com','youtube.com']
    app.stdin.write(b'lock\n')
    receive(first,web)
    hosts=[first]+[launch('host') for _ in range(4)]
    for p in hosts[1:]: receive(p,web)
    t=[]
    for _ in range(30):
        for command,sites in [(b'unlock\n',[]),(b'lock\n',web)]:
            start=time.perf_counter()
            app.stdin.write(command)
            for p in hosts: receive(p,sites)
            t.append((time.perf_counter()-start)*1000)
    app.stdin.write(b'configure\nunlock\n')
    for p in hosts:
        receive(p,[],['new.example.org'])
        receive(p,[])
    print('Selected custom domain and invalid wildcard rejection passed.')
    hosts[0].stdin.close()
    hosts[0].wait(timeout=2)
    app.stdin.close()
    app.wait(timeout=2)
    for p in hosts[1:]:p.wait(timeout=2)
    second=launch('host')
    time.sleep(.15)
    app=launch('relay',root)
    receive(second,[])
    app.stdin.write(b'lock\n')
    receive(second,web)
    print('Browser-first launch, five clients, 60 transitions, late join, custom selection, stale socket and relaunch passed.')
    print('Local delivery to all five clients in ms: median %.2f, max %.2f' % (statistics.median(t),max(t)))
finally:
    for p in children:
        if p.poll() is None:p.terminate()
        p.wait(timeout=3)
PY
