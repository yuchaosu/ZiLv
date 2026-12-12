import XCTest
@testable import ZiLv

final class AutoSetDetectionTests: XCTestCase {

    // MARK: - 合成信号

    /// 一段时间轴：返回相对本段开始位置的位移（主方向, 侧向, 竖直，米）
    struct Segment {
        var duration: Double
        var gravity: (Double, Double, Double)
        var position: (Double) -> (Double, Double, Double)
    }

    static func smooth(_ f: Double) -> Double { (1 - cos(.pi * min(max(f, 0), 1))) / 2 }

    static func still(_ d: Double, gravity: (Double, Double, Double) = (0, -0.7, -0.7)) -> Segment {
        Segment(duration: d, gravity: gravity) { _ in (0, 0, 0) }
    }

    /// 一次动作：顶端停顿 → 下降 → 上升（深蹲 / 卧推那样先离心后向心）
    static func rep(pause: Double = 0.8, down: Double = 1.1, up: Double = 0.9, depth: Double = 0.5,
                    gravity: (Double, Double, Double) = (0, -0.7, -0.7)) -> Segment {
        Segment(duration: pause + down + up, gravity: gravity) { t in
            let m = t - pause
            guard m > 0 else { return (0, 0, 0) }
            let z = m < down ? -depth * smooth(m / down) : -depth + depth * smooth((m - down) / up)
            let bump = sin(.pi * m / (down + up))
            return (0.04 * bump * bump, 0.01 * bump * bump, z)
        }
    }

    static func set(_ n: Int, depth: Double = 0.5, up: Double = 0.9) -> [Segment] {
        (0..<n).map { _ in rep(up: up, depth: depth) } + [still(0.8)]
    }

    /// 走动：步行颠簸 + 前后摆动 + 向前移动（手臂下垂，姿态不同）
    static func walk(_ d: Double) -> Segment {
        Segment(duration: d, gravity: (-1, 0, 0)) { t in
            let ramp = smooth(t / 1.0) * smooth((d - t) / 1.0)
            let f = 1.8
            return (0.5 * d * smooth(t / d) + 0.08 * ramp * sin(2 * .pi * f / 2 * t),
                    0.03 * ramp * sin(2 * .pi * f / 2 * t + 1),
                    0.035 * ramp * sin(2 * .pi * f * t))
        }
    }

    /// 挂杠 / 取杠：抬起一点、水平移动一大段、放下
    static func rerack() -> Segment {
        Segment(duration: 2.4, gravity: (0, -0.7, -0.7)) { t in
            let z: Double = t < 0.7 ? 0.12 * smooth(t / 0.7) : (t < 1.7 ? 0.12 : 0.12 * (1 - smooth((t - 1.7) / 0.7)))
            return (0.4 * smooth((t - 0.3) / 1.4), 0, z)
        }
    }

    /// 装杠铃片：从地上提起、横向挂到杠上、手放下
    static func loadPlate() -> Segment {
        Segment(duration: 4.0, gravity: (-0.9, 0.3, 0)) { t in
            let z: Double = t < 1.2 ? 0.7 * smooth(t / 1.2) : (t < 2.4 ? 0.7 : 0.7 * (1 - smooth((t - 2.4) / 1.2)))
            return (0.3 * smooth((t - 0.6) / 1.4), 0.1 * smooth(t / 3), z)
        }
    }

    /// 组间：挂杠、站一会、走动、装片、取杠
    static func restBetweenSets() -> [Segment] {
        [rerack(), still(4), walk(8), still(2), loadPlate(), still(3), loadPlate(), still(3), rerack(), still(2)]
    }

