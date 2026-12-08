import BrightLightsPlaces
import BrightLightsSchema
import Foundation
import OpeningHoursKit
import SQLiteData
import SwiftUI

struct PlaceHoursDetailSection: View {
  let place: Place
  let readFromWebsiteAgain: () -> Void

  private var schedule: WeeklyHours? { place.hours?.hours }

  var body: some View {
    Section("Hours") {
      ForEach(Weekday.allCases, id: \.rawValue) { weekday in
        HStack {
          Text(weekday.label)
          Spacer()
          Text(schedule?[weekday].display ?? "—")
            .foregroundStyle(.secondary)
        }
      }
      if let hours = place.hours {
        if hours.source == .hand {
          Text("Edited by hand").font(.caption).foregroundStyle(.secondary)
        } else if let url = hours.sourceURL.flatMap(URL.init(string:)) {
          Link(PlaceSourceCaption.make(sourceURL: hours.sourceURL ?? url.absoluteString,
            at: hours.readAt, websiteURL: place.websiteURL), destination: url)
            .font(.caption)
        } else {
          Text(PlaceSourceCaption.make(sourceURL: hours.sourceURL ?? "", at: hours.readAt, websiteURL: place.websiteURL))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      NavigationLink("Edit hours") {
        PlaceHoursEditor(placeID: place.id, hours: schedule)
      }
      if place.hours?.source == .hand {
        Button("Read from website again", action: readFromWebsiteAgain)
      }
    }
  }
}

struct PlaceHoursEditor: View {
  @Environment(\.dismiss) private var dismiss
  @State private var model: PlaceHoursEditorModel

  init(placeID: UUID, hours: WeeklyHours?) {
    _model = State(wrappedValue: PlaceHoursEditorModel(placeID: placeID, hours: hours))
  }

  var body: some View {
    @Bindable var model = model
    Form {
      ForEach(model.days) { day in
        Section(day.weekday.label) {
          Picker("Day", selection: Binding(
            get: { model.status(for: day.weekday) },
            set: { model.setStatus($0, for: day.weekday) }
          )) {
            ForEach(PlaceHoursDayStatus.allCases) { status in
              Text(status.title).tag(status)
            }
          }
          if day.status == .open {
            ForEach(day.periods) { period in
              EditableHoursPeriodFields(
                period: period,
                mealChanged: { model.setMeal($0, periodID: period.id, on: day.weekday) },
                openingTimeChanged: { model.setTime($0, isOpening: true, periodID: period.id, on: day.weekday) },
                closingTimeChanged: { model.setTime($0, isOpening: false, periodID: period.id, on: day.weekday) },
                remove: { model.removePeriod(period.id, from: day.weekday) }
              )
            }
            Button("Add period", systemImage: "plus") { model.addPeriod(to: day.weekday) }
          }
        }
      }
    }
    .navigationTitle("Edit hours")
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") { Task { if await model.save() { dismiss() } } }
          .disabled(model.hasInvalidPeriods)
      }
    }
    .alert("Couldn't save hours", isPresented: Binding(
      get: { model.errorMessage != nil },
      set: { if !$0 { model.clearError() } }
    )) {
      Button("OK", role: .cancel) { model.clearError() }
    } message: { Text(model.errorMessage ?? "") }
  }
}

private struct EditableHoursPeriodFields: View {
  let period: EditableHoursPeriod
  let mealChanged: @MainActor @Sendable (OpeningHoursKit.Meal?) -> Void
  let openingTimeChanged: @MainActor @Sendable (String) -> Void
  let closingTimeChanged: @MainActor @Sendable (String) -> Void
  let remove: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 5) {
        Text("Meal").font(.caption).foregroundStyle(.secondary)
        Picker("Meal", selection: Binding<OpeningHoursKit.Meal?>(
          get: { period.meal },
          set: mealChanged
        )) {
          Text("None").tag(OpeningHoursKit.Meal?.none)
          ForEach(OpeningHoursKit.Meal.allCases, id: \.rawValue) { meal in
            Text(meal.label).tag(Optional(meal))
          }
        }
        .labelsHidden()
      }
      HStack {
        StackedHourTextField(title: "Opens", text: period.openingTime, changed: openingTimeChanged)
        StackedHourTextField(title: "Closes", text: period.closingTime, changed: closingTimeChanged)
      }
      if let message = period.validationMessage {
        Text(message).font(.caption).foregroundStyle(.red)
      }
      Button("Remove period", systemImage: "minus.circle", role: .destructive, action: remove)
        .font(.caption)
    }
    .padding(.vertical, 4)
  }
}

private struct StackedHourTextField: View {
  let title: String
  let text: String
  let changed: @MainActor @Sendable (String) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      TextField("HH:mm", text: Binding(get: { text }, set: changed))
        .accessibilityLabel(title)
    }
  }
}
