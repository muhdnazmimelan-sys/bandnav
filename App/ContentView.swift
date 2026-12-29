import NavCore
import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var session: NavSession
    @AppStorage(Prefs.modeKey) private var mode = TravelMode.car
    @State private var input = ""
    @State private var showSettings = false

    var body: some View {
        // One branch for both phases, so the map isn't rebuilt when Start is pressed.
        if let m = mapped { MapScreen(plan: m.plan, navigating: m.navigating) } else { form }
    }

    private var mapped: (plan: Plan, navigating: Bool)? {
        switch session.phase {
        case let .ready(plan) where plan.canShowMap: return (plan, false)
        case let .navigating(plan) where plan.canShowMap: return (plan, true)
        default: return nil
        }
    }

    private var form: some View {
        NavigationStack {
            Form {
                switch session.phase {
                case .idle: search
                case let .busy(text):
                    Section {
                        HStack(spacing: 12) { ProgressView(); Text(text) }
                        Button("Batal", role: .cancel) { session.stop() }
                    }
                case let .ready(plan): preview(plan)
                case let .navigating(plan): live(plan)
                }
            }
            .navigationTitle("BandNav")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Tetapan")
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .alert("Tidak berjaya", isPresented: Binding(get: { session.error != nil },
                                                          set: { if !$0 { session.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(session.error ?? "") }
        }
    }

    @ViewBuilder private var search: some View {
        if let m = session.lastMessage {
            Section { Label(m.body, systemImage: "checkmark.circle") }
        }
        Section {
            TextField("Pautan Google Maps atau nama tempat", text: $input, axis: .vertical)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Tampal dari Google Maps") {
                let board = UIPasteboard.general
                if let s = board.string ?? board.url?.absoluteString { input = s }
            }
            Picker("Kenderaan", selection: $mode) {
                ForEach(TravelMode.allCases) { Text($0.title).tag($0) }
            }
        } header: { Text("Destinasi") } footer: {
            Text("Dalam Google Maps: buka tempat itu, tekan Share, kemudian Copy.")
        }
        Section {
            Button("Cari laluan") { session.prepare(input) }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        Section {
            Button("Uji band") { session.sendTest() }
        } footer: {
            Text("Notifikasi dihantar selepas 5 saat. Kunci telefon dan lihat band.")
        }
    }

    @ViewBuilder private func preview(_ plan: Plan) -> some View {
        Section {
            Text(plan.name).font(.headline)
            LabeledContent("Jarak", value: BandMessage.distance(plan.route.length))
            LabeledContent("Masa", value: Self.minutes(plan.route.duration))
            LabeledContent("Laluan daripada", value: plan.source.rawValue)
        } footer: {
            Text("Pastikan destinasi betul sebelum bergerak. Laluan Google tidak boleh dilukis pada peta Apple, jadi peta tidak dipaparkan.")
        }
        Section {
            Button("Mula") { session.start() }.bold()
            Button("Batal", role: .cancel) { session.stop() }
        }
    }

    @ViewBuilder private func live(_ plan: Plan) -> some View {
        if let p = session.progress {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(p.next.maneuver.arrow) \(BandMessage.distance(p.distanceToNext))")
                        .font(.system(size: 48, weight: .bold)).monospacedDigit()
                    Text(p.next.instruction).font(.title3)
                }
                LabeledContent("Baki", value: "\(BandMessage.distance(p.remaining)) · \(Self.minutes(p.remainingTime))")
                LabeledContent("Ke", value: plan.name)
                LabeledContent("Laluan daripada", value: plan.source.rawValue)
            }
        }
        if let m = session.lastMessage {
            Section("Terakhir dihantar ke band") {
                Text(m.title).bold()
                Text(m.body)
            }
        }
        Section { Button("Tamat", role: .destructive) { session.stop() } }
    }

    static func minutes(_ seconds: Double) -> String {
        let m = max(1, Int((seconds / 60).rounded()))
        return m < 60 ? "\(m) min" : "\(m / 60) jam \(m % 60) min"
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.arrowsKey) private var arrows = false
    @State private var key = GoogleKey.load() ?? ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Tunjuk simbol anak panah", isOn: $arrows)
                } footer: { Text("Matikan jika band memaparkan kotak kosong.") }
                Section {
                    SecureField("Kunci Google Routes API", text: $key)
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "-")
                        .textSelection(.enabled)
                } header: { Text("Laluan Google (pilihan)") } footer: {
                    Text("Kosong: laluan Apple Maps, percuma, dengan peta langsung. Diisi: laluan Google, tanpa peta. Google mungkin mengenakan caj, jadi hadkan kunci kepada Bundle ID ini dan tetapkan had kuota.")
                }
            }
            .navigationTitle("Tetapan")
            .toolbar {
                Button("Simpan") { if GoogleKey.save(key) { dismiss() } else { failed = true } }
            }
            .alert("Kunci tidak dapat disimpan", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }
}
