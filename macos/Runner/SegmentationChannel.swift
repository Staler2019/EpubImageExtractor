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

  private let channel: FlutterMethodChannel

  /// The picture points refer to, between `load` and `release`.
  private var picture: PictureSegmenter?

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
      self.picture = PictureSegmenter(picture)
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
          answer = try await picture.segment(points).map {
            [
              "width": $0.width,
              "height": $0.height,
              "mask": FlutterStandardTypedData(bytes: Data($0.values)),
            ] as [String: Any]
          }
        } catch is TooManyPointsError {
          answer = FlutterError(
            code: "TOO_MANY_POINTS", message: "Too many points", details: nil)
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
  private static func points(from arguments: Any?) -> [SegmentationPoint]? {
    guard let list = (arguments as? [String: Any])?["points"] as? [[String: Any]],
      !list.isEmpty
    else { return nil }
    var points: [SegmentationPoint] = []
    for entry in list {
      // `contains` is false for NaN and the infinities.
      guard let x = entry["x"] as? Double, (0...1).contains(x),
        let y = entry["y"] as? Double, (0...1).contains(y),
        let include = entry["include"] as? Bool
      else { return nil }
      points.append(SegmentationPoint(x: x, y: y, include: include))
    }
    return points.contains(where: \.include) ? points : nil
  }
}

/// A place on the picture, from 0 to 1 with y from the top.
struct SegmentationPoint: Hashable {
  let x: Double
  let y: Double
  let include: Bool

  func distance(to other: SegmentationPoint) -> Double {
    hypot(x - other.x, y - other.y)
  }
}

/// Vision takes no more points for one object.
struct TooManyPointsError: Error {}

/// How sure Vision is of each pixel, 0 to 255.
struct SegmentationMask {
  let values: [UInt8]
  let width: Int
  let height: Int

  /// From here on a pixel counts as part of the object.
  static let kept: UInt8 = 102

  func value(x: Double, y: Double) -> UInt8 {
    let column = min(width - 1, max(0, Int(x * Double(width))))
    let row = min(height - 1, max(0, Int(y * Double(height))))
    return values[row * width + column]
  }

  func keeps(_ point: SegmentationPoint) -> Bool {
    value(x: point.x, y: point.y) >= Self.kept
  }

  var keptCount: Int { values.lazy.filter { $0 >= Self.kept }.count }
}

/// Where the people on a picture are.
struct PeopleOnPicture {
  /// One person: a point on them and the box around them.
  struct Person {
    let point: SegmentationPoint
    let box: CGRect

    /// How far `pressed` is from this person: the way to the box, and between
    /// overlapping boxes the way to the point.
    func distance(to pressed: SegmentationPoint) -> Double {
      let dx = max(box.minX - pressed.x, 0, pressed.x - box.maxX)
      let dy = max(box.minY - pressed.y, 0, pressed.y - box.maxY)
      return hypot(dx, dy) + 0.05 * point.distance(to: pressed)
    }
  }

  /// People found by their face or upper body.
  let people: [Person]

  /// The whole shape of each person; empty unless there are several.
  let shapes: [SegmentationMask]

  /// Sets of points to try leaving out, best first, so that `object`, found at
  /// `pressed`, holds one person only. Empty when it already does.
  func exclusions(
    from object: SegmentationMask, pressed: SegmentationPoint
  ) -> [[SegmentationPoint]] {
    var sets: [[SegmentationPoint]] = []
    let byShape = shapesJoined(to: object, pressed: pressed)
    if !byShape.isEmpty { sets.append(byShape) }

    let nearest = people.sorted { $0.distance(to: pressed) < $1.distance(to: pressed) }
    // The press may lie in the box of the person in front of the pressed one,
    // so the second nearest gets a try as well.
    for own in nearest.indices.prefix(2) {
      let others = nearest.indices
        .filter { $0 != own && object.keeps(nearest[$0].point) }
        .map { nearest[$0].point }
      if others.isEmpty { break }
      sets.append(others)
    }
    return sets
  }

