import Foundation
import GRDB
import Darwin

public enum BrightLightsChatSnapshot {
  public static func write(from database: any DatabaseReader, to destination: URL,
    fileManager: FileManager = .default) throws {
    let directory = destination.deletingLastPathComponent()
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    let temporary = directory.appendingPathComponent(".chat-snapshot-\(UUID().uuidString).sqlite")
    do {
      try database.unsafeRead { db in
        try db.execute(sql: "VACUUM main INTO ?", arguments: [temporary.path])
      }
      let copy = try DatabaseQueue(path: temporary.path)
      try copy.writeWithoutTransaction { db in
        if try db.tableExists("placeImages") {
          try db.execute(sql: "DELETE FROM \"placeImages\"")
        }
        try db.execute(sql: "VACUUM")
      }
      if fileManager.fileExists(atPath: destination.path) {
        guard Darwin.rename(temporary.path, destination.path) == 0 else {
          throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
      } else {
        try fileManager.moveItem(at: temporary, to: destination)
      }
    } catch {
      try? fileManager.removeItem(at: temporary)
      throw error
    }
  }
}
