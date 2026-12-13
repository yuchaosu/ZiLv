import Foundation

extension TourChapter {
    /// 小组件、表盘与锁屏：只有说明（居中气泡），再讲手表上的基本操作
    static func widgetsWatch(_ c: Context) -> TourChapter? {
        var steps = [
            TourStep("lock", "训练时锁屏显示进度", "组数、休息倒计时"),
            TourStep("island", "灵动岛也能看休息", "点一下回到训练页"),
            TourStep("liveOff", "锁屏上没出现？", "设置→紫律→实时活动"),
        ]
        if c.watchSupported {
            steps += [
                TourStep("face", "表盘可以加上紫律", "长按表盘→编辑→复杂功能"),
                TourStep("faceShow", "表盘显示还能吃多少", "还有今天的训练"),
                TourStep("watchStart", "手表上点计划开始练", "或点「随时练」"),
                TourStep("autoSet", "点 Ⓐ 打开自动记组", "做完一组自动记下"),
                TourStep("wrist", "点曲线图标测腕部轨迹", "看杠铃路线和速度"),
                TourStep("watchSync", "练完自动同步到手机", "离得远时回来再同步"),
            ]
        }
        return TourChapter(id: "widgetsWatch", title: "小组件、表盘与锁屏", symbol: "applewatch", steps: steps)
    }
}
