import AppKit

@MainActor extension App {
    @discardableResult
    func navigateCoach(_ command:String) -> Bool {
        guard !model.guided, island.request == nil,
              island.page != .meeting, island.page != .writing else { return false }
        let starts: [String:DrivePanel.Topic] = [
            "guide me through chrome":.chrome, "guide me through mail":.mail,
            "guide me through photos":.photos, "guide me through news":.news,
            "guide me through youtube":.youtube
        ]
        if let topic = starts[command] {
            model.driveTopic = topic.rawValue
            model.driveStep = 0
        } else {
            guard let topic = DrivePanel.Topic(rawValue:model.driveTopic) else { return false }
            switch command {
            case "next", "next step": model.driveStep = min(model.driveStep+1,topic.steps.count-1)
            case "back", "previous step": model.driveStep = max(0,model.driveStep-1)
            case "repeat", "repeat step", "help": break
            case "dismiss", "dismiss guide":
                model.driveTopic = ""
                model.driveStep = 0
            default: return false
            }
        }
        model.coachHelp = command == "help"
        if command == "repeat" || command == "repeat step" { pointer.hideCoach() }
        refreshCoach()
        if let topic = DrivePanel.Topic(rawValue:model.driveTopic) {
            let message = model.coachHelp ? coachingHelp : topic.steps[model.driveStep]
            NSAccessibility.post(element:panel,notification:.announcementRequested,
                                 userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.high.rawValue])
        }
        return true
    }

    private var coachingHelp:String {
        "Say “Proxa, next”, “Proxa, back”, “Proxa, repeat” or “Proxa, dismiss”. Say “Stop” to end Drive."
    }

    func refreshCoach() {
        guard let topic = DrivePanel.Topic(rawValue:model.driveTopic), model.pointerVisible,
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
            : topic.steps[index]
        pointer.coach(title:topic.title,step:"Step \(index+1) of \(topic.steps.count)",detail:detail,
                      avoiding:island.hasCard ? [rail.frame,panel.frame] : [rail.frame])
    }

    func advanceMatchingGuide(_ plan:LaunchPlan) {
        guard model.driveStep == 0 else { return }
        switch (model.driveTopic, plan.browser) {
        case ("chrome", .search), ("chrome", .searchCanva), ("youtube", .youtube), ("news", .news): break
        case ("mail", nil) where plan.target.bundle == "com.apple.mail": break
        case ("photos", nil) where plan.target.bundle == "com.apple.Photos": break
        default: return
        }
        model.coachHelp = false
        model.driveStep = 1
    }
}
