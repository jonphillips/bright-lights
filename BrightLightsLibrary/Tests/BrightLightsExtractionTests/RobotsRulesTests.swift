import BrightLightsExtraction
import Foundation
import Testing

@Suite
struct RobotsRulesTests {
  @Test func commentedOutRulesDoNotDisallowPaths() {
    let rules = RobotsRules(text: """
      # See http://www.robotstxt.org/norobots.html for documentation on how to use the robots.txt file
      #
      # To ban all spiders from the entire site uncomment the next two lines:
      # User-Agent: *
      # Disallow: /
      """)

    #expect(rules.disallowedPaths.isEmpty)
    #expect(rules.allows(URL(string: "https://res.cloudinary.com/demo/image/upload/photo.jpg")!))
  }

  @Test func trailingCommentKeepsTheDirectiveBeforeIt() {
    let rules = RobotsRules(text: """
      User-agent: *
      Disallow: /a # note
      """)

    #expect(!rules.allows(URL(string: "https://example.com/a")!))
    #expect(rules.allows(URL(string: "https://example.com/b")!))
  }
}
