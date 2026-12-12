import SwiftData
import Foundation

@MainActor enum LottoTicketImport {
    static func numbers(_ text: String) -> [Int]? {
        let parts = text.split(whereSeparator: { $0.isWhitespace })
        let values = parts.compactMap { Int($0) }
        guard parts.count == 7, values.count == 7, Set(values).count == 7,
              values.allSatisfy({ (1...34).contains($0) }), values == values.sorted() else { return nil }
        return values
    }

    static func save(_ lines: [String], date: Date, container: ModelContainer) throws -> Int {
        let day = LotteryCalendar.day(date)
        let rows = lines.compactMap { numbers($0) }
        guard LotteryCalendar.calendar.component(.weekday, from: day) == 7,
              !rows.isEmpty, rows.count == lines.count, Set(rows).count == rows.count else {
            throw LottoBackupValidationError.invalid("Kontroller trekningsdato, tall og eventuelle doble rekker.")
        }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let end = LotteryCalendar.calendar.date(byAdding: .day, value: 1, to: day)!
        let existing = try context.fetch(FetchDescriptor<Result>(predicate: #Predicate { $0.dato >= day && $0.dato < end }))
        let known = Set(existing.map { LotteryOwnRowStore.Key($0).main })
        let additions = rows.filter { !known.contains($0) }
        for n in additions {
            let result = Result(dato: day, nr1: n[0], nr2: n[1], nr3: n[2], nr4: n[3],
                                nr5: n[4], nr6: n[5], nr7: n[6], weekNr: LottoDateSupport.weekNumber(for: day))
            result.originCode = "E"
            context.insert(result)
        }
        let keys = Set(rows.map { LotteryReportRow(game: .lotto, date: day, mainNumbers: $0, extraNumbers: []).id })
        try LotteryDeliverySync.stage(true, keys: keys, context: context)
        try context.save()
        return additions.count
    }
}

