import Foundation

/// How long a saved meeting is kept, counted from the moment the person saved it. The default is 90 days.
/// "Until I delete" never expires. Pure: the app reads the setting and the clock and asks these rules.
enum MeetingKeep: String, CaseIterable, Codable, Sendable {
    case days30, days90, year1, untilDelete

    static let storageKey = "proxa.meeting.keepFor"
    static let standard = MeetingKeep.days90
    static let settingTitle = "Keep saved meetings for"
    static let day: TimeInterval = 86_400

    var title: String {
        switch self {
        case .days30: return "30 days"
        case .days90: return "90 days"
        case .year1: return "1 year"
        case .untilDelete: return "Until I delete"
        }
    }

    /// Seconds kept, or nil for no expiry.
    var period: TimeInterval? {
        switch self {
        case .days30: return 30 * Self.day
        case .days90: return 90 * Self.day
        case .year1: return 365 * Self.day
        case .untilDelete: return nil
        }
    }

    /// An unknown or missing stored value is the default, never "until I delete".
    static func stored(_ raw: String?) -> MeetingKeep { raw.flatMap(MeetingKeep.init(rawValue:)) ?? .standard }

    /// When this copy is due to go, or nil if it is kept until deleted.
    func expiry(saved: Date) -> Date? { period.map { saved.addingTimeInterval($0) } }

    /// Due at the exact moment of expiry. A clock set before the save time never expires anything.
    func isExpired(saved: Date, now: Date) -> Bool {
        guard let due = expiry(saved: saved) else { return false }
        return now >= due && now >= saved
    }

    /// True when this keeps saved meetings for less time than `other`. "Until I delete" is the longest.
    func isShorter(than other: MeetingKeep) -> Bool {
        guard let mine = period else { return false }
        guard let theirs = other.period else { return true }
        return mine < theirs
    }

    /// The expiry check runs at launch and then once a day. A clock that moved back is due too, so it re-anchors.
    static func checkDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now < last || now.timeIntervalSince(last) >= day
    }

    /// The plain sentence shown against a saved meeting.
    static func expiryNote(_ due: Date?, now: Date, zone: TimeZone = .current) -> String {
        guard let due else { return "Kept until you delete it" }
        if now >= due { return "Due for deletion" }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_AU")
        format.timeZone = zone
        format.dateFormat = "d MMM yyyy"
        return "Deleted on " + format.string(from: due)
    }
}

/// One edited text kept with a meeting, keyed by the writing style it belongs to.
struct SavedEdit: Equatable, Codable, Sendable {
    var style: String
    var text: String
}

/// Everything kept for one saved meeting. The words of the transcript, the labels, the turns, the editable
/// summary and the edited texts. Never audio. Never anything the person did not see in the review.
struct SavedMeeting: Equatable, Codable, Sendable {
    var id: UUID
    var title: String
    var start: Date
    var end: Date
    var saved: Date
    var labels: SpeakerLabels
    var informed: String?
    var excerpts: [MeetingExcerpt]
    var turns: [SpeakerTurn]
    var summary: MeetingSummary
    var edits: [SavedEdit]

    static let maxTitle = 120
    static let maxEdits = 8
    static let maxEditText = 20_000
    static let maxItemText = 2_000
    static let maxItemsPerSection = 500

    /// Plain text with no control, line break, hidden or direction changing characters.
    static func isPlain(_ text: String) -> Bool {
        text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil &&
            !text.unicodeScalars.contains { $0.properties.isBidiControl || $0.properties.isDefaultIgnorableCodePoint }
    }

    static func cleanTitle(_ raw: String) -> String? {
        let one = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard (1...maxTitle).contains(one.count), isPlain(one) else { return nil }
        return one
    }

    /// "Meeting, 21 Dec 2026, 3:04 pm" in Australian English, in the zone given.
    static func defaultTitle(start: Date, zone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_AU")
        format.timeZone = zone
        format.dateFormat = "d MMM yyyy, h:mm a"
        return "Meeting, " + format.string(from: start)
    }

