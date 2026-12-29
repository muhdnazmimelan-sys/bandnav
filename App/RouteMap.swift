import MapKit
import NavCore
import SwiftUI

/// Apple map that shows the route and follows the rider, turned to face the direction of travel.
struct RouteMap: UIViewRepresentable {
    let plan: Plan
    let fix: CLLocation?
    /// 0...1, how much of the route is behind the rider.
    let travelled: Double
    let navigating: Bool
    let tilted: Bool
    let traffic: Bool
    @Binding var following: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FittingMapView {
        let map = FittingMapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = true
        // Dragging or pinching means the rider wants to look around, so stop following.
        for gesture in [UIPanGestureRecognizer(), UIPinchGestureRecognizer()] {
            gesture.addTarget(context.coordinator, action: #selector(Coordinator.touched(_:)))
            gesture.delegate = context.coordinator
            map.addGestureRecognizer(gesture)
        }
        return map
    }

    func updateUIView(_ map: FittingMapView, context: Context) {
        let c = context.coordinator
        c.onTouch = { if following { following = false } }

        if c.traffic != traffic {
            c.traffic = traffic
            let style = MKStandardMapConfiguration(elevationStyle: .realistic)
            style.showsTraffic = traffic
            map.preferredConfiguration = style
        }
        if c.planID != plan.id {
            c.planID = plan.id
            c.show(plan, on: map)
        }
        c.setTravelled(travelled)

        guard navigating else {
            if c.fittedID != plan.id {
                c.fittedID = plan.id
                map.fit(c.bounds)
            }
            return
        }
        // Nothing to draw while the phone is locked; the next fix after unlocking catches up.
        guard following, let fix, UIApplication.shared.applicationState == .active else {
            c.lastCamera = nil
            return
        }
        let key = Coordinator.CameraKey(time: fix.timestamp, tilted: tilted, plan: plan.id)
        guard key != c.lastCamera else { return }
        let first = c.lastCamera == nil
        c.lastCamera = key
        c.follow(fix, on: map, tilted: tilted, animated: !first)
    }

    static func dismantleUIView(_ map: FittingMapView, coordinator: Coordinator) {
        map.delegate = nil
        map.showsUserLocation = false
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        struct CameraKey: Equatable { let time: Date; let tilted: Bool; let plan: UUID }

        var onTouch: () -> Void = {}
        var planID: UUID?
        var fittedID: UUID?
        var traffic: Bool?
        var lastCamera: CameraKey?
        private(set) var bounds = MKMapRect.null
        private var line: MKPolyline?
        private var lineRenderer: MKPolylineRenderer?
        private var travelled = 0.0
        private var heading = 0.0

        @objc func touched(_ g: UIGestureRecognizer) {
            if g.state == .began { onTouch() }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func show(_ plan: Plan, on map: MKMapView) {
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations.filter { !($0 is MKUserLocation) })
            let path = plan.route.path
            let coords = path.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
            // Two copies: a grey one that stays, and a blue one that shrinks as you travel.
            let base = MKPolyline(coordinates: coords, count: coords.count)
            let route = MKPolyline(coordinates: coords, count: coords.count)
            line = route
            lineRenderer = nil
            travelled = 0
            bounds = route.boundingMapRect
            heading = Geo.bearing(path[0], path[1])
            map.addOverlays([base, route], level: .aboveRoads)

            let pin = MKPointAnnotation()
            pin.coordinate = coords[coords.count - 1]
            pin.title = plan.name
            map.addAnnotation(pin)
        }

        func setTravelled(_ value: Double) {
            let v = max(0, min(1, value))
            guard abs(v - travelled) > 0.0002 else { return }
            travelled = v
            lineRenderer?.strokeStart = v
            lineRenderer?.setNeedsDisplay()
        }

        func follow(_ fix: CLLocation, on map: MKMapView, tilted: Bool, animated: Bool) {
            // At walking pace or standing still, GPS direction is random; keep the last good one.
            if fix.course >= 0 && fix.speed > 1 { heading = fix.course }
            let height = min(1_400, 450 + max(0, fix.speed) * 28)
            // Aim ahead of the rider so more of the road in front is visible.
            var centre = MKMapPoint(fix.coordinate)
            let ahead = height * 0.16 * MKMapPointsPerMeterAtLatitude(fix.coordinate.latitude)
            centre.x += sin(heading * .pi / 180) * ahead
            centre.y -= cos(heading * .pi / 180) * ahead
            map.setCamera(MKMapCamera(lookingAtCenter: centre.coordinate, fromDistance: height,
                                      pitch: tilted ? 55 : 0, heading: heading), animated: animated)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let shape = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: shape)
            r.lineCap = .round
            r.lineJoin = .round
            r.lineWidth = 9
            if shape === line {
                r.strokeColor = .systemBlue
                r.strokeStart = travelled
                lineRenderer = r
            } else {
                r.strokeColor = .systemGray
            }
            return r
        }
    }
}

/// A map can only zoom to fit once it has a size, which may be after the route arrives.
final class FittingMapView: MKMapView {
    private var pending: MKMapRect?

    func fit(_ rect: MKMapRect) {
        pending = rect
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let rect = pending, bounds.width > 0, bounds.height > 0 else { return }
        pending = nil
        // Wider on the right, so the map buttons never cover the destination pin.
        setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 60, left: 40, bottom: 50, right: 90), animated: false)
    }
}
