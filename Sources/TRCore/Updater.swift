import CryptoKit
import Foundation

public struct Version: Comparable, CustomStringConvertible {
    public let parts: [Int]
    public init?(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = (t.hasPrefix("v") ? String(t.dropFirst()) : t).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !p.isEmpty, p.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        parts = p.map { $0! }
    }
    private func padded(_ n: Int) -> [Int] { parts + Array(repeating: 0, count: max(0, n - parts.count)) }
    public static func == (a: Self, b: Self) -> Bool {
        let n = max(a.parts.count, b.parts.count); return a.padded(n) == b.padded(n)
    }
    public static func < (a: Self, b: Self) -> Bool {
        let n = max(a.parts.count, b.parts.count); return a.padded(n).lexicographicallyPrecedes(b.padded(n))
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }
}

public struct UpdateError: LocalizedError {
    public let errorDescription: String?
    init(_ m: String) { errorDescription = m }
}

/// Mise à jour depuis la dernière release d'un repo GitHub public.
/// La release doit contenir un .zip avec l'app à l'intérieur.
public struct Updater {
    public struct Release {
        public let version: Version
        public let notes: String
        let asset: URL
        let sha256: String
    }

    let api: URL
    let repository: String
    let bundle: URL
    let bundleID: String
    let current: Version

    /// nil si l'app a été construite sans repo de mise à jour.
    public init?(bundle: Bundle = .main) {
        let info = bundle.infoDictionary ?? [:]
        guard let repo = info["TRUpdateRepository"] as? String, repo.split(separator: "/").count == 2,
              let id = bundle.bundleIdentifier,
              let version = Version(info["CFBundleShortVersionString"] as? String ?? "") else { return nil }
        api = URL(string: info["TRUpdateAPI"] as? String ?? "") ?? URL(string: "https://api.github.com")!
        repository = repo
        bundleID = id
        current = version
        self.bundle = bundle.bundleURL
    }

    /// Renvoie la release si elle est plus récente que la version installée.
    public func check() async throws -> Release? {
        struct Payload: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL; let digest: String? }
            let tag_name: String; let body: String?; let assets: [Asset]
        }
        var request = URLRequest(url: api.appending(path: "repos/\(repository)/releases/latest"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("T-ranslate", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw UpdateError("Aucune version publiée n'est accessible sur GitHub.") }
        guard status == 200 else { throw UpdateError("GitHub a répondu avec une erreur (\(status)).") }
        let p = try JSONDecoder().decode(Payload.self, from: data)
        guard let version = Version(p.tag_name) else { throw UpdateError("Numéro de version illisible : \(p.tag_name).") }
        guard version > current else { return nil }
        guard let asset = p.assets.first(where: { $0.name.hasSuffix(".zip") }) else {
            throw UpdateError("La version \(version) ne contient pas de fichier .zip.")
        }
        guard let digest = asset.digest, digest.hasPrefix("sha256:") else {
            throw UpdateError("GitHub ne fournit pas l'empreinte du fichier, mise à jour annulée.")
        }
        return Release(version: version, notes: p.body ?? "", asset: asset.browser_download_url,
                       sha256: String(digest.dropFirst(7)).lowercased())
    }

    /// Télécharge, vérifie puis remplace l'app. Elle doit ensuite être relancée.
    public func install(_ release: Release) async throws {
        let fm = FileManager.default
        if bundle.path.contains("/AppTranslocation/") {
            throw UpdateError("Déplacez d'abord T-ranslate dans le dossier Applications, puis relancez-la.")
        }
        guard bundle.pathExtension == "app", fm.isWritableFile(atPath: bundle.deletingLastPathComponent().path) else {
            throw UpdateError("Vous n'avez pas les droits pour modifier \(bundle.deletingLastPathComponent().path).")
        }
        // Dossier temporaire sur le même volume, pour que le remplacement soit un simple renommage.
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true)
        defer { try? fm.removeItem(at: work) }

        let (tmp, response) = try await URLSession.shared.download(from: release.asset)
        let zip = work.appending(path: "update.zip")
        try fm.moveItem(at: tmp, to: zip)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("Le téléchargement a échoué.") }
        let hash = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard hash == release.sha256 else { throw UpdateError("Le fichier téléchargé est corrompu (empreinte incorrecte).") }

        let out = work.appending(path: "out")
        try await run("/usr/bin/ditto", "-x", "-k", zip.path, out.path)
        guard let app = try fm.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }), let new = Bundle(url: app) else {
            throw UpdateError("L'archive ne contient pas d'application.")
        }
        guard new.bundleIdentifier == bundleID,
              Version(new.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") == release.version else {
            throw UpdateError("L'archive ne correspond pas à la version \(release.version) de T-ranslate.")
        }
        try await run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path)

        let old = work.appending(path: "old.app")
        try fm.moveItem(at: bundle, to: old)
        do { try fm.moveItem(at: app, to: bundle) } catch {
            try? fm.moveItem(at: old, to: bundle)
            throw error
        }
    }

    private func run(_ tool: String, _ args: String...) async throws {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                throw UpdateError("Échec de \((tool as NSString).lastPathComponent) (code \(p.terminationStatus)).")
            }
        }.value
    }
}