    /// Nil when there is nothing to keep or the record cannot be stored as it is.
    init?(record: MeetingRecord, id: UUID = UUID(), title: String? = nil, start: Date, end: Date, saved: Date,
          informed: String?, edits: [SavedEdit] = []) {
        guard !record.excerpts.isEmpty else { return nil }
        self.id = id
        self.title = title.flatMap(Self.cleanTitle) ?? Self.defaultTitle(start: start)
        self.start = start
        self.end = max(end, start)
        self.saved = saved
        self.labels = record.labels
        self.informed = informed.map { String($0.prefix(200)) }
        self.excerpts = record.excerpts
        self.turns = record.turns
        self.summary = record.summary
        self.edits = edits
        guard isValid else { return nil }
    }

    /// The record this was saved from. Nil if the stored lines are no longer a valid record.
    func record() -> MeetingRecord? {
        let lines = excerpts.map { (channel: $0.channel, speaker: $0.speaker, text: $0.text) }
        guard var built = MeetingRecord(lines: lines) else { return nil }
        var extraction = MeetingExtraction()
        extraction.summary = summary
        built.adopt(extraction)
        built.labels = labels
        if !turns.isEmpty { built.setTurns(turns) }
        return built
    }

    var isValid: Bool {
        guard Self.cleanTitle(title) == title, labels.isValid, end >= start,
              (1...MeetingRecord.maxExcerpts).contains(excerpts.count), (informed?.count ?? 0) <= 200,
              edits.count <= Self.maxEdits else { return false }
        for (offset, line) in excerpts.enumerated() {
            guard line.number == offset + 1,
                  !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        }
        if !turns.isEmpty {
            var probe = MeetingRecord(lines: excerpts.map { (channel: $0.channel, speaker: $0.speaker, text: $0.text) })
            guard probe?.setTurns(turns) == true else { return false }
        }
        for section in MeetingSection.allCases {
            let items = summary[section]
            guard items.count <= Self.maxItemsPerSection else { return false }
            for item in items {
                guard !item.text.isEmpty, item.text.count <= Self.maxItemText else { return false }
            }
        }
        var styles = Set<String>()
        for edit in edits {
            guard DriveWriting(rawValue: edit.style) != nil, styles.insert(edit.style).inserted,
                  edit.text.count <= Self.maxEditText else { return false }
        }
        return true
    }

    /// Everything the search is allowed to read: the title and the summary. Never the transcript.
    var searchable: String {
        var parts = [title]
        for section in MeetingSection.allCases {
            for item in summary[section] {
                parts.append(item.text)
                if let owner = item.owner { parts.append(owner) }
                if let deadline = item.deadline { parts.append(deadline) }
            }
        }
        return parts.joined(separator: "\n")
    }
}

/// One line of the saved meetings list.
struct SavedMeetingRow: Equatable, Sendable {
    let id: UUID
    let title: String
    let start: Date
    let saved: Date
    let lines: Int
    let decisions: Int
    let actions: Int
    let expiry: Date?
}

/// One reading of the clocks for the expiry pass. `wall` is the calendar clock, which the person or the network
/// can move. `monotonic` is seconds of steady time since boot, counting sleep, which nothing can set. `boot` names
/// this boot, so a steady reading from before a restart is never compared with one after it. The app reads the
/// real clocks and passes them in, so this file stays pure.
struct ExpiryClock: Equatable, Codable, Sendable {
    var wall: Date
    var monotonic: TimeInterval
    var boot: String
}

/// All saved meetings. Holds no audio and has no way to reach the network or write a file. The app stores the
/// encoded value in the encrypted memory store and nowhere else.
struct MeetingArchive: Equatable, Codable, Sendable {
    static let maxMeetings = 200
    static let empty = MeetingArchive()