  /// A point on each shape, other than the pressed one, that `object` holds a
  /// good part of.
  private func shapesJoined(
    to object: SegmentationMask, pressed: SegmentationPoint
  ) -> [SegmentationPoint] {
    func sureness(_ i: Int) -> UInt8 { shapes[i].value(x: pressed.x, y: pressed.y) }
    guard let own = shapes.indices.max(by: { sureness($0) < sureness($1) }), sureness(own) > 127
    else { return [] }
    return shapes.indices.compactMap { i in
      guard i != own, shapes[i].values.count == shapes[own].values.count else { return nil }
      let shape = shapes[i]
      var joined = [Bool](repeating: false, count: shape.values.count)
      var count = 0
      for row in 0..<shape.height {
        let y = (Double(row) + 0.5) / Double(shape.height)
        for column in 0..<shape.width {
          let at = row * shape.width + column
          guard shape.values[at] > 200, shapes[own].values[at] < 60 else { continue }
          let x = (Double(column) + 0.5) / Double(shape.width)
          guard object.value(x: x, y: y) >= SegmentationMask.kept else { continue }
          joined[at] = true
          count += 1
        }
      }
      guard count * 10 > shape.keptCount else { return nil }
      return Self.pointInside(joined, count: count, width: shape.width, height: shape.height)
    }
  }

  /// The middle of the longest run on the row that has a third of the area
  /// above it.
  private static func pointInside(
    _ area: [Bool], count: Int, width: Int, height: Int
  ) -> SegmentationPoint? {
    var above = 0
    for row in 0..<height {
      let line = area[(row * width)..<((row + 1) * width)]
      above += line.lazy.filter { $0 }.count
      guard above * 3 >= count else { continue }
      var start = 0
      var longest = 0..<0
      for column in 0...width where column == width || !line[line.startIndex + column] {
        if column - start > longest.count { longest = start..<column }
        start = column + 1
      }
      guard !longest.isEmpty else { return nil }
      return SegmentationPoint(
        x: Double(longest.lowerBound + longest.upperBound) / 2 / Double(width),
        y: (Double(row) + 0.5) / Double(height),
        include: false)
    }
    return nil
  }
}

