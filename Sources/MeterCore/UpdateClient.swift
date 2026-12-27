import Foundation

enum UpdateClient {
    static let source = URL(string: "https://github.com/simpleson-bot/looppix-meter/releases/download/update-channel/update-mac-v1.json")!

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        // Leave system proxy settings intact. The resource deadline spans all redirects of this task.
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 20
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return config
    }

    static func request(_ url: URL) throws -> URLRequest {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              parts.scheme == "https", parts.user == nil, parts.password == nil, parts.port == nil,
              let host = parts.percentEncodedHost,
              host == "github.com" || host == "release-assets.githubusercontent.com" else { throw UpdateError.url }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        request.httpShouldHandleCookies = false
        request.setValue("LooppixMeter", forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        return request
    }

    static func check() async throws -> UpdateRelease {
        let data = try await fetch(configuration: configuration())
        try Task.checkCancellation()
        return try UpdateManifest.verify(data)
    }

    static func fetch(configuration: URLSessionConfiguration) async throws -> Data {
        let initial = try request(source)
        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        let delegate = UpdateSession(continuation)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: initial)
        defer { session.invalidateAndCancel() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            task.resume()
            var iterator = stream.makeAsyncIterator()
            let data = try await iterator.next()
            try Task.checkCancellation()
            guard let data else { throw UpdateError.connection }
            return data
        } onCancel: {
            task.cancel()
        }
    }
}

struct UpdateRedirects {
    private var hops = 0

    mutating func follow(status: Int, proposed: URLRequest) throws -> URLRequest {
        guard [301, 302, 303, 307, 308].contains(status), let url = proposed.url else { throw UpdateError.url }
        guard hops < 5 else { throw UpdateError.redirects }
        hops += 1
        // Never forward headers or credentials from the previous hop.
        return try UpdateClient.request(url)
    }
}

// Exactly one task. URLSession's default serial delegate queue owns all mutable state.
private final class UpdateSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let result: AsyncThrowingStream<Data, Error>.Continuation
    private var redirects = UpdateRedirects()
    private var body = Data()
    private var accepted = false

    init(_ result: AsyncThrowingStream<Data, Error>.Continuation) {
        self.result = result
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        do {
            completionHandler(try redirects.follow(status: response.statusCode, proposed: request))
        } catch {
            result.finish(throwing: error)
            completionHandler(nil)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let missing = (response as? HTTPURLResponse)?.statusCode == 404
            result.finish(throwing: missing ? UpdateError.missing : UpdateError.server)
            completionHandler(.cancel)
            return
        }
        guard response.expectedContentLength <= Int64(UpdateManifest.maxBytes) else {
            result.finish(throwing: UpdateError.oversized)
            completionHandler(.cancel)
            return
        }
        accepted = true
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard accepted else { return }
        guard data.count <= UpdateManifest.maxBytes - body.count else {
            accepted = false
            result.finish(throwing: UpdateError.oversized)
            dataTask.cancel()
            return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let timedOut = (error as? URLError)?.code == .timedOut
            result.finish(throwing: timedOut ? UpdateError.timeout : UpdateError.connection)
        } else if accepted {
            result.yield(body)
            result.finish()
        } else {
            result.finish(throwing: UpdateError.server)
        }
    }
}
