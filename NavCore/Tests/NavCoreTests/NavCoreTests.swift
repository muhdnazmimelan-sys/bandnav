import XCTest
@testable import NavCore

final class NavCoreTests: XCTestCase {
    // An L-shaped route near Muar: about 1.1 km north, then about 1.1 km east (a right turn).
    let start = Coord(2.0400, 102.5700)
    let corner = Coord(2.0500, 102.5700)
    let end = Coord(2.0500, 102.5800)

    func makeRoute() -> Route {
        Route(rawSteps: [
            RawStep(path: [start, corner], instruction: "Ke utara"),
            RawStep(path: [corner, end], instruction: "Belok kanan ke Jalan Sulaiman"),
        ], duration: 240)!
    }

    /// Rides the route at `speed`, one fix a second, and collects every event.
    func ride(_ engine: inout NavEngine, _ points: [Coord], speed: Double) -> [NavEvent] {
        var out: [NavEvent] = []
        for (a, b) in zip(points, points.dropFirst()) {
            let n = max(1, Int(Geo.distance(a, b) / speed))
            for i in 0...n {
                let t = Double(i) / Double(n)
                out += engine.update(Coord(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t),
                                     accuracy: 8, speed: speed)
            }
        }
        return out
    }

    func testDecodesGooglePolylineExample() {
        XCTAssertEqual(Geo.decodePolyline("_p~iF~ps|U_ulLnnqC_mqNvxq`@"),
                       [Coord(38.5, -120.2), Coord(40.7, -120.95), Coord(43.252, -126.453)])
    }

    func testRouteFindsTurnFromShape() {
        let r = makeRoute()
        XCTAssertEqual(r.steps.map(\.maneuver), [.right, .arrive])
        XCTAssertEqual(r.steps[0].at, 1112, accuracy: 3)
        XCTAssertEqual(r.path.count, 3)
    }

    func testAlignsInstructionsFromEitherConvention() {
        let atEnd = [RawStep(path: [start, corner], instruction: "Belok kanan"),
                     RawStep(path: [corner, end], instruction: "Tiba")]
        let atStart = [RawStep(path: [start, corner], instruction: "Mula"),
                       RawStep(path: [corner, end], instruction: "Belok kanan"),
                       RawStep(path: [end], instruction: "Tiba")]
        for raw in [atEnd, atStart] {
            let r = Route(rawSteps: RawStep.aligned(raw), duration: 240)!
            XCTAssertEqual(r.steps.map(\.instruction), ["Belok kanan", "Destinasi"])
            XCTAssertEqual(r.steps[0].at, 1112, accuracy: 3)
        }
    }

    func testAnnouncesEachStageOnceAndArrives() {
        var e = NavEngine(route: makeRoute())
        let events = ride(&e, [start, corner, end], speed: 14)
        let turns = events.compactMap { ev -> Double? in
            if case let .announce(s, d) = ev, s.maneuver == .right { return d }
            return nil
        }
        XCTAssertEqual(turns.count, 4)   // new step, 500, 200, now
        XCTAssertEqual(turns[1], 500, accuracy: 15)
        XCTAssertEqual(turns[2], 200, accuracy: 15)
        XCTAssertEqual(turns[3], 63, accuracy: 10)
        XCTAssertEqual(events.last, .arrived)
        XCTAssertFalse(events.contains(.offRoute))
        XCTAssertEqual(events.filter { $0 == .arrived }.count, 1)
    }

    func testStartingCloseToTurnGivesOneAlertNotThree() {
        var e = NavEngine(route: makeRoute())
        XCTAssertEqual(e.update(Coord(2.0491, 102.5700), accuracy: 8, speed: 5).count, 1)
        XCTAssertEqual(e.update(Coord(2.0491, 102.5700), accuracy: 8, speed: 5).count, 0)
    }

    func testOffRouteNeedsThreeFixes() {
        var e = NavEngine(route: makeRoute())
        _ = e.update(start, accuracy: 8, speed: 10)
        let away = Coord(2.0420, 102.5650)
        XCTAssertEqual(e.update(away, accuracy: 8, speed: 10), [])
        XCTAssertEqual(e.update(away, accuracy: 8, speed: 10), [])
        XCTAssertEqual(e.update(away, accuracy: 8, speed: 10), [.offRoute])
        XCTAssertEqual(e.update(away, accuracy: 8, speed: 10), [])
    }

    func testOneStrayFixIsIgnored() {
        var e = NavEngine(route: makeRoute())
        _ = e.update(start, accuracy: 8, speed: 10)
        for _ in 0..<5 {
            XCTAssertEqual(e.update(Coord(2.0420, 102.5650), accuracy: 8, speed: 10), [])
            XCTAssertFalse(e.update(Coord(2.0420, 102.5700), accuracy: 8, speed: 10).contains(.offRoute))
        }
    }

    func testMessages() {
        let s = Step(maneuver: .left, instruction: "Jalan Abdullah", at: 0)
        XCTAssertEqual(BandMessage.make(for: .announce(step: s, distance: 203), arrows: false).title, "KIRI 200 m")
        XCTAssertEqual(BandMessage.make(for: .announce(step: s, distance: 30), arrows: false).title, "KIRI SEKARANG")
        XCTAssertEqual(BandMessage.distance(1240), "1.2 km")
        XCTAssertEqual(BandMessage.distance(980), "1.0 km")
        XCTAssertEqual(BandMessage.distance(12_400), "12 km")
    }

    func testMapsLinks() {
        func p(_ s: String) -> Destination? { MapsLink.parse(URL(string: s)!) }
        XCTAssertEqual(p("https://www.google.com/maps/place/Masjid+Jamek/@2.05,102.56,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x1!8m2!3d2.0511!4d102.5602"),
                       .point(Coord(2.0511, 102.5602), name: "Masjid Jamek"))
        XCTAssertEqual(p("https://www.google.com/maps/search/?api=1&query=2.05%2C102.56"), .point(Coord(2.05, 102.56), name: nil))
        XCTAssertEqual(p("https://maps.google.com/?q=Jalan+Maharani,+Muar&ftid=0x0:0x1"), .text("Jalan Maharani, Muar"))
        XCTAssertEqual(p("https://www.google.com/maps/dir/Muar/Batu+Pahat/@1.9,102.7,11z"), .text("Batu Pahat"))
        XCTAssertNil(p("https://google.com.example.org/maps?q=1,2"))
        XCTAssertNil(p("https://maps.app.goo.gl/abc"))
        XCTAssertTrue(MapsLink.isShort(MapsLink.firstURL(in: "Kedai Kopi\nhttps://maps.app.goo.gl/abc?g_st=ic")!))
    }
}
