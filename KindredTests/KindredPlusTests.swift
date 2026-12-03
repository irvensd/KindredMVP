import SwiftUI
import Foundation
import Testing
@testable import Kindred

struct KindredPlusTests {
    @Test func entitlementRequiresTheFlagAndAFutureExpiration() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let expiration = Date(timeIntervalSince1970: 1_800_000_000)
        let timestamp = expiration.ISO8601Format()
        for (flag, expiresAt, expected) in [(true, "\"\(timestamp)\"", true), (false, "\"\(timestamp)\"", false), (true, "null", false)] {
            let row = Data(#"{"is_plus":\#(flag),"expires_at":\#(expiresAt)}"#.utf8)
            let entitlement = try decoder.decode(PlusEntitlement.self, from: row)
            #expect(entitlement.isActive(at: expiration.addingTimeInterval(-1)) == expected)
            #expect(!entitlement.isActive(at: expiration))
        }
    }

    @Test func likeLimitResponseCarriesTheRemainingCount() {
        let limit = Data(#"{"code":"LIKE_LIMIT_REACHED","message":"Daily like limit reached","details":"{\"remaining\":0,\"resetsAtEpoch\":1800000000}"}"#.utf8)
        let throttle = Data(#"{"code":"PT429","message":"Try again later"}"#.utf8)
        #expect(LikeAllowance.limitReached(in: limit)?.remaining == 0)
        #expect(LikeAllowance.limitReached(in: limit)?.resetsAtEpoch == 1_800_000_000)
        #expect(LikeAllowance.limitReached(in: throttle) == nil)
    }

    @Test func cooldownStartsAtTwelfthLikeAndLastsExactlyTwentyFourHours() throws {
        let formatter = ISO8601DateFormatter()
        let lastLike = try #require(formatter.date(from: "2026-10-31T23:59:00-05:00"))
        let afterMidnight = lastLike.addingTimeInterval(60)
        let reset = lastLike.addingTimeInterval(86_400)
        var allowance = DemoLikeAllowance()
        for _ in 0..<11 { allowance.recordLike(at: lastLike.addingTimeInterval(-86_400)) }
        #expect(allowance.remaining(at: lastLike) == 1)
        #expect(allowance.nextReset(at: lastLike) == nil)
        allowance.recordLike(at: lastLike)
        #expect(allowance.nextReset(at: afterMidnight) == reset)
        #expect(allowance.remaining(at: afterMidnight) == 0)
        allowance.recordLike(at: afterMidnight)
        #expect(allowance.nextReset(at: afterMidnight) == reset)
        #expect(allowance.remaining(at: reset) == 12)
        allowance.recordLike(at: reset)
        #expect(allowance.remaining(at: reset) == 11)
    }

    @MainActor @Test func demoPlusCanHideIncomingIdentitiesWithoutNetwork() throws {
        let store = AppStore()
        let first = try #require(store.pendingIncomingProfiles.first)
        let count = store.pendingIncomingProfiles.count
        store.demoPlusEnabled = false
        #expect(store.pendingIncomingProfiles.isEmpty)
        #expect(store.pendingIncomingCount == count)
        #expect(store.likesRemaining == 12)
        store.demoPlusEnabled = true
        #expect(store.pendingIncomingProfiles.first?.id == first.id)
        #expect(store.likesRemaining == nil)
    }
}


@MainActor
private final class DelayedLikesBackend {
    let plus: Bool
    var loads = 0
    var acknowledgements = 0
    var failLoad = true

    init(plus: Bool) { self.plus = plus }

    func respond(to request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let body: [String: Any]
        switch url.lastPathComponent {
        case "member_activity":
            body = ["members": [], "likes": [], "matches": [], "conversations": [], "endedMemberIDs": [],
                    "unseenIncomingCount": acknowledgements == 0 ? 1 : 0, "incomingLikesCount": 1,
                    "entitlement": ["is_plus": plus, "expires_at": "2099-01-01T00:00:00Z"]]
        case "liked_me":
            loads += 1
            try await Task.sleep(for: .milliseconds(700))
            if failLoad { throw URLError(.timedOut) }
            if plus {
                let profile = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DemoData.people[0]))
                body = ["count": 1, "profiles": [profile]]
            } else {
                body = ["count": 1]
            }
        case "mark_incoming_likes_seen":
            acknowledgements += 1
            body = [:]
        default:
            throw URLError(.unsupportedURL)
        }
        return (try JSONSerialization.data(withJSONObject: body),
                try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    }
}

@Suite(.serialized)
@MainActor
struct IncomingLikesBadgeTests {
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }

    @Test(arguments: [false, true])
    func badgeWaitsForVisibleSuccessfulResponse(plus: Bool) async throws {
        let server = DelayedLikesBackend(plus: plus)
        let backend = BackendAccount(baseURL: URL(string: "https://kindred.invalid"), publishableKey: "test",
                                     sendRequest: { try await server.respond(to: $0) })
        let store = AppStore(backend: backend)
        let session = BackendAccount.Session(access_token: "test", user: .init(id: UUID(), email: nil),
                                             expires_at: Date().addingTimeInterval(3600).timeIntervalSince1970)
        store.openAccount(displayName: "Test", session: session, profile: .init(user_id: session.user.id,
            profile: DemoData.people[0], preferences: .init(), privacy: .init()))
        await store.refreshActivity()
        #expect(store.unseenLikesCount == 1)

        func screen(active: Bool, height: CGFloat? = nil) -> some View {
            LikesView(isActive: active).environment(store).environment(\.scenePhase, .active)
                .frame(height: height)
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: screen(active: true))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }

        try await waitUntil { server.loads > 0 }
        #expect(store.pendingIncomingCount == nil)
        #expect(store.unseenLikesCount == 1)
        try await waitUntil { store.incomingLikesError != nil }
        #expect(server.acknowledgements == 0)
        #expect(store.unseenLikesCount == 1)

        // Reopening Liked you retries the failed load. Leave before the response arrives.
        host.rootView = screen(active: false)
        try await Task.sleep(for: .milliseconds(100))
        server.failLoad = false
        let previousLoads = server.loads
        host.rootView = screen(active: true)
        try await waitUntil { server.loads > previousLoads }
        host.rootView = screen(active: false)
        try await Task.sleep(for: .milliseconds(850))
        #expect(server.acknowledgements == 0)
        #expect(store.unseenLikesCount == 1)

        // Complete the load with only the page header visible, then reveal its contents.
        host.rootView = screen(active: true, height: 90)
        try await waitUntil { store.pendingIncomingCount == 1 }
        try await Task.sleep(for: .milliseconds(150))
        #expect(server.acknowledgements == 0)
        #expect(store.unseenLikesCount == 1)
        host.rootView = screen(active: true)
        try await waitUntil { store.unseenLikesCount == 0 }
        #expect(server.acknowledgements == 1)
        #expect(store.pendingIncomingCount == 1)
        #expect(store.pendingIncomingProfiles.count == (plus ? 1 : 0))
    }
}
