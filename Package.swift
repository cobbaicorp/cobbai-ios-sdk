// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CobbaiChat",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(name: "CobbaiChat", targets: ["CobbaiChat"]),
    ],
    targets: [
        .target(
            name: "CobbaiChat",
            dependencies: ["CobbaiChatHooks"],
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        .target(name: "CobbaiChatHooks"),
    ],
    swiftLanguageModes: [.v6]
)
