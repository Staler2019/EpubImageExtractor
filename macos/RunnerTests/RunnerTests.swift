import XCTest

@testable import epud_image_extractor

/// Which points keep other people out of what Vision found at a press.
class PeopleOnPictureTests: XCTestCase {
  private typealias Point = SegmentationPoint

  /// A 100 x 100 mask that holds `areas`, given in pixels.
  private func mask(_ areas: CGRect...) -> SegmentationMask {
    var values = [UInt8](repeating: 0, count: 100 * 100)
    for area in areas {
      for y in Int(area.minY)..<Int(area.maxY) {
        for x in Int(area.minX)..<Int(area.maxX) { values[y * 100 + x] = 255 }
      }
    }
    return SegmentationMask(values: values, width: 100, height: 100)
  }

  private func person(_ x: Double, _ y: Double, box: CGRect) -> PeopleOnPicture.Person {
    PeopleOnPicture.Person(point: Point(x: x, y: y, include: false), box: box)
  }

  private func press(_ x: Double, _ y: Double) -> Point { Point(x: x, y: y, include: true) }

  private let left = CGRect(x: 0, y: 0, width: 40, height: 100)
  private let right = CGRect(x: 40, y: 0, width: 60, height: 100)

  private lazy var two = [
    person(0.2, 0.1, box: CGRect(x: 0, y: 0, width: 0.4, height: 0.5)),
    person(0.7, 0.1, box: CGRect(x: 0.4, y: 0, width: 0.6, height: 0.5)),
  ]

  func testNothingIsLeftOutWhenTheObjectHoldsOnePerson() {
    let found = PeopleOnPicture(people: two, shapes: [mask(left), mask(right)])

    XCTAssertEqual(found.exclusions(from: mask(left), pressed: press(0.2, 0.3)), [])
  }

  func testNothingIsLeftOutWithoutPeople() {
    let found = PeopleOnPicture(people: [], shapes: [])

    XCTAssertEqual(found.exclusions(from: mask(left, right), pressed: press(0.2, 0.3)), [])
  }

  func testTheOtherFaceIsLeftOutFirstAndTheNearestOneSecond() {
    let found = PeopleOnPicture(people: two, shapes: [])

    XCTAssertEqual(
      found.exclusions(from: mask(left, right), pressed: press(0.7, 0.9)),
      [[two[0].point], [two[1].point]])
  }

  func testBetweenOverlappingBoxesTheNearerFaceIsKept() {
    let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    let people = [person(0.2, 0.1, box: whole), person(0.7, 0.1, box: whole)]
    let found = PeopleOnPicture(people: people, shapes: [])

    XCTAssertEqual(
      found.exclusions(from: mask(left, right), pressed: press(0.6, 0.2)).first,
      [people[0].point])
  }

  func testThePersonWhoseBoxHoldsThePressIsKeptOverANearerFace() {
    let people = [
      person(0.35, 0.1, box: CGRect(x: 0, y: 0, width: 0.4, height: 0.5)),
      person(0.9, 0.1, box: CGRect(x: 0.4, y: 0, width: 0.6, height: 0.5)),
    ]
    let found = PeopleOnPicture(people: people, shapes: [])

    XCTAssertEqual(
      found.exclusions(from: mask(left, right), pressed: press(0.45, 0.2)).first,
      [people[0].point])
  }

  func testAPointInsideTheOtherShapeComesBeforeTheFaces() {
    let found = PeopleOnPicture(people: two, shapes: [mask(left), mask(right)])

    let sets = found.exclusions(from: mask(left, right), pressed: press(0.2, 0.3))

    XCTAssertEqual(sets.count, 3)
    XCTAssertEqual(sets[0], [Point(x: 0.7, y: 0.335, include: false)])
  }

  func testThePointLiesInThePartTheObjectHolds() {
    let found = PeopleOnPicture(people: [], shapes: [mask(left), mask(right)])
    let low = CGRect(x: 40, y: 60, width: 30, height: 30)

    let sets = found.exclusions(from: mask(left, low), pressed: press(0.2, 0.3))

    XCTAssertEqual(sets, [[Point(x: 0.55, y: 0.695, include: false)]])
  }

  func testATouchedEdgeOfTheOtherShapeDoesNotCount() {
    let found = PeopleOnPicture(people: [], shapes: [mask(left), mask(right)])
    let edge = CGRect(x: 40, y: 0, width: 5, height: 100)

    XCTAssertEqual(found.exclusions(from: mask(left, edge), pressed: press(0.2, 0.3)), [])
  }
}

/// How many points Vision takes.
class PointLimitTests: XCTestCase {
  func testThePressAndTwelveMoreFit() {
    let point = SegmentationPoint(x: 0.5, y: 0.5, include: true)

    XCTAssertTrue(PictureSegmenter.takes([SegmentationPoint](repeating: point, count: 13)))
    XCTAssertFalse(PictureSegmenter.takes([SegmentationPoint](repeating: point, count: 14)))
  }
}
