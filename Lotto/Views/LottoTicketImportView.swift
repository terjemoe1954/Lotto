import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LottoTicketImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date = LottoDateSupport.nextSaturday(onOrAfter: .now)
    @State private var picking = false
    @State private var reading = false
    @State private var lines: [String] = []
    @State private var preview: CGImage?
    @State private var error: String?
    let onSaved: (Date) -> Void

    var body: some View {
        let saturday = LotteryCalendar.calendar.component(.weekday, from: date) == 7
        NavigationStack {
            Form {
                Section {
                    Button("Velg PNG fra Filer", systemImage: "doc.badge.plus") { picking = true }
                        .disabled(reading)
                    if reading { ProgressView("Leser tall på enheten …") }
                    if let error { Text(error).foregroundStyle(.red) }
                } footer: {
                    Text("Velg ett helt skjermbilde fra «Mine tall» med 1–10 vanlige Lotto-rekker i mørk visning. Bildet lagres ikke i appen.")
                }
                Section("Trekning") {
                    DatePicker("Trekningsdato", selection: $date, displayedComponents: .date)
                        .environment(\.timeZone, LotteryCalendar.calendar.timeZone)
                    if !saturday { Text("Velg en lørdag.").foregroundStyle(.red) }
                }
                if let preview {
                    Section("Kontroller mot bildet") {
                        Image(decorative: preview, scale: 1).resizable().scaledToFit()
                        Text("Trykk på en rekke for å rette tall. Bruk sju ulike tall fra 1 til 34 i stigende rekkefølge med mellomrom.")
                            .font(.footnote)
                    }
                    TicketRows(date: date, lines: $lines, onSaved: onSaved)
                        .id(LotteryCalendar.day(date))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Importer Lotto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.png]) { result in
                do { read(try result.get()) } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func read(_ url: URL) {
        reading = true
        preview = nil
        error = nil
        Task {
            defer { reading = false }
            do {
                let ticket = try await Task.detached(priority: .userInitiated) { try LottoPNG.scan(url) }.value
                lines = ticket.lines
                preview = ticket.image
            } catch {
                self.error = "Kunne ikke lese lappen. Velg et helt PNG-bilde med «Mine tall» og 1–10 Lotto-rekker."
            }
        }
    }
}

private struct TicketRows: View {
    let date: Date
    @Binding var lines: [String]
    let onSaved: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var existing: [Result]
    @State private var choices: [Int: Bool] = [:]
    @State private var pending: [String] = []
    @State private var summary: String?
    @State private var saveError: String?

    init(date: Date, lines: Binding<[String]>, onSaved: @escaping (Date) -> Void) {
        self.date = date
        _lines = lines
        self.onSaved = onSaved
        let day = LotteryCalendar.day(date)
        let end = LotteryCalendar.calendar.date(byAdding: .day, value: 1, to: day)!
        _existing = Query(filter: #Predicate<Result> { $0.dato >= day && $0.dato < end })
    }

    var body: some View {
        let known = Set(existing.map { LotteryOwnRowStore.Key($0).main })
        let review = LottoTicketImport.Review(lines: lines, known: known, choices: choices)
        Section {
            Text("Nye: \(review.newCount) · Registrert fra før: \(review.existingCount)")
                .font(.subheadline)
            HStack {
                Button("Velg alle") {
                    for i in lines.indices where review.statuses[i].selectable { choices[i] = true }
                }
                Spacer()
                Button("Fjern alle valg") {
                    for i in lines.indices { choices[i] = false }
                }
            }.buttonStyle(.borderless)
            ForEach(lines.indices, id: \.self) { i in
                row(i, review.statuses[i], review.selected.contains(i))
            }
        } header: {
            Text("Valgt \(review.selected.count) av \(lines.count)")
        } footer: {
            Text("Bare nye rekker er forhåndsvalgt. Velg en registrert rekke for å merke den som levert. Ugyldige rekker og dubletter hoppes over.")
        }
        Section {
            if let saveError { Text(saveError).foregroundStyle(.red) }
            Button("Lagre valgte som levert (\(review.selected.count))") {
                pending = review.selected.map { lines[$0] }
            }
            .disabled(review.selected.isEmpty || LotteryCalendar.calendar.component(.weekday, from: date) != 7)
            .alert("Lotto \(WeeklyLotteryReport.dateText(date))", isPresented: Binding(
                get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }
            ), presenting: pending) { selection in
                Button("Avbryt", role: .cancel) {}
                Button("Bekreft") { save(selection) }
            } message: { selection in
                Text("Antall som merkes som levert: \(selection.count). De øvrige rekkene endres ikke.")
            }
            .alert("Import fullført", isPresented: Binding(get: { summary != nil }, set: { _ in })) {
                Button("Ferdig") { onSaved(date); dismiss() }
            } message: { Text(summary ?? "") }
        } footer: {
            Text("Nye rekker merkes E. Ingen spill sendes til Norsk Tipping.")
        }
    }

    private func row(_ i: Int, _ status: LottoTicketImport.Status, _ selected: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                choices[i] = !selected
            } label: {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.title2).frame(minWidth: 36, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .disabled(!status.selectable)
            .accessibilityLabel("Rekke \(i + 1)")
            .accessibilityValue(selected ? "Valgt" : "Ikke valgt")
            VStack(alignment: .leading, spacing: 5) {
                TextField("Rekke \(i + 1)", text: $lines[i])
                    .monospacedDigit().keyboardType(.numbersAndPunctuation)
                Text("\(i + 1) · \(status.rawValue)")
                    .font(.caption.bold())
                    .foregroundStyle(status == .fresh ? Color.green : status == .existing ? Color.blue : Color.red)
            }
        }
    }

    private func save(_ selection: [String]) {
        do {
            let added = try LottoTicketImport.save(selection, date: date, container: context.container)
            summary = "Nye: \(added). Registrert fra før: \(selection.count - added). Merket som levert: \(selection.count)."
        } catch { saveError = error.localizedDescription }
    }
}
