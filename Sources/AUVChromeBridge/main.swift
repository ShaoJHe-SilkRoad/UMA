import AUVChromeBridgeCore
import ClaudeBrowserBridgeProtocol
import Darwin
import Foundation

guard CommandLine.arguments.dropFirst().first == ChromeBridgeContract.extensionOrigin else {
    FileHandle.standardError.write(Data("Only AUV's own Chrome extension can start this.\n".utf8))
    exit(64)
}
ChromeBridgeProgram().run()
