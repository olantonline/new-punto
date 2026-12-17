import CryptoKit
import Foundation

public enum UpdateCheckError: LocalizedError, Sendable {
    case invalidURL
    case httpError(Int)
    case invalidManifest
    case checksumMismatch

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Некорректный URL манифеста обновлений."
        case let .httpError(code):
            return "Сервер вернул код HTTP \(code)."
        case .invalidManifest:
            return "Не удалось прочитать файл версии (latest.json)."
        case .checksumMismatch:
            return "Контрольная сумма SHA-256 скачанного файла не совпала."
        }
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(localVersion: String, localBuild: Int)
    case updateAvailable(manifest: ReleaseManifest, downloadedFileURL: URL?)
}

/// Checks repository `releases/latest.json` for newer versions and downloads updates.
public final class UpdateChecker: Sendable {
    public static let weeklyIntervalSeconds: TimeInterval = 7 * 24 * 60 * 60

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func shouldRunWeeklyCheck(lastCheckedAt: Date?, now: Date = Date()) -> Bool {
        guard let lastCheckedAt else { return true }
        return now.timeIntervalSince(lastCheckedAt) >= weeklyIntervalSeconds
    }

    /// Compares semantic version strings (e.g. "1.0.2" > "1.0.10"? No: 1.0.10 > 1.0.2) and build numbers.
    public static func isRemoteNewer(
        remoteVersion: String,
        remoteBuild: Int,
        localVersion: String,
        localBuild: Int
    ) -> Bool {
        let rParts = parseVersionParts(remoteVersion)
        let lParts = parseVersionParts(localVersion)
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let rv = i < rParts.count ? rParts[i] : 0
            let lv = i < lParts.count ? lParts[i] : 0
            if rv != lv {
                return rv > lv
            }
        }
        return remoteBuild > localBuild
    }

    private static func parseVersionParts(_ version: String) -> [Int] {
        version
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            .split(separator: ".")
            .map { Int($0.filter(\.isNumber)) ?? 0 }
    }

    public static func formatReleaseDate(_ raw: String) -> String {
        let iso1 = ISO8601DateFormatter()
        iso1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        iso2.formatOptions = [.withInternetDateTime]

        let date = iso1.date(from: raw) ?? iso2.date(from: raw)
        guard let date else { return raw }

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "ru_RU")
        fmt.dateFormat = "dd.MM.yyyy, HH:mm"
        return fmt.string(from: date)
    }

    public func fetchManifest(from urlString: String) async throws -> ReleaseManifest {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme == "http" || url.scheme == "https" || url.scheme == "file" else {
            throw UpdateCheckError.invalidURL
        }

        let data: Data
        if url.isFileURL {
            data = try Data(contentsOf: url)
        } else {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            let (downloaded, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw UpdateCheckError.httpError(http.statusCode)
            }
            data = downloaded
        }

        guard let manifest = try? JSONDecoder().decode(ReleaseManifest.self, from: data) else {
            throw UpdateCheckError.invalidManifest
        }
        return manifest
    }

    public func checkAndDownloadIfNeeded(
        manifestURL: String,
        localVersion: String,
        localBuild: Int,
        autoDownload: Bool,
        destinationDir: URL
    ) async throws -> UpdateCheckResult {
        let manifest = try await fetchManifest(from: manifestURL)
        guard Self.isRemoteNewer(
            remoteVersion: manifest.version,
            remoteBuild: manifest.build,
            localVersion: localVersion,
            localBuild: localBuild
        ) else {
            return .upToDate(localVersion: localVersion, localBuild: localBuild)
        }

        var localFile: URL?
        if autoDownload {
            let usePkg = (manifest.pkgURL?.isEmpty == false)
            let chosenURLString = usePkg ? manifest.pkgURL! : manifest.dmgURL
            let expectedHash = usePkg ? (manifest.pkgSHA256 ?? manifest.sha256) : (manifest.dmgSHA256 ?? manifest.sha256)
            localFile = try await downloadInstaller(
                from: chosenURLString,
                expectedSHA256: expectedHash,
                destinationDir: destinationDir
            )
        }
        return .updateAvailable(manifest: manifest, downloadedFileURL: localFile)
    }

    public func downloadInstaller(
        from urlString: String,
        expectedSHA256: String?,
        destinationDir: URL
    ) async throws -> URL {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "http" || url.scheme == "https" || url.scheme == "file" else {
            throw UpdateCheckError.invalidURL
        }

        let data: Data
        if url.isFileURL {
            data = try Data(contentsOf: url)
        } else {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
            let (downloaded, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw UpdateCheckError.httpError(http.statusCode)
            }
            data = downloaded
        }

        if let expected = expectedSHA256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !expected.isEmpty {
            let actual = Self.sha256Hex(of: data)
            if actual != expected {
                throw UpdateCheckError.checksumMismatch
            }
        }

        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let filename = url.lastPathComponent.isEmpty ? "NewPunto-update.pkg" : url.lastPathComponent
        let dest = destinationDir.appendingPathComponent(filename)
        try data.write(to: dest, options: .atomic)
        return dest
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
