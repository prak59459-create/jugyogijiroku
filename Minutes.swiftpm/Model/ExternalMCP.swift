import Foundation
import MinutesCore
import MinutesEngine

extension AppModel {
    private var savedMCPTokens: [String: MCPTokens] {
        guard let text = Keychain.read(.mcpTokens) else { return [:] }
        return (try? JSONDecoder().decode([String: MCPTokens].self, from: Data(text.utf8))) ?? [:]
    }

    public func mcpTokens(for server: ExternalServer) -> MCPTokens? { savedMCPTokens[server.id.uuidString] }

    /// nil なら消す
    public func saveMCPTokens(_ tokens: MCPTokens?, for server: ExternalServer) {
        var all = savedMCPTokens
        all[server.id.uuidString] = tokens
        attempt {
            let data = try JSONEncoder().encode(all)
            try Keychain.write(.mcpTokens, all.isEmpty ? nil : String(decoding: data, as: UTF8.self))
        }
    }

    public func connection(to server: ExternalServer) -> MCPConnection {
        MCPConnection(url: server.url, tokens: mcpTokens(for: server))
    }

    /// 取り直した鍵を残す
    public func keepTokens(of connection: MCPConnection, for server: ExternalServer) async {
        let tokens = await connection.tokens
        if tokens != mcpTokens(for: server) { saveMCPTokens(tokens, for: server) }
    }

    public func removeServer(_ server: ExternalServer) {
        saveMCPTokens(nil, for: server)
        settings.mcpServers.removeAll { $0.id == server.id }
    }

    /// 道具の結果を、授業の「自分のメモ」に足す
    public func addToMemo(_ text: String, of id: String) {
        guard var minutes = library.minutes[id] else { return }
        let memo = MinutesText.memo(in: minutes.body).trimmingCharacters(in: .whitespacesAndNewlines)
        minutes.body = MinutesText.settingMemo(memo.isEmpty ? text : memo + "\n\n" + text, in: minutes.body)
        attempt { try library.save(minutes) }
    }
}
