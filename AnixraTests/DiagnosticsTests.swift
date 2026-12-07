import Foundation
import Testing
@testable import Anixra

private func report(
    failures: [APIFailureRecord] = []
) -> DiagnosticsReport {
    DiagnosticsReport(
        appVersion: "2.0.0",
        build: "34",
        apiVersionCode: AnixartAPIClient.versionCode,
        mirrorHost: "api-s.anixsekai.com",
        mirrorCount: 2,
        account: "гость",
        failures: failures
    )
}

@Suite("Diagnostics report")
struct DiagnosticsReportTests {
    @Test("An empty report names the build, mirror and mode")
    func empty() {
        let text = report().text()
        #expect(text.contains("Anixra 2.0.0 (34)"))
        #expect(text.contains("API: Anixart 11 BETA 3 (26111702)"))
        #expect(text.contains("api-s.anixsekai.com"))
        #expect(text.contains("гость"))
        #expect(text.contains("Ошибок не было"))
    }

    @Test("A failure keeps its path, host and reason")
    func failure() {
        let text = report(failures: [
            APIFailureRecord(
                date: Date(timeIntervalSince1970: 0),
                path: "feed/latest",
                host: "api-s.anixsekai.com",
                reason: "Anixart 401"
            )
        ]).text()
        #expect(text.contains("1970-01-01T00:00:00Z"))
        #expect(text.contains("feed/latest · api-s.anixsekai.com · Anixart 401"))
        #expect(!text.lowercased().contains("token="))
    }

    @Test("Token-like values are redacted even if they reach the report")
    func redaction() {
        let text = DiagnosticsReport.redacted(
            "GET x?token=abc123&page=1 access_token=zzz password=hunter2"
        )
        #expect(!text.contains("abc123"))
        #expect(!text.contains("zzz"))
        #expect(!text.contains("hunter2"))
        #expect(text.contains("token=***"))
        #expect(text.contains("page=1"))
    }

    @Test("Only the last ten failures are listed")
    func cap() {
        let failures = (0..<12).map { index in
            APIFailureRecord(
                date: Date(timeIntervalSince1970: TimeInterval(index)),
                path: "p\(index)",
                host: "api-s.anixsekai.com",
                reason: "HTTP 500"
            )
        }
        let text = report(failures: failures).text()
        #expect(text.contains("Ошибок за запуск: 12"))
        #expect(!text.contains("p0 ·"))
        #expect(!text.contains("p1 ·"))
        #expect(text.contains("p2 ·"))
        #expect(text.contains("p11 ·"))
    }
}

/// Serves a canned response, so the failure recorder can be tested without a
/// network. The handler is static because `URLProtocol` is instantiated by
/// `URLSession`; the suite is serialized to keep it race-free.
private final class DiagnosticsURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var respond: (@Sendable (URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let respond = Self.respond else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (status, data) = try respond(request)
            let url = request.url ?? URL(string: "https://example.test")!
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: nil,
                headerFields: nil
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("API diagnostics recording", .serialized)
struct APIDiagnosticsTests {
    private func stubSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DiagnosticsURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    @Test("A guest 401 is recorded once and never carries the token")
    func recordsFailure() async throws {
        let client = AnixartAPIClient(session: stubSession(), token: "secret-token")
        DiagnosticsURLProtocol.respond = { request in
            // The outgoing request does carry the token; the record must not.
            #expect(request.url?.query?.contains("token=secret-token") == true)
            return (200, Data(#"{"code":401}"#.utf8))
        }
        await #expect(throws: AnixartError.self) {
            _ = try await client.latestArticle()
        }
        let failures = await client.recentFailures()
        #expect(failures.count == 1)
        #expect(failures.first?.path == "feed/latest")
        #expect(failures.first?.host == AnixartAPIClient.defaultURL.host)
        #expect(failures.first?.reason == "Anixart 401")

        await client.clearFailures()
        let cleared = await client.recentFailures()
        #expect(cleared.isEmpty)
        DiagnosticsURLProtocol.respond = nil
    }

    @Test("An HTTP status is recorded as a readable reason")
    func recordsHTTPStatus() async throws {
        let client = AnixartAPIClient(session: stubSession())
        DiagnosticsURLProtocol.respond = { _ in
            (503, Data())
        }
        await #expect(throws: AnixartError.self) {
            _ = try await client.latestArticle()
        }
        let failures = await client.recentFailures()
        #expect(failures.count == 1)
        #expect(failures.first?.reason == "HTTP 503")
        DiagnosticsURLProtocol.respond = nil
    }
}
