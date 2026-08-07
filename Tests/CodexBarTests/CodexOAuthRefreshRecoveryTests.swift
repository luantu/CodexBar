import Foundation
import Testing
@testable import CodexBar
@testable import CodexBarCore

struct CodexOAuthRefreshRecoveryTests {
    @Test
    func `refresh recovers from reused by reloading rotated credentials`() async throws {
        nonisolated(unsafe) var attempt = 0
        let transport = ProviderHTTPTransportStub { request in
            attempt += 1
            let url = try #require(request.url)
            if attempt == 1 {
                let response = try #require(HTTPURLResponse(
                    url: url,
                    statusCode: 400,
                    httpVersion: nil,
                    headerFields: nil))
                return (Data(#"{"error":{"code":"refresh_token_reused"}}"#.utf8), response)
            }
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil))
            return (Data(#"{"access_token":"new-a","refresh_token":"new-r"}"#.utf8), response)
        }
        let stale = CodexOAuthCredentials(
            accessToken: "old-a",
            refreshToken: "old-r",
            idToken: nil,
            accountId: nil,
            lastRefresh: nil)
        let rotated = CodexOAuthCredentials(
            accessToken: "rotated-a",
            refreshToken: "rotated-r",
            idToken: nil,
            accountId: nil,
            lastRefresh: nil)
        let reloaded = { (_: [String: String]) -> CodexOAuthCredentials in rotated }

        let refreshed = try await CodexOAuthFetchStrategy.refreshCredentialsWithReusedRecovery(
            stale,
            env: [:],
            session: transport,
            load: reloaded)

        #expect(refreshed.accessToken == "new-a")
        #expect(refreshed.refreshToken == "new-r")
        #expect(await transport.requests().count == 2)
    }

    @Test
    func `refresh surfaces reused when disk credential is unchanged`() async throws {
        nonisolated(unsafe) var attempt = 0
        let transport = ProviderHTTPTransportStub { request in
            attempt += 1
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: 400,
                httpVersion: nil,
                headerFields: nil))
            return (Data(#"{"error":{"code":"refresh_token_reused"}}"#.utf8), response)
        }
        let stale = CodexOAuthCredentials(
            accessToken: "old-a",
            refreshToken: "old-r",
            idToken: nil,
            accountId: nil,
            lastRefresh: nil)
        let unchanged = { (_: [String: String]) -> CodexOAuthCredentials in stale }

        do {
            _ = try await CodexOAuthFetchStrategy.refreshCredentialsWithReusedRecovery(
                stale,
                env: [:],
                session: transport,
                load: unchanged)
            Issue.record("Expected reused to surface when the reloaded credential is unchanged")
        } catch let error as CodexTokenRefresher.RefreshError {
            switch error {
            case .reused:
                break
            default:
                Issue.record("Expected reused, got \(error)")
            }
        }
        #expect(await transport.requests().count == 1)
    }

    @MainActor
    @Test
    func `reused refresh keeps prior usage snapshot on screen`() {
        #expect(UsageStore.shouldPreservePriorSnapshot(
            after: CodexTokenRefresher.RefreshError.reused,
            hadPriorData: true))
        #expect(!UsageStore.shouldPreservePriorSnapshot(
            after: CodexTokenRefresher.RefreshError.reused,
            hadPriorData: false))
        #expect(!UsageStore.shouldPreservePriorSnapshot(
            after: CodexTokenRefresher.RefreshError.revoked,
            hadPriorData: true))
    }
}
