// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "C4",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
        .tvOS(.v18),
        .watchOS(.v11),
        .visionOS(.v2),
    ],
    products: [
        .library(name: "C4", targets: ["C4M"]),
    ],
    targets: [
        .target(name: "C4M"),
        .testTarget(
            name: "C4MTests",
            dependencies: ["C4M"],
            resources: [.copy("Vectors"), .copy("EpochSecondVector"), .copy("ChainVector"), .copy("DeepenVector"), .copy("LinkTargetVector"), .copy("BackslashNameVector"), .copy("DamagedLineVector"), .copy("UnicodeNameVector"), .copy("NameRuleVector"), .copy("NameEscapeVector"), .copy("SafeNameVector"), .copy("ChildlessDirVector"), .copy("SequenceNullSizeVector"), .copy("SequenceSizeVector"), .copy("RangeDataVector"), .copy("ChainBaseVector"), .copy("SubtractVector"), .copy("FolderTimeVector"), .copy("MergeVector"), .copy("ByReferenceVector"), .copy("ChangedFolderVector"), .copy("SiblingFoldVector"), .copy("RangeRoundtripVector"), .copy("RangeRoundtripUnfolded"), .copy("SequenceKeyVector"), .copy("LinkFoldVector"), .copy("LegacyCheckpointVector"), .copy("IDParseVector")]
        ),
    ]
)
