// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// What the field-merge suites share: the stretch they all start from, devices that hold it, and
/// times on the test day. A suite takes these by conforming to this protocol, then calls them as
/// its own, so the tests read the same in every file.
protocol MergeFixtures {}

extension MergeFixtures {
  var deviceC: DeviceID { DeviceID(rawValue: "device-C") }

  /// A time of day on the test day, as "HH:mm" in UTC.
  func at(_ time: String) -> Date { iso("2026-12-17T\(time):00Z") }

  /// A paid hour of work on job A, from 08:00 to 09:00.
  var s1: Stretch {
    stretch(
      testID(1), A, .work, from: "2026-12-17T08:00:00Z", to: "2026-12-17T09:00:00Z", rate: 40,
      paid: true)
  }

  /// Devices A and B that both hold s1, which A created at 09:00.
  func twoDevices() -> (a: SimulatedDevice, b: SimulatedDevice) {
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    a.create(s1, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    return (a, b)
  }

  /// Devices A, B and C that all hold s1, which A created at 09:00.
  func threeDevices() -> (a: SimulatedDevice, b: SimulatedDevice, c: SimulatedDevice) {
    var (a, b) = twoDevices()
    var c = SimulatedDevice(id: deviceC)
    SimulatedDevice.sync(&b, &c)
    return (a, b, c)
  }

  /// The three devices after syncing A–B, B–C, then C–A, and after A–C, C–B, then B–A.
  func syncedBothWays(
    _ a: SimulatedDevice, _ b: SimulatedDevice, _ c: SimulatedDevice
  ) -> (first: [SimulatedDevice], second: [SimulatedDevice]) {
    var (a1, b1, c1) = (a, b, c)
    SimulatedDevice.sync(&a1, &b1)
    SimulatedDevice.sync(&b1, &c1)
    SimulatedDevice.sync(&c1, &a1)
    var (a2, b2, c2) = (a, b, c)
    SimulatedDevice.sync(&a2, &c2)
    SimulatedDevice.sync(&c2, &b2)
    SimulatedDevice.sync(&b2, &a2)
    return ([a1, b1, c1], [a2, b2, c2])
  }

  func record(_ device: SimulatedDevice) throws -> Versioned<Stretch> {
    try #require(device.records[s1.id])
  }

  /// The linked fields, written out here so these tests don't take them from the code they test.
  static var linkedFields: [Stretch.Field] {
    [.start, .jobID, .projectID, .subTaskID, .kind, .paid, .hourlyRate, .rateSetByHand]
  }
}
