import Foundation

public enum PlaceMapFraming {
  public struct Region: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var latitudeDelta: Double
    public var longitudeDelta: Double
  }

  public static func fitted(_ region: Region, width: Double, height: Double) -> Region {
    guard width > 0, height > 0 else { return region }
    let scale = cos(region.latitude * .pi / 180)
    var fitted = region
    fitted.latitudeDelta = max(region.latitudeDelta, region.longitudeDelta * scale * height / width)
    fitted.longitudeDelta = max(region.longitudeDelta, region.latitudeDelta / scale * width / height)
    return fitted
  }

  public static func region(latitudes: [Double], longitudes: [Double]) -> Region? {
    guard latitudes.count == longitudes.count,
      let south = latitudes.min(), let north = latitudes.max(),
      let west = longitudes.min(), let east = longitudes.max()
    else { return nil }
    return Region(latitude: (south + north) / 2, longitude: (west + east) / 2,
      latitudeDelta: max(0.006, (north - south) * 1.3),
      longitudeDelta: max(0.006, (east - west) * 1.3))
  }
}
