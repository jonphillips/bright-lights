import BrightLightsPlaces
import BrightLightsSchema
import MapKit
import SwiftUI

/// The trip's map. Every pin is night blue, and a pin with a day names its weekday (ADR-0008 Amendment 6).
struct StayTripMapView: View {
  let pins: [StayTripMap.Pin]
  let days: [StayPlanDay]
  let apartment: Household.Apartment?
  let selectedPin: StayTripMap.Pin.Target?
  let selectedDay: Int?
  @Binding var camera: MapCameraPosition
  let select: (StayTripMap.Pin.Target) -> Void

  var body: some View {
    Map(position: $camera) {
      if let apartment {
        Annotation("The apartment", coordinate: CLLocationCoordinate2D(latitude: apartment.latitude,
          longitude: apartment.longitude), anchor: .bottom) {
          Image(systemName: "house.fill").padding(7).background(.regularMaterial, in: Circle())
        }.annotationTitles(.hidden)
      }
      ForEach(pins) { pin in
        Annotation(pin.title, coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)) {
          Button { select(pin.target) } label: {
            marker(pin)
              .opacity(selectedDay == nil || selectedDay == pin.dayIndex ? 1 : 0.35)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(pin.title)
          .accessibilityValue(accessibilityValue(pin))
        }.annotationTitles(.automatic)
      }
    }
  }

  @ViewBuilder private func marker(_ pin: StayTripMap.Pin) -> some View {
    let selected = selectedPin == pin.target
    if let code = pin.dayCode {
      Text(selectedDay == pin.dayIndex ? (pin.time ?? code) : code)
        .font(selected ? .subheadline.weight(.bold) : .caption.weight(.bold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.horizontal, selected ? 13 : 9)
        .padding(.vertical, selected ? 7 : 4)
        .background(Theme.night, in: Capsule())
        .overlay(Capsule().strokeBorder(.white, lineWidth: 1.5))
    } else {
      Circle().fill(Color.secondary)
        .frame(width: selected ? 24 : 18, height: selected ? 24 : 18)
        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
    }
  }

  private func accessibilityValue(_ pin: StayTripMap.Pin) -> String {
    guard let dayIndex = pin.dayIndex else { return pin.time ?? "" }
    let weekday = days[dayIndex].date.formatted(Date.FormatStyle(timeZone: Calendar.newYorkTimeZone).weekday(.wide))
    return [weekday, pin.time].compactMap { $0 }.joined(separator: ", ")
  }
}

private extension Calendar {
  static let newYorkTimeZone = TimeZone(identifier: "America/New_York")!
}
