import SwiftUI
import SwiftData

struct LotteryWinningsView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var deliveries: [LotteryDeliveryChange]
    @Query private var lottoRows: [Result]
    @Query(filter: #Predicate<InternationalLotteryEntry> { !$0.isDraw })
    private var internationalRows: [InternationalLotteryEntry]
    @State private var cache = LotteryPrizeCache.shared
    @State private var from = LotteryCalendar.calendar.dateInterval(of: .month, for: .now)!.start
    @State private var through = Date()
    @State private var gameID = "all"
    private var rows: [LotteryReportRow] {
        let end = LotteryCalendar.calendar.date(byAdding: .day, value: 1, to: LotteryCalendar.day(through))!
        return AutomaticLotteryLedger.deliveredRows(deliveries.map(\.record)).filter {
            $0.date >= LotteryCalendar.day(from) && $0.date < end && (gameID == "all" || $0.game.rawValue == gameID)
        }
    }
    var body: some View {
        let delivered = rows
        let tables = cache.tables
        let report = LotteryWinningsReport(
            items: AutomaticLotteryLedger.items(rows: delivered, tables: tables),
            savedRows: WeeklyLotteryReport.rows(lotto: lottoRows, international: internationalRows),
            tables: tables
        )
        return NavigationStack {
            List {
                Section("Periode") {
                    DatePicker("Fra", selection: $from, displayedComponents: .date)
                    DatePicker("Til og med", selection: $through, in: from..., displayedComponents: .date)
                    Picker("Spill", selection: $gameID) {
                        Text("Alle spill").tag("all")
                        ForEach(LotteryReportGame.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Button { Task { await cache.refresh(rows: delivered) } } label: { Text(cache.updating ? "Henter premier …" : "Oppdater premier") }.disabled(cache.updating || delivered.isEmpty)
                    if let error = cache.error { Text(error).foregroundStyle(.orange) }
                }
                Section("Mine gevinster") {
                    LabeledContent("Sum kjente gevinster", value: LotteryLedger.money(report.totalOre))
                    LabeledContent("Rekker med gevinst", value: "\(report.winningRowCount)")
                    LabeledContent("Venter på resultat / premie", value: "\(report.pendingRowCount)")
                    Text("Bare unike rekker merket Levert / registrert hos Norsk Tipping tas med. Manglende premier regnes ikke som null. Tilleggstrekninger, Joker og manuelle beløp er ikke med her. Kontroller alltid gevinst hos Norsk Tipping.").font(.footnote).foregroundStyle(.secondary)
                    if report.hasSharedWinningRows {
                        Text("Noen gevinstrekker inngår i flere systemer. Totalsummen teller hver rekke én gang.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if report.entries.isEmpty { Text("Ingen kjente gevinster i valgt periode.") }
                    ForEach(report.entries) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(LotteryCalendar.text(entry.row.date)) · \(entry.row.game.title)").font(.headline)
                            if let system = entry.system {
                                Text("Type: System").font(.subheadline)
                                systemNumbers(system, matches: entry.row.matches)
                                if let matches = entry.row.matches {
                                    Text(matches.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            } else {
                                Text(entry.row.mainText + (entry.row.extraNumbers.isEmpty ? "" : " + " + entry.row.extraText))
                                    .monospacedDigit()
                            }
                            let amount = LotteryLedger.money(entry.prizeOre)
                            Text(entry.system == nil ? amount : "\(entry.hasPendingPrize ? "Kjent gevinst" : "Samlet gevinst"): \(amount)")
                                .foregroundStyle(.green)
                        }
                    }
                }
            }
            .navigationTitle("Mine gevinster")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Ferdig") { dismiss() } } }
            .onChange(of: from) { _, value in if through < value { through = value } }
            .task(id: delivered.map(\.id)) { await cache.refresh(rows: delivered) }
        }
    }

    private func systemNumbers(_ system: LotterySystemSelection, matches: LotteryReportMatches?) -> some View {
        let mainHits = matches?.main ?? []
        let extraHits = matches?.extra ?? []
        let main = markedNumbers(system.main, hits: system.extra.isEmpty ? mainHits.union(extraHits) : mainHits)
        let numbers = system.extra.isEmpty ? main : main + AttributedString(" + ") + markedNumbers(system.extra, hits: extraHits)
        return Text(numbers).monospacedDigit()
    }

    private func markedNumbers(_ numbers: [Int], hits: Set<Int>) -> AttributedString {
        var line = AttributedString()
        for number in numbers {
            if !line.characters.isEmpty { line += AttributedString(" · ") }
            var part = AttributedString(String(format: "%02d", number))
            if hits.contains(number) {
                part.foregroundColor = .green
                part.font = .body.bold()
            }
            line += part
        }
        return line
    }
}
