// swift-tools-version: 5.8
import PackageDescription
let package = Package(name: "MarkNote", platforms: [.macOS(.v13)], products: [.executable(name: "MarkNote", targets: ["MarkNote"])], targets: [.systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"), .executableTarget(name: "MarkNote", dependencies: ["CSQLite"], resources: [.copy("Resources/MarkNote.icns"), .copy("Resources/editor.html"), .copy("Resources/json-tool.html"), .copy("Resources/flow-tool.html"), .copy("Resources/THIRD_PARTY_NOTICES.txt")]), .testTarget(name: "MarkNoteTests", dependencies: ["MarkNote"])])
