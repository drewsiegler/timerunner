// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Time and pay added up. Earnings stay exact: round them only when they are shown or exported.
public struct Totals: Hashable, Sendable {
  public var workMillis: Millis
  public var paidBreakMillis: Millis
  /// Unpaid breaks and overruns.
  public var unpaidBreakMillis: Millis
  public var earnings: Decimal

  public init(
    workMillis: Millis, paidBreakMillis: Millis, unpaidBreakMillis: Millis, earnings: Decimal
  ) {
    self.workMillis = workMillis
    self.paidBreakMillis = paidBreakMillis
    self.unpaidBreakMillis = unpaidBreakMillis
    self.earnings = earnings
  }

  public static let zero = Totals(
    workMillis: 0, paidBreakMillis: 0, unpaidBreakMillis: 0, earnings: 0)
}

/// What a node of the report stands for. A nil ID means "no project" or "no sub-task".
public enum ReportKey: Hashable, Sendable {
  case job(UUID)
  case project(UUID?)
  case subTask(UUID?)
}

/// A job, project or sub-task with its totals. A job holds projects and a project holds
/// sub-tasks, so the tree is always three levels deep and only a sub-task has no children.
public struct ReportNode: Hashable, Sendable, Identifiable {
  public var id: ReportKey
  /// Nil for "no project" and "no sub-task", and for an ID the `NameBook` has no name for. The
  /// screen words those itself.
  public var name: String?
  /// The sum of the children's totals. A sub-task's own totals come from its stretches.
  public var totals: Totals
  public var children: [ReportNode]

  public init(id: ReportKey, name: String?, totals: Totals, children: [ReportNode]) {
    self.id = id
    self.name = name
    self.totals = totals
    self.children = children
  }
}

/// The names the report shows, by ID. An ID with no entry has no name.
public struct NameBook: Hashable, Sendable {
  public var jobs: [UUID: String]
  public var projects: [UUID: String]
  public var subTasks: [UUID: String]

  public init(
    jobs: [UUID: String] = [:], projects: [UUID: String] = [:], subTasks: [UUID: String] = [:]
  ) {
    self.jobs = jobs
    self.projects = projects
    self.subTasks = subTasks
  }
}

public struct Report: Hashable, Sendable {
  public var range: ReportRange
  /// The sum of the job nodes' totals.
  public var totals: Totals
  public var jobs: [ReportNode]
  /// The Pomodoros completed in the sessions that started in the range.
  public var pomodoros: Int

  public init(range: ReportRange, totals: Totals, jobs: [ReportNode], pomodoros: Int) {
    self.range = range
    self.totals = totals
    self.jobs = jobs
    self.pomodoros = pomodoros
  }
}

/// Builds a report (spec §5.7) from the stretches and sessions it is given. It sorts stretches into
/// groups and adds them up. It never works out pay: every stretch brings its own `amount`. The
/// report total is rounded once and each CSV row is rounded on its own, so the CSV amount column
/// can differ from the total by a few cents.
public enum ReportBuilder {
  /// A stretch counts if it is not deleted and its `localDate` is in the range. A session counts
  /// its Pomodoros if it is not deleted and its start, in its own time zone, is in the range.
  public static func build(
    range: ReportRange, stretches: [Stretch], sessions: [Session], names: NameBook
  ) -> Report {
    let counted =
      stretches
      .filter { !$0.meta.isDeleted && range.contains($0.localDate) }
      .sorted(by: addedBefore)
    let jobs = nodes(counted, at: .job, names: names)
    let pomodoros =
      sessions
      .filter {
        !$0.meta.isDeleted
          && range.contains(LocalTime.date(of: $0.startedAt, in: $0.timeZoneID))
      }
      .reduce(0) { $0 + $1.pomodorosCompleted }
    return Report(range: range, totals: sum(jobs), jobs: jobs, pomodoros: pomodoros)
  }

  // MARK: The tree

  private enum Level {
    case job, project, subTask

    var below: Level? {
      switch self {
      case .job: .project
      case .project: .subTask
      case .subTask: nil
      }
    }