/// Finds objects on one picture. Vision often answers a press on one of several
/// people with all who touch; the others are then left out by points on them.
actor PictureSegmenter {
  private let picture: CGImage
  private var people: Task<PeopleOnPicture, Never>?

  /// What the first cut at a press kept, and the points that keep others out.
  private struct FirstCut {
    let object: SegmentationMask
    let others: [SegmentationPoint]
  }

  private var firstCuts: [SegmentationPoint: FirstCut] = [:]

  /// The people left out, by the point that keeps them out.
  private var peopleLeftOut: [SegmentationPoint: SegmentationMask] = [:]

  init(_ picture: CGImage) {
    self.picture = picture
  }

  /// Whether Vision takes `points`: the seed and 12 more, measured on macOS 27.
  /// One more makes it throw `outOfBoundsError`.
  static func takes(_ points: [SegmentationPoint]) -> Bool { points.count <= 13 }

  /// The object at `points`, nil when nothing is there. The first included
  /// point is the press.
  @available(macOS 27.0, *)
  func segment(_ points: [SegmentationPoint]) async throws -> SegmentationMask? {
    guard let pressed = points.first(where: \.include) else { return nil }
    let first: FirstCut
    if let known = firstCuts[pressed] {
      first = known
    } else {
      guard let new = try await firstCut(at: pressed) else { return nil }
      firstCuts[pressed] = new
      first = new
    }
    if points == [pressed] { return first.object }

    // Someone who was left out comes back once a point asks for them.
    let added = points.filter { $0.include && !first.object.keeps($0) }
    var others: [SegmentationPoint] = []
    for other in first.others {
      if try await !isWanted(other, by: added, pressed: pressed) { others.append(other) }
    }
    return try await perform(points + others)
  }

  @available(macOS 27.0, *)
  private func firstCut(at pressed: SegmentationPoint) async throws -> FirstCut? {
    let looking = lookForPeople()
    guard let object = try await perform([pressed]) else { return nil }
    let people = await looking.value
    for others in people.exclusions(from: object, pressed: pressed)
    where Self.takes([pressed] + others) {
      guard let alone = try await perform([pressed] + others) else { continue }
      if alone.keeps(pressed), alone.keptCount * 12 > object.keptCount,
        !others.contains(where: alone.keeps)
      {
        return FirstCut(object: alone, others: others)
      }
    }
    return FirstCut(object: object, others: [])
  }

  @available(macOS 27.0, *)
  private func lookForPeople() -> Task<PeopleOnPicture, Never> {
    if let people { return people }
    let picture = picture
    let looking = Task.detached(priority: .userInitiated) { await Self.findPeople(on: picture) }
    people = looking
    return looking
  }

  /// Whether one of `added` lies on the person that `other` keeps out.
  @available(macOS 27.0, *)
  private func isWanted(
    _ other: SegmentationPoint, by added: [SegmentationPoint], pressed: SegmentationPoint
  ) async throws -> Bool {
    if added.isEmpty { return false }
    if peopleLeftOut[other] == nil {
      peopleLeftOut[other] = try await perform([
        SegmentationPoint(x: other.x, y: other.y, include: true),
        SegmentationPoint(x: pressed.x, y: pressed.y, include: false),
      ])
    }
    guard let person = peopleLeftOut[other] else { return false }
    return added.contains(where: person.keeps)
  }

  // MARK: - Vision

  /// Vision counts y from the bottom.
  @available(macOS 27.0, *)
  private static func place(_ p: SegmentationPoint) -> NormalizedPoint {
    NormalizedPoint(x: p.x, y: 1 - p.y)
  }

  @available(macOS 27.0, *)
  private func perform(_ points: [SegmentationPoint]) async throws -> SegmentationMask? {
    guard Self.takes(points) else { throw TooManyPointsError() }
    let included = points.filter(\.include)
    let excluded = points.filter { !$0.include }
    let request = GenerateIterativeSegmentationRequest(seedPoint: Self.place(included[0]))
    // The system fetches its model once; afterwards this returns at once.
    try await request.downloadAssets()
    for p in included.dropFirst() {
      try request.addIncludedPoint(Self.place(p))
    }
    var found = try await request.perform(on: picture)
    if !excluded.isEmpty {
      // Vision refuses an excluded point before the first result.
      for p in excluded {
        try request.addExcludedPoint(Self.place(p))
      }
      found = try await request.perform(on: picture)
    }
    return try found.map { try Self.mask(of: $0.cgImage) }
  }

  /// The people Vision sees; a detector that fails finds nobody.
  @available(macOS 27.0, *)
  private static func findPeople(on picture: CGImage) async -> PeopleOnPicture {
    // Drawn faces get low scores.
    let sure: Float = 0.1
    func box(_ rect: NormalizedRect) -> CGRect {
      let r = rect.cgRect
      return CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    }
    let bodyRequest = {
      var request = DetectHumanRectanglesRequest()
      request.upperBodyOnly = true
      return request
    }()
    async let faceResults = try? DetectFaceRectanglesRequest().perform(on: picture)
    async let bodyResults = try? bodyRequest.perform(on: picture)
    async let shapes = try? shapes(on: picture)

    let faces = (await faceResults ?? []).filter { $0.confidence >= sure }
      .map { box($0.boundingBox) }
    let bodies = (await bodyResults ?? []).filter { $0.confidence >= sure }
      .map { box($0.boundingBox) }
    func body(_ body: CGRect, holds face: CGRect) -> Bool {
      body.insetBy(dx: -0.03, dy: -0.03).contains(CGPoint(x: face.midX, y: face.midY))
    }
    let withFace = faces.map { face in
      PeopleOnPicture.Person(
        point: SegmentationPoint(x: face.midX, y: face.midY, include: false),
        box: bodies.first { body($0, holds: face) } ?? face)
    }
    let withoutFace = bodies.filter { b in !faces.contains { body(b, holds: $0) } }.map {
      PeopleOnPicture.Person(
        point: SegmentationPoint(x: $0.midX, y: $0.minY + $0.height / 4, include: false),
        box: $0)
    }
    return PeopleOnPicture(people: withFace + withoutFace, shapes: await shapes ?? [])
  }

  /// The shape of each person when there are several.
  @available(macOS 27.0, *)
  private static func shapes(on picture: CGImage) async throws -> [SegmentationMask] {
    guard let found = try await GeneratePersonInstanceMaskRequest().perform(on: picture),
      found.allInstances.count > 1
    else { return [] }
    let handler = ImageRequestHandler(picture)
    return try found.allInstances.map {
      try mask(of: found.generateScaledMask(for: [$0], scaledToImageFrom: handler))
    }
  }

  /// The values of a buffer of floats from 0 to 1.
  private static func mask(of buffer: CVPixelBuffer) throws -> SegmentationMask {
    guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float,
      CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess
    else { throw CocoaError(.featureUnsupported) }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else {
      throw CocoaError(.featureUnsupported)
    }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
    var values = [UInt8](repeating: 0, count: width * height)
    for row in 0..<height {
      let line = (base + row * rowBytes).assumingMemoryBound(to: Float.self)
      for column in 0..<width {
        values[row * width + column] = UInt8(max(0, min(1, line[column])) * 255)
      }
    }
    return SegmentationMask(values: values, width: width, height: height)
  }

  /// The mask's grey values, one byte per pixel.
  private static func mask(of image: CGImage) throws -> SegmentationMask {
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
    let values = (0..<(width * height)).map { rgba[$0 * 4] }
    return SegmentationMask(values: values, width: width, height: height)
  }
}
