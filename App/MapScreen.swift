import CoreLocation
import NavCore
import SwiftUI
import UIKit

/// Route preview, then live navigation, on one map. The panels sit beside the map rather than
/// over it, so Apple's required map labels stay visible.
struct MapScreen: View {
    @EnvironmentObject private var session: NavSession
    let plan: Plan
    let navigating: Bool

    @AppStorage("map3d") private var tilted = true
    @AppStorage("mapTraffic") private var traffic = true
    @State private var following = true

    var body: some View {
        VStack(spacing: 0) {
            if navigating { turnPanel } else { destinationPanel }
            RouteMap(plan: plan, fix: session.fix, travelled: travelled, navigating: navigating,
                     tilted: tilted, traffic: traffic, following: $following)
                .overlay(alignment: .topTrailing) { mapButtons }
            if navigating { tripPanel } else { startPanel }
        }
        .onAppear { keepAwake(navigating) }
        .onChange(of: navigating) { on in
            following = true
            keepAwake(on)
        }
        .onDisappear { keepAwake(false) }
    }

    private var travelled: Double {
        guard let p = session.progress, plan.route.length > 0 else { return 0 }
        return 1 - p.remaining / plan.route.length
    }

    // MARK: Panels

    @ViewBuilder private var turnPanel: some View {
        HStack(spacing: 16) {
            if session.rerouting {
                ProgressView().controlSize(.large).tint(.white)
                VStack(alignment: .leading) {
                    Text("Tersasar").font(.title.bold())
                    Text("Mengira laluan baharu...")
                }
            } else if let p = session.progress {
                Image(systemName: p.next.maneuver.symbol)
                    .font(.system(size: 44, weight: .bold))
                    .frame(width: 60)
                    .accessibilityLabel(p.next.maneuver.label)
                VStack(alignment: .leading, spacing: 2) {
                    Text(BandMessage.distance(p.distanceToNext)).font(.largeTitle.bold()).monospacedDigit()
                    Text(p.next.instruction).font(.headline).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, minHeight: 104)
        .background(Color(red: 0.04, green: 0.36, blue: 0.27).ignoresSafeArea(edges: .top))
    }

    private var destinationPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(plan.name).font(.headline).lineLimit(3)
            Text("Pastikan destinasi betul sebelum bergerak.").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private var tripPanel: some View {
        HStack {
            if let p = session.progress {
                stat(Date().addingTimeInterval(p.remainingTime).formatted(date: .omitted, time: .shortened), "Tiba")
                stat(BandMessage.distance(p.remaining), "Baki")
                stat("\(kmh)", "km/j")
            }
            Button("Tamat", role: .destructive) { session.stop() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private var startPanel: some View {
        HStack {
            stat(BandMessage.distance(plan.route.length), "Jarak")
            stat(ContentView.minutes(plan.route.duration), "Masa")
            Button("Batal", role: .cancel) { session.stop() }.buttonStyle(.bordered)
            Button("Mula") { session.start() }.buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Map buttons

    private var mapButtons: some View {
        VStack(spacing: 10) {
            mapButton("car.2.fill", "Trafik", on: traffic) { traffic.toggle() }
            if navigating {
                mapButton("view.3d", "Paparan 3D", on: tilted) { tilted.toggle() }
                if !following {
                    mapButton("location.fill", "Kembali ke kedudukan saya", on: true) { following = true }
                }
            }
        }
        .padding(12)
        .padding(.top, 58)   // leaves room for the compass
    }

    private func mapButton(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
                .frame(width: 46, height: 46)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var kmh: Int { Int((max(0, session.fix?.speed ?? 0) * 3.6).rounded()) }

    /// The screen stays on while the map is in use. Locking the phone by hand still works.
    private func keepAwake(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on }
}

extension Maneuver {
    var symbol: String {
        switch self {
        case .straight: return "arrow.up"
        case .slightLeft: return "arrow.up.left"
        case .left, .sharpLeft: return "arrow.turn.up.left"
        case .slightRight: return "arrow.up.right"
        case .right, .sharpRight: return "arrow.turn.up.right"
        case .uTurn: return "arrow.uturn.right"        // traffic keeps left in Malaysia
        case .roundabout: return "arrow.clockwise.circle"
        case .merge: return "arrow.triangle.merge"
        case .arrive: return "mappin.circle.fill"
        }
    }
}
