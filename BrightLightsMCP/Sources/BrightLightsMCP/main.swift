import ChatAccessKit
import Darwin
import Foundation
import BrightLightsMCPServer
import MCPServerKit

@main
enum BrightLightsMCP {
  static func main() async {
    ChatAccessHelperProcess.enableDatalessMaterialization()
    do {
      let isDevelopment = try ChatAccessHelperFolder.isDevelopment(arguments: CommandLine.arguments)
      await BrightLightsMCPServer.make(isDevelopment: isDevelopment).run()
    } catch {
      FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
      exit(EXIT_FAILURE)
    }
  }
}
