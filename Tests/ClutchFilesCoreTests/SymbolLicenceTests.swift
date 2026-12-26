import AppKit
import XCTest
@testable import ClutchFilesCore

/// Apple reserves some SF Symbols for its own features (AirPlay, Markup, FaceTime…), so the wheels can't use them.
final class SymbolLicenceTests: XCTestCase {
    private static let reservedPrefixes = ["airplay", "pencil.tip", "video", "faceid", "touchid", "icloud", "message"]

    private var wheelSymbols: [String] {
        ImageTool.allCases.map(\.symbolName) + FileAction.allCases.map(\.symbolName)
    }

    func test_wheelsUseNoSymbolReservedByApple() {
        for name in wheelSymbols {
            XCTAssertFalse(Self.reservedPrefixes.contains { name.hasPrefix($0) }, "\(name) is reserved by Apple")
        }
    }

    func test_everyWheelSymbolExists() {
        for name in wheelSymbols {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), "\(name) is not a symbol")
        }
    }
}
