import BrightLightsPlaces
import Testing

@Suite struct PlacePageDetailsTests {
  @Test func readsStructuredRestaurantBeforeOpenGraphAndTitle() {
    let html = """
      <html><head>
      <title>Invented Cafe | Welcome</title>
      <meta property="og:title" content="Invented Cafe Open Graph">
      <script type="application/ld+json">
      {"@context":"https://schema.org","@type":"Restaurant","name":"Invented Cafe",
       "address":{"@type":"PostalAddress","streetAddress":"123 Example Avenue",
       "addressLocality":"Brooklyn","addressRegion":"NY","postalCode":"11211"}}
      </script>
      </head></html>
      """

    #expect(PlacePageDetails.read(from: html) == PlacePageDetails(
      name: "Invented Cafe", address: "123 Example Avenue, Brooklyn, NY, 11211"
    ))
  }

  @Test func readsOpenGraphBeforeDocumentTitle() {
    let html = """
      <html><head><title>Invented Bar article</title>
      <meta property="og:title" content="Invented Bar">
      <meta property="og:street-address" content="5 Fictional Street">
      <meta property="og:locality" content="Brooklyn">
      </head></html>
      """

    #expect(PlacePageDetails.read(from: html) == PlacePageDetails(
      name: "Invented Bar", address: "5 Fictional Street, Brooklyn"
    ))
  }

  @Test func fallsBackToDocumentTitle() {
    #expect(PlacePageDetails.read(from: "<html><title>Invented Theater</title></html>") == PlacePageDetails(
      name: "Invented Theater"
    ))
  }
}
