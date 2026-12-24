import AUVChromeBridgeCore
import ClaudeBrowserBridgeProtocol
import Darwin
import Foundation

guard let source = ChromeBridgeContract.source(ofOrigin: CommandLine.arguments.dropFirst().first) else {
    FileHandle.standardError.write(Data("Only AUV's own Chrome extension can start this.\n".utf8))
    exit(64)
}
ChromeBridgeProgram(source: source).run()
