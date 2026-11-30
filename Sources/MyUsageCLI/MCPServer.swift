import Foundation

/// Minimal Model Context Protocol server over stdio (newline-delimited JSON-RPC 2.0).
/// Exposes one read-only tool, `get_limits`, that returns the same `/v1/limits` envelope as the CLI.
@MainActor
struct MCPServer {
    typealias Reader = @MainActor (_ providerID: String?, _ force: Bool) async throws -> (data: Data, warnings: [String])

    static let supportedProtocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    let version: String
    /// The provider whose quota belongs to the agent running this server (e.g. `claude` for Claude Code).
    var selfProviderID: String?
    let read: Reader

    /// Reads JSON-RPC messages from stdin until EOF, writing one response line per request.
    func run() async throws {
        for try await line in FileHandle.standardInput.bytes.lines {
            guard let response = await handle(Data(line.utf8)) else { continue }
            FileHandle.standardOutput.write(response)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
    }

    /// Handles one message. Returns nil for notifications, which get no response.
    func handle(_ message: Data) async -> Data? {
        guard let request = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any],
              let method = request["method"] as? String else {
            return encode(id: NSNull(), error: (-32700, "Parse error"))
        }
        guard let id = request["id"] else { return nil }
        let params = request["params"] as? [String: Any] ?? [:]

        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String
            let negotiated = requested.flatMap { Self.supportedProtocolVersions.contains($0) ? $0 : nil }
                ?? Self.supportedProtocolVersions[0]
            var result: [String: Any] = [
                "protocolVersion": negotiated,
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "myusage", "version": version]
            ]
            if let selfProviderID {
                result["instructions"] = "Your own usage quota is the MyUsage provider `\(selfProviderID)`. "
                    + "Call get_my_limits for your remaining quota and reset times; use get_limits for other providers."
            }
            return encode(id: id, result: result)
        case "ping":
            return encode(id: id, result: [:])
        case "tools/list":
            let tools = selfProviderID.map { [Self.getLimitsTool, Self.getMyLimitsTool(provider: $0)] } ?? [Self.getLimitsTool]
            return encode(id: id, result: ["tools": tools])
        case "tools/call":
            var arguments = params["arguments"] as? [String: Any] ?? [:]
            switch params["name"] as? String {
            case "get_limits":
                break
            case "get_my_limits" where selfProviderID != nil:
                arguments["provider"] = selfProviderID
            default:
                return encode(id: id, error: (-32602, "Unknown tool: \(params["name"] ?? "")"))
            }
            return encode(id: id, result: await callGetLimits(arguments))
        default:
            return encode(id: id, error: (-32601, "Method not found: \(method)"))
        }
    }

    private func callGetLimits(_ arguments: [String: Any]) async -> [String: Any] {
        let provider = (arguments["provider"] as? String).map { $0.lowercased() }.flatMap { $0.isEmpty ? nil : $0 }
        let force = arguments["force"] as? Bool ?? false
        do {
            let result = try await read(provider, force)
            var content: [[String: Any]] = [["type": "text", "text": String(decoding: result.data, as: UTF8.self)]]
            if !result.warnings.isEmpty {
                content.append(["type": "text", "text": "Warnings:\n" + result.warnings.joined(separator: "\n")])
            }
            return ["content": content, "isError": false]
        } catch {
            return ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
        }
    }

    private func encode(id: Any, result: [String: Any]) -> Data {
        serialize(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func encode(id: Any, error: (code: Int, message: String)) -> Data {
        serialize(["jsonrpc": "2.0", "id": id, "error": ["code": error.code, "message": error.message]])
    }

    private func serialize(_ object: [String: Any]) -> Data {
        // Every value here is built from JSON-compatible types, so serialization cannot fail.
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    static func getMyLimitsTool(provider: String) -> [String: Any] {
        [
            "name": "get_my_limits",
            "title": "Get My Usage Limits",
            "description": "Your own remaining quota and reset times (MyUsage provider `\(provider)`), "
                + "in the same openusage.limits.v1 shape as get_limits. Check it before long or expensive tasks.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "force": ["type": "boolean", "description": "Bypass the five-minute cache and refresh now. Default false."]
                ],
                "additionalProperties": false
            ],
            "annotations": ["readOnlyHint": true, "openWorldHint": true]
        ]
    }

    static let getLimitsTool: [String: Any] = [
        "name": "get_limits",
        "title": "Get AI Usage Limits",
        "description": """
        Current usage limits, balances, and reset times for the AI providers enabled in MyUsage \
        (Claude, Codex, Cursor, Copilot, and others). Returns the openusage.limits.v1 JSON envelope: \
        providers.<id>.resources.<key> with kind (consumption|balance), unit, used, limit, remaining, \
        utilization (0-1), resetsAt (ISO 8601), and windowSeconds. Missing values are omitted, never zero. \
        Data is cached for five minutes; pass force=true only when fresh numbers matter.
        """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "provider": [
                    "type": "string",
                    "description": "Optional provider ID (e.g. claude, codex, cursor). A family ID returns every account of that family. Omit for all enabled providers."
                ],
                "force": [
                    "type": "boolean",
                    "description": "Bypass the five-minute cache and refresh now. Default false."
                ]
            ],
            "additionalProperties": false
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true]
    ]
}
