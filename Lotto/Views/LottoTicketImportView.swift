import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LottoTicketImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var date = LottoDateSupport.nextSaturday(onOrAfter: .now)
    @State private var picking = false
    @State private var reading = false
    @State private var lines: [String] = []
    @State private var preview: CGImage?
    @State private var error: String?
    @State private var summary: String?
    @State private var saveError: String?
    @State private var confirm = false
    let onSaved: (Date) -> Void

    var body: some View {
        let saturday = LotteryCalendar.calendar.component(.weekday, from: date) == 7
        let valid = lines.compactMap { LottoTicketImport.numbers($0) }
        let unique = Set(valid).count == valid.count
        NavigationStack {
            Form {
                Section {
                    Button("Velg PNG fra Filer", systemImage: "doc.badge.plus") { picking = true }
                        .disabled(reading)
                    if reading { ProgressView("Leser tall på enheten …") }
                    if let error { Text(error).foregroundStyle(.red) }
                } footer: {
                    Text("Velg ett helt skjermbilde fra «Mine tall» med 10 vanlige Lotto-rekker i mørk visning. Bildet lagres ikke i appen.")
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
                    Section("Rekker (\(valid.count) av 10 gyldige)") {
                        ForEach(lines.indices, id: \.self) { index in
                            HStack {
                                Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 25)
                                TextField("Rekke \(index + 1)", text: $lines[index])
                                    .monospacedDigit().keyboardType(.numbersAndPunctuation)
                                if LottoTicketImport.numbers(lines[index]) == nil {
                                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
                                        .accessibilityLabel("Må rettes")
                                }
                            }
                        }
                        if !unique { Text("To rekker er like. Kontroller tallene.").foregroundStyle(.red) }
                    }
                    Section {
                        if let saveError { Text(saveError).foregroundStyle(.red) }
                        Button("Lagre og merk som levert") { confirm = true }
                            .disabled(!saturday || valid.count != 10 || !unique || reading)
                    } footer: {
                        Text("Nye rekker merkes E. Eksisterende rekker beholder merkingen sin. Ingen spill sendes til Norsk Tipping.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Importer Lotto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.png]) { result in
                do { read(try result.get()) } catch { self.error = error.localizedDescription }
            }
            .alert("Lotto \(WeeklyLotteryReport.dateText(date))", isPresented: $confirm) {
                Button("Avbryt", role: .cancel) {}
                Button("Bekreft") { save() }
            } message: {
                Text("Er alle tallene og datoen riktige? Alle 10 rekker merkes som levert, også de som allerede finnes for denne trekningen.")
            }
            .alert("Import fullført", isPresented: Binding(get: { summary != nil }, set: { _ in })) {
                Button("Ferdig") { onSaved(date); dismiss() }
            } message: { Text(summary ?? "") }
        }
    }

    private func read(_ url: URL) {
        reading = true
        preview = nil
        saveError = nil
        error = nil
        Task {
            defer { reading = false }
            do {
                let ticket = try await Task.detached(priority: .userInitiated) { try LottoPNG.scan(url) }.value
                lines = ticket.lines
                preview = ticket.image
            } catch {
                self.error = "Kunne ikke lese lappen. Velg et helt PNG-bilde med «Mine tall» og 10 Lotto-rekker."
            }
        }
    }

    private func save() {
        do {
            let added = try LottoTicketImport.save(lines, date: date, container: context.container)
            summary = "\(added) nye rekker. \(lines.count - added) fantes fra før. Alle er merket som levert."
        } catch { saveError = error.localizedDescription }
    }
}

