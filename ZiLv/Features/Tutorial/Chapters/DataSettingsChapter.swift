import Foundation

extension TourChapter {
    /// 数据与设置：单位与营养标准（只讲不改）→ 存储管理（清理被拦下）→ 备份与导出（恢复被拦下）→ 关于 → 使用指南
    static func dataSettings(_ c: Context) -> TourChapter? {
        let units = "units", storage = "storage", backup = "backup", about = "about"
        let inUnits: [TourEvent: String] = [.close(units): "units"]
        let inStorage: [TourEvent: String] = [.close(storage): "storage"]
        let inBackup: [TourEvent: String] = [.close(backup): "backup"]
        let inAbout: [TourEvent: String] = [.close(about): "about"]
        return TourChapter(id: "dataSettings", title: "数据与设置", symbol: "gearshape.2", steps: enterSettings() + [
            TourStep("units", tab: 4, anchor: "settings.units", "点「单位与营养标准」", "公斤 / 磅都在这里改",
                     .go(.open(units))),
            TourStep("body", anchor: "units.body", "体重、训练单位分开选", "记录按公斤存，随时换",
                     onEnter: "units.scroll.body", retreat: inUnits),
            TourStep("equipment", anchor: "units.equipment", "按器械单独设单位", "哑铃磅、杠铃片公斤",
                     onEnter: "units.scroll.equipment", retreat: inUnits),
            TourStep("exercise", anchor: "units.exercise", "某个动作单独设单位", "训练中点单位也能切",
                     onEnter: "units.scroll.exercise", retreat: inUnits),
            TourStep("step", anchor: "units.step", "＋ / − 每次加减多少", "按健身房的档位改",
                     onEnter: "units.scroll.step", retreat: inUnits),
            TourStep("volume", anchor: "units.volume", "液体：毫升或盎司", "喝水、饮料按这个记",
                     onEnter: "units.scroll.volume", retreat: inUnits),
            TourStep("unitsBack", anchor: .navBack, "点这里返回", "引导中改动不会保存", .go(.close(units))),
            TourStep("storage", tab: 4, anchor: "settings.storage", "点「存储管理」", "看看占了多少空间",
                     .go(.open(storage))),
            TourStep("usage", anchor: "storage.usage", "各类数据各占多少", "记录、照片、视频、地图",
                     retreat: inStorage),
            TourStep("clean", anchor: "storage.maps", "地图缓存在这里清理", "引导中先不清理", .blocked,
                     retreat: inStorage),
            TourStep("storageBack", anchor: .navBack, "点这里返回", "自己的记录不会被清理", .go(.close(storage))),
            TourStep("backup", tab: 4, anchor: "settings.backup", "点「备份与导出」", "换手机前先备份",
                     .go(.open(backup))),
            TourStep("make", anchor: "backup.make", "这里生成备份", "存到「文件」或 iCloud",
                     retreat: inBackup),
            TourStep("export", anchor: "backup.export", "导出表格（CSV）", "可以用 Excel 打开",
                     retreat: inBackup),
            TourStep("restore", anchor: "backup.restore", "这里从备份恢复", "引导中先不恢复", .blocked,
                     retreat: inBackup),
            TourStep("backupBack", anchor: .navBack, "点这里返回", "数据只保存在本机", .go(.close(backup))),
            TourStep("about", tab: 4, anchor: "settings.about", "点「关于紫律」", "版本和数据来源",
                     .go(.open(about))),
            TourStep("version", anchor: "about.version", "这里是版本号", "反馈问题时附上",
                     retreat: inAbout),
            TourStep("copyright", anchor: "about.copyright", "这里是版权信息", "点开看完整说明",
                     retreat: inAbout),
            TourStep("sources", anchor: "about.sources", "数据与图片的来源", "营养数据、地图等出处",
                     onEnter: "about.scroll.sources", retreat: inAbout),
            TourStep("aboutBack", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(about))),
            TourStep("guide", tab: 4, anchor: "settings.guide", "使用指南在这里", "每一章都能再看"),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(units), startingAt: "body")
    }
}
