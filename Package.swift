// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ReceiptTodo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ReceiptTodo",
            path: "Sources/ReceiptTodo"
        )
    ]
)