    var meetings: [SavedMeeting] = []
    /// The calendar time of the last expiry check. Kept for files written before `lastCheck` existed.
    var lastChecked: Date?
    /// Both clocks at the last expiry check. A clock set back or jumped forward never deletes, and re-anchors this.
    var lastCheck: ExpiryClock?
    /// When a removal was put off for a second pass, or nil.
    var pendingSince: ExpiryClock?

    var isEmpty: Bool { meetings.isEmpty }

    enum AddResult: Equatable, Sendable { case added, replaced, full, invalid, gone }

    mutating func add(_ meeting: SavedMeeting) -> AddResult {
        guard meeting.isValid else { return .invalid }
        if let at = meetings.firstIndex(where: { $0.id == meeting.id }) {
            meetings[at] = meeting
            return .replaced
        }
        guard meetings.count < Self.maxMeetings else { return .full }
        meetings.append(meeting)
        return .added
    }

    /// Save again a meeting that is already saved (opened from the list, or saved earlier in this review). The
    /// stored copy's title, start, end and saved time are kept, so a re-save never resets the retention clock or
    /// undoes a rename made in the list. Everything else comes from the review on screen. If the copy is no longer
    /// here (it expired or was deleted while open), nothing is added and the answer is `gone`.
    mutating func resave(_ meeting: SavedMeeting) -> AddResult {
        guard let at = meetings.firstIndex(where: { $0.id == meeting.id }) else { return .gone }
        var copy = meeting
        copy.title = meetings[at].title
        copy.start = meetings[at].start
        copy.end = meetings[at].end
        copy.saved = meetings[at].saved
        guard copy.isValid else { return .invalid }
        meetings[at] = copy
        return .replaced
    }

    func meeting(_ id: UUID) -> SavedMeeting? { meetings.first { $0.id == id } }

    @discardableResult
    mutating func rename(_ id: UUID, to raw: String) -> Bool {
        guard let at = meetings.firstIndex(where: { $0.id == id }), let title = SavedMeeting.cleanTitle(raw) else { return false }
        meetings[at].title = title
        return true
    }

    @discardableResult
    mutating func remove(_ id: UUID) -> Bool {
        guard let at = meetings.firstIndex(where: { $0.id == id }) else { return false }
        meetings.remove(at: at)
        return true
    }

    /// Removes meetings saved at or before `cutoff`, only the listed ones when `only` is given. A meeting saved
    /// after the cutoff is never touched. Returns how many went.
    @discardableResult
    mutating func removeSaved(upTo cutoff: Date, only ids: [UUID]? = nil) -> Int {
        let before = meetings.count
        meetings.removeAll { $0.saved <= cutoff && (ids?.contains($0.id) ?? true) }
        return before - meetings.count
    }

    /// True when a meeting was saved after `cutoff`.
    func hasSaved(after cutoff: Date) -> Bool { meetings.contains { $0.saved > cutoff } }

    /// Returns how many were removed.
    @discardableResult
    mutating func removeAll() -> Int {
        let count = meetings.count
        meetings = []
        return count
    }

    private var newestFirst: [SavedMeeting] {
        meetings.sorted { a, b in
            if a.start != b.start { return a.start > b.start }
            if a.saved != b.saved { return a.saved > b.saved }
            return a.id.uuidString < b.id.uuidString
        }
    }

