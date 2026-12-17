// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation
import Testing

import Core

@Suite struct MillisTests {
  @Test func roundsToTheNearestMillisecond() {
    #expect(Date(timeIntervalSince1970: 1_797_440_400.123_4).millis == 1_797_440_400_123)
    #expect(Date(timeIntervalSince1970: 1_797_440_400.123_6).millis == 1_797_440_400_124)
    #expect(Date(millis: 1_797_440_400_123).millis == 1_797_440_400_123)
    #expect(Millis.between(Date(millis: 0), Date(millis: 1_500_000)) == 1_500_000)
  }
}

@Suite struct MoneyTests {
  @Test(arguments: [
    ("40", Millis(1_500_000), "16.67"), ("40", 300_000, "3.33"),
    ("24", 7_500_000, "50.00"), ("40", 14_700_000, "163.33"),
  ])
  func amountIsRoundedOnlyForDisplay(rate: String, millis: Millis, shown: String) throws {
    let amount = Money.amount(hourlyRate: try #require(Decimal(string: rate)), millis: millis)
    #expect(Money.csvString(amount) == shown)
  }

  @Test func amountsAddUpExactlyBeforeRounding() {
    #expect(Money.amount(hourlyRate: 36, millis: 1) == Decimal(string: "0.00001"))
    #expect(Money.amount(hourlyRate: 36, millis: 100_000) == 1)
  }

  @Test(arguments: [
    ("2.675", "2.68"), ("2.665", "2.67"), ("0.005", "0.01"),
    ("40", "40.00"), ("0", "0.00"), ("1234.5", "1234.50"),
  ])
  func roundsHalfAwayFromZero(value: String, shown: String) throws {
    #expect(Money.csvString(try #require(Decimal(string: value))) == shown)
  }
}

@Suite struct StableIDTests {
  @Test func derivedIDsAreDeterministicAndDistinct() throws {
    let base = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
    let a = StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_000)
    #expect(a == StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_000))
    #expect(a != StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_001))
    #expect(a != StableID.derive(from: base, purpose: .syntheticAction, index: 1_797_440_400_000))
    #expect(StableID.derive(from: base, purpose: .segment, index: 0) != base)
    #expect(Array(a.uuidString)[14] == "8")  // version nibble 8 marks derived IDs
  }

  @Test func derivedIDsMatchGoldenValues() throws {
    let base = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
    #expect(
      StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_000).uuidString
        == "E621E1F8-C36C-895A-93FD-0D8605F584DE")
    #expect(
      StableID.derive(from: base, purpose: .segment, index: (1 << 48) - 2).uuidString
        == "E621E1F8-C36C-895A-93FD-F3DB85C191A0")
    #expect(
      StableID.derive(from: base, purpose: .syntheticAction, index: 1).uuidString
        == "E621E1F8-C36C-895A-93FE-0C247A3E6E5D")
  }
}
