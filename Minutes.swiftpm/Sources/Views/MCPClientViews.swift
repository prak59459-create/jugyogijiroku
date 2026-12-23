import AuthenticationServices
import SwiftUI
import UIKit

/// アプリから使う、ほかの MCP サーバーの一覧
struct ExternalServersSection: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false

    var body: some View {
        Section {
            ForEach(model.settings.mcpServers) { server in
                NavigationLink {
                    ExternalServerPage(server: server)
                } label: {
                    VStack(alignment: .leading) {
                        Text(server.name)
                        Text(server.url.host() ?? server.url.absoluteString).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Button("MCP サーバーを足す", systemImage: "plus") { adding = true }
        } header: {
            Text("アプリから使う、ほかの MCP")
        } footer: {
            Text("ほかのサービスの MCP サーバーを足すと、議事録の画面の「その他」>「ほかの MCP の道具を使う」で、その道具を使えます。")
        }
        .sheet(isPresented: $adding) { AddServerSheet() }
    }
}

private struct AddServerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var token = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("名前（例: 図書館の検索）", text: $name)
                TextField("URL（https://…/mcp）", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("鍵（あれば。ログインが要るサーバーは空のまま）", text: $token)
            }
            .navigationTitle("MCP サーバーを足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("足す") {
                        guard let url else { return }
                        let server = ExternalServer(name: name.isEmpty ? (url.host() ?? "MCP") : name, url: url)
                        model.settings.mcpServers.append(server)
                        if !token.isEmpty { model.saveMCPTokens(MCPTokens(access: token), for: server) }
                        dismiss()
                    }
                    .disabled(url == nil)
                }
            }
        }
    }

    private var url: URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text.contains("://") ? text : "https://" + text), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }
}

/// 1 つのサーバーの道具と、ログイン
private struct ExternalServerPage: View {
    let server: ExternalServer
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.dismiss) private var dismiss
    @State private var tools: [MCPTool] = []
    @State private var problem: String?
    @State private var needsLogin = false
    @State private var isBusy = false

    var body: some View {
        Form {
            if isBusy { ProgressView() }
            if let problem { Text(problem).foregroundStyle(.red) }
            if needsLogin || model.mcpTokens(for: server)?.refresh != nil {
                Section {
                    Button(needsLogin ? "ログインする" : "ログインし直す", systemImage: "person.badge.key") { Task { await login() } }
                }
            }
            Section("道具") {
                if tools.isEmpty, !isBusy { Text("ありません").foregroundStyle(.secondary) }
                ForEach(tools) { tool in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tool.name).font(.body.monospaced())
                        if !tool.note.isEmpty { Text(tool.note).font(.footnote).foregroundStyle(.secondary).lineLimit(3) }
                    }
                }
            }
            Section {
                Button("このサーバーを外す", role: .destructive) {
                    model.removeServer(server)
                    dismiss()
                }
            }
        }
        .navigationTitle(server.name)
        .task { await load() }
    }

    private func load() async {
        isBusy = true
        problem = nil
        let connection = model.connection(to: server)
        do {
            tools = try await connection.tools()
            needsLogin = false
            await model.keepTokens(of: connection, for: server)
        } catch MCPFailure.needsLogin {
            needsLogin = true
        } catch {
            problem = error.localizedDescription
        }
        isBusy = false
    }

    private func login() async {
        isBusy = true
        problem = nil
        do {
            let plan = try await MCPLogin.plan(for: server.url)
            let callback = try await webAuthenticationSession.authenticate(
                using: plan.authorize, callback: .customScheme(MCPLogin.callbackScheme), preferredBrowserSession: .ephemeral,
                additionalHeaderFields: [:])
            let tokens = try await MCPLogin.finish(plan, callback: callback, server: server.url)
            model.saveMCPTokens(tokens, for: server)
            isBusy = false
            await load()
        } catch {
            problem = error.localizedDescription
            isBusy = false
        }
    }
}

/// 授業の画面から、ほかの MCP の道具を使う
struct ToolRunner: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var serverID: UUID?
    @State private var tools: [MCPTool] = []
    @State private var toolName = ""
    @State private var inputs: [String: String] = [:]
    @State private var result: String?
    @State private var isError = false
    @State private var isBusy = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if model.settings.mcpServers.isEmpty {
                    Text("まだありません。設定の「MCP」で、ほかの MCP サーバーを足してください。").foregroundStyle(.secondary)
                } else {
                    Picker("サーバー", selection: $serverID) {
                        ForEach(model.settings.mcpServers) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    if !tools.isEmpty {
                        Picker("道具", selection: $toolName) {
                            ForEach(tools) { Text($0.name).tag($0.name) }
                        }
                    }
                }
                if let tool {
                    Section {
                        if !tool.note.isEmpty { Text(tool.note).font(.footnote).foregroundStyle(.secondary) }
                        ForEach(tool.fields) { field in fieldEditor(field) }
                        Button {
                            Task { await run(tool) }
                        } label: {
                            HStack {
                                Label("使う", systemImage: "play.fill")
                                if isBusy {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isBusy || tool.arguments(inputs) == nil)
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
                if let result {
                    Section(isError ? "道具のエラー" : "結果") {
                        Text(result).textSelection(.enabled)
                        Button("コピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = result }
                        if model.library.minutes[id] != nil, !isError {
                            Button("自分のメモに貼る", systemImage: "note.text.badge.plus") {
                                model.addToMemo("【\(toolName) の結果】\n" + result, of: id)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("ほかの MCP の道具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } }
            }
            .task(id: serverID) { await loadTools() }
            .onAppear { if serverID == nil { serverID = model.settings.mcpServers.first?.id } }
            .onChange(of: toolName) {
                inputs = [:]
                result = nil
            }
        }
    }

    private var server: ExternalServer? { model.settings.mcpServers.first { $0.id == serverID } }
    private var tool: MCPTool? { tools.first { $0.name == toolName } }

    @ViewBuilder private func fieldEditor(_ field: MCPTool.Field) -> some View {
        let binding = Binding(get: { inputs[field.name] ?? "" }, set: { inputs[field.name] = $0 })
        let label = field.required ? field.name + "（必須）" : field.name
        VStack(alignment: .leading, spacing: 4) {
            switch field.kind {
            case .flag:
                Toggle(label, isOn: Binding(get: { inputs[field.name] == "true" }, set: { inputs[field.name] = $0 ? "true" : "false" }))
            case .choice(let choices):
                Picker(label, selection: binding) {
                    Text("選ばない").tag("")
                    ForEach(choices, id: \.self) { Text($0).tag($0) }
                }
            case .number, .integer:
                TextField(label, text: binding).keyboardType(.decimalPad)
            case .text, .json:
                TextField(label, text: binding, axis: .vertical).lineLimit(1...6)
            }
            if !field.note.isEmpty { Text(field.note).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func loadTools() async {
        guard let server else { return }
        problem = nil
        tools = []
        do {
            let connection = model.connection(to: server)
            tools = try await connection.tools()
            await model.keepTokens(of: connection, for: server)
            if tool == nil { toolName = tools.first?.name ?? "" }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func run(_ tool: MCPTool) async {
        guard let server, let arguments = tool.arguments(inputs) else { return }
        isBusy = true
        problem = nil
        do {
            let connection = model.connection(to: server)
            let answer = try await connection.run(tool.name, arguments: arguments)
            result = answer.text
            isError = answer.isError
            await model.keepTokens(of: connection, for: server)
        } catch {
            problem = error.localizedDescription
        }
        isBusy = false
    }
}