    func rows(keep: MeetingKeep) -> [SavedMeetingRow] {
        newestFirst.map { m in
            SavedMeetingRow(id: m.id, title: m.title, start: m.start, saved: m.saved, lines: m.excerpts.count,
                            decisions: m.summary.decisions.count, actions: m.summary.actions.count,
                            expiry: keep.expiry(saved: m.saved))
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_AU"))
    }

    /// Titles and summary text only. Every word typed must appear. Words that appear only in a transcript,
    /// a label or an edited email never match. An empty query lists everything.
    func search(_ query: String) -> [SavedMeeting] {
        let terms = Self.fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !terms.isEmpty else { return newestFirst }
        return newestFirst.filter { meeting in
            let haystack = Self.fold(meeting.searchable)
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    struct ExpiryReport: Equatable, Sendable {
        var removed: [UUID] = []
        /// The clock was earlier than the last check, so nothing was removed this time.
        var clockBehind = false
        /// The calendar clock moved more than a day further than the steady clock since the last check in this
        /// boot, so nothing was removed this time.
        var clockJumped = false
        /// Something is due, but the calendar clock cannot be vouched for yet (a restart after a long gap, or no
        /// earlier check). Nothing was removed. A second pass at least `secondPassWait` of steady time later decides.
        var deferred = false
        /// Saved times that were in the future and were moved to now.
        var restamped = 0
    }

    /// The most the calendar clock may run ahead of the steady clock between two checks in one boot.
    static let maxJump: TimeInterval = MeetingKeep.day
    /// Across a restart there is no steady clock to compare. A longer gap than this waits for a second pass.
    static let rebootGap: TimeInterval = 2 * MeetingKeep.day
    /// The steady time a deferred removal waits before a second pass may carry it out.
    static let secondPassWait: TimeInterval = 3600

    private enum ClockVerdict { case trusted, behind, jumped, unproven }

    private func verdict(_ clock: ExpiryClock) -> ClockVerdict {
        guard let last = lastCheck else {
            guard let legacy = lastChecked else { return .unproven }
            if clock.wall < legacy { return .behind }
            return clock.wall.timeIntervalSince(legacy) > Self.rebootGap ? .unproven : .trusted
        }
        if clock.wall < last.wall { return .behind }
        let wallGap = clock.wall.timeIntervalSince(last.wall)
        if last.boot == clock.boot && clock.monotonic >= last.monotonic {
            let steady = clock.monotonic - last.monotonic
            return wallGap - steady > Self.maxJump ? .jumped : .trusted
        }
        return wallGap > Self.rebootGap ? .unproven : .trusted
    }

    /// Any saved time later than now is moved to now, so a copy saved under a clock that ran fast cannot
    /// live longer, or go sooner, than its real age. Returns how many moved.
    private mutating func restampFuture(_ now: Date) -> Int {
        var moved = 0
        for at in meetings.indices where meetings[at].saved > now {
            meetings[at].saved = now
            moved += 1
        }
        return moved
    }

    /// The ids past their keep time at this calendar time. Changes nothing.
    func expiredIDs(now: Date, keep: MeetingKeep) -> [UUID] {
        meetings.filter { keep.isExpired(saved: $0.saved, now: now) }.map(\.id)
    }

    /// Remove every copy past its keep time, but only when the calendar clock can be trusted. The steady clock
    /// (counting sleep) and the boot name are kept with the last check. Within one boot, a calendar clock that ran
    /// more than a day ahead of the steady clock deletes nothing and re-anchors. A clock earlier than the last check
    /// deletes nothing and re-anchors. After a restart with more than two days since the last check, or with no
    /// earlier check, removal waits for a second pass at least an hour of steady time later in the same boot.
    @discardableResult
    mutating func applyExpiry(_ clock: ExpiryClock, keep: MeetingKeep) -> ExpiryReport {
        var report = ExpiryReport()
        report.restamped = restampFuture(clock.wall)
        let judged = verdict(clock)
        lastCheck = clock
        lastChecked = clock.wall
        let due = expiredIDs(now: clock.wall, keep: keep)
        switch judged {
        case .behind:
            report.clockBehind = true
            pendingSince = nil
            return report
        case .jumped:
            report.clockJumped = true
            pendingSince = nil
            return report
        case .unproven:
            pendingSince = due.isEmpty ? nil : clock
            report.deferred = !due.isEmpty
            return report
        case .trusted:
            break
        }
        guard !due.isEmpty else { pendingSince = nil; return report }
        if let pending = pendingSince {
            let sameBoot = pending.boot == clock.boot && clock.monotonic >= pending.monotonic
            if !sameBoot { pendingSince = clock; report.deferred = true; return report }
            if clock.monotonic - pending.monotonic < Self.secondPassWait { report.deferred = true; return report }
            pendingSince = nil
        }
        meetings.removeAll { due.contains($0.id) }
        report.removed = due
        return report
    }

    /// How many would go if this keep time applied now. Used to warn before the setting is shortened.
    func wouldExpire(now: Date, keep: MeetingKeep) -> Int { expiredIDs(now: now, keep: keep).count }

    var isValid: Bool {
        guard meetings.count <= Self.maxMeetings else { return false }
        var seen = Set<UUID>()
        return meetings.allSatisfy { $0.isValid && seen.insert($0.id).inserted }
    }
}

/// What a delete will remove, decided before anything is touched. Every delete is confirmed by a click.
enum MeetingDeleteTarget: Equatable, Sendable {
    case one(UUID)
    case all
}

struct MeetingDeletePlan: Equatable, Sendable {
    let ids: [UUID]
    let message: String
    let confirm: String
    /// Delete all, rather than one meeting.
    var isAll = false
}

enum MeetingDeletion {
    /// Nil when there is nothing to delete.
    static func plan(_ target: MeetingDeleteTarget, in archive: MeetingArchive) -> MeetingDeletePlan? {
        switch target {
        case .one(let id):
            guard let found = archive.meeting(id) else { return nil }
            return MeetingDeletePlan(ids: [id], message: "Delete “" + found.title + "” from this Mac? The saved transcript, summary and edits are removed. This cannot be undone.",
                                     confirm: "Delete this meeting")
        case .all:
            guard !archive.isEmpty else { return nil }
            let count = archive.meetings.count
            let what = count == 1 ? "your only saved meeting" : "all \(count) saved meetings"
            return MeetingDeletePlan(ids: archive.meetings.map(\.id), message: "Delete " + what + " from this Mac? This cannot be undone.",
                                     confirm: "Delete all saved meetings", isAll: true)
        }
    }

    /// The saved copy that goes with the review on screen when "Delete now" is clicked. The spoken phrase only
    /// opens that confirmation. Nothing is removed by speech.
    static func savedCopyToRemove(openID: UUID?, in archive: MeetingArchive) -> [UUID] {
        guard let openID, archive.meeting(openID) != nil else { return [] }
        return [openID]
    }

    /// What the person sees after saying the delete phrase. Says plainly that a saved copy goes too.
    static func spokenNotice(hasSavedCopy: Bool) -> String {
        let base = "Heard “delete this meeting”. Nothing is deleted until you choose Delete now. Keep leaves it as it is."
        return hasSavedCopy ? base + " Delete now also deletes the saved copy on this Mac." : base
    }
}

/// Which button Return presses when a confirmation is showing. With a save confirmation and a delete
/// confirmation on screen together, only Keep is the default, so Return can never delete or save by surprise.
enum MeetingConfirmDefault: Equatable, Sendable {
    case none, saveMeeting, keep

    static func choose(confirmingSave: Bool, confirmingDelete: Bool) -> MeetingConfirmDefault {
        if confirmingDelete { return .keep }
        return confirmingSave ? .saveMeeting : .none
    }
}

/// What choosing a new keep time does. A longer or equal time, or a shorter one that would remove nothing, is
/// stored at once. A shorter time that would delete saved meetings now asks first, and the setting stays as it
/// was until the person chooses.
enum MeetingKeepChange: Equatable, Sendable {
    case store
    case ask(count: Int, message: String, keepButton: String, deleteButton: String)

    /// True when the archive must be read (off the main thread) to decide.
    static func needsCount(from old: MeetingKeep, to new: MeetingKeep) -> Bool { new.isShorter(than: old) }

    static func decide(from old: MeetingKeep, to new: MeetingKeep, affected: Int) -> MeetingKeepChange {
        guard needsCount(from: old, to: new), affected > 0 else { return .store }
        let what = affected == 1 ? "1 saved meeting" : "\(affected) saved meetings"
        return .ask(count: affected, message: "This deletes " + what + " now.", keepButton: "Keep", deleteButton: "Delete \(affected)")
    }
}

/// What a review held while open about the saved copy it came from or made.
struct SavedMeetingOrigin: Equatable, Sendable {
    let id: UUID
    let title: String
    let start: Date
    let end: Date
    let saved: Date

    init(_ meeting: SavedMeeting) {
        id = meeting.id
        title = meeting.title
        start = meeting.start
        end = meeting.end
        saved = meeting.saved
    }
}

/// The copy a Save writes, decided before the store is touched.
enum MeetingSavePlan {
    /// A first save gets a new id and is stamped `now`. A save of a review tied to a saved copy keeps that copy's
    /// id, title, start, end and saved time (the store keeps its own if they differ, see `MeetingArchive.resave`).
    /// A review whose saved copy has gone (`savedID` nil, `origin` set) is a new save with a new id, stamped now,
    /// keeping the title and times the person saw.
    static func meeting(record: MeetingRecord, savedID: UUID?, origin: SavedMeetingOrigin?, started: Date, now: Date,
                        informed: String?, edits: [SavedEdit], newID: UUID = UUID()) -> SavedMeeting? {
        if let origin, let savedID, origin.id == savedID {
            return SavedMeeting(record: record, id: savedID, title: origin.title, start: origin.start, end: origin.end,
                                saved: origin.saved, informed: informed, edits: edits)
        }
        if let origin {
            return SavedMeeting(record: record, id: newID, title: origin.title, start: origin.start, end: origin.end,
                                saved: now, informed: informed, edits: edits)
        }
        return SavedMeeting(record: record, id: savedID ?? newID, start: started, end: now, saved: now,
                            informed: informed, edits: edits)
    }
}

/// Plain words for the person at each step. No dashes, and nothing here says more than is done.
enum MeetingSaveWording {
    static func confirmation(keep: MeetingKeep, labelled: Bool) -> String {
        let labels = labelled ? " the speaker labels," : ""
        let span = keep == .untilDelete ? "It is kept until you delete it." : "It is kept for \(keep.title), then deleted automatically."
        return "Save this meeting on this Mac? Proxa keeps the title, the transcript words,\(labels) the summary and your edits, in its encrypted store. Audio is never kept. "
            + span + " Nothing is sent anywhere. You can delete it at any time."
    }

    static let confirmButton = "Save meeting"
    /// Delete now could not remove the saved copy. The review stays open and nothing is said to be deleted.
    static let deleteFailed = "Could not delete the saved copy yet. Proxa will try again the next time it starts."
    static let pendingUnreadable = "A pending deletion could not be read, so nothing was deleted. Open Saved meetings to check what is kept."
    static let forgetRetry = " Proxa will try again the next time it starts."
    /// A save finished after the person chose Delete now or Forget everything, and its copy could not be removed.
    static let lateCopyNotTidied = "The copy was removed. Proxa could not finish tidying its store; it will try again next launch."
    static let notSavedStopped = "Not saved. Nothing was written."
    static let lateCopyNotRemoved = "A saved copy of that meeting could not be removed. Open Saved meetings to delete it."
    static let declineButton = "Don't save"

    static func saved(keep: MeetingKeep) -> String {
        keep == .untilDelete ? "Saved on this Mac, encrypted. It stays until you delete it."
            : "Saved on this Mac, encrypted, for \(keep.title). It is deleted automatically after that."
    }
}

/// Why a save did not happen. Nothing is written in any of these cases, and never as plain text.
enum MeetingSaveRefusal: Equatable, Sendable {
    case nothingToSave, storeOff, keyUnavailable, unreadable, newerFormat, full, invalid, writeFailed, busy, storageFull, savedCopyGone

    var message: String {
        switch self {
        case .nothingToSave: return "Not saved. There is no meeting to save."
        case .storeOff: return "Not saved. Saving is off in this launch."
        case .keyUnavailable: return "Not saved. Proxa cannot use its encryption key or its storage folder right now, and it never saves a transcript as plain text."
        case .unreadable: return "Not saved. The saved meetings file cannot be read with this key, and it was left as it is."
        case .newerFormat: return "Not saved. The saved meetings were written by a newer Proxa and are left alone. Update Proxa."
        case .full: return "Not saved. \(MeetingArchive.maxMeetings) meetings are already saved. Delete one first."
        case .invalid: return "Not saved. This meeting cannot be stored as it is."
        case .writeFailed: return "Not saved. The file could not be written. Nothing was kept."
        case .busy: return "Not saved. Another copy of Proxa is using the saved meetings. Try again in a moment. Nothing was changed."
        case .storageFull: return "Not saved. Saved meetings storage is full. Delete some saved meetings, then save again."
        case .savedCopyGone: return "Not saved. The saved copy of this meeting is no longer on this Mac. It expired or was deleted while it was open. Choose Save again to keep it as a new saved meeting."
        }
    }
}

/// The versioned wire format for the saved meetings. The version is inside the payload and the file header
/// carries one too, so a file from a newer Proxa is recognised and left alone.
enum MeetingArchiveCodec {
    static let version = 1
    static let maxBytes = 8 * 1024 * 1024

    private struct Envelope: Codable {
        var version: Int
        var archive: MeetingArchive
    }

    private struct VersionOnly: Codable { var version: Int }

    enum Decoded: Equatable {
        case archive(MeetingArchive)
        case newerVersion(Int)
        case invalid
    }

    private static func encoder(pretty: Bool) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    enum Encoded: Equatable { case data(Data), invalid, tooLarge }

    /// The bytes, or why there are none: an invalid archive, or one over the size limit (storage is full).
    static func encodeChecked(_ archive: MeetingArchive) -> Encoded {
        guard archive.isValid, let data = try? encoder(pretty: false).encode(Envelope(version: version, archive: archive))
        else { return .invalid }
        return data.count <= maxBytes ? .data(data) : .tooLarge
    }

    /// Nil when the archive is invalid or over the size limit.
    static func encode(_ archive: MeetingArchive) -> Data? {
        if case .data(let data) = encodeChecked(archive) { return data }
        return nil
    }

    static func decode(_ data: Data) -> Decoded {
        guard !data.isEmpty, data.count <= maxBytes + 4096,
              let head = try? JSONDecoder().decode(VersionOnly.self, from: data) else { return .invalid }
        if head.version > version { return .newerVersion(head.version) }
        guard head.version == version else { return .invalid }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let envelope = try? decoder.decode(Envelope.self, from: data), envelope.archive.isValid else { return .invalid }
        return .archive(envelope.archive)
    }
}

/// A short plain header before the sealed box, like the memory file's, with its own magic so one file can
/// never be taken for the other. Checked before any decryption.
enum MeetingFileHeader {
    static let magic = Data("PXMTG".utf8)
    static let version: UInt8 = 1
    static var current: Data { magic + Data([version]) }
    static let maxFileBytes = MeetingArchiveCodec.maxBytes + 64 * 1024

    static func parse(_ file: Data) -> MemoryFileHeader.Parsed {
        guard file.count > magic.count + 1, file.count <= maxFileBytes, file.prefix(magic.count) == magic else { return .invalid }
        let found = file[file.startIndex + magic.count]
        if found > version { return .newer(Int(found)) }
        guard found == version else { return .invalid }
        return .supported(body: Data(file.dropFirst(magic.count + 1)))
    }
}
