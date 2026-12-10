import BrightLightsPlaces
import BrightLightsSchema
import Dependencies
import DependenciesTestSupport
import Foundation
import OpeningHoursKit
import Testing

@Suite(.dependencies { $0.uuid = .incrementing }) @MainActor struct PlaceHoursEditorModelTests {
  @Test func addingRuleAndSelectingMealFillsOnlyWhenTimesAreOn() {
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    model.addRule()
    let ruleID = model.rules[0].id
    model.setMeal(.dinner, for: ruleID)
    #expect(model.rules[0].interval == nil)
    model.setHasTimes(true, for: ruleID)
    #expect(model.rules[0].interval == Meal.dinner.window)
    model.setHasTimes(false, for: ruleID)
    #expect(model.rules[0].times == .off)
    model.setHasTimes(true, for: ruleID)
    #expect(model.rules[0].interval == Meal.dinner.window)
    let edited = OpenInterval(open: 18 * 60, close: 23 * 60)
    model.setTime(date(hour: 18), isOpening: true, for: ruleID)
    model.setTime(date(hour: 23), isOpening: false, for: ruleID)
    #expect(model.rules[0].interval == edited)
    model.setMeal(.lunch, for: ruleID)
    #expect(model.rules[0].interval == edited)
  }

  @Test func timesWithoutAMealRequireBothClockValuesBeforeSave() {
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    model.addRule()
    let ruleID = model.rules[0].id
    model.setDay(.tuesday, in: ruleID, isSelected: true)
    model.setHasTimes(true, for: ruleID)
    #expect(!model.canSave)
    #expect(model.timeDate(for: model.rules[0], isOpening: true) == nil)
    #expect(model.timeDate(for: model.rules[0], isOpening: false) == nil)
    model.setTime(date(hour: 9), isOpening: true, for: ruleID)
    #expect(!model.canSave)
    #expect(model.timeDate(for: model.rules[0], isOpening: false) == nil)
    model.setTime(date(hour: 17), isOpening: false, for: ruleID)
    #expect(model.canSave)
    #expect(model.rules[0].interval == OpenInterval(open: 9 * 60, close: 17 * 60))
  }

  @Test func setButtonUsesNextQuarterHourAndLeavesOtherEndUnset() {
    let now = date(hour: 11, minute: 7)
    withDependencies {
      $0.date.now = now
    } operation: {
      let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
      model.addRule()
      let ruleID = model.rules[0].id
      model.setDay(.tuesday, in: ruleID, isSelected: true)
      model.setHasTimes(true, for: ruleID)
      model.setTimeToNextQuarterHour(isOpening: true, for: ruleID)
      #expect(model.rules[0].times == .unset(opens: 11 * 60 + 15, closes: nil))
      #expect(model.timeDate(for: model.rules[0], isOpening: false) == nil)
      #expect(!model.canSave)
      model.setTime(date(hour: 17, minute: 0), isOpening: false, for: ruleID)
      #expect(model.rules[0].times == .set(OpenInterval(open: 11 * 60 + 15, close: 17 * 60)))
      #expect(model.canSave)
    }
  }

  @Test func duplicateStartsWithoutDaysAndSaveReasonsNameMissingInputs() {
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    model.addRule()
    let original = model.rules[0]
    model.setMeal(.dinner, for: original.id)
    model.setHasTimes(true, for: original.id)
    model.duplicateRule(original.id)
    #expect(model.rules.count == 2)
    #expect(model.rules[1].weekdays.isEmpty)
    #expect(model.saveDisabledReason == "Choose at least one day for each rule.")
    model.setDay(.tuesday, in: model.rules[0].id, isSelected: true)
    model.setDay(.wednesday, in: model.rules[1].id, isSelected: true)
    #expect(model.canSave)
    model.setHasTimes(false, for: model.rules[1].id)
    model.setMeal(nil, for: model.rules[1].id)
    #expect(model.canSave)
  }

  @Test func tickingDayRemovesItFromOtherDaysAndUntickingRestoresClosed() {
    var hours = WeeklyHours.unknown
    hours[.monday] = .closed
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: hours)
    model.addRule()
    let id = model.rules[0].id
    model.setDay(.monday, in: id, isSelected: true)
    #expect(model.uncoveredDays[.monday] == nil)
    model.setDay(.monday, in: id, isSelected: false)
    #expect(model.uncoveredDays[.monday] == .closed)
  }

  @Test func duplicateAndOverlapCaptionKeepDifferentRulesDistinct() {
    var hours = WeeklyHours.unknown
    hours[.tuesday] = .open([
      ServicePeriod(meal: .lunch, interval: OpenInterval(open: 12 * 60, close: 16 * 60)),
      ServicePeriod(meal: .dinner, interval: OpenInterval(open: 15 * 60, close: 21 * 60)),
    ])
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: hours)
    #expect(model.rules.count == 2)
    #expect(model.rules.contains { model.overlapsCaption(for: $0) != nil })
  }

  @Test func overlapCaptionNamesTheOtherRuleAndADayTheyShare() {
    var hours = WeeklyHours.unknown
    let dinner = ServicePeriod(meal: .dinner, interval: OpenInterval(open: 17 * 60, close: 22 * 60))
    for day in Weekday.allCases { hours[day] = .open([dinner]) }
    hours[.tuesday] = .open([ServicePeriod(meal: .lunch, interval: OpenInterval(open: 12 * 60, close: 18 * 60)), dinner])
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: hours)
    let dinnerRule = model.rules.first { $0.meal == .dinner }
    let lunchRule = model.rules.first { $0.meal == .lunch }
    #expect(dinnerRule.flatMap { model.overlapsCaption(for: $0) } == "Overlaps Lunch on Tue.")
    #expect(lunchRule.flatMap { model.overlapsCaption(for: $0) } == "Overlaps Dinner on Tue.")
  }

  @Test func timesOnWithATimeMissingSaysWhichInputsAreMissing() {
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    model.addRule()
    let ruleID = model.rules[0].id
    model.setDay(.tuesday, in: ruleID, isSelected: true)
    model.setHasTimes(true, for: ruleID)
    #expect(model.saveDisabledReason == "Set both Opens and Closes, or turn Times off.")
  }

  @Test func everyDayUnknownHasNoRulesAndSavesNothing() {
    let model = PlaceHoursEditorModel(placeID: UUID(), hours: nil)
    #expect(model.rules.isEmpty)
    #expect(model.uncoveredDays.count == 7)
    #expect(model.uncoveredDays.values.allSatisfy { $0 == .unknown })
    #expect(model.scheduleToSave() == nil)
  }

  private func date(hour: Int, minute: Int = 0) -> Date {
    var components = DateComponents()
    components.year = 2026
    components.month = 12
    components.day = 10
    components.hour = hour
    components.minute = minute
    return Calendar(identifier: .gregorian).date(from: components)!
  }
}
