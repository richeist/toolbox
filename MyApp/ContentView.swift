import SwiftUI
import UIKit
import CryptoKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - 首页

struct ContentView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("常用") {
                    NavigationLink {
                        TOTPView()
                    } label: {
                        Label("2FA 验证码", systemImage: "key.fill")
                    }
                    NavigationLink {
                        PasswordView()
                    } label: {
                        Label("密码生成", systemImage: "lock.shield")
                    }
                    NavigationLink {
                        QRCodeView()
                    } label: {
                        Label("二维码生成", systemImage: "qrcode")
                    }
                }

                Section("开发") {
                    NavigationLink {
                        TimestampView()
                    } label: {
                        Label("时间戳转换", systemImage: "clock")
                    }
                    NavigationLink {
                        JSONView()
                    } label: {
                        Label("JSON 格式化", systemImage: "curlybraces")
                    }
                    NavigationLink {
                        EncodeView()
                    } label: {
                        Label("Base64 / URL 编解码", systemImage: "arrow.left.arrow.right")
                    }
                    NavigationLink {
                        HashView()
                    } label: {
                        Label("哈希计算", systemImage: "number.square")
                    }
                    NavigationLink {
                        UUIDView()
                    } label: {
                        Label("UUID 生成", systemImage: "barcode")
                    }
                }

                Section("文字") {
                    NavigationLink {
                        TextToolView()
                    } label: {
                        Label("文字统计与转换", systemImage: "textformat")
                    }
                }

                Section {
                    Text("所有工具都在本地运行，不联网、不保存输入内容。2FA 密钥离开页面即清除。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("个人工具箱")
        }
    }
}

// MARK: - 通用复制按钮

struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "已复制" : "复制") {
            UIPasteboard.general.string = text
            copied = true
        }
        .disabled(text.isEmpty)
    }
}

// MARK: - 2FA 验证码（即用即弃，不保存）

struct TOTPView: View {
    @State private var input = ""
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private struct Parsed {
        var secret: Data
        var digits: Int
        var period: Int
        var algorithm: String
        var label: String
    }

    private var parsed: Parsed? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        if raw.lowercased().hasPrefix("otpauth://") {
            guard let comps = URLComponents(string: raw),
                  let secretString = comps.queryItems?.first(where: { $0.name == "secret" })?.value,
                  let secret = base32Decode(secretString) else { return nil }
            let digits = Int(comps.queryItems?.first(where: { $0.name == "digits" })?.value ?? "") ?? 6
            let period = Int(comps.queryItems?.first(where: { $0.name == "period" })?.value ?? "") ?? 30
            let algorithm = (comps.queryItems?.first(where: { $0.name == "algorithm" })?.value ?? "SHA1").uppercased()
            let issuer = comps.queryItems?.first(where: { $0.name == "issuer" })?.value ?? ""
            let account = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .removingPercentEncoding ?? ""
            let label = [issuer, account].filter { !$0.isEmpty }.joined(separator: " · ")
            return Parsed(secret: secret, digits: digits, period: max(period, 1),
                          algorithm: algorithm, label: label)
        }

