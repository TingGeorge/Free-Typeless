// swift-tools-version: 6.2
import PackageDescription

var dependencies: [Package.Dependency] = []
var targets: [Target] = [
    .target(name: "DictationCore"),
    .testTarget(name: "DictationCoreTests", dependencies: ["DictationCore"])
]

#if os(macOS)
// The unit suite imports only DictationCore. Keep the app's inference library
// out of that build graph. Verify.command also tests the shipped executable.
if Context.environment["MELLOW_CORE_TESTS"] != "1" {
    dependencies.append(
        .package(url: "https://github.com/FluidInference/FluidAudio.git",
                 revision: "0e7a107c0926cc8d875bf0e46d91439af4415ac0", traits: [])
    )
    targets.append(.executableTarget(
        name: "Mellow",
        dependencies: ["DictationCore", .product(name: "FluidAudio", package: "FluidAudio")]
    ))
}
#endif

let package = Package(
    name: "Mellow", platforms: [.macOS(.v14)],
    dependencies: dependencies, targets: targets,
    swiftLanguageModes: [.v5]
)
