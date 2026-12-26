// New site and Follow: the two small forms that come up as sheets.
import SwiftUI
import AppKit
import CryptoKit

struct NewSiteSheet: View {
    private enum Mode: String, CaseIterable {
        case fresh = "Start fresh"
        case curate = "Curate"
        case adopt = "Adopt an existing site"
    }

    @EnvironmentObject var model: AppModel
    @State private var mode: Mode = .fresh
    @State private var name = ""
    @State private var about = ""
    @State private var logo: URL?
    @State private var sources = ""
    @State private var busy = false
    @State private var error: String?
    @State private var testURL: URL?
    @State private var cancelled = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("New site").font(Theme.heading(28))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if mode != .adopt {
                    Labeled(title: "Name") {
                        TextField("Name", text: $name).field(compact: true).focused($nameFocused)
                    }
                    Labeled(title: "About") {
                        TextField("A line about it (optional)", text: $about).field(compact: true)
                    }
                    Labeled(title: "Logo") { SiteLogoPicker(selection: $logo) }
                    }
                    Picker("Site type", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.radioGroup).horizontalRadioGroupLayout()
                    .controlSize(.small).labelsHidden().font(Theme.formText)
                    .fixedSize(horizontal: true, vertical: true)
                    if mode == .adopt {
                        AdoptNativeView()
                    }
                    if mode == .curate {
                        Labeled(title: "Sites", help: "Combine posts from these sites, with credit to the original authors. Enter one ENS name or IPNS address per line.") {
                            TextEditor(text: $sources)
                                .font(Theme.formText)
                                .scrollContentBackground(.hidden)
                                .frame(height: 88)
                                .padding(6)
                                .fieldOutline()
                                .accessibilityLabel("Sites")
                        }
                    }
                }
                .padding(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: mode == .curate ? 500 : 320)
            if let error {
                Text(error).font(Theme.formHelp).foregroundColor(Theme.attention)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { cancelled = true; busy = false; model.sheet = nil }
                    .buttonStyle(BorderedButton(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                if mode != .adopt {
                    Button(busy ? "Creating…" : "Create", action: create)
                        .buttonStyle(BorderedButton(kind: .hot))
                        .disabled(!canCreate)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(Theme.content)
        .frame(width: 520)
        .background(Theme.paper)
        .interactiveDismissDisabled(busy)
        .defaultFocus($nameFocused, true)
        .task { nameFocused = true }
        .onChange(of: mode) { _ in error = nil }
    }

    private var canCreate: Bool {
        if mode == .adopt { return !busy }
        return !busy && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (mode == .fresh || !sources.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func create() {
        guard canCreate else { return }
        let submittedName = name
        let submittedAbout = about
        let submittedLogo = logo
        let submittedSources = mode == .curate ? sources : nil
        error = nil
        busy = true
        Task {
            do {
                if mode == .adopt {
                    let handoff = try await API.shared.startAdoptHandoff()
                    if let raw = handoff.testUrl { testURL = API.shared.url(raw) }
                    if let raw = handoff.hyperpassUrl, let url = URL(string: raw) { NSWorkspace.shared.open(url) }
                    while !cancelled {
                        try await Task.sleep(nanoseconds: 1_500_000_000)
                        let status = try await API.shared.adoptHandoff(handoff.id)
                        if status.status == "done", let siteID = status.siteId {
                            await model.load(); model.sheet = nil; model.screen = .site(siteID); break
                        }
                        if status.status == "error" || status.status == "expired" {
                            throw APIError(message: status.error ?? "Handoff expired")
                        }
                    }
                    busy = false
                    return
                }
                let site = try await API.shared.createSite(name: submittedName, about: submittedAbout, avatar: submittedLogo, sources: submittedSources)
                var gatewayError: Error?
                do { try await API.shared.saveSite(site.id, values: ["gateway": "crop.top"]) }
                catch { gatewayError = error }
                await model.load()
                model.sheet = nil
                model.screen = .site(site.id)
                if let gatewayError { model.show(gatewayError) }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct FollowSheet: View {
    @EnvironmentObject var model: AppModel
    @State private var name = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Follow a site").font(Theme.heading(28))
            Labeled(title: "IPNS name or ENS domain") { TextField("k51… or theirsite.eth", text: $name).field() }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { busy = false; model.sheet = nil }.buttonStyle(BorderedButton(kind: .quiet)).keyboardShortcut(.cancelAction)
                Button(busy ? "Following…" : "Follow") {
                    busy = true
                    Task {
                        do {
                            try await API.shared.follow(name.trimmingCharacters(in: .whitespaces))
                            await model.load()
                            model.sheet = nil
                            model.screen = .feed
                            await model.refreshFeed()
                        } catch { model.show(error) }
                        busy = false
                    }
                }.buttonStyle(BorderedButton(kind: .hot)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || busy).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.content)
        .frame(width: 520)
        .background(Theme.paper)
    }
}




struct AdoptNativeView: View {
    @EnvironmentObject var model: AppModel
    @State private var step = "start"
    @State private var error = ""
    @State private var code = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add your Hyperpass site").font(Theme.heading(24))
            if step == "start" {
                Text("Approve in Hyperpass. This copies your full site key into Croptop on this Mac permanently. Publishing then needs no Hyperpass approval. Scoped expiring publish signer is the safer path when available.")
                Button("Continue with Hyperpass") { step = "working"; Task { await approve() } }.buttonStyle(BorderedButton(kind: .hot))
            } else if step == "waiting" {
                Text("Check code").font(Theme.formHelp)
                Text(code).font(.system(size: 36, weight: .bold, design: .monospaced))
                Text("Approve in the browser window. Make sure the code matches.")
                ProgressView()
            } else if step == "working" {
                ProgressView(); Text("Adding your site…")
            } else if step == "done" {
                Text("Done. Your site is in Croptop.")
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(Theme.formHelp) }
        }
    }
    func b64url(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    func unb64url(_ s: String) -> Data? {
        var x = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while x.count % 4 != 0 { x += "=" }
        return Data(base64Encoded: x)
    }
    func post(_ url: URL, _ body: [String: Any]) async throws -> [String: Any] {
        var r = URLRequest(url: url); r.httpMethod = "POST"
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, resp) = try await URLSession.shared.data(for: r)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if (resp as? HTTPURLResponse)?.statusCode != 200 { throw APIError(message: obj["error"] as? String ?? "Request failed") }
        return obj
    }
    func approve() async {
        do {
            let priv = P256.KeyAgreement.PrivateKey()
            let pub = priv.publicKey.x963Representation
            let requestId = UUID().uuidString
            let expires = Int(Date().timeIntervalSince1970 * 1000) + 5 * 60 * 1000
            let digest = SHA256.hash(data: pub + Data(requestId.utf8))
            let n = digest.withUnsafeBytes { Int($0[0]) << 16 | Int($0[1]) << 8 | Int($0[2]) } % 1000000
            code = String(format: "%06d", n); step = "waiting"
            let req = try await post(URL(string: "https://hyperpass.castrater.xyz/api/app-key-handoff/request")!,
                ["kind": "release", "app": "croptop-desktop", "item": "site-key", "label": "Croptop site key",
                 "purpose": "Add your site to Croptop on this Mac", "requestId": requestId,
                 "publicKey": b64url(pub), "expires": expires])
            guard let id = req["id"] as? String, let receipt = req["receipt"] as? String,
                  let approve = req["approveUrl"] as? String, let url = URL(string: approve) else { throw APIError(message: "Bad handoff response") }
            NSWorkspace.shared.open(url)
            while Date().timeIntervalSince1970 * 1000 < Double(expires) {
                try await Task.sleep(nanoseconds: 2_000_000_000)
                let st = try await post(URL(string: "https://hyperpass.castrater.xyz/api/app-key-handoff/\(id)/status")!, ["receipt": receipt])
                if st["status"] as? String == "cancelled" { throw APIError(message: "Cancelled") }
                if st["status"] as? String == "expired" { throw APIError(message: "Expired. Try again.") }
                guard st["status"] as? String == "done", let result = st["result"] as? [String: Any],
                      let eph = unb64url(result["publicKey"] as? String ?? ""),
                      let ct = unb64url(result["ciphertext"] as? String ?? "") else { continue }
                step = "working"
                let ephPub = try P256.KeyAgreement.PublicKey(x963Representation: eph)
                let shared = try priv.sharedSecretFromKeyAgreement(with: ephPub)
                let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(requestId.utf8),
                    sharedInfo: Data("hyperpass-release-app-key-v1".utf8), outputByteCount: 32)
                let box = try AES.GCM.SealedBox(combined: ct)
                let plain = try AES.GCM.open(box, using: key, authenticating: Data(requestId.utf8))
                let name: String; let pem: String
                if plain.count == 32 {
                    let signing = try Curve25519.Signing.PrivateKey(rawRepresentation: plain)
                    let pub = signing.publicKey.rawRepresentation
                    var bytes: [UInt8] = [0x01, 0x72, 0x00, 0x24, 0x08, 0x01, 0x12, 0x20] + [UInt8](pub)
                    let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
                    var digits: [Int] = []
                    while !bytes.isEmpty {
                        var rem = 0; var next: [UInt8] = []
                        for b in bytes { let cur = rem * 256 + Int(b); let q = cur / 36; rem = cur % 36; if !next.isEmpty || q > 0 { next.append(UInt8(q)) } }
                        digits.append(rem); bytes = next
                    }
                    name = "k" + String(digits.reversed().map { alphabet[$0] })
                    let der = Data([0x30,0x2e,0x02,0x01,0x00,0x30,0x05,0x06,0x03,0x2b,0x65,0x70,0x04,0x22,0x04,0x20]) + plain
                    pem = "-----BEGIN PRIVATE KEY-----\n" + der.base64EncodedString() + "\n-----END PRIVATE KEY-----\n"
                } else {
                    let payload = try JSONSerialization.jsonObject(with: plain) as? [String: Any] ?? [:]
                    guard let n = payload["name"] as? String, let p = payload["pem"] as? String else { throw APIError(message: "Sealed item is not a Croptop site key") }
                    name = n; pem = p
                }
                let adopted = try await post(API.shared.url("/v0/croptop/adopt"), ["name": name, "pem": pem])
                await model.load(); step = "done"
                if let siteId = adopted["id"] as? String { model.sheet = nil; model.screen = .site(siteId) }
                return
            }
            throw APIError(message: "Expired. Try again.")
        } catch { self.error = error.localizedDescription; step = "start" }
    }
}
