// 动作库补充数据：背部补充动作。指导内容为本 App 自己编写。
import Foundation

// MARK: - 背：补充动作

extension ExerciseLibrary {
    static let addedBack: [Exercise] = [
        make("仰卧地板划船", .back, .bodyweight, 3.0, [.traps, .lats]),
        make("俯卧毛巾下拉", .back, .bodyweight, 3.0, [.lats, .lowerBack, .traps]),
        make("地面滑行下拉", .back, .bodyweight, 4.0, [.lats, .abs, .biceps]),
        make("坐姿等长引体", .back, .bodyweight, 4.0, [.lats, .biceps, .forearms], .time),
        make("悍马俯身划船", .back, .plateLoaded, 5.0, [.lats, .traps, .biceps, .lowerBack]),
        make("旋转划船", .back, .dumbbell, 5.0, [.lats, .obliques, .traps, .biceps]),
        make("臀桥直臂上拉", .back, .kettlebell, 4.0, [.glutes, .hamstrings, .lats, .abs]),
    ]
}

extension ExerciseGuides {
    static let variantsBack: [String: GuideVariant] = [
        "仰卧地板划船": GuideVariant(base: "反向划船", summary: "仰卧屈膝，用手肘压地把上背抬起，练肩胛后缩和上背",
            keyPoints: [
                "仰卧，屈膝双脚踩地，屈肘约 90° 放在身体两侧",
                "手肘向下压地，夹紧肩胛，把上背和胸口抬离地面",
                "顶端停 1 秒，感受上背收紧",
                "慢慢放回，头颈保持放松",
            ], equipment: "瑜伽垫", replacesSteps: true),
        "俯卧毛巾下拉": GuideVariant(base: "毛巾划船", summary: "俯卧把拉紧的毛巾从头前拉向胸口，模仿下拉动作，练背阔肌和下背",
            keyPoints: [
                "俯卧，双手握住毛巾两端，手臂向前伸直并把毛巾拉紧",
                "胸口和手臂微微抬离地面",
                "屈肘把毛巾拉到头后或胸口上方，肩胛向下向后收",
                "再把手臂伸回前方，全程毛巾保持绷紧",
            ], equipment: "毛巾、瑜伽垫", replacesSteps: true),
        "地面滑行下拉": GuideVariant(base: "毛巾划船", summary: "俯卧手压毛巾，靠手臂把身体沿地面往前拖，以体重为阻力练背阔肌",
            keyPoints: [
                "俯卧在光滑地面上，双手压住毛巾放在头前方",
                "收紧核心，双腿伸直并拢",
                "手掌压住毛巾往身体方向拉，带动身体向前滑行",
                "手再伸回前方，重复；地面要干净平滑",
            ], equipment: "毛巾、光滑地面", replacesSteps: true),
        "坐姿等长引体": GuideVariant(base: "辅助引体向上", summary: "坐在低杠下方把身体拉到顶端并静止保持，练引体向上的顶端力量",
            keyPoints: [
                "把杠调到坐在地上伸直手臂刚好能握到的高度",
                "双手握杠，脚跟着地，把胸口拉向杠",
                "在最高点保持，肩膀下沉，不要耸肩",
                "到时间后慢慢放下",
            ], equipment: "低杠或史密斯机", replacesSteps: true),
        "悍马俯身划船": GuideVariant(base: "杠铃划船", summary: "站在挂片式杠杆划船器上俯身拉起把手，轨迹固定的俯身划船",
            keyPoints: [
                "双脚踩稳踏板，屈髋俯身，背部挺直",
                "握住把手，手臂自然伸直",
                "手肘向后上方拉，把手拉向腹部，夹紧肩胛",
                "控制着下放，下背始终不弓",
            ], equipment: "悍马机（挂片式俯身划船器）", replacesSteps: true),
        "旋转划船": GuideVariant(base: "哑铃划船", summary: "单臂划船时让躯干转向拉起的一侧，同时练背部和腹斜肌",
            keyPoints: [
                "分腿站或屈髋俯身，单手持哑铃垂于身前",
                "拉起哑铃的同时把胸口转向这一侧",
                "拉到手肘高过躯干，停顿片刻",
                "转回正中再放下哑铃，做完一侧换另一侧",
            ], equipment: "哑铃", replacesSteps: true),
        "臀桥直臂上拉": GuideVariant(base: "仰卧屈臂上拉", summary: "保持臀桥的同时双手持壶铃做直臂上拉，同时练臀部和背阔肌",
            keyPoints: [
                "仰卧屈膝，双手握壶铃举在胸口上方",
                "顶起臀部成臀桥，想加难度可以抬起一条腿",
                "髋部保持不掉，手臂微屈把壶铃向头后方放下",
                "用背阔肌把壶铃拉回胸口上方",
            ], equipment: "壶铃", replacesSteps: true),
    ]
}
