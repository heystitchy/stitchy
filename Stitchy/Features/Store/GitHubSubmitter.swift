// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Security

/// GitHub sign-in and pull requests for Store submissions.
///
/// Sign-in uses GitHub's OAuth device flow: Stitchy shows a short code, the user
/// approves it on github.com in their browser, and GitHub hands Stitchy a token.
/// The app only carries the OAuth App's public client ID (`StitchyGitHubClientID`
/// in Info.plist, stamped by `Scripts/build-app.sh`); there is no client secret and
/// no token in the app. The token is kept in the Keychain.
///
/// A submission forks heystitchy/stitchy-store into the user's account, commits the
/// files to a new branch of the fork and opens a pull request. Nothing is ever
/// written to the official repository.
enum GitHub {
    static let scope = "public_repo"

    static var clientID: String? {
        let id = (Bundle.main.object(forInfoDictionaryKey: "StitchyGitHubClientID") as? String)?.trimmingCharacters(in: .whitespaces)
        return id?.isEmpty == false ? id : nil
    }

    struct User: Decodable, Equatable, Sendable {
        var login: String
        var name: String?
        var avatar_url: String
    }

    struct DeviceCode: Decodable, Equatable, Sendable {
        var device_code: String
        var user_code: String
        var verification_uri: String
        var expires_in: Int
        var interval: Int
    }

    struct PullRequest: Equatable, Sendable {
        var url: URL
        var number: Int
    }

    enum Failure: Error, Equatable {
        case notConfigured, denied, expired, unauthorized, http(Int, String), network(String), unexpected(String)

