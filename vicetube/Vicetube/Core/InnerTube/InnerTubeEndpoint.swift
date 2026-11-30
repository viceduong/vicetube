import Foundation

/// The two client identities this app uses, and why they differ.
///
/// Probing (see `docs/RESEARCH.md` §II.1) showed the split is not a preference
/// but a requirement:
///
/// - **Browse surfaces** (`/search`, `/browse`) must use `WEB`. The iOS client's
///   `/search` returns only `chipCloudRenderer` chips plus a continuation token
///   with zero inline results, so it cannot page search at all.
/// - **`/player`** must use `IOS`. The `WEB` and `MWEB` clients answer
///   `UNPLAYABLE` ("the page needs to be reloaded") without a PO token, while
///   `TVHTML5` is retired and `ANDROID_VR` demands a login. Only `IOS` returns
///   usable streams, and it returns **direct URLs with no `n` parameter and no
///   `signatureCipher`** — so no signature deciphering exists in this codebase.
public enum InnerTubeClientKind: Sendable {
    case web
    case iOS

    var context: JSONValue {
        switch self {
        case .web:
            return .object([
                "client": .object([
                    "clientName": .string("WEB"),
                    "clientVersion": .string("2.20250101.00.00"),
                    "hl": .string("en"),
                    "gl": .string("US"),
                    "userAgent": .string(Self.desktopUserAgent),
                ]),
            ])
        case .iOS:
            return .object([
                "client": .object([
                    "clientName": .string("IOS"),
                    "clientVersion": .string("20.10.4"),
                    "deviceMake": .string("Apple"),
                    "deviceModel": .string("iPhone16,2"),
                    "osName": .string("iPhone"),
                    "osVersion": .string("18.3.2.22D82"),
                    "hl": .string("en"),
                    "gl": .string("US"),
                    "userAgent": .string(Self.iOSUserAgent),
                ]),
            ])
        }
    }

    var userAgent: String {
        switch self {
        case .web: return Self.desktopUserAgent
        case .iOS: return Self.iOSUserAgent
        }
    }

    /// Sent as `X-YouTube-Client-Name`; the values are YouTube's own numbering.
    var headerName: String {
        switch self {
        case .web: return "1"
        case .iOS: return "5"
        }
    }

    var headerVersion: String {
        switch self {
        case .web: return "2.20250101.00.00"
        case .iOS: return "20.10.4"
        }
    }

    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    private static let iOSUserAgent =
        "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
}

/// InnerTube RPC names and the public web key that authors them.
///
/// The key is shipped in every YouTube web page and is not a secret; it
/// identifies the API surface, not a caller.
public enum InnerTubeEndpoint: Sendable {
    public static let baseURL = URL(string: "https://www.youtube.com/youtubei/v1")!
    public static let publicAPIKey = "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc"

    public static func requestURL(_ rpc: String) -> URL {
        var components = URLComponents(url: baseURL.appendingPathComponent(rpc), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "key", value: publicAPIKey),
            URLQueryItem(name: "prettyPrint", value: "false"),
        ]
        return components.url!
    }

    public static func request(rpc: String, client: InnerTubeClientKind, body: JSONValue) throws -> URLRequest {
        var request = URLRequest(url: requestURL(rpc))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(client.headerName, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(client.headerVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }
}
