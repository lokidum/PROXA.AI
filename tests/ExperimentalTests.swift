import Foundation

func checkExperimental() {
    checkExperimentalTable()
    checkExperimentalEffective()
    checkExperimentalWrites()
    checkLocalModelTags()
    checkPinnedModels()
}

private func freshDefaults() -> UserDefaults {
    UserDefaults(suiteName: "proxa.experimental.test.\(UUID().uuidString)")!
}

private func checkExperimentalTable() {
    let expected = ["proxa.agent.loop", "proxa.agent.loop.continue", "proxa.agent.act.wide", "proxa.routines",
                    "proxa.guide.loop", "proxa.guide.hints", "proxa.dictation.rewrite", "proxa.dictation.insert", "proxa.meeting.routing",
                    "proxa.presence.display", "proxa.presence.voice",
                    "proxa.wake.listen", "proxa.memory.learn", "proxa.planner.cloud", "proxa.meeting.followup", "proxa.dictation.email",
                    "proxa.numbers.web", "proxa.pointer.dwell", "proxa.browser.safari", "proxa.dictation.insert.web", "proxa.canvas.objects",
                    "proxa.page.read", "proxa.pointer.drag", "proxa.wake.quiet"]
    check(ExperimentalFlags.keys.count == Set(ExperimentalFlags.keys).count, "every experimental key appears once")
    // The legacy flow keys sit beside the table, not in it: they default ON and the experimental list stays all off.
    check(ExperimentalFlags.legacyKeys == ["proxa.legacy.canva", "proxa.legacy.editor", "proxa.legacy.lessons"], "the legacy flow keys")
    check(Set(ExperimentalFlags.legacyKeys).isDisjoint(with: Set(ExperimentalFlags.keys)), "legacy keys are not experimental keys")
    check(ExperimentalFlags.legacyKeys.allSatisfy { ExperimentalFlags.legacyOn($0, freshDefaults()) }, "every legacy flow is on by default")
    check(Set(ExperimentalFlags.keys) == Set(expected), "the table holds exactly the known keys")
    check(ExperimentalFlags.acyclic, "dependencies are acyclic")
    for item in ExperimentalFlags.all {
        check(!item.title.isEmpty && !item.summary.isEmpty && !item.risk.isEmpty, "text for \(item.key)")
        check(!(item.summary + item.risk + item.title + item.allows).contains("\u{2014}") &&
              !(item.summary + item.risk + item.title + item.allows).contains("\u{2013}"), "no long dashes in \(item.key)")
        if let parent = item.parent { check(ExperimentalFlags.flag(parent) != nil, "parent of \(item.key) exists") }
        check(item.acts == !item.allows.isEmpty, "acting keys name what they allow: \(item.key)")
    }
    let parents: [String: String?] = ["proxa.agent.loop.continue": "proxa.agent.loop", "proxa.agent.act.wide": "proxa.agent.loop",
                                       "proxa.routines": "proxa.agent.loop", "proxa.planner.cloud": "proxa.agent.loop", "proxa.guide.hints": "proxa.guide.loop",
                                       "proxa.agent.loop": nil, "proxa.guide.loop": nil, "proxa.dictation.rewrite": nil, "proxa.dictation.insert": nil, "proxa.dictation.email": nil, "proxa.pointer.dwell": nil,
                                       "proxa.meeting.routing": nil, "proxa.presence.display": nil, "proxa.presence.voice": nil, "proxa.browser.safari": nil,
                                       "proxa.dictation.insert.web": "proxa.dictation.insert", "proxa.wake.quiet": "proxa.wake.listen"]
    for (key, parent) in parents { check(ExperimentalFlags.flag(key)?.parent == parent, "dependency of \(key)") }
    let acting = Set(ExperimentalFlags.actingKeys)
    var actingExpected: Set<String> = ["proxa.agent.loop", "proxa.agent.loop.continue", "proxa.agent.act.wide"]
    actingExpected.formUnion(["proxa.routines", "proxa.guide.loop", "proxa.planner.cloud", "proxa.meeting.followup"])
    actingExpected.insert("proxa.dictation.insert")
    actingExpected.insert("proxa.dictation.email")
    actingExpected.insert("proxa.numbers.web")
    actingExpected.insert("proxa.pointer.dwell")
    actingExpected.insert("proxa.browser.safari")
    actingExpected.insert("proxa.dictation.insert.web")
    actingExpected.insert("proxa.canvas.objects")
    actingExpected.insert("proxa.page.read")
    actingExpected.insert("proxa.pointer.drag")
    check(acting == actingExpected, "keys that let Proxa act need a confirmation")
    check(ExperimentalFlags.flag("proxa.meeting.followup")?.parent == "proxa.agent.loop", "follow-up is a child of the agent")
    let wakeRisk = ExperimentalFlags.flag("proxa.wake.listen")?.risk ?? ""
    check(wakeRisk.contains("microphone indicator") && wakeRisk.contains("on this Mac only"), "the wake risk names the indicator and on-device recognition")
    check(wakeRisk.lowercased().contains("anyone's voice"), "the wake risk says any voice can start it")
    check(wakeRisk.contains("even after Stop"), "the wake risk says Stop leaves the microphone open")
    check(ExperimentalFlags.flag("proxa.meeting.followup")?.otherParents == ["proxa.meeting.routing"], "and of meeting commands")
    check(ExperimentalFlags.descendants(of: "proxa.agent.loop").count == 7, "agent has seven dependants")
    check(ExperimentalFlags.flag("proxa.pointer.drag")?.parent == "proxa.agent.loop", "drag is a child of the agent")
    check(ExperimentalFlags.flag("proxa.pointer.drag")?.otherParents == ["proxa.agent.act.wide"], "and of wider actions")
    check(AgentDrag.key == "proxa.pointer.drag", "the drag key")
    check(!ExperimentalFlags.effective(AgentDrag.key, freshDefaults()), "drag is off by default")
    check(!ExperimentalFlags.effective(AgentDrag.key, stored: { $0 == AgentDrag.key }), "drag alone does nothing")
    check(!ExperimentalFlags.effective(AgentDrag.key, stored: { $0 != "proxa.agent.act.wide" }), "drag needs wider actions")
    check(!ExperimentalFlags.effective(AgentDrag.key, stored: { $0 != "proxa.agent.loop" }), "drag needs the agent")
    check(ExperimentalFlags.effective(AgentDrag.key, stored: { _ in true }), "drag with both parents on")
    check(ExperimentalFlags.descendants(of: "proxa.guide.loop") == ["proxa.guide.hints"], "guide has hints as a dependant")
}

