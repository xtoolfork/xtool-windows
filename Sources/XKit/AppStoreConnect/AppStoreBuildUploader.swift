import Foundation
import Crypto
import Dependencies
import HTTPTypes

/// Uploads an .ipa to App Store Connect (for TestFlight and App Review) through the App Store
/// Connect API's build uploads (`/v1/buildUploads`, `/v1/buildUploadFiles`), so neither Xcode,
/// Transporter nor altool is needed. Authenticates with an App Store Connect API key.
public struct AppStoreBuildUploader: Sendable {
    public struct Failure: Error, CustomStringConvertible {
        public var description: String
    }

    public enum State: String, Sendable {
        case awaitingUpload = "AWAITING_UPLOAD"
        case processing = "PROCESSING"
        case failed = "FAILED"
        case complete = "COMPLETE"
    }

    public struct Status: Sendable {
        public var state: State?
        public var errors: [String]
        public var warnings: [String]
    }

    @Dependency(\.httpClient) private var httpClient

    private let generator: ASCJWTGenerator
    private static let base = "https://api.appstoreconnect.apple.com"

    public init(key: ASCKey) {
        generator = ASCJWTGenerator(key: key)
    }

    /// The App Store Connect app ID of `bundleID`; the app must already exist there.
    public func appID(bundleID: String) async throws -> String {
        let query = "filter[bundleId]=\(bundleID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? bundleID)"
        let response: Collection<Resource<AppAttributes>> = try await call(.get, "/v1/apps?\(query)&fields[apps]=bundleId")
        guard let app = response.data.first(where: { $0.attributes?.bundleId == bundleID }) else {
            throw Failure(description: """
            No app with bundle ID \(bundleID) in App Store Connect. Create it first \
            (App Store Connect → Apps → New App), then upload again.
            """)
        }
        return app.id
    }

    /// Uploads `ipa` as build `buildNumber` of version `version`; returns the build upload's ID.
    public func upload(
        ipa: URL,
        appID: String,
        version: String,
        buildNumber: String,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> String {
        let buildUpload: Single<Resource<BuildUploadAttributes>> = try await call(.post, "/v1/buildUploads", body: [
            "data": [
                "type": "buildUploads",
                "attributes": [
                    "cfBundleShortVersionString": version,
                    "cfBundleVersion": buildNumber,
                    "platform": "IOS",
                ],
                "relationships": ["app": ["data": ["type": "apps", "id": appID]]],
            ],
        ])
        let uploadID = buildUpload.data.id

        let data = try Data(contentsOf: ipa, options: .alwaysMapped)
        let file: Single<Resource<UploadFileAttributes>> = try await call(.post, "/v1/buildUploadFiles", body: [
            "data": [
                "type": "buildUploadFiles",
                "attributes": [
                    "assetType": "ASSET",
                    "fileName": ipa.lastPathComponent,
                    "fileSize": data.count,
                    "uti": "com.apple.ipa",
                ],
                "relationships": ["buildUpload": ["data": ["type": "buildUploads", "id": uploadID]]],
            ],
        ])
        let operations = file.data.attributes?.uploadOperations ?? []
        guard !operations.isEmpty else { throw Failure(description: "App Store Connect gave no upload operations") }

        var sent = 0
        for operation in operations {
            guard let url = URL(string: operation.url),
                  operation.offset >= 0, operation.offset + operation.length <= data.count else {
                throw Failure(description: "Invalid upload operation for \(operation.url)")
            }
            var request = HTTPRequest(method: .init(operation.method) ?? .put, url: url)
            for header in operation.requestHeaders ?? [] {
                guard let name = HTTPField.Name(header.name) else {
                    throw Failure(description: "Invalid upload header name \(header.name)")
                }
                request.headerFields[name] = header.value
            }
            let part = data.subdata(in: operation.offset..<(operation.offset + operation.length))
            _ = try await httpClient.makeRequest(request, body: part)
            sent += operation.length
            progress(Double(sent) / Double(data.count))
        }

        let md5 = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let _: Single<Resource<UploadFileAttributes>> = try await call(
            .patch, "/v1/buildUploadFiles/\(file.data.id)", body: [
                "data": [
                    "type": "buildUploadFiles",
                    "id": file.data.id,
                    "attributes": [
                        "uploaded": true,
                        "sourceFileChecksums": ["file": ["hash": md5, "algorithm": "MD5"]],
                    ],
                ],
            ]
        )
        return uploadID
    }

    public func status(uploadID: String) async throws -> Status {
        let upload: Single<Resource<BuildUploadAttributes>> = try await call(.get, "/v1/buildUploads/\(uploadID)")
        let state = upload.data.attributes?.state
        return Status(
            state: state?.state.flatMap(State.init(rawValue:)),
            errors: (state?.errors ?? []).map(\.text),
            warnings: (state?.warnings ?? []).map(\.text)
        )
    }

    // MARK: - JSON:API plumbing

    private func call<Response: Decodable>(
        _ method: HTTPRequest.Method, _ path: String, body: [String: Any]? = nil
    ) async throws -> Response {
        guard let url = URL(string: Self.base + path) else { throw Failure(description: "Invalid URL path \(path)") }
        var request = HTTPRequest(method: method, url: url)
        request.headerFields[.authorization] = "Bearer \(try await generator.generate())"
        request.headerFields[.accept] = "application/json"
        var bodyData: Data?
        if let body {
            request.headerFields[.contentType] = "application/json"
            bodyData = try JSONSerialization.data(withJSONObject: body)
        }
        let (_, data) = try await httpClient.makeRequest(request, body: bodyData)
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private struct Single<T: Decodable>: Decodable { var data: T }
    private struct Collection<T: Decodable>: Decodable { var data: [T] }
    private struct Resource<Attributes: Decodable>: Decodable {
        var id: String
        var attributes: Attributes?
    }

    private struct AppAttributes: Decodable { var bundleId: String? }

    private struct UploadFileAttributes: Decodable {
        struct Operation: Decodable {
            struct Header: Decodable { var name: String; var value: String }
            var method: String
            var url: String
            var length: Int
            var offset: Int
            var requestHeaders: [Header]?
        }
        var uploadOperations: [Operation]?
    }

    private struct BuildUploadAttributes: Decodable {
        struct StateInfo: Decodable {
            struct Detail: Decodable {
                var code: String?
                var description: String?
                var text: String { [code, description].compactMap { $0 }.joined(separator: ": ") }
            }
            var state: String?
            var errors: [Detail]?
            var warnings: [Detail]?
        }
        var state: StateInfo?
    }
}
