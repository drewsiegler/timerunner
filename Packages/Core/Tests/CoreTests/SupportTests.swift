// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct MillisTests {
  @Test func roundsToTheNearestMillisecond() {
    #expect(Date(timeIntervalSince1970: 1_797_440_400.123_4).millis == 1_797_440_400_123)
    #expect(Date(timeIntervalSince1970: 1_797_440_400.123_6).millis == 1_797_440_400_124)
    #expect(Date(millis: 1_797_440_400_123).millis == 1_797_440_400_123)
    #expect(Millis.between(Date(millis: 0), Date(millis: 1_500_000)) == 1_500_000)
  }

  @Test func aDateOutsideTheMillisecondRangeSaturates() {
    // A date from a corrupt record must not crash the conversion: it clamps, and NaN counts as 0.
    #expect(Date(timeIntervalSince1970: 1e300).millis == Millis.max)
    #expect(Date(timeIntervalSince1970: -1e300).millis == Millis.min)
    #expect(Date(timeIntervalSince1970: .infinity).millis == Millis.max)
    #expect(Date(timeIntervalSince1970: -.infinity).millis == Millis.min)
    #expect(Date(timeIntervalSince1970: .nan).millis == 0)
    // The ends of the range, and the last dates before them, still convert.
    #expect(Date(millis: .max).millis == Millis.max)
    #expect(Date(millis: .min).millis == Millis.min)
    #expect(Date(millis: 253_402_300_799_999).millis == 253_402_300_799_999)
    #expect(Date(millis: -62_135_596_800_000).millis == -62_135_596_800_000)
  }

  @Test func betweenSaturates() {
    let farPast = Date(millis: .min)
    let farFuture = Date(millis: .max)
    #expect(Millis.between(farPast, farFuture) == Millis.max)  // the real length does not fit
    #expect(Millis.between(farFuture, farPast) == Millis.min)
    #expect(Millis.between(Date(millis: -1), farFuture) == Millis.max)
    let huge = Millis.between(
      Date(timeIntervalSince1970: -1e300), Date(timeIntervalSince1970: 1e300))
    #expect(huge == Millis.max)
    #expect(Millis.between(Date(timeIntervalSince1970: .nan), Date(millis: 1_500)) == 1_500)
    #expect(Millis.between(farFuture, farFuture) == 0)
    #expect(Millis.between(Date(millis: 1_000), Date(millis: 4_000)) == 3_000)
    #expect(Millis.between(Date(millis: 4_000), Date(millis: 1_000)) == -3_000)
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

  @Test(arguments: [
    // An exact half cent goes away from zero, for both signs.
    ("0.005", "0.01"), ("-0.005", "-0.01"), ("2.675", "2.68"), ("-2.675", "-2.68"),
    ("2.665", "2.67"), ("-2.665", "-2.67"), ("1234.565", "1234.57"),
    // Anything clearly on one side of it goes that way.
    ("0.0049", "0"), ("-0.0049", "0"), ("0.0051", "0.01"), ("-0.0051", "-0.01"),
    ("10.01", "10.01"), ("40", "40"),
  ])
  func roundedGoesHalfAwayFromZeroOnAnExactHalfCent(value: String, expected: String) throws {
    let rounded = Money.rounded(try #require(Decimal(string: value)))
    #expect(rounded == Decimal(string: expected))
  }

  @Test func aValueTrulyUnderAHalfCentRoundsDown() throws {
    // 22 decimals, so nothing is lost before the cent is chosen: this one really is under.
    let under = try #require(Decimal(string: "10.0049999999999999999999"))
    #expect(Money.rounded(under) == 10)
    #expect(Money.rounded(-under) == -10)
    #expect(Money.csvString(under) == "10.00")
  }

  @Test func aValueWithinDecimalPrecisionOfAHalfCentRoundsUp() throws {
    // A sum of repeating amounts whose exact total is 10.005 can come out as 10.005 less 1e-36,
    // which is as close as a 38-digit Decimal gets. That last digit must not decide the cent.
    let sum = try #require(Decimal(string: "10.004999999999999999999999999999999999"))
    #expect(Money.rounded(sum) == Decimal(string: "10.01"))
    #expect(Money.rounded(-sum) == Decimal(string: "-10.01"))
  }

  @Test func roundedKeepsTheScaleItIsAskedFor() throws {
    let value = try #require(Decimal(string: "1.23456789"))
    #expect(Money.rounded(value, scale: 4) == Decimal(string: "1.2346"))
    #expect(Money.rounded(value, scale: 0) == 1)
    // A scale past the 30 places it rounds to first is still honored.
    let long = try #require(Decimal(string: "0.1234567890123456789012345678901234"))
    #expect(
      Money.rounded(long, scale: 33) == Decimal(string: "0.123456789012345678901234567890123"))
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

  @Test func derivingAnIDNeverTraps() throws {
    // Any index gives some ID, the same one every time, so a bad date can't crash a replay.
    // IDs for the indexes the engine really uses are pinned by the golden values below.
    let base = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
    let indexes: [Int64] = [-1, Int64.min, Int64.max, (1 << 48) - 1, 1 << 48, 1 << 62]
    for index in indexes {
      let id = StableID.derive(from: base, purpose: .segment, index: index)
      #expect(id == StableID.derive(from: base, purpose: .segment, index: index))
      #expect(Array(id.uuidString)[14] == "8", "index \(index) lost the version nibble")
    }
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
