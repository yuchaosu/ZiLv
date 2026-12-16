import XCTest
@testable import ZiLv

/// 训练中 iPhone ⇄ 手表的握手确认同步
@MainActor
final class LiveSyncTests: XCTestCase {
    /// 假的 WatchConnectivity：记下发出的消息，测试决定回执还是报错
    final class FakeTransport {
        var canSync = true
        var reachable = true
        var sent: [[String: Any]] = []
        var replies: [(LiveReply) -> Void] = []
        var failures: [(Error) -> Void] = []

        var transport: LiveLink.Transport {
            LiveLink.Transport(canSync: { [unowned self] in canSync }, isReachable: { [unowned self] in reachable },
                               send: { [unowned self] m, r, f in sent.append(m); replies.append(r); failures.append(f) })
        }
    }

    struct Dropped: Error {}

    private func stateLink(_ fake: FakeTransport, outbox: @escaping () -> LiveStateOutbox, ack: @escaping (String, Int) -> Void) -> LiveLink {
        let l = LiveLink(name: "测试", transport: fake.transport)
        l.retryDelay = .milliseconds(10)
        l.next = {
            guard let p = outbox().pending else { return nil }
            return (["s": p.data], p.version, p.uid)
        }
        l.onAck = { uid, v, _ in ack(uid, v) }
        return l
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(80)) }

    // MARK: 丢消息后重发

    func testDroppedMessageIsResentUntilAcked() async {
        let fake = FakeTransport()
        var outbox = LiveStateOutbox()
        let link = stateLink(fake, outbox: { outbox }, ack: { outbox.ack(uid: $0, version: $1) })
        let v = outbox.stage(uid: "t1", encode: { Data("v\($0)".utf8) })!
        link.kick()
        XCTAssertEqual(fake.sent.count, 1)
        // 第一次没送到：报错后自动重发
        fake.failures[0](Dropped())
        await settle()
        XCTAssertEqual(fake.sent.count, 2, "失败后应重发")
        XCTAssertNotNil(outbox.pending)
        // 第二次收到回执：不再重发
        fake.replies[1](LiveReply(ack: v))
        await settle()
        XCTAssertNil(outbox.pending)
        link.kick()
        XCTAssertEqual(fake.sent.count, 2, "确认后不再发送")
    }

    /// 结束训练后 iPhone 还在收尾（等手表结果、查「健康」要几秒），这期间定时刷新又发一版状态，
    /// 手表会把已结束的训练重新显示出来、再也收不到结束。结束了的训练不能再排队
    func testEndedTrainingIsNotStagedAgain() {
        var outbox = LiveStateOutbox()
        outbox.stage(uid: "t1", encode: { Data("v\($0)".utf8) })
        outbox.end(uid: "t1")
        XCTAssertNil(outbox.pending)
        XCTAssertNil(outbox.stage(uid: "t1", encode: { Data("v\($0)".utf8) }), "已结束的训练不能再发状态")
        XCTAssertNil(outbox.pending)
        // 下一场训练照常
        XCTAssertNotNil(outbox.stage(uid: "t2", encode: { Data("v\($0)".utf8) }))
        XCTAssertEqual(outbox.pending?.uid, "t2")
    }

    func testNoReplyTimesOutAndResends() {
        let fake = FakeTransport()
        var outbox = LiveStateOutbox()
        let link = stateLink(fake, outbox: { outbox }, ack: { outbox.ack(uid: $0, version: $1) })
        outbox.stage(uid: "t1", encode: { Data("v\($0)".utf8) })
        let t0 = Date.now
        link.kick(now: t0)
        link.kick(now: t0.addingTimeInterval(1))
        XCTAssertEqual(fake.sent.count, 1, "等回执期间不重复发")
        link.kick(now: t0.addingTimeInterval(30))
        XCTAssertEqual(fake.sent.count, 2, "既没回执也没报错：超时后重发")
    }

    func testRapidChangesSendOnlyLatestVersion() async {
        let fake = FakeTransport()
        var outbox = LiveStateOutbox()
        let link = stateLink(fake, outbox: { outbox }, ack: { outbox.ack(uid: $0, version: $1) })
        let v1 = outbox.stage(uid: "t1", encode: { Data("\($0)".utf8) })!
        link.kick()
        // 等回执期间又改了两次
        outbox.stage(uid: "t1", encode: { Data("\($0)".utf8) })
        link.kick()
        let v3 = outbox.stage(uid: "t1", encode: { Data("\($0)".utf8) })!
        link.kick()
        XCTAssertEqual(fake.sent.count, 1)
        fake.replies[0](LiveReply(ack: v1))
        await settle()
        // 合并：只再发一次，发的是最新一版
        XCTAssertEqual(fake.sent.count, 2)
        XCTAssertEqual(fake.sent[1]["s"] as? Data, Data("\(v3)".utf8))
        fake.replies[1](LiveReply(ack: v3))
        await settle()
        XCTAssertNil(outbox.pending)
        XCTAssertEqual(fake.sent.count, 2)
    }

    func testQueuedWhileUnreachableThenSentOnReconnect() {
        let fake = FakeTransport()
        fake.reachable = false
        var outbox = LiveStateOutbox()
        let link = stateLink(fake, outbox: { outbox }, ack: { outbox.ack(uid: $0, version: $1) })
        outbox.stage(uid: "t1", encode: { Data("\($0)".utf8) })
        link.kick()
        XCTAssertTrue(fake.sent.isEmpty, "连不上时排队")
        fake.reachable = true
        link.kick()   // sessionReachabilityDidChange
        XCTAssertEqual(fake.sent.count, 1, "连上后补发")
    }

    // MARK: 没有手表时不发送

    func testNoWatchMeansNoSendNoRetry() async {
        let fake = FakeTransport()
        fake.canSync = false
        var outbox = LiveStateOutbox()
        let link = stateLink(fake, outbox: { outbox }, ack: { outbox.ack(uid: $0, version: $1) })
        outbox.stage(uid: "t1", encode: { Data("\($0)".utf8) })
        link.kick()
        await settle()
        link.kick()
        XCTAssertTrue(fake.sent.isEmpty)
    }

    func testPhoneLiveNotStagedWithoutWatch() {
        // 单元测试的模拟器没有配对手表：iPhone 训练状态不进发送队列
        guard !WatchSync.shared.canSyncTraining else { return }
        let s = WatchLiveState(uid: "no-watch", title: "测试", startedAt: .now, elapsed: 0, sentAt: .now, heartRate: 0, activeEnergy: 0,
                               exercises: [], current: 0, currentSet: 0, restEnd: nil, restTotal: 0, isPaused: false, origin: .phone)
        WatchSync.shared.sendPhoneLive(s)
        XCTAssertNil(WatchSync.shared.phoneOutbox.pending)
        let before = WatchSync.shared.commandQueue.items.count
        WatchSync.shared.sendLiveCommand(.skipRest)
        XCTAssertEqual(WatchSync.shared.commandQueue.items.count, before, "没有手表时操作不排队")
    }

    // MARK: 乱序 / 旧版本被忽略

    func testOlderVersionIgnored() {
        var gate = LiveVersionGate()
        XCTAssertEqual(gate.check(uid: "a", version: 5), .apply)
        XCTAssertEqual(gate.check(uid: "a", version: 3), .stale)
        XCTAssertEqual(gate.check(uid: "a", version: 5), .stale, "同一版本重复到达也不再应用")
        XCTAssertEqual(gate.check(uid: "a", version: 6), .apply)
        XCTAssertEqual(gate.check(uid: "b", version: 1), .apply, "新的训练重新开始")
        XCTAssertEqual(gate.check(uid: "b", version: nil), .apply, "旧版本没有版本号：照旧应用")
    }

    func testPhoneIgnoresOutOfOrderWatchState() {
        let uid = "order-\(UUID().uuidString)"
        func state(_ v: Int, reps: Int) -> WatchLiveState {
            WatchLiveState(uid: uid, title: "测试", startedAt: .now, elapsed: 0, sentAt: .now, heartRate: 0, activeEnergy: 0,
                           exercises: [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90,
                                                             sets: [WatchSetDTO(weight: 60, reps: reps)])],
                           current: 0, currentSet: 0, restEnd: nil, restTotal: 0, isPaused: false, version: v)
        }
        let sync = WatchSync.shared
        XCTAssertTrue(sync.handleLive(state(200, reps: 10)))
        XCTAssertFalse(sync.handleLive(state(100, reps: 8)), "晚到的旧版本丢弃")
        XCTAssertEqual(sync.liveFromWatch?.exercises[0].sets[0].reps, 10)
        sync.handleLiveEnded(uid: uid)
    }

    func testVersionsSurviveRestart() {
        // App 重启后计数不从 1 开始（否则会被当成旧版本）
        var a = LiveStateOutbox()
        let v1 = a.stage(uid: "x", now: Date(timeIntervalSince1970: 1_000), encode: { _ in Data() })!
        var b = LiveStateOutbox()   // 重启
        let v2 = b.stage(uid: "x", now: Date(timeIntervalSince1970: 1_001), encode: { _ in Data() })!
        XCTAssertGreaterThan(v2, v1)
    }

    // MARK: 回传不覆盖本地新值

    func testEchoDoesNotOverwriteLocalEdit() {
        let setID = UUID()
        let ex = [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90,
                                        sets: [WatchSetDTO(id: setID, weight: 60, reps: 8)])]
        var queue = LiveCommandQueue()
        // 本地把次数改成 10（还没被对方确认）
        var edited = ex[0].sets[0]; edited.reps = 10; edited.markFilled(.reps)
        let seq = queue.enqueue(.patchSet(exercise: 0, set: 0, setID: setID,
                                          patch: WatchSetPatch.diff(ex[0].sets[0], edited)!), uid: "t")
        // 对方回传的旧状态（还没执行这条操作）：次数还是 8
        var echo = ex
        for c in queue.unacked(after: nil, uid: "t") { LiveCommandReplay.apply(c, to: &echo) }
        XCTAssertEqual(echo[0].sets[0].reps, 10, "旧回传上重放本地操作")
        // 对方执行后回传（带已执行编号）：不再重放，以对方为准
        var applied = ex; applied[0].sets[0].reps = 10
        XCTAssertTrue(queue.unacked(after: seq, uid: "t").isEmpty)
        queue.ack(uid: "t", upTo: seq)
        XCTAssertNil(queue.batch)
        XCTAssertEqual(applied[0].sets[0].reps, 10)
    }

    func testPhoneDisplaysPendingEditOverWatchEcho() {
        // iPhone 改了手表训练的一组：手表的旧状态到达时，iPhone 显示的仍是刚改的值
        let uid = "echo-\(UUID().uuidString)"
        let setID = UUID()
        var queue = LiveCommandQueue()
        var newSet = WatchSetDTO(id: setID, weight: 60, reps: 12); newSet.markFilled(.reps)
        queue.enqueue(.patchSet(exercise: 0, set: 0, setID: setID,
                                patch: WatchSetPatch(fields: [.reps], value: newSet)), uid: uid)
        var shown = [WatchFinishedExercise(name: "卧推", recordType: .weightReps, restSeconds: 90,
                                           sets: [WatchSetDTO(id: setID, weight: 60, reps: 10)])]
        for c in queue.unacked(after: 0, uid: uid) { LiveCommandReplay.apply(c, to: &shown) }
        XCTAssertEqual(shown[0].sets[0].reps, 12)
        XCTAssertEqual(shown[0].sets[0].weight, 60)
    }

    // MARK: 只改次数不动重量

    func testPatchOnlyRepsKeepsWeight() throws {
        let old = WatchSetDTO(weight: 60, reps: 8)
        var new = old; new.reps = 10; new.markFilled(.reps)
        let p = try XCTUnwrap(WatchSetPatch.diff(old, new))
        XCTAssertEqual(p.fields, [.reps])
        // 接收方的重量已经在别处改成 62.5：只改次数，重量不动
        var receiver = WatchSetDTO(id: old.id, weight: 62.5, reps: 8)
        p.apply(to: &receiver)
        XCTAssertEqual(receiver.weight, 62.5)
        XCTAssertEqual(receiver.reps, 10)
        XCTAssertTrue(receiver.isFilled(.reps))
    }

    func testEditFormSendsOnlyChangedFields() throws {
        // 手表开始的训练：手表上设了 10 次；iPhone 表单只改了重量
        let o = WatchSetDTO(weight: 60, reps: 10)
        let p = try XCTUnwrap(WatchLiveSessionView.patch(original: o, weight: 65, entry: nil, reps: 10))
        XCTAssertEqual(p.fields, [.weight])
        var onWatch = WatchSetDTO(id: o.id, weight: 60, reps: 10)
        p.apply(to: &onWatch)
        XCTAssertEqual(onWatch.reps, 10, "次数保持手表上的值，不会变成别的")
        XCTAssertEqual(onWatch.weight, 65)
        XCTAssertNil(WatchLiveSessionView.patch(original: o, weight: 60, entry: nil, reps: 10), "什么都没改不发")
    }

    func testPhoneAppliesPatchFromWatch() {
        let e = ExerciseLibrary.named("卧推")!
        var ex = [SessionExercise(exercise: e, sets: [WorkoutSet(weight: 60, reps: 8), WorkoutSet(weight: 60, reps: 8)])]
        let id = ex[0].sets[1].id
        var v = WatchPayloadMapper.dto(ex[0].sets[1]); v.reps = 6; v.weight = 999
        var end: Date?, total = 90.0
        PhoneSessionBridge.apply(.patchSet(exercise: 0, set: 1, setID: id, patch: WatchSetPatch(fields: [.reps], value: v)),
                                 to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[0].sets[1].reps, 6)
        XCTAssertEqual(ex[0].sets[1].weight, 60, "没列出的字段不动")
    }

    // MARK: 操作排队 / 去重 / 合并

    func testCommandInboxDedupsResentBatch() {
        var queue = LiveCommandQueue()
        queue.enqueue(.toggleSet(exercise: 0, set: 0), uid: "t")
        queue.enqueue(.addSet(exercise: 0), uid: "t")
        var inbox = LiveCommandInbox()
        let b = queue.batch!
        XCTAssertEqual(inbox.accept(b).count, 2)
        // 回执丢了，对方重发同一批：不再执行
        XCTAssertEqual(inbox.accept(b).count, 0)
        queue.enqueue(.skipRest, uid: "t")
        XCTAssertEqual(inbox.accept(queue.batch!), [.skipRest])
    }

    func testConsecutivePatchesOfSameSetMerge() {
        var q = LiveCommandQueue()
        let id = UUID()
        var a = WatchSetDTO(id: id, weight: 60, reps: 8)
        a.reps = 9
        q.enqueue(.patchSet(exercise: 0, set: 0, setID: id, patch: WatchSetPatch(fields: [.reps], value: a)), uid: "t")
        a.weight = 62.5
        q.enqueue(.patchSet(exercise: 0, set: 0, setID: id, patch: WatchSetPatch(fields: [.weight], value: a)), uid: "t")
        a.reps = 10
        q.enqueue(.patchSet(exercise: 0, set: 0, setID: id, patch: WatchSetPatch(fields: [.reps], value: a)), uid: "t")
        XCTAssertEqual(q.items.count, 1, "表冠连续调整只留最新一条")
        guard case .patchSet(_, _, _, let p) = q.items[0].command else { return XCTFail() }
        XCTAssertEqual(Set(p.fields), [.weight, .reps])
        XCTAssertEqual(p.value.reps, 10)
        XCTAssertEqual(p.value.weight, 62.5)
    }

    func testOldCommandsStillDecode() throws {
        // 旧版本的一键修改没有 from
        let json = #"{"editRemaining":{"exercise":1,"weight":60,"reps":8}}"#
        let c = try JSONDecoder().decode(WatchLiveCommand.self, from: Data(json.utf8))
        XCTAssertEqual(c, .editRemaining(exercise: 1, weight: 60, reps: 8, entry: nil, from: nil))
        // 旧版本的状态没有版本号
        let s = WatchLiveState(uid: "x", title: "t", startedAt: .now, elapsed: 0, sentAt: .now, heartRate: 0, activeEnergy: 0,
                               exercises: [], current: 0, currentSet: 0, restEnd: nil, restTotal: 0, isPaused: false)
        let d = try XCTUnwrap(WatchCoding.encode(s))
        XCTAssertNil(WatchCoding.decode(WatchLiveState.self, from: d)?.version)
    }

    // MARK: 剩余组

    func testRemainingFromCurrentSkipsDone() {
        let done = [true, false, true, false, false]
        XCTAssertEqual(RemainingSets.indices(from: RemainingSets.start(from: nil, sets: done, current: 3), done: done), [3, 4])
        XCTAssertEqual(RemainingSets.indices(from: RemainingSets.start(from: nil, sets: done, current: nil), done: done), [1, 3, 4])
        XCTAssertEqual(RemainingSets.indices(from: RemainingSets.start(from: 2, sets: done, current: 0), done: done), [3, 4])
        XCTAssertEqual(RemainingSets.label(2), "更新剩余 2 组")
    }

    func testEditRemainingWithStartIndex() {
        let e = ExerciseLibrary.named("卧推")!
        var ex = [SessionExercise(exercise: e, sets: [WorkoutSet(weight: 50, reps: 8, done: true), WorkoutSet(weight: 50, reps: 8),
                                                      WorkoutSet(weight: 50, reps: 8), WorkoutSet(weight: 50, reps: 8, done: true),
                                                      WorkoutSet(weight: 50, reps: 8)])]
        var end: Date?, total = 90.0
        PhoneSessionBridge.apply(.editRemaining(exercise: 0, weight: 70, reps: 5, from: 2), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertEqual(ex[0].sets.map(\.weight), [50, 50, 70, 50, 70])
        XCTAssertEqual(ex[0].sets.map(\.reps), [8, 8, 5, 8, 5])
        XCTAssertTrue(ex[0].sets[2].isFilled(.reps))
        XCTAssertEqual(ex[0].remainingCount, 3)
    }

    // MARK: 灰色参考值

    func testHintPlanFirstThenPrevious() throws {
        var pe = try XCTUnwrap(WatchPayloadMapper.exercise(PlanExercise(name: "卧推", categoryRaw: ExerciseCategory.strength.rawValue, met: 5,
                                                                         sets: 2, reps: "8-10 次", durationMinutes: 0, restSeconds: 90, tip: "")))
        let prev = [WatchSetDTO(weight: 60, reps: 12), WatchSetDTO(weight: 62.5, reps: 10)]
        var sets = pe.hintedSets(previous: prev)
        XCTAssertEqual(sets.map { $0.hint?.reps }, [9, 9], "次数按计划（旧数据「8-10」取中间值）")
        XCTAssertEqual(sets.map { $0.hint?.weight }, [60, 62.5], "计划没有重量：按上次同一组")
        XCTAssertFalse(sets[0].isFilled(.weight))
        XCTAssertFalse(sets[0].isFilled(.reps))
        XCTAssertTrue(sets[0].showsHint(.reps))
        pe.plannedWeight = 70
        sets = pe.hintedSets(previous: prev)
        XCTAssertEqual(sets.map { $0.hint?.weight }, [70, 70], "计划里有重量：按计划")
        // 不输入直接完成 → 按灰色值记录；填了 0 的保留 0
        var s = sets[0]
        s.reps = 0; s.markFilled(.reps)
        s.adoptHint()
        XCTAssertEqual(s.weight, 70)
        XCTAssertEqual(s.reps, 0)
    }

    func testPhoneSetsGetHintsAndAdoptOnDone() {
        var s = WorkoutSet(reps: 10)   // 计划给了次数，没给重量
        SessionHints.prepare(&s, recordType: .weightReps, mode: .bilateral, previous: WorkoutSet(weight: 55, reps: 6))
        XCTAssertEqual(s.hint?.weight, 55)
        XCTAssertEqual(s.hint?.reps, 10)
        XCTAssertEqual(s.filled, [])
        // 再次打开训练页不重复处理
        var again = s; again.reps = 99; again.markFilled(.reps)
        SessionHints.prepare(&again, recordType: .weightReps, mode: .bilateral, previous: nil)
        XCTAssertEqual(again.reps, 99)
        // 手表上完成这一组（iPhone 训练）：没填的按参考值记录
        let e = ExerciseLibrary.named("卧推")!
        var ex = [SessionExercise(exercise: e, sets: [s])]
        ex[0].sets[0].weight = 0
        var end: Date?, total = 90.0
        PhoneSessionBridge.apply(.toggleSet(exercise: 0, set: 0), to: &ex, restEnd: &end, restTotal: &total)
        XCTAssertTrue(ex[0].sets[0].done)
        XCTAssertEqual(ex[0].sets[0].weight, 55)
        XCTAssertEqual(ex[0].sets[0].reps, 10)
    }

    func testClearFilledRestoresHint() {
        var s = WorkoutSet()
        s.applyHint(SetHint(weight: 40, reps: 12))
        s.reps = 15; s.markFilled(.reps)
        s.clearFilled(.reps)
        XCTAssertEqual(s.reps, 12)
        XCTAssertFalse(s.isFilled(.reps))
    }

    // MARK: 悬浮气泡

    func testBubbleText() {
        let now = Date(timeIntervalSince1970: 10_000)
        let p = TrainingBubbleInfo.phone(title: "上肢推", elapsed: 754, done: 3, total: 12, restEnd: nil, now: now)
        XCTAssertEqual(p.line, "12:34 · 3/12 组")
        let r = TrainingBubbleInfo.phone(title: "上肢推", elapsed: 754, done: 3, total: 12, restEnd: now.addingTimeInterval(45), now: now)
        XCTAssertEqual(r.line, "休息 00:45 · 3/12 组")
        let o = OutdoorLive(activityName: "跑步", routeID: nil, routeName: nil, distanceM: 3456, ascentM: 0, descentM: 0, altitude: nil,
                            speed: 3, fraction: nil, remainingM: nil, isOffRoute: false, lastEvent: nil, track: [])
        let w = WatchLiveState(uid: "o", title: "跑步", startedAt: now, elapsed: 600, sentAt: now, heartRate: 0, activeEnergy: 0,
                               exercises: [], current: 0, currentSet: 0, restEnd: nil, restTotal: 0, isPaused: false, outdoor: o)
        XCTAssertEqual(TrainingBubbleInfo.watch(w, now: now).line, "10:00 · 3.46 km")
    }
}
