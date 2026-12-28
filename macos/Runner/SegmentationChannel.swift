import Cocoa
import FlutterMacOS
import Vision

/// The `segmentation` channel: finds the object at tapped points with Vision's
/// iterative segmentation, on this Mac. Needs macOS 27.
///
/// The Dart side is `MethodChannelSegmentationEngine`.
final class SegmentationChannel {
  private static let name = "com.staler2019.epud_image_extractor/segmentation"
  private static let maxSide = 2048
  private static let maxPoints = 32

  private struct Point {
    let x: Double
    let y: Double
    let include: Bool
  }

  private struct Mask {
    let values: Data
    let width: Int
    let height: Int
  }

  private let channel: FlutterMethodChannel

  /// The picture points refer to, between `load` and `release`.
  private var picture: CGImage?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: Self.name, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard #available(macOS 27.0, *) else {
      result(call.method == "isSupported" ? false : FlutterMethodNotImplemented)
      return
    }
    switch call.method {
    case "isSupported":
      result(true)
    case "load":
      guard let picture = Self.picture(from: call.arguments) else {
        result(FlutterError(code: "BAD_PICTURE", message: "Invalid picture", details: nil))
        return
      }
      self.picture = picture
      result(nil)
    case "segment":
      guard let picture else {
        result(FlutterError(code: "NO_PICTURE", message: "No picture loaded", details: nil))
        return
      }
      guard let points = Self.points(from: call.arguments) else {
        result(FlutterError(code: "BAD_POINTS", message: "Invalid points", details: nil))
        return
      }
      Task.detached(priority: .userInitiated) {
        let answer: Any?
        do {
          answer = try await Self.segment(picture, points).map {
            [
              "width": $0.width,
              "height": $0.height,
              "mask": FlutterStandardTypedData(bytes: $0.values),
            ] as [String: Any]
          }
        } catch {
          answer = FlutterError(
            code: "SEGMENTATION_FAILED", message: error.localizedDescription, details: nil)
        }
        await MainActor.run { result(answer) }
      }
    case "release":
      picture = nil
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Input

  /// The RGBA pixels of a `load` call, or nil unless their count fits the size.
  private static func picture(from arguments: Any?) -> CGImage? {
    guard let arguments = arguments as? [String: Any],
      let rgba = (arguments["rgba"] as? FlutterStandardTypedData)?.data,
      let width = arguments["width"] as? Int,
      let height = arguments["height"] as? Int,
      (1...maxSide).contains(width),
      (1...maxSide).contains(height),
      rgba.count == width * height * 4,
      let provider = CGDataProvider(data: rgba as CFData),
      let sRGB = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    return CGImage(
      width: width,
      height: height,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: width * 4,
      space: sRGB,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: provider,
      decode: nil,
      shouldInterpolate: false,
      intent: .defaultIntent)
  }

  /// The points of a `segment` call, or nil unless each lies on the picture and
  /// one is included.
  private static func points(from arguments: Any?) -> [Point]? {
    guard let list = (arguments as? [String: Any])?["points"] as? [[String: Any]],
      (1...maxPoints).contains(list.count)
    else { return nil }
    var points: [Point] = []
    for entry in list {
      // `contains` is false for NaN and the infinities.
      guard let x = entry["x"] as? Double, (0...1).contains(x),
        let y = entry["y"] as? Double, (0...1).contains(y),
        let include = entry["include"] as? Bool
      else { return nil }
      points.append(Point(x: x, y: y, include: include))
    }
    return points.contains(where: \.include) ? points : nil
  }

  // MARK: - Vision

  /// How sure Vision is of each pixel, 0 to 255; nil when nothing is there.
  @available(macOS 27.0, *)
  private static func segment(_ picture: CGImage, _ points: [Point]) async throws -> Mask? {
    // Vision counts y from the bottom.
    func place(_ p: Point) -> NormalizedPoint { NormalizedPoint(x: p.x, y: 1 - p.y) }

    let included = points.filter(\.include)
    let excluded = points.filter { !$0.include }
    let request = GenerateIterativeSegmentationRequest(seedPoint: place(included[0]))
    // The system fetches its model once; afterwards this returns at once.
    try await request.downloadAssets()
    for p in included.dropFirst() {
      try request.addIncludedPoint(place(p))
    }
    var found = try await request.perform(on: picture)
    if !excluded.isEmpty {
      // Vision refuses an excluded point before the first result.
      for p in excluded {
        try request.addExcludedPoint(place(p))
      }
      found = try await request.perform(on: picture)
    }
    return try found.map { try mask(of: $0.cgImage) }
  }

  /// The mask's grey values, one byte per pixel.
  private static func mask(of image: CGImage) throws -> Mask {
    let width = image.width
    let height = image.height
    // Same colour space in and out: the values are copied, not converted.
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw CocoaError(.featureUnsupported) }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let pixels = context.data else { throw CocoaError(.featureUnsupported) }
    let rgba = pixels.assumingMemoryBound(to: UInt8.self)
    var values = Data(count: width * height)
    values.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
      for i in 0..<(width * height) {
        out[i] = rgba[i * 4]
      }
    }
    return Mask(values: values, width: width, height: height)
  }
}
