import Foundation

/// The order a switch scan walks the numbered controls of a window, when a bundled pack for that app has notes on it.
/// Pure values. The pack gives named groups in a preferred order and control names to leave out (core/PackTypes.swift,
/// `AppPack.Scan`); the screen gives the controls. It changes only the order of the scan and the words said for each
/// stop. Choosing a stop still asks for that one numbered control, and the press takes every check and card it always did.
///
/// With no pack, no notes, or notes that do not apply, the order is exactly today's: the numbers as drawn.
/// Every control is always in the order: `skip` moves a control to the end, it never removes one.
/// "Proxa, scan numbers" with the numbers showing starts such a scan (apps/macos/SwitchInput.swift), with the pack
/// from `pack(bundle:host:in:)` for the numbered window.
enum PackScan {
    struct Row: Equatable, Sendable {
        /// The number on the badge, from 1.
        let number: Int
        /// The pack's own name for the group the control is in, or nil.
        let group: String?
        /// The pack's own spelling of the control's name when a group named it, or nil.
        let name: String?
    }

    /// The pack that may order a scan of this window: a bundled one only, never a person's file.
    static func pack(bundle: String, host: String?, in trusted: AppPacks) -> AppPack? {
        guard let found = trusted.pack(bundle: bundle, host: host), found.isValid, found.scan != nil else { return nil }
        return found
    }

    /// The scan order for one page of numbered controls (`items` in badge order, number 1 first).
    static func rows(_ items: [NumberOverlay.Item], pack: AppPack?) -> [Row] {
        let plain = items.indices.map { Row(number: $0 + 1, group: nil, name: nil) }
        guard let pack, pack.isValid, let scan = pack.scan else { return plain }
        // A skipped control is visited last, never dropped: a switch user must always be able to reach it.
        let skip = Set((scan.skip ?? []).map(PackRecipeBind.fold))
        var kept = [Int]()
        var last = [Int]()
        for index in items.indices {
            if skip.contains(PackRecipeBind.fold(items[index].label)) { last.append(index) } else { kept.append(index) }
        }
        // A pack that would leave nothing in front changes nothing.
        guard !kept.isEmpty else { return plain }
        var used = Set<Int>()
        var rows = [Row]()
        for group in scan.groups ?? [] {
            for control in group.controls {
                let wanted = PackRecipeBind.fold(control)
                for index in kept where !used.contains(index) && PackRecipeBind.fold(items[index].label) == wanted {
                    used.insert(index)
                    rows.append(Row(number: index + 1, group: group.name, name: control))
                }
            }
        }
        for index in kept where !used.contains(index) { rows.append(Row(number: index + 1, group: nil, name: nil)) }
        for index in last { rows.append(Row(number: index + 1, group: nil, name: nil)) }
        return rows
    }

    /// What is announced at one stop. Only the number, and the pack's own words for the control and its group.
    /// Screen text is never spoken here.
    static func announcement(_ row: Row) -> String {
        var text = "Number \(row.number)"
        if let name = row.name { text += ", " + name }
        if let group = row.group { text += ", " + group }
        return text
    }
}
