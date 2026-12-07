import Foundation

/// `appstore-sync`: POST `{ signedTransactions }`, answer `{ plan: "pro" | "free", expiresAt }`
/// (docs/api-contract.md). The decoder is the exact path the answer takes, tested on its own.
public final class SupabasePlanSyncService: PlanSyncService {
    private let backend: SupabaseBackend

    public init(backend: SupabaseBackend) { self.backend = backend }

    struct Answer: Decodable { var plan: String; var expiresAt: Date? }

    static func decode(_ data: Data) throws -> ServerPlan {
        let a = try FlightJSON.decoder.decode(Answer.self, from: data)
        return ServerPlan(isPro: a.plan == "pro", expiresAt: a.expiresAt)
    }

    static func body(_ signedTransactions: [String]) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["signedTransactions": signedTransactions])) ?? Data()
    }

    public func sync(signedTransactions: [String]) async throws(APIError) -> ServerPlan {
        try await backend.call("appstore-sync", method: .post, body: Self.body(signedTransactions), decode: Self.decode)
    }
}
