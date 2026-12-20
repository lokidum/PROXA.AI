import AppKit

@MainActor extension App {
    @discardableResult
    func navigateCoach(_ command:String) -> Bool {
        guard !model.guided, island.request == nil,
              !island.exclusive else { return false }
        let starts: [String:DrivePanel.Topic] = [
            "guide me through chrome":.chrome, "guide me through mail":.mail,
            "guide me through photos":.photos, "guide me through news":.news,
            "guide me through youtube":.youtube
        ]
        if let topic = starts[command] {
            model.mode = .guide
            model.driveTopic = topic.rawValue
            model.driveStep = 0
        } else {
            guard let topic = DrivePanel.Topic(rawValue:model.driveTopic) else { return false }
            switch command {
            case "next", "next step": model.driveStep = min(model.driveStep+1,topic.steps.count-1)
            case "back", "previous step": model.driveStep = max(0,model.driveStep-1)
            case "repeat", "repeat step", "help", "where was i", "simpler", "explain simply": break
            case "dismiss", "dismiss guide":
                if model.continuous && model.mode.teaching { model.mode = .selfDrive }
                model.driveTopic = ""
                model.driveStep = 0
            default: return false
            }
        }
        model.coachHelp = command == "help"
        model.simpleGuide = ["simpler","explain simply"].contains(command)
        if command == "repeat" || command == "repeat step" { pointer.hideCoach() }
        refreshCoach()
        if let topic = DrivePanel.Topic(rawValue:model.driveTopic) {
            let message = model.coachHelp ? coachingHelp : instruction(topic,model.driveStep)
            NSAccessibility.post(element:panel,notification:.announcementRequested,
                                 userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.high.rawValue])
        }
        return true
    }

    var currentInstruction:String? {
        guard model.continuous, let topic = DrivePanel.Topic(rawValue:model.driveTopic) else { return nil }
        return model.coachHelp ? coachingHelp : instruction(topic,min(topic.steps.count-1,max(0,model.driveStep)))
    }
    private func instruction(_ topic:DrivePanel.Topic,_ index:Int) -> String {
        let full = model.mode == .learn ? topic.lessons[index] : topic.steps[index]
        return model.simpleGuide ? String(full.prefix(while:{ $0 != "." })) + "." : full
    }
    private var coachingHelp:String {
        "Next · Back · Repeat · Simpler · Do it for me · Stop"
    }

    func refreshCoach() {
        guard model.pointHint.isEmpty, let topic = DrivePanel.Topic(rawValue:model.driveTopic), model.pointerVisible,
              !model.practice, !model.guided, !island.paused,
              UserDefaults.standard.object(forKey:"proxa.coach.enabled") as? Bool != false,
              island.page == .drive || (island.page == .compact && model.continuous && model.recording),
              [.idle,.listening,.completed].contains(island.phase) else {
            pointer.hideCoach()
            return
        }
        let index = min(max(0,model.driveStep),topic.steps.count-1)
        let detail = model.coachHelp
            ? coachingHelp
            : instruction(topic,index)
        pointer.coach(title:topic.title,step:"Step \(index+1) of \(topic.steps.count)",detail:detail,
                      avoiding:island.hasCard ? [rail.frame,panel.frame] : [rail.frame])
    }

    func advanceMatchingGuide(_ plan:LaunchPlan,searchEvidence:BrowserManual.ArrivalSample? = nil) {
        guard model.driveStep == 0 else { return }
        switch (model.driveTopic, plan.browser) {
        case ("chrome", .search), ("youtube", .youtube), ("news", .news):
            guard searchEvidence != nil else { return }
        case ("chrome", .searchCanva):
            guard plan.hit != nil else { return }
        case ("mail", nil) where plan.target.bundle == "com.apple.mail": break
        case ("photos", nil) where plan.target.bundle == "com.apple.Photos": break
        default: return
        }
        model.coachHelp = false
        model.driveStep = 1
        refreshCoach()
    }
}
