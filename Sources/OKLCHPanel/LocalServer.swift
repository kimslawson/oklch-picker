import Foundation
import Network

/// A tiny HTTP server on 127.0.0.1 for the OKLCH Live helper script running
/// in Affinity. Only GET requests (Affinity's script HTTP API has no request
/// body); each is answered with JSON and the connection is closed.
final class LocalServer {
    typealias Handler = (_ path: String, _ query: [String: String]) -> String

    private let listener: NWListener
    private let queue = DispatchQueue(label: "org.slawson.OKLCHPanel.server")
    private let handler: Handler

    init(port: UInt16, handler: @escaping Handler) throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params)
        self.handler = handler
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
    }

    func start() { listener.start(queue: queue) }
    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, _ in
            guard let self, let data, let text = String(data: data, encoding: .utf8),
                  let requestLine = text.split(separator: "\r\n", maxSplits: 1).first else {
                connection.cancel()
                return
            }
            // "GET /poll?seq=3 HTTP/1.1"
            let parts = requestLine.split(separator: " ")
            let target = parts.count > 1 ? String(parts[1]) : "/"
            let components = URLComponents(string: "http://127.0.0.1" + target)
            var query: [String: String] = [:]
            for item in components?.queryItems ?? [] { query[item.name] = item.value ?? "" }
            let body = self.handler(components?.path ?? target, query)
            let bytes = Data(body.utf8)
            let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
