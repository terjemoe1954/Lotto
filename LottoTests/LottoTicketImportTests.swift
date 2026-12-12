import Foundation
import SwiftData
import Testing
@testable import Lotto

@MainActor struct LottoTicketImportTests {
    @Test func importAndRepeat() throws {
        let container = try LotteryRegistrationsTests().store()
        let date = LotteryCalendar.date("2026-12-12")!
        let c = container.mainContext
        let first = Result(dato: date, nr1: 1, nr2: 2, nr3: 3, nr4: 4, nr5: 5, nr6: 6, nr7: 7)
        first.originCode = "H"
        c.insert(first)
        try c.save()
        let lines = (7...16).map { "1 2 3 4 5 6 \($0)" }
        #expect(try LottoTicketImport.save(lines, date: date, container: container) == 9)
        #expect(try LottoTicketImport.save(lines, date: date, container: container) == 0)
        let fresh = ModelContext(container)
        let rows = try fresh.fetch(FetchDescriptor<Result>())
        #expect(rows.count == 10)
        #expect(rows.filter { $0.originCode == "E" }.count == 9)
        #expect(rows.first { $0.nr7 == 7 }?.originCode == "H")
        let marks = try fresh.fetch(FetchDescriptor<LotteryDeliveryChange>()).map(\.record)
        #expect(marks.count == 10)
        #expect(LotteryDeliverySync.applying(WeeklyLotteryReport.rows(lotto: rows, international: []), records: marks).allSatisfy { $0.isRegistered })
        #expect(try LottoTicketImport.save(lines, date: LotteryCalendar.date("2026-12-19")!, container: container) == 10)
    }

    @Test func rejectsInvalidInputWithoutPartialSaves() throws {
        let container = try LotteryRegistrationsTests().store()
        let valid = "1 2 3 4 5 6 7"
        for bad in ["1 2 3 4 5 6 ?", "1 2 3 4 5 6 35", "1 2 2 4 5 6 7", valid] {
            #expect(throws: (any Error).self) {
                try LottoTicketImport.save([valid, bad], date: LotteryCalendar.date("2026-12-12")!, container: container)
            }
        }
        #expect(throws: (any Error).self) {
            try LottoTicketImport.save([valid], date: LotteryCalendar.date("2026-12-11")!, container: container)
        }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Result>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<LotteryDeliveryChange>()) == 0)
    }
}

