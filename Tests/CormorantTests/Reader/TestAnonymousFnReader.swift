//
//  TestAnonymousFnReader.swift
//  Cormorant
//
//  Created by Codex on 3/16/26.
//

import Foundation
import XCTest
@testable import Cormorant

/// Test the #( ... ) anonymous function reader macro.
class TestAnonymousFnReader : InterpreterTest {

  private func parseForm(_ input: String) -> Value? {
    let context = interpreter.currentNamespace!
    switch lex(input) {
    case let .Just(lexed):
      switch parse(tokens: lexed, context) {
      case let .Just(parsed):
        return parsed
      case let .Error(err):
        XCTFail("parser error: \(err.description)")
      }
    case let .Error(err):
      XCTFail("lexer error: \(err.description)")
    }
    return nil
  }

  private func items(in seq: SeqType) -> [Value] {
    var values: [Value] = []
    for item in SeqIterator(seq) {
      switch item {
      case let .Just(value):
        values.append(value)
      case .Error:
        XCTFail("unexpected lazy sequence while reading parser output")
      }
    }
    return values
  }

  func testSinglePlaceholderExpandsToFn() {
    guard let parsed = parseForm("#(.+ % 1)") else {
      return
    }
    guard case let .seq(fnForm) = parsed else {
      XCTFail("expected anonymous function to parse as a list")
      return
    }

    let outerItems = items(in: fnForm)
    XCTAssertEqual(outerItems.count, 3)
    XCTAssertEqual(outerItems[0], .special(.Fn))

    guard case let .vector(params) = outerItems[1] else {
      XCTFail("expected fn params vector")
      return
    }
    XCTAssertEqual(params.count, 1)

    guard case let .seq(body) = outerItems[2] else {
      XCTFail("expected fn body list")
      return
    }
    let bodyItems = items(in: body)
    XCTAssertEqual(bodyItems.count, 3)
    XCTAssertEqual(bodyItems[0], .builtInFunction(.Plus))
    XCTAssertEqual(bodyItems[1], params[0])
    XCTAssertEqual(bodyItems[2], .int(1))
  }

  func testSecondPlaceholderAllocatesLeadingArgument() {
    guard let parsed = parseForm("#(.+ %2 1)") else {
      return
    }
    guard case let .seq(fnForm) = parsed else {
      XCTFail("expected anonymous function to parse as a list")
      return
    }

    let outerItems = items(in: fnForm)
    guard case let .vector(params) = outerItems[1] else {
      XCTFail("expected fn params vector")
      return
    }
    XCTAssertEqual(params.count, 2)
    XCTAssertNotEqual(params[0], params[1])

    guard case let .seq(body) = outerItems[2] else {
      XCTFail("expected fn body list")
      return
    }
    let bodyItems = items(in: body)
    XCTAssertEqual(bodyItems[1], params[1])
  }

  func testVariadicPlaceholderExpandsToVariadicFn() {
    guard let parsed = parseForm("#(.count %&)") else {
      return
    }
    guard case let .seq(fnForm) = parsed else {
      XCTFail("expected anonymous function to parse as a list")
      return
    }

    let outerItems = items(in: fnForm)
    guard case let .vector(params) = outerItems[1] else {
      XCTFail("expected fn params vector")
      return
    }
    XCTAssertEqual(params.count, 2)
    XCTAssertEqual(params[0], .symbol(symbol("&")))

    guard case let .seq(body) = outerItems[2] else {
      XCTFail("expected fn body list")
      return
    }
    let bodyItems = items(in: body)
    XCTAssertEqual(bodyItems[1], params[1])
  }
}
