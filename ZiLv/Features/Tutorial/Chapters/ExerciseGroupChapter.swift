import Foundation

extension TourChapter {
    /// 动作组：打开列表 → 新建（加动作、填组数次数；保存拦下）→ 打开示例动作组 → 保存时的覆盖 / 另存为（拦下）
    /// → 力量日里「添加动作组」→ 选一个 → 整块加入（只在没保存的编辑页里）→ 取消关联 → 退出
    static func exerciseGroups(_ c: Context) -> TourChapter? {
        let list = "groupList", editor = "groupEditor", day = "planDayEdit", picker = "groupPicker"
        let backToList: [TourEvent: String] = [.close(list): "open"]
        return TourChapter(id: "exerciseGroups", title: "动作组", symbol: "square.stack.3d.up", steps: [
            TourStep(TourChapter.toolsStep, tab: 3, anchor: "training.tools", "点「训练工具」", "动作组在这里面",
                     .go(.open(TourChapter.toolsScreen)), onEnter: "training.showGroupsLink"),
            TourStep("open", anchor: "training.groups", "点「动作组」", "常一起练的动作存一组",
                     .go(.open(list))),
            TourStep("new", anchor: "groups.new", "点＋新建动作组", nil, .go(.open(editor)), retreat: backToList),
            TourStep("items", anchor: "groupEditor.firstItem", "点动作填组数、次数", "数字不预填，自己填",
                     onEnter: "groupEditor.demoItems", retreat: [.close(editor): "new"]),
            TourStep("add", anchor: "groupEditor.add", "这里继续加动作", "可拖动排序、左滑删除",
                     retreat: [.close(editor): "new"]),
            TourStep("save", anchor: "groupEditor.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(editor): "new"]),
            TourStep("cancel", anchor: "groupEditor.cancel", "点「取消」退出", "填的内容不会留下",
                     .go(.close(editor))),
            TourStep("openDemo", anchor: "groups.first", "点开示例动作组", "改一改再保存",
                     .go(.open(editor)), retreat: backToList),
            TourStep("overwrite", anchor: "groupEditor.save", "保存时先选「覆盖」", "用到的训练日可一起同步",
                     retreat: [.close(editor): "openDemo"]),
            TourStep("saveAs", anchor: "groupEditor.save", "或选「另存为」", "名字加「(1)」，可改",
                     retreat: [.close(editor): "openDemo"]),
            TourStep("save2", anchor: "groupEditor.save", "这里保存", "引导中先不保存", .blocked,
                     retreat: [.close(editor): "openDemo"]),
            TourStep("cancel2", anchor: "groupEditor.cancel", "点「取消」退出", "原来的动作组不变",
                     .go(.close(editor))),
            TourStep("addGroup", anchor: "planDay.addGroup", "力量日里点这里", "整组加到这一天",
                     .go(.open(picker)), onEnter: "groups.openDemoDay", retreat: backToList),
            TourStep("pick", anchor: "groupPicker.first", "选一个动作组", nil,
                     .tap("groupPicker.demoPick"), retreat: [.close(picker): "addGroup", .close(day): "addGroup"]),
            TourStep("block", anchor: "planDay.block", "整组加在这里", "上面写着组名",
                     retreat: [.close(day): "addGroup"]),
            TourStep("unlink", anchor: "planDay.block", "左滑可「取消关联」", "变回普通动作",
                     retreat: [.close(day): "addGroup"]),
            TourStep("dayCancel", anchor: "planDay.cancel", "点「取消」退出", "这一天不会改",
                     .go(.close(day))),
            TourStep("back", anchor: .navBack, "点这里返回", "也可从左边缘向右滑", .go(.close(list))),
        ])
            // 第一次打开这个功能时提示，从当前页面开始
            .triggered(by: .open(list), startingAt: "new")
    }
}

/// 动作组一章的示例数据：只在引导里显示，从不插入数据库
extension TourDemo {
    @MainActor private static func item(_ name: String, _ sets: Int, _ reps: String, rest: Int, kg: Double? = nil) -> PlanExercise? {
        guard let e = ExerciseLibrary.named(name) else { return nil }
        var pe = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: sets,
                              reps: reps, durationMinutes: 0, restSeconds: rest, tip: "")
        pe.weightKg = kg
        pe.recomputeStrengthMinutes()
        return pe
    }

    /// 列表和选择页里的示例动作组
    @MainActor static let exerciseGroups: [ExerciseGroup] = [
        ExerciseGroup(name: "示例 · 推", items: [item("卧推", 4, "6-8", rest: 120, kg: 60), item("上斜哑铃卧推", 3, "8-10", rest: 90, kg: 20),
                                                item("绳索夹胸", 3, "12-15", rest: 60, kg: 15)].compactMap { $0 }),
        ExerciseGroup(name: "示例 · 核心", items: [item("平板支撑", 3, "45 秒", rest: 45), item("卷腹", 3, "15", rest: 45)].compactMap { $0 }),
    ]

    /// 新建页里的示例：一个填好了，一个还没填
    @MainActor static var newGroupItems: [PlanExercise] {
        var rdl = item("罗马尼亚硬拉", 3, "", rest: 0)
        rdl?.sets = 0
        return [item("深蹲", 4, "5", rest: 150, kg: 80), rdl].compactMap { $0 }
    }

    /// 力量日示例（计划没插入数据库，编辑页不保存）
    @MainActor static var groupPlanDay: (WorkoutPlan, PlanDay) {
        let day = PlanDay(weekdayIndex: 0, title: "示例 · 力量日", focus: "", isRest: false,
                          exercises: [item("硬拉", 3, "5", rest: 150, kg: 100)].compactMap { $0 }, kindRaw: DayKind.strength.rawValue)
        return (WorkoutPlan(goal: .gainMuscle, title: "示例计划", summary: "", days: [day]), day)
    }
}
