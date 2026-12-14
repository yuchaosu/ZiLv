import XCTest
import SwiftData
@testable import ZiLv

@MainActor
final class ExerciseGroupTests: XCTestCase {
    private func container() throws -> ModelContainer {
        try ModelContainer(for: ExerciseGroup.self, WorkoutPlan.self, WorkoutSession.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func item(_ name: String, sets: Int, reps: String, rest: Int = 90) -> PlanExercise {
        let e = ExerciseLibrary.named(name)!
        var pe = PlanExercise(name: e.name, categoryRaw: e.category.rawValue, met: e.met, sets: sets,
                              reps: reps, durationMinutes: 0, restSeconds: rest, tip: "")
        pe.recomputeStrengthMinutes()
        return pe
    }

    private func plan(_ ctx: ModelContext, title: String = "计划", days: [PlanDay]) -> WorkoutPlan {
        let p = WorkoutPlan(goal: .gainMuscle, title: title, summary: "", days: days)
        ctx.insert(p)
        return p
    }

    private func strengthDay(_ i: Int, _ ex: [PlanExercise] = []) -> PlanDay {
        PlanDay(weekdayIndex: i, title: "训练日 \(i)", focus: "", isRest: false, exercises: ex, kindRaw: DayKind.strength.rawValue)
    }

    private func pushGroup(_ ctx: ModelContext) -> ExerciseGroup {
        let g = ExerciseGroup(name: "推", items: [item("卧推", sets: 4, reps: "6-8"), item("俯卧撑", sets: 3, reps: "15", rest: 60)])
        ExerciseGroupStore.save(g, name: "推", note: "", items: g.items, isNew: true, syncDays: false, plans: [], context: ctx)
        return g
    }

    func testCreateAndEditGroup() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseGroup>()).count, 1)
        XCTAssertEqual(g.items.map(\.name), ["卧推", "俯卧撑"])
        XCTAssertTrue(g.items.allSatisfy { $0.groupID == nil })

