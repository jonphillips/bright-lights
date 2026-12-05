import BrightLightsSchema
import Foundation

public enum BLPlacesLabelCheck {
  public struct MatchedLabel: Equatable, Encodable, Sendable {
    public var facet: String?
    public var label: String
  }

  public struct NewLabel: Equatable, Encodable, Sendable {
    public var facet: String?
    public var label: String
    public var did_you_mean: String?
  }

  public struct Result: Equatable, Encodable, Sendable {
    public var matched: [MatchedLabel]
    public var new: [NewLabel]
  }

  public enum CheckError: Error, Equatable, LocalizedError, Sendable {
    case unknownFacet(place: Int, facet: String)
    public var errorDescription: String? {
      switch self {
      case let .unknownFacet(place, facet): "Place \(place) uses unknown facet \(facet). Call get_vocabulary and use one of its facets."
      }
    }
  }

  public static func check(_ contract: BLPlacesContract, vocabulary: PlaceVocabulary) throws -> Result {
    var matched: [MatchedLabel] = []
    var new: [NewLabel] = []
    var seenMatched = Set<String>()
    var seenNew = Set<String>()

    for (placeIndex, place) in contract.places.enumerated() {
      for requested in place.labels {
        let facet: PlaceVocabulary.Facet?
        if let requestedFacet = requested.facet {
          if let found = vocabulary.facets.first(where: {
            PlaceLabel.normalized($0.name) == PlaceLabel.normalized(requestedFacet)
          }) {
            facet = found
          } else if vocabulary.facets.isEmpty, vocabulary.looseLabels.isEmpty {
            // No readable vocabulary means the chat's label check is advisory and cannot reject staging.
            facet = nil
          } else {
            throw CheckError.unknownFacet(place: placeIndex + 1, facet: requestedFacet)
          }
        } else {
          facet = nil
        }
        let candidates = facet?.labels ?? vocabulary.looseLabels
        let matchedLabel = candidates.first {
          PlaceLabel.normalized($0.name) == PlaceLabel.normalized(requested.label)
        }
        let facetKey = facet?.id.uuidString ?? requested.facet.map(PlaceLabel.normalized) ?? "loose"
        let key = "\(facetKey)|\(PlaceLabel.normalized(matchedLabel?.name ?? requested.label))"
        if let matchedLabel {
          if seenMatched.insert(key).inserted {
            matched.append(MatchedLabel(facet: facet?.name, label: matchedLabel.name))
          }
        } else if seenNew.insert(key).inserted {
          let closestID = LabelSuggestions.closestLabelID(to: requested.label, in: candidates)
          let closestName = closestID.flatMap { id in candidates.first(where: { $0.id == id })?.name }
          new.append(NewLabel(facet: facet?.name ?? requested.facet, label: requested.label, did_you_mean: closestName))
        }
      }
    }
    return Result(matched: matched, new: new)
  }
}