        guard let secret = base32Decode(raw) else { return nil }
        return Parsed(secret: secret, digits: 6, period: 30, algorithm: "SHA1", label: "")
    }

    private func code(for parsed: Parsed, counterOffset: UInt64 = 0) -> String {
        let counter = UInt64(now.timeIntervalSince1970) / UInt64(parsed.period) + counterOffset
        var counterBytes = [UInt8](repeating: 0, count: 8)
        var value = counter
        for i in stride(from: 7, through: 0, by: -1) {
            counterBytes[i] = UInt8(value & 0xff)
            value >>= 8
        }
        let key = SymmetricKey(data: parsed.secret)
        let mac: [UInt8]
        switch parsed.algorithm {
        case "SHA256":
            mac = Array(HMAC<SHA256>.authenticationCode(for: Data(counterBytes), using: key))
        case "SHA512":
            mac = Array(HMAC<SHA512>.authenticationCode(for: Data(counterBytes), using: key))
        default:
            mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: Data(counterBytes), using: key))
        }
        let offset = Int(mac[mac.count - 1] & 0x0f)
        let binary = (UInt32(mac[offset] & 0x7f) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
        let modulus = UInt32(pow(10.0, Double(parsed.digits)))
        return String(format: "%0\(parsed.digits)d", binary % modulus)
    }

    var body: some View {
        Form {
            Section("粘贴密钥或 otpauth:// 链接") {
                TextField("Base32 密钥 / otpauth://...", text: $input, axis: .vertical)
                    .lineLimit(2...4)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(.system(.body, design: .monospaced))

                if !input.isEmpty {
                    Button("清除", role: .destructive) { input = "" }
                }
            }

            if let parsed {
                let remaining = parsed.period - Int(now.timeIntervalSince1970) % parsed.period
                Section(parsed.label.isEmpty ? "验证码" : parsed.label) {
                    HStack {
                        Text(code(for: parsed))
                            .font(.system(size: 40, weight: .bold, design: .monospaced))
                        Spacer()
                        CopyButton(text: code(for: parsed))
                    }
                    ProgressView(value: Double(remaining), total: Double(parsed.period))
                    Text("\(remaining) 秒后刷新 · 下一个：\(code(for: parsed, counterOffset: 1))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if !input.isEmpty {
                Section {
                    Text("无法识别：请粘贴 Base32 密钥（字母 A-Z 和数字 2-7）或完整的 otpauth:// 链接。")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section("说明") {
                Text("密钥只在当前页面内存里使用，不保存、不联网。离开页面自动清除。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("2FA 验证码")
        .onReceive(timer) { now = $0 }
        .onDisappear { input = "" }
    }
}

func base32Decode(_ string: String) -> Data? {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    let cleaned = string.uppercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "=" }
    guard !cleaned.isEmpty else { return nil }

    var bits = 0
    var value = 0
    var output = Data()
    for char in cleaned {
        guard let index = alphabet.firstIndex(of: char) else { return nil }
        value = (value << 5) | index
        bits += 5
        if bits >= 8 {
            output.append(UInt8((value >> (bits - 8)) & 0xff))
            bits -= 8
        }
    }
    return output.isEmpty ? nil : output
}

// MARK: - 密码生成

struct PasswordView: View {
    @State private var length: Double = 16
    @State private var useLetters = true
    @State private var useDigits = true
    @State private var useSymbols = true
    @State private var password = ""

    private func generate() {
        var pools: [String] = []
        if useLetters { pools.append("abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ") }
        if useDigits { pools.append("23456789") }
        if useSymbols { pools.append("!@#$%^&*()-_=+") }
        guard !pools.isEmpty else { password = ""; return }

        let all = pools.joined()
        var chars: [Character] = pools.compactMap { $0.randomElement() }
        while chars.count < Int(length) {
            if let c = all.randomElement() { chars.append(c) }
        }
        password = String(chars.shuffled())
    }

    var body: some View {
        Form {
            Section("密码") {
                Text(password.isEmpty ? "点下面生成" : password)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                HStack {
                    Button("生成新密码") { generate() }
                    Spacer()
                    CopyButton(text: password)
                }
            }

            Section("选项") {
                HStack {
                    Text("长度 \(Int(length))")
                    Slider(value: $length, in: 8...40, step: 1)
                }
                Toggle("字母", isOn: $useLetters)
                Toggle("数字", isOn: $useDigits)
                Toggle("符号", isOn: $useSymbols)
            }
        }
        .navigationTitle("密码生成")
        .onAppear { if password.isEmpty { generate() } }
    }
}

// MARK: - 二维码生成

struct QRCodeView: View {
    @State private var text = ""

    private var qrImage: UIImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    var body: some View {
        Form {
            Section("内容（网址、文字都可以）") {
                TextField("输入内容", text: $text, axis: .vertical)
                    .lineLimit(2...5)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            if let qrImage {
                Section {
                    HStack {
                        Spacer()
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 220, height: 220)
                        Spacer()
                    }
                    Button("保存到相册") {
                        UIImageWriteToSavedPhotosAlbum(qrImage, nil, nil, nil)
                    }
                }
            }
        }
        .navigationTitle("二维码生成")
    }
}

// MARK: - 时间戳转换

struct TimestampView: View {
    @State private var now = Date()
    @State private var input = ""
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var formatter: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }

    private var converted: String? {
        guard let value = Double(input.trimmingCharacters(in: .whitespaces)) else { return nil }
        let seconds = value > 10_000_000_000 ? value / 1000 : value
        return formatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    var body: some View {
        Form {
            Section("当前时间") {
                LabeledContent("时间", value: formatter.string(from: now))
                HStack {
                    Text("秒：\(Int(now.timeIntervalSince1970))")
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    CopyButton(text: "\(Int(now.timeIntervalSince1970))")
                }
                HStack {
                    Text("毫秒：\(Int(now.timeIntervalSince1970 * 1000))")
                        .font(.system(.body, design: .monospaced))
                    Spacer()
                    CopyButton(text: "\(Int(now.timeIntervalSince1970 * 1000))")
                }
            }

            Section("时间戳转日期") {
                TextField("输入秒或毫秒时间戳", text: $input)
                    .keyboardType(.numberPad)
                if let converted {
                    Text(converted)
                } else if !input.isEmpty {
                    Text("请输入数字").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("时间戳转换")
        .onReceive(timer) { now = $0 }
    }
}

// MARK: - JSON 格式化

struct JSONView: View {
    @State private var input = ""
    @State private var output = ""
    @State private var error = ""

    private func format(minify: Bool) {
        error = ""
        guard let data = input.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            error = "JSON 格式不正确"
            output = ""
            return
        }
        let options: JSONSerialization.WritingOptions = minify
            ? [.withoutEscapingSlashes]
            : [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let outData = try? JSONSerialization.data(withJSONObject: object, options: options),
           let text = String(data: outData, encoding: .utf8) {
            output = text
        } else {
            error = "格式化失败"
        }
    }

    var body: some View {
        Form {
            Section("输入 JSON") {
                TextField("粘贴 JSON", text: $input, axis: .vertical)
                    .lineLimit(4...10)
                    .font(.system(.footnote, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                HStack {
                    Button("格式化") { format(minify: false) }
                    Spacer()
                    Button("压缩") { format(minify: true) }
                }
            }

            if !error.isEmpty {
                Section { Text(error).foregroundStyle(.red) }
            }

            if !output.isEmpty {
                Section("结果") {
                    Text(output)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                    CopyButton(text: output)
                }
            }
        }
        .navigationTitle("JSON 格式化")
    }
}

// MARK: - Base64 / URL 编解码

struct EncodeView: View {
    @State private var input = ""
    @State private var output = ""

    var body: some View {
        Form {
            Section("输入") {
                TextField("输入文字", text: $input, axis: .vertical)
                    .lineLimit(3...8)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            Section("操作") {
                Button("Base64 编码") {
                    output = Data(input.utf8).base64EncodedString()
                }
                Button("Base64 解码") {
                    if let data = Data(base64Encoded: input.trimmingCharacters(in: .whitespacesAndNewlines)),
                       let text = String(data: data, encoding: .utf8) {
                        output = text
                    } else {
                        output = "解码失败：不是有效的 Base64"
                    }
                }
                Button("URL 编码") {
                    output = input.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                }
                Button("URL 解码") {
                    output = input.removingPercentEncoding ?? "解码失败"
                }
            }

            if !output.isEmpty {
                Section("结果") {
                    Text(output)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                    CopyButton(text: output)
                }
            }
        }
        .navigationTitle("编解码")
    }
}

// MARK: - 哈希计算

struct HashView: View {
    @State private var input = ""

    private func hex(_ digest: some Sequence<UInt8>) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    var body: some View {
        Form {
            Section("输入文字") {
                TextField("输入文字", text: $input, axis: .vertical)
                    .lineLimit(2...6)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            if !input.isEmpty {
                let data = Data(input.utf8)
                Section("结果") {
                    hashRow("SHA-256", hex(SHA256.hash(data: data)))
                    hashRow("SHA-1", hex(Insecure.SHA1.hash(data: data)))
                    hashRow("MD5", hex(Insecure.MD5.hash(data: data)))
                }
            }
        }
        .navigationTitle("哈希计算")
    }

    private func hashRow(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).font(.headline)
                Spacer()
                CopyButton(text: value)
            }
            Text(value)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}

// MARK: - UUID 生成

struct UUIDView: View {
    @State private var uuids: [String] = [UUID().uuidString]

    var body: some View {
        Form {
            Section {
                ForEach(uuids, id: \.self) { uuid in
                    HStack {
                        Text(uuid)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        CopyButton(text: uuid)
                    }
                }
            }

            Section {
                Button("再生成一个") { uuids.append(UUID().uuidString) }
                Button("重新生成") { uuids = [UUID().uuidString] }
            }
        }
        .navigationTitle("UUID 生成")
    }
}

// MARK: - 文字统计与转换

struct TextToolView: View {
    @State private var input = ""

    var body: some View {
        Form {
            Section("输入文字") {
                TextField("输入文字", text: $input, axis: .vertical)
                    .lineLimit(4...10)
            }

            Section("统计") {
                LabeledContent("字符数", value: "\(input.count)")
                LabeledContent("不含空格", value: "\(input.filter { !$0.isWhitespace }.count)")
                LabeledContent("行数", value: "\(input.isEmpty ? 0 : input.components(separatedBy: "\n").count)")
                LabeledContent("字节数 (UTF-8)", value: "\(input.utf8.count)")
            }

            if !input.isEmpty {
                Section("转换") {
                    Button("转大写") { input = input.uppercased() }
                    Button("转小写") { input = input.lowercased() }
                    Button("去除首尾空格") {
                        input = input.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    CopyButton(text: input)
                }
            }
        }
        .navigationTitle("文字工具")
    }
}

#Preview {
    ContentView()
}
