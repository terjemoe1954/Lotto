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


extension LottoTicketImportTests {
    @Test func selectedOnly() throws {
        let container = try LotteryRegistrationsTests().store()
        let date = LotteryCalendar.date("2026-12-12")!
        let c = container.mainContext
        c.insert(Result(dato: date, nr1: 1, nr2: 2, nr3: 3, nr4: 4, nr5: 5, nr6: 6, nr7: 7))
        try c.save()
        let lines = ["1 2 3 4 5 6 7", "1 2 3 4 5 6 8", "1 2 3 4 5 6 9", "?", "1 2 3 4 5 6 8"]
        let known: Set<[Int]> = [Array(1...7)]
        let review = LottoTicketImport.Review(lines: lines, known: known, choices: [:])
        #expect(review.statuses == [.existing, .fresh, .fresh, .invalid, .duplicate])
        #expect(review.selected == [1, 2])
        let selection = LottoTicketImport.Review(lines: lines, known: known, choices: [1:false, 3:true, 4:true])
        #expect(selection.selected == [2])
        let count = try LottoTicketImport.save(selection.selected.map { lines[$0] }, date: date, container: container)
        #expect(count == 1)
        let fresh = ModelContext(container)
        let saved = try fresh.fetch(FetchDescriptor<Result>())
        #expect(saved.map(\.nr7).sorted() == [7, 9])
        let changes = try fresh.fetch(FetchDescriptor<LotteryDeliveryChange>()).map(\.record)
        let delivered = AutomaticLotteryLedger.deliveredRows(changes)
        #expect(delivered.map(\.mainNumbers) == [[1,2,3,4,5,6,9]])
        #expect(LottoTicketImport.Review(lines: lines, known: known, choices: [0:true]).selected == [0,1,2])
        #expect(LottoTicketImport.Review(lines: lines, known: [], choices: [:]).selected == [0,1,2])
    }

    @Test func acceptedSizes() throws {
        let container = try LotteryRegistrationsTests().store()
        let date = LotteryCalendar.date("2026-12-12")!
        let lines = (7...17).map { "1 2 3 4 5 6 \($0)" }
        for size in 1...10 {
            let added = try LottoTicketImport.save(Array(lines.prefix(size)), date: date, container: container)
            #expect(added == 1)
        }
        for input in [[], lines] {
            #expect(throws: (any Error).self) {
                try LottoTicketImport.save(input, date: date, container: container)
            }
        }
    }
}