        var message: String {
            switch self {
            case .notConfigured: "GitHub sign-in isn't set up in this build of Stitchy."
            case .denied: "GitHub sign-in was cancelled."
            case .expired: "The sign-in code expired. Try again."
            case .unauthorized: "GitHub no longer accepts the saved sign-in. Sign in again."
            case .http(let code, let m): m.isEmpty ? "GitHub answered \(code)." : "GitHub answered \(code): \(m)"
            case .network(let m): m
            case .unexpected(let m): m
            }
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    // MARK: Device flow

    static func requestDeviceCode(clientID: String) async throws -> DeviceCode {
        let (status, data) = try await send("POST", URL(string: "https://github.com/login/device/code")!,
                                            form: ["client_id": clientID, "scope": scope])
        guard status == 200, let code = try? JSONDecoder().decode(DeviceCode.self, from: data) else {
            throw Failure.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return code
    }

    /// Polls until the user approves (or denies) the code in the browser. Returns the access token.
    static func pollForToken(clientID: String, code: DeviceCode) async throws -> String {
        var interval = max(code.interval, 5)
        let deadline = Date().addingTimeInterval(TimeInterval(code.expires_in))
        while Date() < deadline {
            try await Task.sleep(for: .seconds(interval))
            let (_, data) = try await send("POST", URL(string: "https://github.com/login/oauth/access_token")!, form: [
                "client_id": clientID, "device_code": code.device_code, "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if let token = obj["access_token"] as? String, !token.isEmpty { return token }
            switch obj["error"] as? String {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            case "expired_token": throw Failure.expired
            case "access_denied": throw Failure.denied
            default: throw Failure.unexpected((obj["error_description"] as? String) ?? "GitHub sign-in failed.")
            }
        }
        throw Failure.expired
    }

    static func user(token: String) async throws -> User {
        let data = try await api("GET", "/user", token: token)
        guard let u = try? JSONDecoder().decode(User.self, from: data) else { throw Failure.unexpected("GitHub sent an unexpected answer.") }
        return u
    }

    /// The public avatar, re-encoded so only pixels are kept.
    static func avatar(_ user: User) async -> Data? {
        guard var c = URLComponents(string: user.avatar_url), c.scheme == "https" else { return nil }
        c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: "s", value: "256")]
        guard let url = c.url, let (data, _) = try? await session.data(from: url), data.count < 5_000_000 else { return nil }
        return ExtIconImage.normalized(data)
    }

    // MARK: Pull request

    /// Forks the Store, commits `files` to a new branch of the fork and opens a pull request.
    /// Returns only after GitHub confirms the pull request.
    static func openPullRequest(token: String, files: [StoreSubmission.File], branch: String, title: String, body: String,
                                progress: @escaping @Sendable (String) async -> Void) async throws -> PullRequest {
        let upstream = StoreSubmission.upstream
        await progress("Forking \(upstream)…")
        let fork = try json(try await api("POST", "/repos/\(upstream)/forks", token: token, body: ["default_branch_only": true]))
        guard let forkName = fork["full_name"] as? String, let owner = (fork["owner"] as? [String: Any])?["login"] as? String,
              forkName.lowercased() != upstream.lowercased() else {
            throw Failure.unexpected("GitHub didn't create a fork to submit from.")
        }
        // Forks are created in the background; wait until it answers.
        for attempt in 0..<20 {
            if (try? await api("GET", "/repos/\(forkName)", token: token)) != nil { break }
            if attempt == 19 { throw Failure.unexpected("Your fork isn't ready yet. Try again in a minute.") }
            try await Task.sleep(for: .seconds(2))
        }

        await progress("Preparing a branch…")
        let ref = try json(try await api("GET", "/repos/\(upstream)/git/ref/heads/main", token: token))
        guard let base = (ref["object"] as? [String: Any])?["sha"] as? String else { throw Failure.unexpected("Couldn't read the Store's main branch.") }
        _ = try? await api("POST", "/repos/\(forkName)/merge-upstream", token: token, body: ["branch": fork["default_branch"] as? String ?? "main"])
        var baseTree: String?
        for _ in 0..<10 {
            if let c = try? json(try await api("GET", "/repos/\(forkName)/git/commits/\(base)", token: token)),
               let t = (c["tree"] as? [String: Any])?["sha"] as? String { baseTree = t; break }
            try await Task.sleep(for: .seconds(2))
        }
        guard let baseTree else { throw Failure.unexpected("Your fork doesn't have the Store's latest commit yet. Try again in a minute.") }

        await progress("Uploading \(files.count) files…")
        var tree: [[String: Any]] = []
        for f in files {
            let blob = try json(try await api("POST", "/repos/\(forkName)/git/blobs", token: token,
                                              body: ["content": f.data.base64EncodedString(), "encoding": "base64"]))
            guard let sha = blob["sha"] as? String else { throw Failure.unexpected("Uploading \(f.path) failed.") }
            tree.append(["path": f.path, "mode": "100644", "type": "blob", "sha": sha])
        }
        let newTree = try json(try await api("POST", "/repos/\(forkName)/git/trees", token: token, body: ["base_tree": baseTree, "tree": tree]))
        guard let treeSHA = newTree["sha"] as? String else { throw Failure.unexpected("Creating the commit failed.") }
        let commit = try json(try await api("POST", "/repos/\(forkName)/git/commits", token: token,
                                            body: ["message": title, "tree": treeSHA, "parents": [base]]))
        guard let commitSHA = commit["sha"] as? String else { throw Failure.unexpected("Creating the commit failed.") }

        // A new branch on the fork; add a suffix if the name is taken.
        var branchName = branch
        do {
            _ = try await api("POST", "/repos/\(forkName)/git/refs", token: token, body: ["ref": "refs/heads/\(branchName)", "sha": commitSHA])
        } catch Failure.http(422, _) {
            branchName += "-\(Int(Date().timeIntervalSince1970))"
            _ = try await api("POST", "/repos/\(forkName)/git/refs", token: token, body: ["ref": "refs/heads/\(branchName)", "sha": commitSHA])
        }

        await progress("Opening the pull request…")
        let pr = try json(try await api("POST", "/repos/\(upstream)/pulls", token: token, body: [
            "title": title, "head": "\(owner):\(branchName)", "base": "main", "body": body, "maintainer_can_modify": true,
        ]))
        guard let html = pr["html_url"] as? String, let url = URL(string: html), let number = pr["number"] as? Int else {
            throw Failure.unexpected("GitHub didn't confirm the pull request.")
        }
        return PullRequest(url: url, number: number)
    }

    // MARK: HTTP

    private static func json(_ data: Data) throws -> [String: Any] {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure.unexpected("GitHub sent an unexpected answer.")
        }
        return obj
    }

    @discardableResult
    static func api(_ method: String, _ path: String, token: String, body: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: URL(string: "https://api.github.com" + path)!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("Stitchy", forHTTPHeaderField: "User-Agent")
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch { throw Failure.network((error as NSError).localizedDescription) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw Failure.unauthorized }
        guard (200..<300).contains(status) else {
            let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"] as? String ?? ""
            throw Failure.http(status, message)
        }
        return data
    }

    private static func send(_ method: String, _ url: URL, form: [String: String]) async throws -> (Int, Data) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Stitchy", forHTTPHeaderField: "User-Agent")
        var c = URLComponents()
        c.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = Data((c.percentEncodedQuery ?? "").utf8)
        do {
            let (data, response) = try await session.data(for: req)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch { throw Failure.network((error as NSError).localizedDescription) }
    }
}

/// The GitHub token, in the login Keychain (this device only; never in files, logs or packages).
enum GitHubKeychain {
    private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "app.stitchy.github", kSecAttrAccount as String: "store"] }

    static var token: String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ token: String?) {
        SecItemDelete(query as CFDictionary)
        guard let token, !token.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrLabel as String] = "Stitchy Store GitHub sign-in"
        SecItemAdd(item as CFDictionary, nil)
    }
}
