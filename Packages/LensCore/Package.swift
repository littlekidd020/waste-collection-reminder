// swift-tools-version: 5.9
import PackageDescription

// LensCore: everything behind the Sort tab that is not interface. The catalogue of household
// things, the rules that turn a thing into a bin for one household, recognition, cut-outs and the
// log of sorted things. It builds and tests on the Mac (`swift test`), where Vision and Core ML
// run natively, and the app links it for iOS.
let package = Package(
    name: "LensCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LensCore", targets: ["LensCore"])
    ],
    targets: [
        // `Model/` is copied as it is: the compiled Core ML model must not be compiled again by SwiftPM or Xcode.
        .target(name: "LensCore", path: "Sources/LensCore", resources: [.process("Resources"), .copy("Model")]),
        // Mac only: the self-test and the accuracy scorer. The app never links it.
        .executableTarget(name: "lens-eval", dependencies: ["LensCore"], path: "Sources/lens-eval"),
        .testTarget(name: "LensCoreTests", dependencies: ["LensCore"], path: "Tests/LensCoreTests")
    ]
)
