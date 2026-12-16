// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "RivoType",
  platforms: [.macOS(.v14)],
  dependencies: [
    // The same ONNX Runtime package Rivo Note gets through flutter_onnxruntime.
    .package(url: "https://github.com/masicai/onnxruntime-swift-package-manager", exact: "1.28.1")
  ],
  targets: [
    .binaryTarget(
      name: "llama",
      url: "https://github.com/ggml-org/llama.cpp/releases/download/b13358/llama-b13358-xcframework.zip",
      checksum: "ca2643e2a609d0d91f2424dbc3c530dd8b8efa7ec1c26d20390cad6b950797cb"
    ),
    .executableTarget(
      name: "RivoType",
      dependencies: [
        "llama",
        .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager"),
      ],
      linkerSettings: [
        .linkedFramework("CoreML"),
        .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
      ]
    ),
  ]
)
