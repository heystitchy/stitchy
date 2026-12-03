// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// State for Settings → Store → Submit an Extension.
@MainActor @Observable
final class SubmissionModel {
    enum Status: Equatable {
        case editing
        case preparing
        case invalid
        case ready
        case signingIn(GitHub.DeviceCode)
        case submitting(String)
        case opened(GitHub.PullRequest)
        case exported(URL)
        case failed(String)
    }

    enum Picture: Hashable { case none, github, custom }

    var extensionID: UUID?
    var draft = StoreSubmission.Draft()
    var tagsText = ""
    var manualGitHub = ""
    var picture: Picture = .none
    private(set) var customImage: Data?
    private(set) var user: GitHub.User?
    private(set) var avatar: Data?
    private(set) var prepared: StoreSubmission.Prepared?
    private(set) var status: Status = .editing

    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private var signInTask: Task<Void, Never>?

    init(services: AppServices) {
        self.services = services
        if let first = services.extensions.extensions.first { pick(first.id) }
    }

    var canSignIn: Bool { GitHub.clientID != nil }
    var selected: StitchyExtension? { extensionID.flatMap(services.extensions.extensionNamed) }
    var isBusy: Bool {
        switch status { case .preparing, .submitting, .signingIn: true; default: false }
    }

    /// Any edit invalidates the last check.
    func edited() {
        if case .signingIn = status { return }
        if case .submitting = status { return }
        prepared = nil
        status = .editing
    }

    func pick(_ id: UUID?) {
        extensionID = id
        guard let ext = selected else { return }
        let store = services.store
        // An extension installed from the Store keeps its Store id; otherwise suggest one from its name.
        let storeID = store.records.last { $0.extensionID == ext.id }?.storeID ?? StoreSubmission.slug(ext.name)
        draft.id = storeID
        if let v = store.listing(storeID)?.version.flatMap(SemVer.init) {
            draft.version = "\(v.parts[0]).\(v.parts[1]).\(v.parts[2] + 1)"
        } else {
            draft.version = "1.0.0"
        }
        draft.description = store.listing(storeID)?.description ?? ext.summary
        draft.categories = store.listing(storeID)?.categories ?? []
        tagsText = (store.listing(storeID)?.tags ?? []).joined(separator: ", ")
        edited()
    }

    func setCustomImage(_ url: URL) {
        guard let data = try? Data(contentsOf: url), let png = ExtIconImage.normalized(data) else {
            status = .failed("That image couldn't be used. Choose a PNG or JPEG.")
            return
        }
        customImage = png
        picture = .custom
        edited()
    }

    // MARK: Prepare

    func prepare() async {
        guard let ext = selected else { return }
        status = .preparing
        draft.tags = tagsText.split(whereSeparator: { $0 == "," || $0 == " " }).map { $0.lowercased() }.filter { !$0.isEmpty }
        draft.author.github = user?.login ?? manualGitHub.trimmingCharacters(in: .whitespaces)
        draft.author.verified = user != nil
        draft.author.image = switch picture {
        case .none: nil
        case .github: avatar
        case .custom: customImage
        }
        if services.store.catalog == nil { services.store.refresh() }
        let existing: [String: Any]?
        do { existing = try await Self.existingListing(draft.id) } catch {
            status = .failed("Couldn't reach the Store to check the id: \(error.localizedDescription)")
            return
        }
        let p = StoreSubmission.prepare(ext, draft: draft, catalog: services.store.catalog, existing: existing)
        prepared = p
        status = p.isValid ? .ready : .invalid
    }

    /// The listing already in the Store for `id`, or nil when the id is new.
    nonisolated private static func existingListing(_ id: String) async throws -> [String: Any]? {
        guard StoreCatalog.isValidID(id), let url = URL(string: StoreSubmission.rawBase + "extensions/\(id)/listing.json") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("Stitchy", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: req)
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_000_000,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        return obj
    }

    // MARK: GitHub

    func restoreSession() async {
        guard user == nil, let token = GitHubKeychain.token else { return }
        do {
            user = try await GitHub.user(token: token)
            if let user { avatar = await GitHub.avatar(user) }
        } catch GitHub.Failure.unauthorized {
            GitHubKeychain.set(nil)
        } catch {}
    }

