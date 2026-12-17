// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Checks GitHub for a newer release. It only reads the public "latest release"
/// endpoint: no account, no tracking, and nothing is downloaded or installed
/// automatically. The user is pointed to the release page instead.
final class UpdateChecker {
    struct Release {
        let version: String
        let page: URL
    }

    enum Result {
        case available(Release)
        case upToDate
        case failed(String)
    }

    static let repository = "heyjones/scarlett-volume"
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases/latest")!
    private static let autoCheckKey = "checkForUpdatesAutomatically"
    private static let interval: TimeInterval = 24 * 60 * 60

    /// The running app's version, from Info.plist.
    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    /// Called on the main thread after automatic checks that find an update.
    var onUpdateFound: ((Release) -> Void)?
    private(set) var available: Release?
    private var timer: Timer?

    var checksAutomatically: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey)
            newValue ? startAutomaticChecks() : stopAutomaticChecks()
        }
    }

    /// Checks shortly after launch, then once a day, while automatic checks are on.
    func startAutomaticChecks() {
        guard checksAutomatically, timer == nil else { return }
        let check: () -> Void = { [weak self] in
            self?.check { result in
                if case .available(let release) = result { self?.onUpdateFound?(release) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { check() }
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in check() }
    }

    private func stopAutomaticChecks() {
        timer?.invalidate()
        timer = nil
    }

    /// Asks GitHub for the latest release. Calls back on the main thread.
    func check(completion: @escaping (Result) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ScarlettVolume/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let result: Result
            if let error {
                result = .failed(error.localizedDescription)
            } else if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                result = .upToDate  // no published release yet
            } else if let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String,
                      let page = (json["html_url"] as? String).flatMap(URL.init(string:)) {
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                result = Self.isNewer(version, than: Self.currentVersion)
                    ? .available(Release(version: version, page: page)) : .upToDate
            } else {
                result = .failed("GitHub sent an unexpected response.")
            }
            DispatchQueue.main.async {
                switch result {
                case .available(let r): self?.available = r
                case .upToDate: self?.available = nil
                case .failed: break
                }
                completion(result)
            }
        }.resume()
    }

    /// Compares dotted version numbers ("1.10.0" > "1.9.2"). Any suffix such as
    /// "-beta" is ignored.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.split(separator: "-").first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
