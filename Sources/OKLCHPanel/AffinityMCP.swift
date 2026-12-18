import Foundation

/// Minimal client for Affinity's built-in MCP server (Settings > Model Context
/// Protocol; http://localhost:6767/sse). OKLCH Panel uses it only to start the
/// OKLCH Live helper script: execute_script runs for as long as the script
/// keeps going, so the call stays open while the panel is connected.
/// Tools that send data to Canva (hints, issue reports) are never called.
final class AffinityMCP {
    enum MCPError: LocalizedError {
        case notRunning, protocolError(String)
        var errorDescription: String? {
            switch self {
            case .notRunning: return "Affinity's MCP server isn't reachable"
            case .protocolError(let message): return message
            }
        }
    }

    private let base: URL
    private let session: URLSession
    private var messagePath: String?
    private var pending: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var nextID = 1
    private let lock = NSLock()
    private var endpointReady: CheckedContinuation<String, Error>?

    init(port: Int = 6767) {
        base = URL(string: "http://localhost:\(port)")!
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 24 * 3600   // the SSE stream and the long execute_script call
        config.timeoutIntervalForResource = 7 * 24 * 3600
        session = URLSession(configuration: config)
    }

    /// Opens a session, reads the required preamble, and runs `script`.
    /// Returns the script's console output when it ends.
    func run(script: String) async throws -> String {
        try await connect()
        _ = try await request("initialize", [
            "protocolVersion": "2025-11-25",
            "capabilities": [String: Any](),
            "clientInfo": ["name": "OKLCH Panel", "version": "0.1"],
        ])
        try await post(["jsonrpc": "2.0", "method": "notifications/initialized", "params": [String: Any]()])
        _ = try await request("tools/call", ["name": "read_sdk_documentation_topic", "arguments": ["filename": "preamble"]])
        let result = try await request("tools/call", ["name": "execute_script", "arguments": ["script": script]])
        let content = result["content"] as? [[String: Any]] ?? []
        return content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func connect() async throws {
        var request = URLRequest(url: base.appendingPathComponent("sse"))
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let bytes: URLSession.AsyncBytes
        do {
            let (stream, response) = try await session.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPError.notRunning }
            bytes = stream
        } catch {
            throw MCPError.notRunning
        }
        let path: String = try await withCheckedThrowingContinuation { continuation in
            lock.withLock { endpointReady = continuation }
            Task.detached { [weak self] in await self?.readEvents(bytes) }
        }
        messagePath = path
    }

    private func readEvents(_ bytes: URLSession.AsyncBytes) async {
        var event = ""
        do {
            for try await line in bytes.lines {
                if line.hasPrefix("event:") {
                    event = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if event == "endpoint" {
                        let continuation = lock.withLock { () -> CheckedContinuation<String, Error>? in
                            defer { endpointReady = nil }
                            return endpointReady
                        }
                        continuation?.resume(returning: data)
                    } else if let json = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any],
                              let id = json["id"] as? Int {
                        let continuation = lock.withLock { pending.removeValue(forKey: id) }
                        if let error = json["error"] as? [String: Any] {
                            continuation?.resume(throwing: MCPError.protocolError(error["message"] as? String ?? "MCP error"))
                        } else {
                            continuation?.resume(returning: json["result"] as? [String: Any] ?? [:])
                        }
                    }
                    event = ""
                }
            }
        } catch {}
        // Stream ended: fail anything still waiting.
        let waiting = lock.withLock { () -> [CheckedContinuation<[String: Any], Error>] in
            defer { pending.removeAll() }
            return Array(pending.values)
        }
        waiting.forEach { $0.resume(throwing: MCPError.notRunning) }
        lock.withLock { endpointReady }?.resume(throwing: MCPError.notRunning)
    }

    private func request(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        let id = lock.withLock { () -> Int in defer { nextID += 1 }; return nextID }
        return try await withCheckedThrowingContinuation { continuation in
            lock.withLock { pending[id] = continuation }
            Task {
                do {
                    try await post(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
                } catch {
                    lock.withLock { pending.removeValue(forKey: id) }?.resume(throwing: error)
                }
            }
        }
    }

    private func post(_ message: [String: Any]) async throws {
        guard let path = messagePath, let url = URL(string: path, relativeTo: base) else { throw MCPError.notRunning }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: message)
        _ = try await session.data(for: request)
    }
}