        var items = g.items
        items.move(fromOffsets: [1], toOffset: 0)
        items[1].sets = 5
        items.append(item("绳索夹胸", sets: 3, reps: "12"))
        ExerciseGroupStore.save(g, name: "  推 · 胸 ", note: "热身后", items: items, isNew: false, syncDays: false, plans: [], context: ctx)
        XCTAssertEqual(g.name, "推 · 胸")
        XCTAssertEqual(g.note, "热身后")
        XCTAssertEqual(g.items.map(\.name), ["俯卧撑", "卧推", "绳索夹胸"])
        XCTAssertEqual(g.items[1].sets, 5)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseGroup>()).count, 1)

        let copy = ExerciseGroupStore.duplicate(g, context: ctx)
        XCTAssertNotEqual(copy.uid, g.uid)
        XCTAssertEqual(copy.items.map(\.name), g.items.map(\.name))
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseGroup>()).count, 2)
    }

    func testDraftItemsNeverPrefilled() throws {
        let d = GroupDraftItem(exercise: ExerciseLibrary.named("深蹲")!)
        XCTAssertEqual(d.pe.sets, 0)
        XCTAssertEqual(d.pe.reps, "")
        XCTAssertEqual(d.pe.restSeconds, 0)
        XCTAssertTrue(d.bySets)
        XCTAssertFalse(d.isComplete)
        var filled = d
        filled.pe.sets = 4; filled.pe.reps = "5"
        XCTAssertTrue(filled.isComplete)
        XCTAssertEqual(filled.finalized.restSeconds, 0)
        let run = GroupDraftItem(exercise: ExerciseLibrary.named("跑步")!)
        XCTAssertFalse(run.bySets)
        XCTAssertEqual(run.pe.durationMinutes, 0)
    }

    func testInsertIntoDayAsBlock() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var day = strengthDay(0, [item("深蹲", sets: 5, reps: "5")])
        let first = day.appendGroup(g)
        XCTAssertEqual(day.exercises.count, 3)
        XCTAssertEqual(first, day.exercises[1].id)
        XCTAssertEqual(day.exercises[1].groupID, g.uid)
        XCTAssertEqual(day.exercises[1].groupBlock, day.exercises[2].groupBlock)
        XCTAssertEqual(day.exercises[2].groupName, "推")
        XCTAssertNil(day.exercises[0].groupID)
        // 新的 id，不和动作组里的相同
        XCTAssertFalse(g.items.map(\.id).contains(day.exercises[1].id))
        // 分段：普通 1 段 + 动作组 1 块
        XCTAssertEqual(day.segments.map(\.exercises.count), [1, 2])
        XCTAssertEqual(day.segments[1].groupName, "推")
        // 同一天再加一次：第二块
        day.appendGroup(g)
        XCTAssertEqual(day.segments.count, 3)
        XCTAssertNotEqual(day.segments[1].groupBlock, day.segments[2].groupBlock)

        // 休息日加：改成力量日
        var rest = PlanDay(weekdayIndex: 6, title: DayKind.rest.title, focus: "", isRest: true, exercises: [])
        rest.appendGroup(g)
        XCTAssertEqual(rest.kind, .strength)
        XCTAssertEqual(rest.title, DayKind.strength.title)

        // 存进计划后能读回（Codable 带上关联字段），手表照常显示
        let p = plan(ctx, days: [day])
        XCTAssertEqual(ExerciseGroupStore.usageCount(g.uid, plans: [p]), 1)
        let payload = WatchPayloadMapper.payload(plan: p, sessions: [])
        XCTAssertEqual(payload.days.first?.exercises.count, 5)
    }

    func testOldPlanDataDecodesWithoutGroupFields() throws {
        let json = #"[{"id":"\#(UUID().uuidString)","name":"卧推","categoryRaw":"strength","met":5,"sets":3,"reps":"8","durationMinutes":10,"restSeconds":90,"tip":""}]"#
        let list = try JSONDecoder().decode([PlanExercise].self, from: Data(json.utf8))
        XCTAssertNil(list[0].groupID)
        XCTAssertNil(list[0].groupBlock)
    }

    func testSyncUpdatesLinkedDays() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var d0 = strengthDay(0, [item("深蹲", sets: 5, reps: "5")]); d0.appendGroup(g)
        var d1 = strengthDay(1); d1.appendGroup(g)
        // d1 单独把俯卧撑改成 4 组（动作组没改俯卧撑 → 同步后保留）；卧推也单独改了（动作组改了卧推 → 用动作组的）
        d1.exercises[1].sets = 4
        d1.exercises[0].reps = "10"
        let d2 = strengthDay(2, [item("硬拉", sets: 3, reps: "5")])
        let p1 = plan(ctx, title: "A", days: [d0, d1])
        let p2 = plan(ctx, title: "B", days: [d2])
        XCTAssertEqual(ExerciseGroupStore.usageCount(g.uid, plans: [p1, p2]), 2)

        var items = g.items
        items[0].sets = 5                                   // 卧推 4 → 5 组
        items.append(item("绳索夹胸", sets: 3, reps: "12"))  // 新加
        let changed = ExerciseGroupStore.save(g, name: "推（新）", note: "", items: items, isNew: false,
                                              syncDays: true, plans: [p1, p2], context: ctx)
        XCTAssertEqual(changed, 2)

        let n0 = p1.days[0], n1 = p1.days[1]
        XCTAssertEqual(n0.exercises.map(\.name), ["深蹲", "卧推", "俯卧撑", "绳索夹胸"])
        XCTAssertEqual(n0.exercises[1].sets, 5)
        XCTAssertNil(n0.exercises[0].groupID)
        XCTAssertTrue(n0.exercises.dropFirst().allSatisfy { $0.groupName == "推（新）" && $0.groupID == g.uid })
        XCTAssertEqual(Set(n0.exercises.dropFirst().compactMap(\.groupBlock)).count, 1)
        XCTAssertEqual(n1.exercises.map(\.name), ["卧推", "俯卧撑", "绳索夹胸"])
        XCTAssertEqual(n1.exercises[0].sets, 5)
        XCTAssertEqual(n1.exercises[0].reps, "6-8")          // 动作组改了卧推：单独改的次数被覆盖
        XCTAssertEqual(n1.exercises[1].sets, 4)              // 动作组没改俯卧撑：保留这一天的 4 组
        XCTAssertEqual(p2.days[0].exercises.map(\.name), ["硬拉"])

        // 删掉一个动作也同步
        ExerciseGroupStore.save(g, name: g.name, note: "", items: Array(g.items.dropFirst()), isNew: false,
                                syncDays: true, plans: [p1, p2], context: ctx)
        XCTAssertEqual(p1.days[1].exercises.map(\.name), ["俯卧撑", "绳索夹胸"])
    }

    func testOnlyGroupLeavesDays() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var d = strengthDay(0); d.appendGroup(g)
        let p = plan(ctx, days: [d])
        var items = g.items; items[0].sets = 8
        ExerciseGroupStore.save(g, name: "推", note: "", items: items, isNew: false, syncDays: false, plans: [p], context: ctx)
        XCTAssertEqual(g.items[0].sets, 8)
        XCTAssertEqual(p.days[0].exercises[0].sets, 4)
    }

    func testUnlinkBlock() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var d = strengthDay(0); d.appendGroup(g); d.appendGroup(g)
        let firstBlock = try XCTUnwrap(d.exercises[0].groupBlock)
        d.unlinkGroupBlock(firstBlock)
        XCTAssertNil(d.exercises[0].groupID)
        XCTAssertNil(d.exercises[1].groupName)
        XCTAssertEqual(d.exercises[2].groupID, g.uid)      // 第二块还关联着
        XCTAssertEqual(d.exercises.count, 4)
        // 同步只改还关联的那块
        let p = plan(ctx, days: [d])
        var items = g.items; items[0].sets = 6
        ExerciseGroupStore.save(g, name: "推", note: "", items: items, isNew: false, syncDays: true, plans: [p], context: ctx)
        XCTAssertEqual(p.days[0].exercises.map(\.sets), [4, 3, 6, 3])
    }

    func testDeleteGroupKeepsDays() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var d = strengthDay(0, [item("深蹲", sets: 5, reps: "5")]); d.appendGroup(g)
        let p = plan(ctx, days: [d])
        ExerciseGroupStore.delete(g, plans: [p], context: ctx)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseGroup>()).count, 0)
        XCTAssertEqual(p.days[0].exercises.map(\.name), ["深蹲", "卧推", "俯卧撑"])
        XCTAssertEqual(p.days[0].exercises[1].sets, 4)
        XCTAssertTrue(p.days[0].exercises.allSatisfy { $0.groupID == nil && $0.groupBlock == nil })
    }

    func testSaveFromDay() throws {
        var d = strengthDay(0, [item("深蹲", sets: 5, reps: "5")])
        d.title = "腿"
        let g = ExerciseGroupStore.draft(from: d)
        XCTAssertEqual(g.name, "腿")
        XCTAssertEqual(g.items.map(\.sets), [5])
        XCTAssertNotEqual(g.items[0].id, d.exercises[0].id)
    }

    func testSaveAsNaming() {
        XCTAssertEqual(ExerciseGroupStore.saveAsName("推", existing: ["推"]), "推(1)")
        XCTAssertEqual(ExerciseGroupStore.saveAsName("推", existing: ["推", "推(1)"]), "推(2)")
        XCTAssertEqual(ExerciseGroupStore.saveAsName("推", existing: ["推", "推(1)", "推(2)"]), "推(3)")
        XCTAssertEqual(ExerciseGroupStore.saveAsName("推(1)", existing: ["推", "推(1)"]), "推(2)")
        XCTAssertEqual(ExerciseGroupStore.saveAsName("推", existing: ["推", "推(2)"]), "推(1)")
    }

    func testSaveAsLeavesOriginalAndDays() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var d = strengthDay(0); d.appendGroup(g)
        let p = plan(ctx, days: [d])
        let before = p.days
        var items = g.items; items[0].sets = 9
        let copy = ExerciseGroupStore.saveAs(name: ExerciseGroupStore.saveAsName(g.name, existing: ["推"]), note: "",
                                             items: items, context: ctx)
        XCTAssertEqual(copy.name, "推(1)")
        XCTAssertEqual(copy.items[0].sets, 9)
        XCTAssertNotEqual(copy.uid, g.uid)
        XCTAssertEqual(g.items[0].sets, 4)
        XCTAssertEqual(g.name, "推")
        XCTAssertEqual(p.days, before)
        XCTAssertEqual(ExerciseGroupStore.usageCount(copy.uid, plans: [p]), 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ExerciseGroup>()).count, 2)
    }

    func testSessionInsertion() throws {
        let c = try container(); let ctx = c.mainContext
        let g = pushGroup(ctx)
        var items = g.items
        items[1].unilateralRaw = true
        let added = PlanSessionBuilder.exercises(from: items, sessions: [])
        XCTAssertEqual(added.map(\.name), ["卧推", "俯卧撑"])
        XCTAssertEqual(added[0].sets.count, 4)
        XCTAssertEqual(added[0].sets.first?.hint?.reps, 7, "计划次数（旧数据「6-8」取中间值）作灰色参考值")
        XCTAssertEqual(added[0].restSeconds, 90)
        XCTAssertEqual(added[1].restSeconds, 60)
        XCTAssertTrue(added[1].isUnilateral)
        // 加到进行中的训练（随时练也一样）
        let s = WorkoutSession(title: "随时练", exercises: PlanSessionBuilder.exercises(from: [item("深蹲", sets: 2, reps: "5")], sessions: []))
        ctx.insert(s)
        s.exercises += added
        XCTAssertEqual(s.exercises.map(\.name), ["深蹲", "卧推", "俯卧撑"])
    }
}
