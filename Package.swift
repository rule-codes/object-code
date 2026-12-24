// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "object-code",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "Object Code", targets: ["Object Code"])
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/apple-mach-o", branch: "main"),
        .package(url: "https://github.com/rule-codes/dwarf", branch: "main"),
        .package(url: "https://github.com/rule-codes/intel-sdm", branch: "main"),
        .package(url: "https://github.com/rule-codes/tis-elf", branch: "main"),
        .package(url: "https://github.com/rule-codes/standard-library-extensions", branch: "main"),
        .package(url: "https://github.com/rule-codes/product", branch: "main", traits: ["Macro"]),
    ],
    targets: [
        .target(
            name: "Object Code",
            dependencies: [
                .product(name: "Standard Library Extensions", package: "standard-library-extensions"),
                .product(name: "Apple Mach-O", package: "apple-mach-o"),
                .product(name: "DWARF", package: "dwarf"),
                .product(name: "Intel SDM", package: "intel-sdm"),
                .product(name: "TIS ELF", package: "tis-elf"),
                .product(name: "Product Macro", package: "product"),
            ]
        ),
        .testTarget(
            name: "Object Code Tests",
            dependencies: [
                .target(name: "Object Code"),
                .product(name: "DWARF", package: "dwarf"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets where ![.system, .binary, .plugin, .macro].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .strictMemorySafety(),
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
            .treatAllWarnings(as: .error),
        ]
}
