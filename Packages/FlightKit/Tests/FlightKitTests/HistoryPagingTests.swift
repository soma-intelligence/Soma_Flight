@testable import FlightKit
import Testing

/// The server caps an answer at 1,000 rows, so the Passport and its exports read page after page.
struct HistoryPagingTests {
    /// Reads `total` rows the way the server serves them, and the first row of every page asked for.
    private func read(_ total: Int) async throws -> (rows: [Int], asked: [Int]) {
        var asked: [Int] = []
        let rows = try await SupabaseHistoryService.allPages { from, to throws(APIError) in
            asked.append(from)
            return Array(0..<total).filter { $0 >= from && $0 <= to }
        }
        return (rows, asked)
    }

    @Test func everyRowComesBackOnceAndInOrder() async throws {
        for total in [0, 1, 999, 1000, 1001, 2500] {
            #expect(try await read(total).rows == Array(0..<total))
        }
    }

    @Test func aShortHistoryTakesOneRequest() async throws {
        #expect(try await read(999).asked == [0])
        #expect(try await read(2500).asked == [0, 1000, 2000])
    }

    @Test func aFailedPageFailsTheRead() async {
        await #expect(throws: APIError.offline) {
            _ = try await SupabaseHistoryService.allPages { from, _ throws(APIError) -> [Int] in
                if from > 0 { throw .offline }
                return Array(0..<1000)
            }
        }
    }
}