private func checkExperimentalEffective() {
    for item in ExperimentalFlags.all {
        let allOn: (String) -> Bool = { _ in true }
        check(ExperimentalFlags.effective(item.key, stored: allOn), "\(item.key) is on when it and its parents are on")
        check(!ExperimentalFlags.effective(item.key, stored: { _ in false }), "\(item.key) is off when nothing is on")
        if let parent = item.parent {
            let childOnly: (String) -> Bool = { $0 == item.key }
            check(!ExperimentalFlags.effective(item.key, stored: childOnly), "\(item.key) reads off when \(parent) is off")
            check(ExperimentalFlags.disabledReason(item.key, stored: childOnly) != nil, "reason shown for \(item.key)")
            check(ExperimentalFlags.disabledReason(item.key, stored: allOn) == nil, "no reason when parent on for \(item.key)")
        } else {
            check(ExperimentalFlags.disabledReason(item.key, stored: { _ in false }) == nil, "\(item.key) is never disabled")
        }
    }
    check(!ExperimentalFlags.effective("proxa.unknown", stored: { _ in true }), "an unknown key is off")
    let defaults = freshDefaults()
    defaults.set(true, forKey: "proxa.guide.hints")
    check(!ExperimentalFlags.effective("proxa.guide.hints", defaults), "hints stored on but guide off reads off")
    defaults.set(true, forKey: "proxa.guide.loop")
    check(ExperimentalFlags.effective("proxa.guide.hints", defaults), "hints read on with guide on")
    check(ExperimentalFlags.stateWord("proxa.guide.hints", stored: { _ in true }) == "On", "state word On")
    check(ExperimentalFlags.stateWord("proxa.guide.hints", stored: { _ in false }) == "Off", "state word Off")
    check(ExperimentalFlags.disabledReason("proxa.routines", stored: { _ in false })?.contains("Agent") == true, "reason names the parent")
}

private func checkExperimentalWrites() {
    let defaults = freshDefaults()
    check(ExperimentalFlags.keys.allSatisfy { !ExperimentalFlags.effective($0, defaults) }, "everything is off by default")
    check(!ExperimentalFlags.set("proxa.routines", true, defaults), "a child cannot be turned on without its parent")
    check(!defaults.bool(forKey: "proxa.routines"), "the refused write stored nothing")
    check(ExperimentalFlags.set("proxa.agent.loop", true, defaults), "parent turns on")
    check(ExperimentalFlags.set("proxa.routines", true, defaults) && ExperimentalFlags.set("proxa.agent.act.wide", true, defaults), "children turn on")
    check(ExperimentalFlags.effective("proxa.routines", defaults), "child effective")
    check(ExperimentalFlags.set("proxa.agent.loop", false, defaults), "parent turns off")
    check(!defaults.bool(forKey: "proxa.routines") && !defaults.bool(forKey: "proxa.agent.act.wide"), "turning a parent off clears its children in storage")
    check(ExperimentalFlags.set("proxa.agent.loop", true, defaults) && !ExperimentalFlags.effective("proxa.routines", defaults),
          "turning the parent back on does not revive a child")
    check(!ExperimentalFlags.set("proxa.nothing", true, defaults), "an unknown key is refused")
    for key in ExperimentalFlags.keys where ExperimentalFlags.flag(key)?.parent == nil { _ = ExperimentalFlags.set(key, true, defaults) }
    check(ExperimentalFlags.keys.contains { defaults.bool(forKey: $0) }, "some are on before turn all off")
    ExperimentalFlags.turnAllOff(defaults)
    check(ExperimentalFlags.keys.allSatisfy { !defaults.bool(forKey: $0) }, "turn all off clears every key")
    check(ExperimentalFlags.confirmationBody("proxa.agent.loop").contains("Stop always works"), "confirmation names Stop")
    check(ExperimentalFlags.confirmationBody("proxa.presence.display").isEmpty, "no confirmation text for a non-acting key")
    check(ExperimentalFlags.needsConfirmation("proxa.guide.loop") && !ExperimentalFlags.needsConfirmation("proxa.guide.hints"), "confirmation only for acting keys")
}