    func signIn() {
        guard let clientID = GitHub.clientID else { status = .failed(GitHub.Failure.notConfigured.message); return }
        signInTask?.cancel()
        signInTask = Task {
            do {
                let code = try await GitHub.requestDeviceCode(clientID: clientID)
                status = .signingIn(code)
                copyCodeAndOpen(code)
                let token = try await GitHub.pollForToken(clientID: clientID, code: code)
                GitHubKeychain.set(token)
                let u = try await GitHub.user(token: token)
                user = u
                if draft.author.name.isEmpty { draft.author.name = u.name ?? u.login }
                avatar = await GitHub.avatar(u)
                if avatar != nil, picture == .none { picture = .github }
                status = .editing
                await prepare()
            } catch is CancellationError {
                status = .editing
            } catch let f as GitHub.Failure {
                status = .failed(f.message)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        status = .editing
    }

    func copyCodeAndOpen(_ code: GitHub.DeviceCode) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code.user_code, forType: .string)
        if let url = URL(string: code.verification_uri), url.scheme == "https", url.host == "github.com" { NSWorkspace.shared.open(url) }
    }

    func signOut() {
        GitHubKeychain.set(nil)
        user = nil
        avatar = nil
        if picture == .github { picture = .none }
        edited()
    }

    func submit() {
        guard case .ready = status, let p = prepared, let token = GitHubKeychain.token, let user,
              draft.author.github.lowercased() == user.login.lowercased() else { return }
        let title = p.isUpdate ? "Update \(p.extensionName) to \(draft.version)" : "Add \(p.extensionName) \(draft.version)"
        let body = """
        ## Extension

        - Id: `extensions/\(draft.id)`
        - \(p.isUpdate ? "Update to version \(draft.version)" : "New extension, version \(draft.version)")
        - Package SHA-256: `\(p.sha256)`

        ## Checklist

        - [x] The package is an unedited export from Stitchy (prepared by Stitchy's Submit an Extension).
        - [x] I made this extension, or have permission to share it.
        - [x] It uses only public HTTPS services: \(p.permissions.network.joined(separator: ", ")).
        - [x] I did not edit `catalog.json`.

        Submitted from Stitchy \(StoreCatalog.appVersion) by @\(user.login).
        """
        let files = p.files
        let branch = "submit/\(draft.id)-\(draft.version)"
        status = .submitting("Starting…")
        Task {
            do {
                let pr = try await GitHub.openPullRequest(token: token, files: files, branch: branch, title: title, body: body) { step in
                    await MainActor.run { self.status = .submitting(step) }
                }
                status = .opened(pr)
            } catch GitHub.Failure.unauthorized {
                signOut()
                status = .failed(GitHub.Failure.unauthorized.message)
            } catch let f as GitHub.Failure {
                status = .failed(f.message)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    /// Without GitHub sign-in: write the files to a folder the user picks and open the Store on github.com,
    /// where uploading them proposes the change as a pull request from the user's own fork.
    func exportFiles() {
        guard case .ready = status, let p = prepared else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Stitchy saves an extensions/\(draft.id) folder here."
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        do {
            for f in p.files {
                let url = dir.appendingPathComponent(f.path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try f.data.write(to: url, options: .atomic)
            }
            let folder = dir.appendingPathComponent("extensions/\(draft.id)")
            NSWorkspace.shared.activateFileViewerSelecting([folder])
            NSWorkspace.shared.open(URL(string: "https://github.com/\(StoreSubmission.upstream)/upload/main/extensions")!)
            status = .exported(folder)
        } catch {
            status = .failed("Couldn't save the files: \(error.localizedDescription)")
        }
    }
}

/// Settings → Store → Submit an Extension.
struct StoreSubmitView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model: SubmissionModel?
    @State private var showPackage = false

    var body: some View {
        Group {
            if let model { form(model) } else { ProgressView() }
        }
        .frame(minWidth: 520, idealWidth: 600, maxWidth: 720, minHeight: 380, idealHeight: 440, maxHeight: 1000)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            if let model { ToolbarItem(placement: .confirmationAction) { primary(model) } }
        }
        .task {
            if model == nil { model = SubmissionModel(services: services) }
            await model?.restoreSession()
        }
    }

    // MARK: Form

    private func form(_ m: SubmissionModel) -> some View {
        @Bindable var m = m
        let catalog = services.store.catalog
        return Form {
            Section {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Submit an Extension").font(.title2.weight(.semibold))
                    Text("Share one of your extensions in the Stitchy Store. Stitchy prepares the files and opens a pull request on GitHub; the Store's maintainers review it before it appears.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }

            Section("Extension") {
                if services.extensions.extensions.isEmpty {
                    Text("You don't have any extensions yet. Make one in Extensions first.").foregroundStyle(.secondary)
                } else {
                    Picker("Extension", selection: Binding(get: { m.extensionID }, set: { m.pick($0) })) {
                        ForEach(services.extensions.extensions) { e in
                            Text(e.enabled ? e.name : "\(e.name) (off)").tag(Optional(e.id))
                        }
                    }
                }
                if let ext = m.selected { manifest(ext) }
            }

            Section {
                TextField("Store id", text: $m.draft.id, prompt: Text("my-extension"))
                TextField("Version", text: $m.draft.version, prompt: Text("1.0.0"))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Description")
                    TextEditor(text: $m.draft.description)
                        .font(.body).frame(minHeight: 80, maxHeight: 160)
                        .scrollContentBackground(.hidden)
                        .accessibilityLabel("Description")
                }
                TextField("Release notes", text: $m.draft.notes, prompt: Text("First release."))
                TextField("Tags", text: $m.tagsText, prompt: Text("space, rockets"))
                if let cats = catalog?.categories, !cats.isEmpty {
                    LabeledContent("Categories") {
                        VStack(alignment: .trailing, spacing: 4) {
                            ForEach(cats) { c in
                                Toggle(c.name, isOn: Binding(
                                    get: { m.draft.categories.contains(c.id) },
                                    set: { on in
                                        if on { m.draft.categories.append(c.id) } else { m.draft.categories.removeAll { $0 == c.id } }
                                    }))
                                .toggleStyle(.checkbox)
                                .disabled(!m.draft.categories.contains(c.id) && m.draft.categories.count >= 3)
                            }
                        }
                    }
                } else {
                    Text("Categories appear once the Store catalog has loaded.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Store Listing")
            } footer: {
                Text("The id is permanent. Name, summary and icon come from the extension itself; change them in Extensions.")
            }

            authorSection(m)
            reviewSection(m)
            statusSection(m)
        }
        .formStyle(.grouped)
        .onChange(of: m.draft) { m.edited() }
        .onChange(of: m.tagsText) { m.edited() }
        .onChange(of: m.manualGitHub) { m.edited() }
        .onChange(of: m.picture) { m.edited() }
        .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: m.status)
    }

    private func manifest(_ ext: StitchyExtension) -> some View {
        let perms = StoreSubmission.permissions(of: ext)
        return Group {
            HStack(spacing: 10) {
                ExtIcon(ext: ext, size: 14).foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor.gradient))
                VStack(alignment: .leading, spacing: 1) {
                    Text(ext.name)
                    Text(ext.summary.isEmpty ? "No summary" : ext.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            LabeledContent("Components", value: "\(ext.root.count)")
            LabeledContent("APIs") {
                Text(perms.network.isEmpty ? "None" : perms.network.joined(separator: "\n")).multilineTextAlignment(.trailing)
            }
            LabeledContent("Automations", value: ext.automations.isEmpty ? "None" : "\(ext.automations.count)")
            LabeledContent("Token", value: perms.credentials == "none" ? "Not used" : "Used (stays in your Keychain)")
            LabeledContent("Format", value: "Version \(ext.formatVersion)")
        }
    }

    @ViewBuilder private func authorSection(_ m: SubmissionModel) -> some View {
        @Bindable var m = m
        Section {
            if let user = m.user {
                HStack(spacing: 10) {
                    avatarView(m.avatar, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text("@\(user.login)")
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.blue).font(.caption)
                        }
                        Text("Verified with GitHub").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Sign Out") { m.signOut() }
                }
            } else if m.canSignIn {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GitHub account")
                        Text("Sign in to open the pull request from your account. Stitchy never sees your password.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Sign in with GitHub…") { m.signIn() }.disabled(m.isBusy)
                }
            } else {
                TextField("GitHub user name", text: $m.manualGitHub, prompt: Text("your-github-name"))
                Text("Not verified. GitHub sign-in isn't set up in this build, so reviewers check this matches the pull request's author.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if case .signingIn(let code) = m.status {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Enter this code on GitHub:").font(.callout)
                    Text(code.user_code).font(.system(.title, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                    HStack {
                        Button("Copy Code & Open GitHub") { m.copyCodeAndOpen(code) }
                        Button("Cancel") { m.cancelSignIn() }
                        Spacer()
                        ProgressView().controlSize(.small)
                        Text("Waiting for approval…").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            TextField("Display name", text: $m.draft.author.name, prompt: Text("Your name"))
            HStack {
                Picker("Profile picture", selection: $m.picture) {
                    Text("None").tag(SubmissionModel.Picture.none)
                    if m.avatar != nil { Text("GitHub avatar").tag(SubmissionModel.Picture.github) }
                    if m.customImage != nil { Text("Custom image").tag(SubmissionModel.Picture.custom) }
                }
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.png, .jpeg]
                    if panel.runModal() == .OK, let url = panel.url { m.setCustomImage(url) }
                }
                switch m.picture {
                case .github: avatarView(m.avatar, size: 26)
                case .custom: avatarView(m.customImage, size: 26)
                case .none: EmptyView()
                }
            }
        } header: {
            Text("Author")
        } footer: {
            Text("Pictures are re-encoded to a 128 × 128 PNG, so no photo metadata is included.")
        }
    }

    @ViewBuilder private func reviewSection(_ m: SubmissionModel) -> some View {
        Section {
            if let p = m.prepared {
                ForEach(p.files) { f in
                    LabeledContent {
                        Text(f.data.count.formatted(.byteCount(style: .file)))
                    } label: {
                        Label(f.path, systemImage: f.path.hasSuffix(".png") ? "photo" : f.path.hasSuffix(".json") ? "doc.text" : "shippingbox")
                            .font(.system(.callout, design: .monospaced))
                    }
                }
                LabeledContent("SHA-256") {
                    Text(p.sha256).font(.system(.caption, design: .monospaced)).textSelection(.enabled).multilineTextAlignment(.trailing)
                }
                DisclosureGroup("Show listing.json and package", isExpanded: $showPackage) {
                    codeView(String(decoding: p.listing, as: UTF8.self))
                    codeView(String(decoding: p.package.prefix(40_000), as: UTF8.self)
                             + (p.package.count > 40_000 ? "\n… (\(p.package.count - 40_000) more bytes)" : ""))
                }
            } else {
                Text("Check the submission to see exactly what will be included.").foregroundStyle(.secondary)
            }
        } header: {
            Text("What Will Be Submitted")
        } footer: {
            Text("Only these files. Never included: tokens (they stay in your Keychain), secret header and query values, cached data, your other extensions and anything else on your Mac.")
        }
    }

    private func codeView(_ s: String) -> some View {
        ScrollView {
            Text(s).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }
        .frame(height: 180)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
    }

    @ViewBuilder private func statusSection(_ m: SubmissionModel) -> some View {
        Section("Status") {
            switch m.status {
            case .editing:
                Label("Check the submission when you're ready.", systemImage: "circle.dashed").foregroundStyle(.secondary)
            case .preparing:
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Preparing submission…") }
            case .invalid:
                Label("Fix these before submitting:", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                ForEach(m.prepared?.problems ?? [], id: \.self) { problem in
                    Text("• " + problem).fixedSize(horizontal: false, vertical: true)
                }
            case .ready:
                Label("Ready to submit. All checks passed.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                if m.user == nil, m.canSignIn {
                    Label("GitHub sign-in required to open the pull request.", systemImage: "person.badge.key.fill").foregroundStyle(.orange)
                }
            case .signingIn:
                Label("GitHub sign-in required. Approve the code in your browser.", systemImage: "person.badge.key.fill").foregroundStyle(.orange)
            case .submitting(let step):
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(step) }
            case .opened(let pr):
                Label("Pull request #\(pr.number) opened. CI validates it, then a maintainer reviews it.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Link(pr.url.absoluteString, destination: pr.url)
            case .exported(let folder):
                Label("Files saved to \(folder.lastPathComponent). Drag the folder onto the GitHub page that opened, then choose “Propose changes”.",
                      systemImage: "folder.fill")
            case .failed(let message):
                Label("Submission failed: \(message)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private func primary(_ m: SubmissionModel) -> some View {
        switch m.status {
        case .ready where m.user != nil:
            Button("Open Pull Request") { m.submit() }
        case .ready where m.canSignIn:
            Button("Sign in with GitHub…") { m.signIn() }
        case .ready:
            Button("Export Files…") { m.exportFiles() }
        case .opened(let pr):
            Button("View Pull Request") { NSWorkspace.shared.open(pr.url) }
        case .preparing, .submitting, .signingIn:
            Button("Check Submission") {}.disabled(true)
        default:
            Button("Check Submission") { Task { await m.prepare() } }.disabled(m.selected == nil)
        }
    }

    @ViewBuilder private func avatarView(_ data: Data?, size: CGFloat) -> some View {
        if let data, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                .accessibilityHidden(true)
        } else {
            Image(systemName: "person.crop.circle.fill").font(.system(size: size * 0.9)).foregroundStyle(.secondary)
        }
    }
}