    /// 把时间轴转换成手表采样（加速度为位移的二阶差分 + 偏置 + 噪声）
    static func synth(_ segs: [Segment], rate: Double = 50, noise: Double = 0.08) -> [AutoSetSample] {
        var starts: [Double] = []
        var offsets: [(Double, Double, Double)] = []
        var t = 0.0
        var off = (0.0, 0.0, 0.0)
        for s in segs {
            starts.append(t)
            offsets.append(off)
            let e = s.position(s.duration)
            off = (off.0 + e.0, off.1 + e.1, off.2 + e.2)
            t += s.duration
        }
        let total = t
        func locate(_ time: Double) -> Int {
            var k = 0
            while k + 1 < segs.count, time >= starts[k + 1] { k += 1 }
            return k
        }
        func pos(_ time: Double) -> (Double, Double, Double) {
            let k = locate(min(max(time, 0), total - 1e-9))
            let p = segs[k].position(min(max(time, 0), total) - starts[k])
            return (offsets[k].0 + p.0, offsets[k].1 + p.1, offsets[k].2 + p.2)
        }
        var seed: UInt64 = 11
        func gauss() -> Double {
            func u() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return (Double(seed >> 11) + 0.5) / Double(1 << 53)
            }
            return (-2 * log(u())).squareRoot() * cos(2 * .pi * u())
        }
        let h = 1e-3
        return stride(from: 0.0, to: total, by: 1 / rate).map { t in
            let p0 = pos(t - h), p1 = pos(t), p2 = pos(t + h)
            let g = segs[locate(t)].gravity
            return AutoSetSample(t: 1000 + t,
                                 x: (p0.0 - 2 * p1.0 + p2.0) / (h * h) + 0.04 + noise * gauss(),
                                 y: (p0.1 - 2 * p1.1 + p2.1) / (h * h) - 0.03 + noise * gauss(),
                                 z: (p0.2 - 2 * p1.2 + p2.2) / (h * h) + 0.05 + noise * gauss(),
                                 gx: g.0, gy: g.1, gz: g.2)
        }
    }

    /// 模拟手表：每 1.5 秒送一批采样并分析
    static func run(_ engine: inout AutoSetEngine, _ samples: [AutoSetSample], tail: Double = 10,
                    onEvent: ((AutoSetEvent, inout AutoSetEngine) -> Void)? = nil) -> [AutoSetEvent] {
        var events: [AutoSetEvent] = []
        var all = samples
        if let last = all.last {
            // 结尾静止一段（让最后一组超时结束）
            all += stride(from: 0.02, through: tail, by: 0.02).map {
                AutoSetSample(t: last.t + $0, x: 0.04, y: -0.03, z: 0.05, gx: 0, gy: -0.7, gz: -0.7)
            }
        }
        var i = 0
        while i < all.count {
            let j = min(i + 75, all.count)
            engine.append(Array(all[i..<j]))
            for e in engine.process() {
                events.append(e)
                onEvent?(e, &engine)
            }
            i = j
        }
        return events
    }

    // MARK: - 端到端

    func testFiveByFiveWithRestNoise() {
        var segs: [Segment] = [Self.still(3)]
        for k in 0..<5 {
            segs += Self.set(5)
            if k < 4 { segs += Self.restBetweenSets() }
        }
        var engine = AutoSetEngine(motion: .legs, profile: AutoSetProfile(), plannedReps: 5)
        let events = Self.run(&engine, Self.synth(segs))
        XCTAssertEqual(events.map(\.count), [5, 5, 5, 5, 5])
        for e in events {
            for r in e.reps { XCTAssertEqual(r.rom, 0.5, accuracy: 0.08) }
        }
    }

    func testShortPausesSmallerROM() {
        // 手臂动作：行程小、顶端停顿短
        let one = (0..<6).map { _ in Self.rep(pause: 0.4, down: 0.8, up: 0.6, depth: 0.35) } + [Self.still(1)]
        var engine = AutoSetEngine(motion: .arms, profile: AutoSetProfile(), plannedReps: 6)
        let events = Self.run(&engine, Self.synth([Self.still(3)] + one + Self.restBetweenSets() + one))
        XCTAssertEqual(events.map(\.count), [6, 6])
    }

    func testProfileLearnedBetweenSetsKeepsCounting() {
        var segs: [Segment] = [Self.still(3)]
        for k in 0..<3 {
            segs += Self.set(5)
            if k < 2 { segs += Self.restBetweenSets() }
        }
        var engine = AutoSetEngine(motion: .legs, profile: AutoSetProfile(), plannedReps: 5)
        // 每组记录后用这组的动作学习（手表在撤销期过后做同样的事）
        let events = Self.run(&engine, Self.synth(segs)) { e, eng in
            var p = eng.profile
            p.learn(e.reps)
            eng.updateProfile(p, plannedReps: 5)
        }
        XCTAssertEqual(events.map(\.count), [5, 5, 5])
        XCTAssertTrue(engine.profile.isLearned)
        XCTAssertEqual(engine.segmenter.startReps, 2)
    }

    func testMoreAndFewerRepsDetectedAndFlagged() {
        let segs: [Segment] = [Self.still(3)] + Self.set(7) + Self.restBetweenSets() + Self.set(4) + [Self.still(1)]
        var engine = AutoSetEngine(motion: .legs, profile: AutoSetProfile(), plannedReps: 5)
        let events = Self.run(&engine, Self.synth(segs))
        XCTAssertEqual(events.map(\.count), [7, 4])
        let notes = events.map { AutoSetComparison(detected: $0.count, planned: 5) }
        XCTAssertEqual(notes, [.more(2), .fewer(1)])
        XCTAssertEqual(notes.map(\.note), ["比计划多 2 次", "比计划少 1 次"])
        XCTAssertNil(AutoSetComparison(detected: 5, planned: 5).note)
    }

    func testWalkingRerackAndPlateLoadingNotCounted() {
        let segs: [Segment] = [Self.still(3)] + Self.restBetweenSets() + [Self.walk(15), Self.still(2)] + Self.restBetweenSets()
        var engine = AutoSetEngine(motion: .legs, profile: AutoSetProfile(), plannedReps: 5)
        let events = Self.run(&engine, Self.synth(segs))
        XCTAssertEqual(events.count, 0)
        XCTAssertEqual(engine.liveCount, 0)
    }

    func testManualSetProvidesRepsForLearning() {
        // 档案学的是另一种幅度，这组动作被排除、没有自动记录；手动完成后仍能取出这 5 次来学习
        var p = AutoSetProfile()
        for _ in 0..<10 { p.learn(AutoSetRep(t: 0, rom: 0.2, duration: 0.6, gravity: (0, -0.7, -0.7))) }
        var engine = AutoSetEngine(motion: .legs, profile: p, plannedReps: 5)
        let events = Self.run(&engine, Self.synth([Self.still(3)] + Self.set(5)), tail: 3)
        XCTAssertEqual(events.count, 0)
        let reps = engine.repsForManualSet(count: 5)
        XCTAssertEqual(reps.count, 5)
        XCTAssertTrue(engine.repsForManualSet(count: 9).isEmpty)
    }

    // MARK: - 档案

    func testProfileLearningNarrowsAcceptance() {
        let g = (0.0, -0.7, -0.7)
        var p = AutoSetProfile()
        let wide = AutoSetRep(t: 0, rom: 0.7, duration: 1.0, gravity: g)
        XCTAssertTrue(p.accepts(wide, motion: .press), "没学过时按默认范围接受")
        XCTAssertTrue(p.accepts(AutoSetRep(t: 0, rom: 0.3, duration: 0.8, gravity: (-1, 0, 0)), motion: .press))
        for k in 0..<12 {
            p.learn(AutoSetRep(t: 0, rom: 0.30 + 0.01 * Double(k % 3 - 1), duration: 0.8 + 0.05 * Double(k % 2), gravity: g))
        }
        XCTAssertTrue(p.isLearned)
        XCTAssertEqual(p.romMean, 0.30, accuracy: 0.01)
        XCTAssertTrue(p.accepts(AutoSetRep(t: 0, rom: 0.32, duration: 0.85, gravity: g), motion: .press))
        XCTAssertFalse(p.accepts(wide, motion: .press), "学过后行程差太多被排除")
        XCTAssertFalse(p.accepts(AutoSetRep(t: 0, rom: 0.3, duration: 0.8, gravity: (-1, 0, 0)), motion: .press),
                       "手腕姿态不同被排除")
        XCTAssertTrue(p.accepts(AutoSetRep(t: 0, rom: 0.3, duration: 1.8, gravity: g), motion: .press), "最后几次变慢仍接受")
        XCTAssertLessThan(p.romRange(.press).upperBound - p.romRange(.press).lowerBound,
                          AutoSetMotion.press.defaultROM.upperBound - AutoSetMotion.press.defaultROM.lowerBound)
        // 编解码
        let data = try! JSONEncoder().encode(p)
        XCTAssertEqual(try! JSONDecoder().decode(AutoSetProfile.self, from: data), p)
    }

    func testDefaultRejectsLargeHorizontalMotion() {
        let p = AutoSetProfile()
        XCTAssertFalse(p.accepts(AutoSetRep(t: 0, rom: 0.12, duration: 0.7, horizontal: 0.4), motion: .press))
        XCTAssertFalse(p.accepts(AutoSetRep(t: 0, rom: 0.05, duration: 0.7), motion: .press))
        XCTAssertFalse(p.accepts(AutoSetRep(t: 0, rom: 0.3, duration: 0.1), motion: .press))
        XCTAssertFalse(p.accepts(AutoSetRep(t: 0, rom: 0.3, duration: 0.8), motion: .unsupported))
    }

    // MARK: - 分组

    func testEndOfSetTimeout() {
        var s = AutoSetSegmenter(startReps: 3)
        for k in 0..<3 { XCTAssertNil(s.add(AutoSetRep(t: Double(k) * 3, rom: 0.4, duration: 0.8), accepted: true)) }
        XCTAssertEqual(s.liveCount, 3)
        XCTAssertNil(s.tick(now: 6 + AutoSetSegmenter.setEndTimeout - 0.5), "还没超时")
        // 组内停顿较长（< 超时）仍算同一组
        XCTAssertNil(s.add(AutoSetRep(t: 12.0, rom: 0.42, duration: 1.4), accepted: true))
        XCTAssertNil(s.tick(now: 12 + AutoSetSegmenter.setEndTimeout - 0.1))
        let e = s.tick(now: 12 + AutoSetSegmenter.setEndTimeout)
        XCTAssertEqual(e?.count, 4)
        XCTAssertEqual(s.liveCount, 0)
    }

    func testSetStartNeedsConsecutiveSimilarReps() {
        var s = AutoSetSegmenter(startReps: 3)
        // 两次后间隔太久：不算开始
        _ = s.add(AutoSetRep(t: 0, rom: 0.4, duration: 0.8), accepted: true)
        _ = s.add(AutoSetRep(t: 3, rom: 0.4, duration: 0.8), accepted: true)
        _ = s.add(AutoSetRep(t: 3 + AutoSetSegmenter.startMaxGap + 1, rom: 0.4, duration: 0.8), accepted: true)
        XCTAssertEqual(s.liveCount, 0)
        // 中间夹一个不像的动作：重新计数
        _ = s.add(AutoSetRep(t: 12, rom: 0.4, duration: 0.8), accepted: false)
        _ = s.add(AutoSetRep(t: 14, rom: 0.4, duration: 0.8), accepted: true)
        _ = s.add(AutoSetRep(t: 16, rom: 0.4, duration: 0.8), accepted: true)
        XCTAssertEqual(s.liveCount, 0)
        // 幅度差太多的不算连续
        _ = s.add(AutoSetRep(t: 18, rom: 0.9, duration: 0.8), accepted: true)
        XCTAssertEqual(s.liveCount, 0)
        _ = s.add(AutoSetRep(t: 20, rom: 0.9, duration: 0.8), accepted: true)
        _ = s.add(AutoSetRep(t: 22, rom: 0.85, duration: 0.8), accepted: true)
        XCTAssertEqual(s.liveCount, 3)
        // 组内不像的动作被忽略
        _ = s.add(AutoSetRep(t: 24, rom: 0.3, duration: 0.8), accepted: true)
        XCTAssertEqual(s.liveCount, 3)
        s.reset()
        XCTAssertEqual(s.liveCount, 0)
    }

    func testStartReps() {
        var learned = AutoSetProfile()
        for _ in 0..<8 { learned.learn(AutoSetRep(t: 0, rom: 0.4, duration: 0.8)) }
        XCTAssertEqual(AutoSetEngine.startReps(profile: AutoSetProfile(), plannedReps: 5), 3)
        XCTAssertEqual(AutoSetEngine.startReps(profile: learned, plannedReps: 5), 2)
        XCTAssertEqual(AutoSetEngine.startReps(profile: AutoSetProfile(), plannedReps: 2), 2)
        XCTAssertEqual(AutoSetEngine.startReps(profile: AutoSetProfile(), plannedReps: 1), 2)
    }

    // MARK: - 分类

    func testClassify() {
        XCTAssertEqual(AutoSetMotion.classify(name: "卧推", recordType: .weightReps, bodyPart: "chest", equipment: "barbell"), .press)
        XCTAssertEqual(AutoSetMotion.classify(name: "深蹲", recordType: .weightReps), .legs)
        XCTAssertEqual(AutoSetMotion.classify(name: "哈克深蹲", recordType: .weightReps, bodyPart: "legs", equipment: "machine"), .legs)
        XCTAssertEqual(AutoSetMotion.classify(name: "杠铃划船", recordType: .weightReps), .pull)
        XCTAssertEqual(AutoSetMotion.classify(name: "二头弯举", recordType: .weightReps), .arms)
        for name in ["腿举", "腿屈伸", "坐姿腿弯举", "提踵", "引体向上", "俯卧撑", "双杠臂屈伸", "卷腹"] {
            XCTAssertEqual(AutoSetMotion.classify(name: name, recordType: .weightReps), .unsupported, name)
        }
        XCTAssertEqual(AutoSetMotion.classify(name: "髋外展机", recordType: .weightReps, bodyPart: "glutes", equipment: "machine"), .unsupported)
        XCTAssertEqual(AutoSetMotion.classify(name: "某个自定义腿部器械", recordType: .weightReps, bodyPart: "legs", equipment: "machine"), .unsupported)
        XCTAssertEqual(AutoSetMotion.classify(name: "平板支撑", recordType: .time), .unsupported)
        XCTAssertEqual(AutoSetMotion.classify(name: "跑步", recordType: .distanceTime), .unsupported)
    }
}

