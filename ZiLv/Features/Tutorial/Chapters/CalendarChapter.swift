import Foundation

extension TourChapter {
    /// 日历与统计：日 / 周 / 月切换 → 点一天看当天汇总 → 建议框
    static func calendarStats(_ c: Context) -> TourChapter? {
        TourChapter(id: "calendarStats", title: "日历与统计", symbol: "calendar", steps: [
            TourStep("kind", tab: 1, anchor: "calendar.kind", "日、周、月、年切换", "先看周视图",
                     onEnter: "calendar.showWeek"),
            TourStep("week", tab: 1, anchor: "calendar.week", "每天一个圆环", "外圈运动，里面饮食",
                     onEnter: "calendar.showWeek"),
            TourStep("month", tab: 1, anchor: "calendar.month", "月视图看整个月", "颜色含义看下面图例",
                     onEnter: "calendar.showMonth"),
            TourStep("day", tab: 1, anchor: "calendar.month", "点一天看当天", "先打开今天",
                     .tap("calendar.showDay"), onEnter: "calendar.showMonth"),
            // 上一步的 .tap 已让页面打开今天并滚到顶（这一步不能再带 onEnter，否则会覆盖那个请求）
            TourStep("summary", tab: 1, anchor: "calendar.daySummary", "当天吃了、练了多少", "百分比是目标完成度"),
            TourStep("trainAdvice", tab: 1, anchor: "calendar.trainAdvice", "明天的训练建议", "按这天的记录给出",
                     onEnter: "calendar.scroll.trainAdvice"),
            TourStep("dietAdvice", tab: 1, anchor: "calendar.dietAdvice", "明天的饮食建议", "吃多吃少都会提醒",
                     onEnter: "calendar.scroll.dietAdvice"),
            TourStep("done", tab: 1, anchor: "calendar.kind", "随时点这里切换", "已切回原来的视图",
                     onEnter: "calendar.restore"),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .tab(1), startingAt: "kind")
    }
}