// MARK: Local models

private func nameCheck(_ name: String) -> Bool {
    // A stand-in with the same rules as OllamaPlanner.validName. The real one is exercised in tools/ModelPickerCheck.swift.
    !name.isEmpty && name.utf8.count <= 128 && !name.lowercased().contains("cloud") && name.first != "-" &&
        name.utf8.allSatisfy { (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) || ":._-/".utf8.contains($0) }
}

private let tagsFixture = """
{"models":[
{"name":"qwen3:8b","model":"qwen3:8b","size":5225388164,"digest":"AB12cd","details":{"family":"qwen3"}},
{"name":"llama3.2:3b","model":"llama3.2:3b","size":2019393189,"digest":"sha256:ff00"},
{"name":"gpt-oss:120b-cloud","model":"gpt-oss:120b-cloud","size":384,"digest":"aa"},
{"name":"remote:7b","model":"remote:7b","size":10,"digest":"bb","remote_host":"https://elsewhere.example"},
{"name":"viaother:7b","model":"viaother:7b","size":10,"digest":"cc","remote_model":"x"},
{"name":"bad name","size":1,"digest":"dd"},
{"name":"qwen3:8b","model":"qwen3:8b","size":1,"digest":"zz"},
{"name":"tiny:1b","model":"tiny:1b"}
]}
"""

private func checkLocalModelTags() {
    let models = LocalModels.parse(Data(tagsFixture.utf8), isValidName: nameCheck)
    check(models.map(\.name) == ["llama3.2:3b", "qwen3:8b", "tiny:1b"], "only local, valid, distinct models are listed")
    check(models.first { $0.name == "qwen3:8b" }?.digest == "ab12cd", "digest is lower case")
    check(models.first { $0.name == "llama3.2:3b" }?.digest == "ff00", "sha256 prefix removed")
    check(models.first { $0.name == "tiny:1b" }?.sizeBytes == 0, "missing size is zero")
    check(models.first { $0.name == "qwen3:8b" }?.sizeText == "5.2 GB", "size text in GB")
    check(!models.contains { $0.name.lowercased().contains("cloud") }, "no cloud model is ever listed")
    check(LocalModels.parse(Data("not json".utf8), isValidName: nameCheck).isEmpty, "garbage gives no models")
    check(LocalModels.parse(Data("{\"models\":5}".utf8), isValidName: nameCheck).isEmpty, "wrong shape gives no models")
    check(LocalModels.parse(Data("{}".utf8), isValidName: nameCheck).isEmpty, "missing list gives no models")
    check(LocalModels.parse(Data("{\"models\":[{\"name\":\"a:b\",\"model\":\"x-cloud\"}]}".utf8), isValidName: nameCheck).isEmpty, "a cloud model field drops the entry")
    let sizes: [(Int64, String)] = [(0, "size unknown"), (999, "999 bytes"), (1500, "1.5 KB"), (2_500_000, "2.5 MB"), (4_900_000_000, "4.9 GB")]
    for (bytes, text) in sizes { check(LocalModels.sizeText(bytes) == text, "size \(bytes)") }
}

private func checkPinnedModels() {
    check(LocalModels.pinned == [PinnedModel(name: "qwen3:8b", digest: "")], "the shipped list holds qwen3:8b with no digest")
    let pinned = [PinnedModel(name: "a:1", digest: "abc"), PinnedModel(name: "b:1", digest: ""), PinnedModel(name: "c:1", digest: "SHA256:DEF")]
    let rows: [(LocalModel, PinStatus)] = [
        (LocalModel(name: "a:1", sizeBytes: 1, digest: "abc"), .pinned),
        (LocalModel(name: "a:1", sizeBytes: 1, digest: "abd"), .digestChanged),
        (LocalModel(name: "b:1", sizeBytes: 1, digest: "abc"), .digestNotPinned),
        (LocalModel(name: "c:1", sizeBytes: 1, digest: "def"), .pinned),
        (LocalModel(name: "z:1", sizeBytes: 1, digest: "abc"), .notListed)
    ]
    for (model, expected) in rows { check(LocalModels.status(model, in: pinned) == expected, "pin status for \(model.name) \(model.digest)") }
    check(!PinStatus.pinned.warns && PinStatus.notListed.warns && PinStatus.digestChanged.warns && PinStatus.digestNotPinned.warns, "everything but a match warns")
    check(PinStatus.allMessages.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("\u{2013}") && !$0.isEmpty }, "warning text is plain")
    let shipped = LocalModel(name: "qwen3:8b", sizeBytes: 1, digest: "ab12")
    check(LocalModels.status(shipped) == .digestNotPinned, "the shipped model warns until its digest is pinned")
}
