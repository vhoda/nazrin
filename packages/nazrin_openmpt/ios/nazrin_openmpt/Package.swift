// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "nazrin_openmpt",
    platforms: [
        .iOS("15.0"),
    ],
    products: [
        .library(name: "nazrin-openmpt", targets: ["nazrin_openmpt"]),
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
    ],
    targets: [
        .target(
            name: "openmpt",
            path: "Vendor/src",
            exclude: [
                "libopenmpt/libopenmpt_test",
            ],
            publicHeadersPath: "libopenmpt",
            cSettings: [
                .define("LIBOPENMPT_BUILD"),
                .define("MPT_WITH_ZLIB"),
                .define("NDEBUG"),
                .headerSearchPath("."),
                .headerSearchPath("common"),
                .headerSearchPath("src"),
            ],
            cxxSettings: [
                .define("LIBOPENMPT_BUILD"),
                .define("MPT_WITH_ZLIB"),
                .define("NDEBUG"),
                .headerSearchPath("."),
                .headerSearchPath("common"),
                .headerSearchPath("src"),
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("c++"),
            ]
        ),
        .target(
            name: "nazrin_openmpt",
            dependencies: [
                "openmpt",
                .product(name: "FlutterFramework", package: "FlutterFramework"),
            ],
            path: "Sources/nazrin_openmpt"
        ),
    ],
    cxxLanguageStandard: .cxx17
)
