// One hibernating channel per Mac credential digest. No stored data or public
// room IDs. Only the outer worker authenticates clients and publishes events.
export class SessionChannel {
  constructor(ctx) { this.ctx = ctx }
  async fetch(request) {
    if (request.method === 'POST') {
      const message = await request.text()
      for (const socket of this.ctx.getWebSockets()) {
        try { socket.send(message) } catch { /* disconnected */ }
      }
      return new Response(null,{status:204})
    }
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return new Response(null,{status:426})
    const [client,server] = Object.values(new WebSocketPair())
    const peers = this.ctx.getWebSockets()
    if (peers.length >= 3) peers[0].close(1000,'Reconnected')
    this.ctx.acceptWebSocket(server)
    server.send('ready')
    return new Response(null,{status:101,webSocket:client})
  }
  webSocketMessage(socket) { socket.close(1008,'Receive only') }
  webSocketClose(socket) { socket.close(1000) }
  webSocketError(socket) { socket.close(1011) }
}