    func key(of target: WorkTarget) -> ReportKey {
      switch self {
      case .job: .job(target.jobID)
      case .project: .project(target.projectID)
      case .subTask: .subTask(target.subTaskID)
      }
    }
  }

  /// The nodes for one level, sorted, each holding the nodes of the level below. A parent's totals
  /// are added up from its children, never from the stretches again: Decimal addition is not
  /// associative, so only this keeps a parent exactly equal to the sum of its children.
  private static func nodes(_ stretches: [Stretch], at level: Level, names: NameBook)
    -> [ReportNode]
  {
    Dictionary(grouping: stretches) { level.key(of: $0.target) }
      .map { key, members in
        guard let below = level.below else {
          let totals = members.reduce(Totals.zero) { $0 + Totals(of: $1) }
          return ReportNode(id: key, name: name(of: key, in: names), totals: totals, children: [])
        }
        let children = nodes(members, at: below, names: names)
        return ReportNode(
          id: key, name: name(of: key, in: names), totals: sum(children), children: children)
      }
      .sorted(by: precedes)
  }

  private static func name(of key: ReportKey, in names: NameBook) -> String? {
    switch key {
    case .job(let id): names.jobs[id]
    case .project(let id): id.flatMap { names.projects[$0] }
    case .subTask(let id): id.flatMap { names.subTasks[$0] }
    }
  }

  private static func sum(_ nodes: [ReportNode]) -> Totals {
    nodes.reduce(Totals.zero) { $0 + $1.totals }
  }

  // MARK: Order

  /// The order stretches are added in: by start, equal starts by ID text. Decimal addition is not
  /// associative, so adding in a fixed order is what makes a report the same whichever way the
  /// caller happened to pass the stretches.
  private static func addedBefore(_ a: Stretch, _ b: Stretch) -> Bool {
    a.start != b.start ? a.start < b.start : a.id.uuidString < b.id.uuidString
  }

  /// Siblings sort by name, ignoring case and reading digits as numbers ("Job 2" before
  /// "Job 10"), the same in every locale. Nodes with no name come last. Equal names, and nodes
  /// with none, fall back to the text of the key's UUID, so the order never depends on the input.
  private static func precedes(_ a: ReportNode, _ b: ReportNode) -> Bool {
    switch (a.name, b.name) {
    case (let x?, let y?):
      let order = x.compare(y, options: [.caseInsensitive, .numeric], range: nil, locale: nil)
      if order != .orderedSame { return order == .orderedAscending }
    case (nil, nil):
      break
    case (nil, _?):
      return false
    case (_?, nil):
      return true
    }
    return a.id.uuidText < b.id.uuidText
  }
}

extension ReportKey {
  /// The key's UUID as text. "No project" and "no sub-task" have none, which counts as empty text.
  fileprivate var uuidText: String {
    switch self {
    case .job(let id): id.uuidString
    case .project(let id), .subTask(let id): id?.uuidString ?? ""
    }
  }
}

extension Totals {
  /// One stretch's share, classified by its kind and nothing else. Work counts as work, paid or
  /// not. A break counts as paid or unpaid by its `paid` flag, and an overrun is always an unpaid
  /// break. Earnings are the stretch's own `amount`, which is 0 unless it is paid and has a rate.
  fileprivate init(of stretch: Stretch) {
    self = .zero
    switch stretch.kind {
    case .work:
      workMillis = stretch.millis
    case .breakTime:
      if stretch.paid {
        paidBreakMillis = stretch.millis
      } else {
        unpaidBreakMillis = stretch.millis
      }
    case .breakOverrun:
      unpaidBreakMillis = stretch.millis
    }
    earnings = stretch.amount
  }

  fileprivate static func + (a: Totals, b: Totals) -> Totals {
    Totals(
      workMillis: a.workMillis + b.workMillis,
      paidBreakMillis: a.paidBreakMillis + b.paidBreakMillis,
      unpaidBreakMillis: a.unpaidBreakMillis + b.unpaidBreakMillis,
      earnings: a.earnings + b.earnings)
  }
}
