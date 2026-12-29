import Foundation

// No pairing credentials in URLs. The WebSocket is read-only and carries
// versioned snapshots. A fresh state read closes the subscription race.
@MainActor final class LiveSession {
    private var task: Task<Void,Never>?
    private var socket: URLSessionWebSocketTask?
    private var heartbeat: Task<Void,Never>?
    private(set) var connected = false
    private var awaitingPong = false

    func stop() {
        task?.cancel()
        task = nil
        heartbeat?.cancel()
        heartbeat = nil
        socket?.cancel(with:.goingAway,reason:nil)
        socket = nil
        connected = false
    }

    func start(origin:String, token:String, onChange:@escaping @MainActor (CompanionState?) -> Void) {
        stop()
        guard var parts = URLComponents(string:origin), parts.scheme == "https",
              parts.host != nil, parts.user == nil, parts.password == nil else { return }
        parts.scheme = "wss"
        parts.path = "/v1/live"
        parts.query = nil
        guard let url = parts.url else { return }
        var request = URLRequest(url:url,timeoutInterval:12)
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        task = Task { [weak self] in
            var retry = 2
            while !Task.isCancelled {
                guard let self else { return }
                let stream = URLSession.shared.webSocketTask(with:request)
                self.socket = stream
                stream.maximumMessageSize = 4096
                stream.resume()
                do {
                    while !Task.isCancelled {
                        let message = try await stream.receive()
                        guard self.socket === stream, !Task.isCancelled else { return }
                        guard case .string(let text) = message else { break }
                        if text == "ready" {
                            retry = 2
                            self.connected = true
                            self.keepAlive(stream)
                            onChange(nil)
                        } else if text == "refresh" {
                            onChange(nil)
                        } else if let state = try? JSONDecoder().decode(CompanionState.self,from:Data(text.utf8)),
                                  state.version != nil, state.nearbyKey == nil {
                            onChange(state)
                        }
                    }
                } catch { /* the HTTP recovery loop continues independently */ }
                guard self.socket === stream else { return }
                self.connected = false
                self.heartbeat?.cancel()
                self.socket = nil
                stream.cancel(with:.goingAway,reason:nil)
                do { try await Task.sleep(for:.seconds(retry),tolerance:.milliseconds(350)) }
                catch { return }
                retry = min(60,retry*2)
            }
        }
    }

    private func keepAlive(_ stream:URLSessionWebSocketTask) {
        heartbeat?.cancel()
        awaitingPong = false
        heartbeat = Task { [weak self,weak stream] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(40),tolerance:.seconds(4)) } catch { return }
                guard let self, let stream, self.socket === stream else { return }
                self.awaitingPong = true
                stream.sendPing { [weak self,weak stream] error in
                    Task { @MainActor in
                        guard let self, let stream, self.socket === stream else { return }
                        self.awaitingPong = false
                        if error != nil { stream.cancel(with:.goingAway,reason:nil) }
                    }
                }
                do { try await Task.sleep(for:.seconds(8)) } catch { return }
                if self.awaitingPong && self.socket === stream {
                    stream.cancel(with:.goingAway,reason:nil)
                    return
                }
            }
        }
    }
}
