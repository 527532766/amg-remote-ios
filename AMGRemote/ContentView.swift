// AMG Remote - 本地 HTTP 遥控器（仅调用已安装的 AMG 本地接口，不自行篡改设备标识）
// 最低系统：iOS 16（NavigationStack）
//
// 使用前在 Xcode 项目的 Info.plist 中加入 ATS 例外，允许访问本地明文 HTTP：
//
// <key>NSAppTransportSecurity</key>
// <dict>
//     <key>NSAllowsLocalNetworking</key>
//     <true/>
//     <key>NSExceptionDomains</key>
//     <dict>
//         <key>127.0.0.1</key>
//         <dict>
//             <key>NSExceptionAllowsInsecureHTTPLoads</key>
//             <true/>
//         </dict>
//     </dict>
// </dict>
//
// 本 App 需要侧载（AltStore / Sideloadly / TrollStore 白巨魔 / 越狱环境），
// 无法上架 App Store：用到了 LSApplicationWorkspace 私有 API 来按 Bundle ID 启动 AMG。
//
// 用「白巨魔」TrollStore 安装时，务必先用 ldid 把 TrollStore.entitlements 伪签进主二进制，
// 这样 App 才脱沙盒、能直接读取 /var/mobile/amgResult.txt。TrollStore 重装签名会保留这些权限。
// 注意：iOS 15 / A12 及以上不要加 com.apple.private.cs.debugger、
// dynamic-codesigning、com.apple.private.skip-library-validation，会闪退。

import SwiftUI

struct ContentView: View {
    private let baseURL = "http://127.0.0.1:8080/cmd"
    private let amgBundleID = "com.superdev.AMG"

    @State private var recordName = ""
    @State private var oldName = ""
    @State private var newName = ""
    @State private var log = "就绪。请先确认 AMG 已打开，且其本地服务在 8080 端口运行。\n"
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    statusCard
                    launchCard
                    quickCommands
                    namedCommands
                    renameCard
                    resultCard
                    logCard
                }
                .padding()
            }
            .navigationTitle("AMG Remote")
        }
    }

    // MARK: - 状态

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("目标服务").font(.headline)
            Text(baseURL).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            Text("HTTP 200 仅代表请求送达；真正的执行结果在 /var/mobile/amgResult.txt（0 失败 / 1 成功 / 2 执行中）。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 启动 AMG

    private var launchCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("启动").font(.headline)
            Button {
                openAMG()
                appendLog("已尝试启动 AMG（\(amgBundleID)）")
            } label: {
                Label("打开 AMG App", systemImage: "app.badge")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 常用指令

    private var quickCommands: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常用指令").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                commandButton("原始机器", "originRecord")
                commandButton("一键新机", "newRecord")
                commandButton("下一条记录", "nextRecord")
                commandButton("还原第一条", "firstRecord")
                commandButton("获取当前记录名", "getCurrentRecordName")
                commandButton("导入记录", "importData", note: "从 /var/mobile/Media/AMG/import 导入")
                commandButton("导出记录", "exportData", note: "导出到 /var/mobile/Media/AMG/export")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 需要记录名的指令

    private var namedCommands: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("按记录名操作").font(.headline)
            TextField("记录名称，例如 A0001", text: $recordName)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            HStack(spacing: 10) {
                Button("还原指定记录") {
                    guard !recordName.isEmpty else { return appendLog("请先填写记录名称") }
                    Task { await call(fun: "setRecord", params: ["recordName": recordName]) }
                }
                .buttonStyle(.bordered)
                Button("删除指定记录") {
                    guard !recordName.isEmpty else { return appendLog("请先填写记录名称") }
                    Task { await call(fun: "deleteRecord", params: ["recordName": recordName]) }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var renameCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("重命名记录").font(.headline)
            TextField("旧名称", text: $oldName).textFieldStyle(.roundedBorder).autocorrectionDisabled()
            TextField("新名称", text: $newName).textFieldStyle(.roundedBorder).autocorrectionDisabled()
            Button("执行重命名") {
                guard !oldName.isEmpty, !newName.isEmpty else { return appendLog("请填写旧名称和新名称") }
                Task {
                    await call(fun: "setRecordName", params: ["oldName": oldName, "newName": newName])
                }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 结果文件

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("执行结果").font(.headline)
            Button("读取 /var/mobile/amgResult.txt") {
                readResultFile()
            }
            .buttonStyle(.bordered)
            Text("侧载 App 通常受沙盒限制，读不到该文件时属正常现象；可改用 TouchIOS 脚本读取。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("调用日志").font(.headline)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("清空") { log = "" }.buttonStyle(.borderless).font(.caption)
            }
            Text(log)
                .font(.system(.caption, design: .monospaced))
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                .padding(10)
                .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 按钮工厂

    private func commandButton(_ title: String, _ fun: String, note: String? = nil) -> some View {
        Button {
            Task { await call(fun: fun) }
        } label: {
            VStack(spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                if let note { Text(note).font(.caption2).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.bordered)
    }

    // MARK: - 网络

    private func call(fun: String, params: [String: String] = [:]) async {
        var components = URLComponents(string: baseURL)
        components?.queryItems = [URLQueryItem(name: "fun", value: fun)]
            + params.map { URLQueryItem(name: $0.key, value: $0.value) }

        guard let url = components?.url else {
            appendLog("[\(fun)] URL 构造失败")
            return
        }

        await MainActor.run { busy = true }
        defer { Task { await MainActor.run { busy = false } } }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            let body = String(data: data, encoding: .utf8)
                ?? String(decoding: data, as: UTF8.self)
            let line = "[\(fun)] HTTP \(code) \(body.trimmingCharacters(in: .whitespacesAndNewlines))"
            await MainActor.run { appendLog(line) }
        } catch {
            await MainActor.run { appendLog("[\(fun)] 请求失败：\(error.localizedDescription)") }
        }
    }

    // MARK: - 私有 API：按 Bundle ID 启动 AMG

    private func openAMG() {
        guard let cls = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let workspace = cls.perform(NSSelectorFromString("defaultWorkspace"))?
                  .takeUnretainedValue() as? NSObject else {
            appendLog("无法调用 LSApplicationWorkspace，请手动打开 AMG")
            return
        }
        _ = workspace.perform(NSSelectorFromString("openApplicationWithBundleID:"), with: amgBundleID)
    }

    // MARK: - 结果文件

    private func readResultFile() {
        let path = "/var/mobile/amgResult.txt"
        if let text = try? String(contentsOfFile: path, encoding: .utf8) {
            appendLog("结果文件：\(text.trimmingCharacters(in: .whitespacesAndNewlines))")
        } else {
            appendLog("读取失败：沙盒限制或文件不存在。0=失败，1=成功，2=执行中。")
        }
    }

    // MARK: - 日志

    private func appendLog(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        log += "\(formatter.string(from: Date())) \(line)\n"
    }
}

#Preview {
    ContentView()
}
