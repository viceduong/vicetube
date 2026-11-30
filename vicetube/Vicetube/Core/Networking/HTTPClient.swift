import Foundation

/// Thin async wrapper over `URLSession` with InnerTube-appropriate defaults.
///
/// Deliberately not a general-purpose client: it emits JSON payloads, applies
/// a fixed timeout, and maps every failure into `InnerTubeError` so callers
/// never have to reason about `URLError` cases.
public actor HTTPClient {
    private let session: URLSession

    public init(timeout: TimeInterval = 20) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        // Only encodings `URLSession` transparently decodes. Offering `br` makes
        // the server reply with Brotli, which arrives as unreadable bytes.
        configuration.httpAdditionalHeaders = ["Accept-Encoding": "gzip, deflate"]
        configuration.waitsForConnectivity = true
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        let delegate = RedirectPreservingDelegate()
        self.session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    public func data(for request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw InnerTubeError.decoding("Non-HTTP response")
            }
            guard (200..<300).contains(http.statusCode) else {
                let body = String(data: data.prefix(512), encoding: .utf8)
                throw InnerTubeError.http(status: http.statusCode, body: body)
            }
            return data
        } catch let error as InnerTubeError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw InnerTubeError.cancelled
        } catch let error as URLError {
            throw InnerTubeError.transport(error)
        }
    }

    public func json(for request: URLRequest) async throws -> JSONValue {
        let data = try await data(for: request)
        do {
            return try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw InnerTubeError.decoding(error.localizedDescription)
        }
    }
}

/// `URLSession` strips headers on cross-host redirects by default, which breaks
/// signed `googlevideo.com` fetches. Preserving them is safe here: every host
/// involved belongs to Google.
private final class RedirectPreservingDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var forwarded = request
        task.originalRequest?.allHTTPHeaderFields?.forEach { key, value in
            if forwarded.value(forHTTPHeaderField: key) == nil {
                forwarded.setValue(value, forHTTPHeaderField: key)
            }
        }
        completionHandler(forwarded)
    }
}
