import Foundation

extension TourChapter {
    /// Apple 健康与通知：设置 → Apple 健康（立即同步被拦下，不弹授权）→ 通知提醒（只讲开关，不改）
    static func healthNotify(_ c: Context) -> TourChapter? {
        let health = "healthSettings", notify = "notifySettings"
        let inHealth: [TourEvent: String] = [.close(health): "health"]
        let inNotify: [TourEvent: String] = [.close(notify): "notify"]
        return TourChapter(id: "healthNotify", title: "Apple 健康与通知", symbol: "heart.text.square",
                           steps: enterSettings() + [
            TourStep("health", tab: 4, anchor: "settings.health", "点「Apple 健康」", "体重、训练、饮食同步",
                     .go(.open(health))),
            TourStep("autoSync", anchor: "health.autoSync", "打开就会自动同步", "训练、饮食、体重写入健康",
                     retreat: inHealth),
            TourStep("syncNow", anchor: "health.syncNow", "这里立即同步", "引导中先不同步", .blocked,
                     retreat: inHealth),
            TourStep("healthBack", anchor: .navBack, "点这里返回", "权限在「健康」App 里改",
                     .go(.close(health))),
            TourStep("notify", tab: 4, anchor: "settings.notify", "点「通知提醒」", "提醒都在本机排定",
                     .go(.open(notify))),
            TourStep("permission", anchor: "notify.permission", "先看系统通知权限", "没允许就点下面开启",
                     retreat: inNotify),
            TourStep("protein", anchor: "notify.protein", "蛋白质不够时提醒", "晚上 7:30 还差就提醒",
                     retreat: inNotify),
            TourStep("rest", anchor: "notify.rest", "组间休息到点提醒", "锁屏时也会提醒",
                     onEnter: "notify.scroll.rest", retreat: inNotify),
            TourStep("outdoor", anchor: "notify.outdoor", "户外偏离路线提醒", "超时没结束也会提醒",
                     onEnter: "notify.scroll.outdoor", retreat: inNotify),
            TourStep("notifyBack", anchor: .navBack, "点这里返回", "引导中改动不会保存", .go(.close(notify))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(health), startingAt: "autoSync")
    }

    /// 进入设置：从章节列表开始时先返回，否则从「我的」点进去
    static func enterSettings() -> [TourStep] {
        let list = leaveTourList(toProfile: false)
        if !list.isEmpty { return list }
        return [TourStep("settings", tab: 4, anchor: "profile.settings", "点「设置」", "设置都在这里",
                         .go(.open("settings")), onEnter: "profile.scroll.settings")]
    }
}
