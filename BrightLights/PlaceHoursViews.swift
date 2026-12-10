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
          Text(PlaceHoursText.display(schedule?[weekday] ?? .unknown))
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
      ForEach(model.rules) { rule in
        // One control per row: a Form row holding a default-style Button fires it on a tap anywhere in the row.
        Section {
          StackedFormField(title: "Days") {
            HStack(spacing: 0) {
              ForEach(Weekday.allCases, id: \.rawValue) { weekday in
                Button {
                  model.setDay(weekday, in: rule.id, isSelected: !rule.weekdays.contains(weekday))
                } label: {
                  Text(String(weekday.shortLabel.prefix(1)))
                }
                .buttonStyle(.bordered)
                .tint(rule.weekdays.contains(weekday) ? Color.accentColor : Color.secondary)
                .accessibilityLabel(weekday.label)
                .accessibilityAddTraits(rule.weekdays.contains(weekday) ? .isSelected : [])
              }
            }
          }
          StackedFormField(title: "Meal") {
            Picker("Meal", selection: Binding<OpeningHoursKit.Meal?>(
              get: { rule.meal }, set: { model.setMeal($0, for: rule.id) }
            )) {
              Text("None").tag(OpeningHoursKit.Meal?.none)
              ForEach(OpeningHoursKit.Meal.allCases, id: \.rawValue) { meal in
                Text(meal.label).tag(Optional(meal))
              }
            }
            .labelsHidden()
          }
          Toggle("Times", isOn: Binding(
            get: { rule.timesEnabled }, set: { model.setHasTimes($0, for: rule.id) }
          ))
          if rule.timesEnabled {
            HStack {
              if let opening = model.timeDate(for: rule, isOpening: true) {
                StackedFormField(title: "Opens") {
                  DatePicker("Opens", selection: Binding(
                    get: { opening },
                    set: { model.setTime($0, isOpening: true, for: rule.id) }
                  ), displayedComponents: .hourAndMinute)
                  .labelsHidden()
                }
              } else {
                StackedFormField(title: "Opens") {
                  Button("Set") { model.setTimeToNextQuarterHour(isOpening: true, for: rule.id) }
                    .buttonStyle(.bordered)
                }
              }
              if let closing = model.timeDate(for: rule, isOpening: false) {
                StackedFormField(title: "Closes") {
                  DatePicker("Closes", selection: Binding(
                    get: { closing },
                    set: { model.setTime($0, isOpening: false, for: rule.id) }
                  ), displayedComponents: .hourAndMinute)
                  .labelsHidden()
                  if let close = rule.interval?.close, close >= 24 * 60 {
                    Text("Next day").font(.caption).foregroundStyle(.secondary)
                  }
                }
              } else {
                StackedFormField(title: "Closes") {
                  Button("Set") { model.setTimeToNextQuarterHour(isOpening: false, for: rule.id) }
                    .buttonStyle(.bordered)
                }
              }
            }
          }
          if let caption = model.overlapsCaption(for: rule) {
            Text(caption).font(.caption).foregroundStyle(.secondary)
          }
          HStack {
            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateRule(rule.id) }
            Spacer()
            Button("Remove", systemImage: "minus.circle", role: .destructive) { model.removeRule(rule.id) }
          }
          .buttonStyle(.borderless)
        } header: {
          Text(rule.meal?.label ?? "Hours")
            .contextMenu {
              Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateRule(rule.id) }
            }
        }
      }
      Section {
        Button("Add hours", systemImage: "plus") { model.addRule() }
      }
      if !model.uncoveredDays.isEmpty {
        Section("Other days") {
          ForEach(Weekday.allCases.filter { model.uncoveredDays[$0] != nil }, id: \.rawValue) { weekday in
            StackedFormField(title: weekday.label) {
              Picker(weekday.label, selection: Binding(
                get: { model.uncoveredDays[weekday] ?? .unknown },
                set: { model.setUncoveredStatus($0, for: weekday) }
              )) {
                Text("Closed").tag(PlaceHoursDayStatus.closed)
                Text("Unknown").tag(PlaceHoursDayStatus.unknown)
              }
              .labelsHidden()
            }
          }
        }
      }
      if let reason = model.saveDisabledReason {
        Text(reason).font(.caption).foregroundStyle(.secondary)
      }
    }
    .navigationTitle("Edit hours")
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save") { Task { if await model.save() { dismiss() } } }
          .disabled(!model.canSave)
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

private struct StackedFormField<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
