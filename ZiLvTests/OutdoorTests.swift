import XCTest
import SwiftData
@testable import ZiLv

final class GeoMathTests: XCTestCase {
    func testDistance() {
        // 北京天安门 → 故宫午门约 1.0 公里内；赤道 1 度经度约 111.2 公里
        let d = GeoMath.distance(GeoPoint(lat: 0, lon: 0), GeoPoint(lat: 0, lon: 1))
        XCTAssertEqual(d, 111_195, accuracy: 100)
    }

    func testElevationHysteresis() {
        // 抖动 ±1 米不计入；真正的爬升 100 米、下降 50 米
        var eles: [Double] = []
        for i in 0...100 { eles.append(Double(i) + (i % 2 == 0 ? 1 : -1)) }
        for i in 0...50 { eles.append(100 - Double(i)) }
        let c = GeoMath.elevationChange(eles)
        XCTAssertEqual(c.up, 100, accuracy: 4)
        XCTAssertEqual(c.down, 50, accuracy: 4)
        XCTAssertEqual(GeoMath.elevationChange([5, 6, 5, 6, 5, 6]).up, 0)
    }

    private func line(_ n: Int, step: Double = 0.001) -> [GeoPoint] {
        (0..<n).map { GeoPoint(lat: 30, lon: 120 + Double($0) * step, ele: Double($0) * 10) }
    }

    func testExpandModes() {
        let p = line(5)
        let ob = GeoMath.expand(p, mode: .outAndBack)
        XCTAssertEqual(ob.points.count, 9)
        XCTAssertEqual(ob.turnaround, 4)
        XCTAssertEqual(ob.points.last, p.first)
        XCTAssertEqual(GeoMath.length(ob.points), 2 * GeoMath.length(p), accuracy: 0.01)
        let loop = GeoMath.expand(p, mode: .loop)
        XCTAssertEqual(loop.points.last, p.first)
        XCTAssertEqual(GeoMath.expand(p, mode: .oneWay).points, p)
        XCTAssertFalse(GeoMath.looksLikeLoop(p))
        XCTAssertTrue(GeoMath.looksLikeLoop(loop.points))
    }

    func testProjectionOnOutAndBackDoesNotJumpToReturnLeg() {
        let ob = GeoMath.expand(line(11), mode: .outAndBack)
        var t = RouteTracker(points: ob.points, turnaroundIndex: ob.turnaround)
        let total = t.total
        // 去程走到第 3 个点附近：进度约 3/20，不能被认成回程（17/20）
        _ = t.update(GeoPoint(lat: 30.00001, lon: 120.0005))
        _ = t.update(GeoPoint(lat: 30.00001, lon: 120.003))
        XCTAssertEqual(t.fraction, 0.15, accuracy: 0.02)
        // 走到折返点
        var events: [RouteTracker.Event] = []
        for k in 4...10 { events += t.update(GeoPoint(lat: 30, lon: 120 + Double(k) * 0.001)) }
        XCTAssertTrue(events.contains(.turnaround))
        XCTAssertEqual(t.fraction, 0.5, accuracy: 0.02)
        // 回程
        for k in stride(from: 9, through: 0, by: -1) { events += t.update(GeoPoint(lat: 30, lon: 120 + Double(k) * 0.001)) }
        XCTAssertTrue(events.contains(.finished))
        XCTAssertEqual(t.remaining, 0, accuracy: 35)
        XCTAssertGreaterThan(total, 1800)
    }

    func testOffRouteEvents() {
        var t = RouteTracker(points: line(10))
        XCTAssertEqual(t.update(GeoPoint(lat: 30, lon: 120.002)), [])
        let off = t.update(GeoPoint(lat: 30.001, lon: 120.003))   // 往北约 110 米
        guard case .offRoute(let d)? = off.first else { return XCTFail("\(off)") }
        XCTAssertEqual(d, 110, accuracy: 5)
        XCTAssertTrue(t.isOffRoute)
        XCTAssertEqual(t.update(GeoPoint(lat: 30, lon: 120.004)), [.backOnRoute])
    }

    func testResampleAndEstimates() {
        let p = line(1000, step: 0.0001)
        let r = GeoMath.resample(p, maxPoints: 100)
        XCTAssertEqual(r.count, 100)
        XCTAssertEqual(r.first, p.first)
        XCTAssertEqual(r.last, p.last)
        XCTAssertEqual(GeoMath.length(r), GeoMath.length(p), accuracy: 1)
        // 10 公里、爬升 600 米：10/4.5 + 1 ≈ 3.2 小时
        XCTAssertEqual(GeoMath.estimatedHours(distanceM: 10_000, ascentM: 600), 3.22, accuracy: 0.01)
        // 70 kg 爬升 500 米约 330 千卡
        XCTAssertEqual(GeoMath.climbKcal(ascentM: 500, weightKg: 70), 328, accuracy: 5)
        XCTAssertEqual(GeoMath.paceText(metersPerSecond: 1000.0 / 360), "6'00\"")
    }
}

final class RouteImporterTests: XCTestCase {
    func testGPXTrackWithMetadata() throws {
        let gpx = """
        <?xml version="1.0"?><gpx version="1.1" creator="AllTrails" xmlns="http://www.topografix.com/GPX/1/1">
        <metadata><name>Mount Tam Loop</name></metadata>
        <wpt lat="37.92" lon="-122.59"><name>观景台</name></wpt>
        <trk><name>Mount Tam Loop</name><trkseg>
        <trkpt lat="37.9000" lon="-122.6000"><ele>100</ele><time>2026-05-01T08:00:00Z</time></trkpt>
        <trkpt lat="37.9010" lon="-122.6010"><ele>120.5</ele><time>2026-05-01T08:05:00Z</time></trkpt>
        <trkpt lat="37.9020" lon="-122.6020"><ele>140</ele></trkpt>
        </trkseg></trk></gpx>
        """
        let r = try XCTUnwrap(RouteImporter.parse(Data(gpx.utf8), ext: "gpx").first)
        XCTAssertEqual(r.name, "Mount Tam Loop")
        XCTAssertEqual(r.points.count, 3)
        XCTAssertEqual(r.points[1].ele, 120.5)
        XCTAssertNotNil(r.points[0].time)
        XCTAssertTrue(r.hasTimes)
        XCTAssertEqual(r.waypoints.first?.name, "观景台")
    }

    func testGPXRouteOnlyAndMultipleTracks() throws {
        let rte = #"<gpx><rte><name>计划路线</name><rtept lat="30" lon="120"/><rtept lat="30.01" lon="120.01"/></rte></gpx>"#
        XCTAssertEqual(try RouteImporter.parse(Data(rte.utf8), ext: "gpx").first?.points.count, 2)
        let two = #"<gpx><trk><name>A</name><trkseg><trkpt lat="30" lon="120"/><trkpt lat="30.1" lon="120"/></trkseg></trk><trk><name>B</name><trkseg><trkpt lat="31" lon="121"/><trkpt lat="31.1" lon="121"/></trkseg></trk></gpx>"#
        XCTAssertEqual(try RouteImporter.parse(Data(two.utf8), ext: "gpx").map(\.name), ["A", "B"])
    }

    func testKMLLineStringAndGxTrack() throws {
        let kml = """
        <kml xmlns="http://www.opengis.net/kml/2.2" xmlns:gx="http://www.google.com/kml/ext/2.2"><Document><name>两步路轨迹</name>
        <Placemark><name>起点</name><Point><coordinates>116.1,40.1,50</coordinates></Point></Placemark>
        <Placemark><name>线路</name><LineString><coordinates>
          116.1,40.1,50 116.2,40.2,80
          116.3,40.3,120
        </coordinates></LineString></Placemark>
        <Placemark><gx:Track><when>2026-01-01T00:00:00Z</when><when>2026-01-01T00:01:00Z</when>
        <gx:coord>116.1 40.1 50</gx:coord><gx:coord>116.2 40.2 60</gx:coord></gx:Track></Placemark>
        </Document></kml>
        """
        let rs = try RouteImporter.parse(Data(kml.utf8), ext: "kml")
        XCTAssertEqual(rs.count, 2)
        XCTAssertEqual(rs[0].name, "线路")
        XCTAssertEqual(rs[0].points.map(\.lat), [40.1, 40.2, 40.3])
        XCTAssertEqual(rs[0].points[2].ele, 120)
        XCTAssertEqual(rs[0].waypoints.first?.name, "起点")
        XCTAssertTrue(rs[1].hasTimes)
        XCTAssertEqual(rs[1].name, "两步路轨迹", "没有名称的轨迹用文档名")
    }

    func testKMZDeflated() throws {
        let data = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAIAABui10DimKsBgAAADIAAAAMAAAAaW1hZ2VzL2EucG5nq6ggFQAAUEsDBBQAAAAIAABui10tDE+cyAAAACkBAAAHAAAAZG9jLmttbE3PTw7BQBQG8KtI1828mfoTI8/YWFpInKCpCRP6RtqhTmHvArZiRVi4DMEtFE11+8v38r0Pe+t4XlvpJDWWup5g3OspnOWWO6Vdb+rcogOQZRmzC00TkzLSDvIEBCzwFPZttIw1OYUUxlq9dtv74fDY7B/nK8KXcDgPIx2HyazI3E6X57EaGBjSI5cYmiiMrE3GhkKnUyVEi4l2m/t1yaQMuC84r/1QFljPsVmg5AU2uB+UyfJc+EJwhGoBQrUaKo/Cf9dnrHoDUEsBAhQDFAAAAAgAAG6LXQOKYqwGAAAAMgAAAAwAAAAAAAAAAAAAAIABAAAAAGltYWdlcy9hLnBuZ1BLAQIUAxQAAAAIAABui10tDE+cyAAAACkBAAAHAAAAAAAAAAAAAACAATAAAABkb2Mua21sUEsFBgAAAAACAAIAbwAAAB0BAAAAAA=="))
        let r = try XCTUnwrap(RouteImporter.parse(data, ext: "kmz").first)
        XCTAssertEqual(r.name, "主路线")
        XCTAssertEqual(r.points.count, 4)
        XCTAssertEqual(r.points[2].ele, 200)
        // 扩展名不对时按内容识别
        XCTAssertEqual(try RouteImporter.parse(data, ext: "zip").first?.points.count, 4)
    }

    func testTCX() throws {
        let tcx = """
        <TrainingCenterDatabase><Activities><Activity Sport="Running"><Id>2026-03-01T07:00:00Z</Id><Lap><Track>
        <Trackpoint><Time>2026-03-01T07:00:00Z</Time><Position><LatitudeDegrees>31.2</LatitudeDegrees><LongitudeDegrees>121.4</LongitudeDegrees></Position><AltitudeMeters>5</AltitudeMeters></Trackpoint>
        <Trackpoint><Time>2026-03-01T07:00:10Z</Time><HeartRateBpm><Value>120</Value></HeartRateBpm></Trackpoint>
        <Trackpoint><Time>2026-03-01T07:00:20Z</Time><Position><LatitudeDegrees>31.21</LatitudeDegrees><LongitudeDegrees>121.41</LongitudeDegrees></Position><AltitudeMeters>7</AltitudeMeters></Trackpoint>
        </Track></Lap></Activity></Activities></TrainingCenterDatabase>
        """
        let r = try XCTUnwrap(RouteImporter.parse(Data(tcx.utf8), ext: "tcx").first)
        XCTAssertEqual(r.points.count, 2, "没有位置的点跳过")
        XCTAssertEqual(r.points[1].ele, 7)
    }

    func testGeoJSON() throws {
        let j = #"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"西湖环线"},"geometry":{"type":"LineString","coordinates":[[120.14,30.25,10],[120.15,30.26],[120.16,30.25,12]]}},{"type":"Feature","properties":{"name":"断桥"},"geometry":{"type":"Point","coordinates":[120.15,30.26]}}]}"#
        let r = try XCTUnwrap(RouteImporter.parse(Data(j.utf8), ext: "geojson").first)
        XCTAssertEqual(r.name, "西湖环线")
        XCTAssertEqual(r.points.count, 3)
        XCTAssertNil(r.points[1].ele)
        XCTAssertEqual(r.waypoints.first?.name, "断桥")
    }

    func testErrorsAndGarbage() {
        XCTAssertThrowsError(try RouteImporter.parse(Data("hello".utf8), ext: "txt"))
        XCTAssertThrowsError(try RouteImporter.parse(Data("<gpx></gpx>".utf8), ext: "gpx"))
        XCTAssertThrowsError(try RouteImporter.parse(Data([0x50, 0x4B, 0x03, 0x04, 0, 0]), ext: "kmz"))
        // 0,0 和越界坐标被过滤
        let bad = #"<gpx><trk><trkseg><trkpt lat="0" lon="0"/><trkpt lat="95" lon="10"/><trkpt lat="30" lon="120"/></trkseg></trk></gpx>"#
        XCTAssertThrowsError(try RouteImporter.parse(Data(bad.utf8), ext: "gpx"))
    }

    func testGPXRoundTrip() throws {
        let pts = [GeoPoint(lat: 30, lon: 120, ele: 10, time: Date(timeIntervalSince1970: 1_800_000_000)),
                   GeoPoint(lat: 30.01, lon: 120.01, ele: 12.5)]
        let data = GPXWriter.gpx(name: "我的 <轨迹> & 路线", points: pts)
        let r = try XCTUnwrap(RouteImporter.parse(data, ext: "gpx").first)
        XCTAssertEqual(r.name, "我的 <轨迹> & 路线")
        XCTAssertEqual(r.points.count, 2)
        XCTAssertEqual(r.points[1].ele, 12.5)
        XCTAssertEqual(r.points[0].time, pts[0].time)
    }
}

final class OutdoorServiceTests: XCTestCase {
    func testElevationParseAndInterpolate() {
        XCTAssertEqual(ElevationService.parse(Data(#"{"elevation":[38.0,120.5]}"#.utf8)), [38, 120.5])
        XCTAssertEqual(ElevationService.parse(Data("oops".utf8)), [])
        let pts = (0..<5).map { GeoPoint(lat: 30, lon: 120 + Double($0) * 0.001) }
        let out = ElevationService.interpolate(pts, cumulative: GeoMath.cumulative(pts), sampleIdx: [0, 4], eles: [100, 200])
        XCTAssertEqual(out.map { $0.ele ?? -1 }, [100, 125, 150, 175, 200].map(Double.init), accuracy: 0.5)
    }

    func testWeatherParse() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let t0 = 1_800_000_000 - 1800
        let json = """
        {"current":{"temperature_2m":21.4,"apparent_temperature":20.1,"weather_code":61,"wind_speed_10m":12,"wind_gusts_10m":55},
         "hourly":{"time":[\(t0),\(t0 + 3600),\(t0 + 7200)],"temperature_2m":[21,20,18],"precipitation_probability":[10,70,40],"weather_code":[2,61,61]},
         "daily":{"sunrise":[\(t0 - 20000)],"sunset":[\(1_800_000_000 + 3000)]}}
        """
        let w = try XCTUnwrap(WeatherService.parse(Data(json.utf8), now: now))
        XCTAssertEqual(w.temperature, 21.4)
        XCTAssertEqual(w.summary, "雨")
        XCTAssertEqual(w.hours.count, 3)
        XCTAssertEqual(w.maxRainChance, 70)
        let warn = w.warnings(now: now)
        XCTAssertTrue(warn.contains { $0.contains("降水概率 70%") })
        XCTAssertTrue(warn.contains { $0.contains("阵风") })
        XCTAssertTrue(warn.contains { $0.contains("日落") })
        XCTAssertNil(WeatherService.parse(Data("{}".utf8)))
    }

    func testTileMath() {
        // 北京香山附近：15 级中心图块 26959/12406（与标准 slippy map 公式一致）
        let keys = MapTileStore.tiles(along: [GeoPoint(lat: 39.99, lon: 116.19)], zooms: 15...15)
        XCTAssertEqual(keys.count, 9, "14 级以上沿线两侧各一块")
        XCTAssertTrue(keys.contains("15/26959/12406"), "\(keys)")
        // 10 公里路线的离线包规模合理
        let route = (0..<100).map { GeoPoint(lat: 39.95 + Double($0) * 0.0009, lon: 116.19) }
        let n = MapTileStore.tiles(along: route).count
        XCTAssertGreaterThan(n, 30)
        XCTAssertLessThan(n, MapTileStore.maxTilesPerPack)
    }

    func testPackDeletionKeepsSharedTiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MapTileStore(root: dir)
        for k in ["1/0/0", "1/0/1", "1/1/1"] { try Data([1, 2, 3]).write(to: store.fileURL(k)) }
        try Data([9]).write(to: store.fileURL("2/0/0"))   // 浏览缓存
        let packs = [MapTileStore.Pack(id: "a", name: "A", createdAt: .now, tiles: ["1/0/0", "1/0/1"], bytes: 6),
                     MapTileStore.Pack(id: "b", name: "B", createdAt: .now, tiles: ["1/0/1", "1/1/1"], bytes: 6)]
        try JSONEncoder().encode(packs).write(to: dir.appendingPathComponent("packs.json"))
        XCTAssertEqual(store.browseCacheBytes().count, 1)
        store.delete(packIDs: ["a"])
        XCTAssertNil(store.cached("1/0/0"), "只属于 A 的图块删除")
        XCTAssertNotNil(store.cached("1/0/1"), "B 也在用的图块保留")
        XCTAssertEqual(store.packs.map(\.id), ["b"])
        store.clearBrowseCache()
        XCTAssertNil(store.cached("2/0/0"))
        XCTAssertNotNil(store.cached("1/1/1"))
        try? FileManager.default.removeItem(at: dir)
    }

    func testRouteModelTotalsAndPayload() {
        let path = (0..<11).map { GeoPoint(lat: 30, lon: 120 + Double($0) * 0.001, ele: 100 + Double($0) * 10) }
        let r = OutdoorRoute(name: "测试", path: path, mode: .oneWay, source: .planned)
        XCTAssertEqual(r.ascentM, 100, accuracy: 1)
        XCTAssertTrue(r.hasElevation)
        let one = r.totals
        r.mode = .outAndBack
        XCTAssertEqual(r.totals.distance, one.distance * 2, accuracy: 0.1)
        XCTAssertEqual(r.totals.ascent, 100, accuracy: 1)
        let p = r.watchPayload(activityRaw: 24)
        XCTAssertEqual(p.points.count, 21)
        XCTAssertEqual(p.turnaroundIndex, 10)
        XCTAssertEqual(p.distanceM, r.totals.distance, accuracy: 0.1)
        let big = OutdoorRoute(name: "长", path: (0..<5000).map { GeoPoint(lat: 30 + Double($0) * 0.0001, lon: 120) }, mode: .loop, source: .imported)
        XCTAssertLessThanOrEqual(big.watchPayload(activityRaw: 24).points.count, 601)
    }
}

private func XCTAssertEqual(_ a: [Double], _ b: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}

@MainActor
final class OutdoorRecorderTests: XCTestCase {
    private func route() -> [GeoPoint] {
        (0...20).map { GeoPoint(lat: 30, lon: 120 + Double($0) * 0.001, ele: 100 + Double($0) * 10) }
    }

    func testIngestDistanceElevationFallbackAndProgress() {
        let r = OutdoorRecorder()
        let path = route()
        r.setRoute(path, turnaround: nil, name: "测试")
        r.start()
        let t0 = Date()
        for k in 0...10 {
            r.ingest(GeoPoint(lat: 30.00001, lon: 120 + Double(k) * 0.001, time: t0.addingTimeInterval(Double(k) * 60)))
        }
        // 抖动点不计入
        r.ingest(GeoPoint(lat: 30.00001, lon: 120.01001, time: t0.addingTimeInterval(700)))
        // 精度差的点不计入
        r.ingest(GeoPoint(lat: 30.01, lon: 120.01, time: t0.addingTimeInterval(710)), accuracy: 80)
        XCTAssertEqual(r.track.count, 11)
        XCTAssertEqual(r.distance, GeoMath.length(Array(path.prefix(11))), accuracy: 5)
        XCTAssertEqual(r.altitude ?? 0, 200, accuracy: 2, "没有 GPS 海拔时按路线海拔估计")
        XCTAssertEqual(r.ascent, 100, accuracy: 5)
        XCTAssertEqual(r.tracker?.fraction ?? 0, 0.5, accuracy: 0.02)
        XCTAssertGreaterThan(r.movingSeconds, 500)
        r.togglePause()
        r.ingest(GeoPoint(lat: 30, lon: 120.015, time: t0.addingTimeInterval(800)))
        XCTAssertEqual(r.track.count, 11, "暂停时不记录")
        r.togglePause()
        r.finish()
        XCTAssertEqual(r.state, .finished)
    }

    func testOffRouteEventSetsMessage() {
        let r = OutdoorRecorder()
        r.setRoute(route(), turnaround: nil, name: nil)
        r.start()
        r.ingest(GeoPoint(lat: 30, lon: 120.002, time: .now))
        r.ingest(GeoPoint(lat: 30.002, lon: 120.003, time: .now.addingTimeInterval(60)))
        XCTAssertEqual(r.tracker?.isOffRoute, true)
        XCTAssertTrue(r.lastEvent?.contains("偏离路线") == true)
    }

    func testOutdoorSaveCalories() {
        let p = UserProfile(weightKg: 70)
        let flat = OutdoorSave.calories(activity: "徒步登山", minutes: 120, ascent: 0, profile: p)
        let hill = OutdoorSave.calories(activity: "徒步登山", minutes: 120, ascent: 600, profile: p)
        XCTAssertEqual(hill.kcal - flat.kcal, GeoMath.climbKcal(ascentM: 600, weightKg: 70), accuracy: 1)
        let rec = OutdoorSave.record(activity: "徒步登山", start: .now, minutes: 120, distanceM: 8000, ascent: 600, descent: 590,
                                     track: route(), routeName: "香山", profile: p)
        XCTAssertEqual(rec.distanceKm, 8)
        XCTAssertEqual(rec.track.count, 21)
        XCTAssertEqual(rec.routeName, "香山")
    }
}

@MainActor
final class WatchOutdoorSyncTests: XCTestCase {
    func testReceiveOutdoorResultCreatesTrackRecordAndDedupes() throws {
        let container = try ModelContainer(for: UserProfile.self, WorkoutRecord.self, WorkoutPlan.self, WorkoutSession.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        context.insert(UserProfile())
        let hid = UUID().uuidString
        // 之前从「健康」导入过同一条
        context.insert(WorkoutRecord(exerciseName: "徒步", category: .cardio, durationMinutes: 90, met: 6, calories: 400,
                                     healthWorkoutID: hid, importedFromHealth: true))
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let track = (0..<50).map { GeoPoint(lat: 30, lon: 120 + Double($0) * 0.001, ele: 100 + Double($0), time: start.addingTimeInterval(Double($0) * 60)) }
        let o = WatchOutdoorResult(uid: "w1", activityName: "徒步登山", routeID: "r", routeName: "香山", start: start,
                                   end: start.addingTimeInterval(3000), movingSeconds: 2900, distanceM: 4800, ascentM: 49, descentM: 0,
                                   activeEnergyKcal: 321, averageHeartRate: 120, track: track, healthWorkoutID: hid)
        // 经 WatchConnectivity 编解码
        let decoded = try XCTUnwrap(WatchCoding.decode(WatchOutdoorResult.self, from: WatchCoding.encode(o)))
        WatchSync.shared.receiveOutdoor(decoded, context: context)
        WatchSync.shared.receiveOutdoor(decoded, context: context)   // 重复送达
        let records = try context.fetch(FetchDescriptor<WorkoutRecord>())
        XCTAssertEqual(records.count, 1, "去重，并替换之前从「健康」导入的同一条")
        let r = try XCTUnwrap(records.first)
        XCTAssertEqual(r.sessionUID, "w1")
        XCTAssertEqual(r.calories, 321, "用手表测得的活动能量")
        XCTAssertEqual(r.track.count, 50)
        XCTAssertEqual(r.distanceKm, 4.8)
        XCTAssertEqual(r.ascentM, 49)
        XCTAssertEqual(r.routeName, "香山")
        XCTAssertEqual(r.healthWorkoutID, hid)
        XCTAssertTrue(r.importedFromHealth, "手表已写入「健康」，iPhone 不再重复写")
    }

    func testRoutePayloadRoundTrip() throws {
        let r = OutdoorRoute(name: "往返", path: (0..<10).map { GeoPoint(lat: 30, lon: 120 + Double($0) * 0.001, ele: 50) },
                             mode: .outAndBack, source: .planned)
        let p = r.watchPayload(activityRaw: 24)
        let back = try XCTUnwrap(WatchCoding.decode(OutdoorRoutePayload.self, from: WatchCoding.encode(p)))
        XCTAssertEqual(back, p)
        XCTAssertLessThan(WatchCoding.encode(p)?.count ?? .max, 100_000, "传输体积适中")
    }
}

final class SatelliteSignalTests: XCTestCase {
    func testLevels() {
        let now = Date()
        XCTAssertEqual(SatelliteSignal.from(accuracy: 5, lastFix: now, now: now), .strong)
        XCTAssertEqual(SatelliteSignal.from(accuracy: 20, lastFix: now, now: now), .fair)
        XCTAssertEqual(SatelliteSignal.from(accuracy: 65, lastFix: now, now: now), .weak)
        XCTAssertEqual(SatelliteSignal.from(accuracy: -1, lastFix: now, now: now), .none, "无效定位")
        XCTAssertEqual(SatelliteSignal.from(accuracy: 5, lastFix: now.addingTimeInterval(-30), now: now), .none, "超过 20 秒没有定位")
        XCTAssertEqual(SatelliteSignal.from(accuracy: nil, lastFix: nil, now: now), .none)
    }

    @MainActor
    func testRecorderTracksAccuracyEvenWhenRejected() {
        let r = OutdoorRecorder()
        r.start()
        r.ingest(GeoPoint(lat: 30, lon: 120, time: .now), accuracy: 80)
        XCTAssertEqual(r.signal(), .weak)
        XCTAssertTrue(r.track.isEmpty, "精度差的点不进轨迹，但信号图标照常显示")
        r.ingest(GeoPoint(lat: 30, lon: 120, time: .now), accuracy: 4)
        XCTAssertEqual(r.signal(), .strong)
        XCTAssertEqual(r.track.count, 1)
    }
}

final class OutdoorPersonalTests: XCTestCase {
    func testPaceProfileRecoversPersonalSpeeds() throws {
        // 这个人平路 5 公里/时、每小时爬升 400 米
        let rs: [(km: Double, ascent: Double, hours: Double)] = [(8, 200, 8 / 5 + 0.5), (12, 800, 12 / 5 + 2), (6, 0, 1.2), (15, 1200, 3 + 3)]
        let f = try XCTUnwrap(PaceProfile.fit(rs))
        XCTAssertEqual(f.flatKmh, 5, accuracy: 0.1)
        XCTAssertEqual(f.climbMph, 400, accuracy: 10)
        XCTAssertEqual(PaceProfile.hours(f, distanceM: 10_000, ascentM: 400), 3, accuracy: 0.05)
        XCTAssertNil(PaceProfile.fit(Array(rs.prefix(2))), "少于 3 次不拟合")
        // 全是平路：退回只拟合平路速度
        let flat = try XCTUnwrap(PaceProfile.fit([(5, 0, 1), (10, 0, 2), (8, 0, 1.6)]))
        XCTAssertEqual(flat.flatKmh, 5, accuracy: 0.1)
        XCTAssertEqual(flat.climbMph, 600)
    }

    func testSafetyMessageAndStalePacks() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let msg = SafetyCheckIn.message(routeName: "香山环线", activity: "徒步登山", start: start, eta: start.addingTimeInterval(3 * 3600),
                                        startPoint: GeoPoint(lat: 39.992, lon: 116.188))
        XCTAssertTrue(msg.contains("香山环线"))
        XCTAssertTrue(msg.contains("maps.apple.com/?ll=39.99200,116.18800"))
        let p = MapTileStore.Pack(id: "a", name: "A", createdAt: start, tiles: [], bytes: 0)
        XCTAssertTrue(p.isStale(now: start.addingTimeInterval(61 * 86400)))
        var used = p; used.lastUsed = start.addingTimeInterval(50 * 86400)
        XCTAssertFalse(used.isStale(now: start.addingTimeInterval(61 * 86400)))
        // 旧版本保存的地图包没有 lastUsed 字段
        let old = #"[{"id":"x","name":"X","createdAt":1800000000,"tiles":[],"bytes":0}]"#
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        XCTAssertNoThrow(try decoder.decode([MapTileStore.Pack].self, from: Data(old.utf8)))
    }
}

/// 重复导入同一条路线：起终点、点数、长度都基本一致才算相同
final class RouteDedupeTests: XCTestCase {
    private func track(_ n: Int, start: Double = 120, step: Double = 0.0005, lat: Double = 30) -> [GeoPoint] {
        (0..<n).map { GeoPoint(lat: lat, lon: start + Double($0) * step) }
    }

    func testSameTrackDetected() {
        let a = track(200)
        XCTAssertTrue(RouteDedupe.isSame(a, a))
        // 补了海拔、起点抖动几米：仍是同一条
        var b = a.map { GeoPoint(lat: $0.lat, lon: $0.lon, ele: 50) }
        b[0] = GeoPoint(lat: a[0].lat + 0.00005, lon: a[0].lon)
        XCTAssertTrue(RouteDedupe.isSame(a, b))
        // 少一两个点也算
        var c = a; c.remove(at: 100)
        XCTAssertTrue(RouteDedupe.isSame(a, c))
    }

    func testDifferentTracksNotMerged() {
        let a = track(200)
        // 反方向走同一条路：起终点对调
        XCTAssertFalse(RouteDedupe.isSame(a, a.reversed()))
        // 同一起点但更长
        XCTAssertFalse(RouteDedupe.isSame(a, track(260)))
        // 起终点相同、点数相同，但中间绕远（长度差很多）
        var detour = a
        for i in 50..<150 { detour[i] = GeoPoint(lat: 30.01, lon: a[i].lon) }
        XCTAssertFalse(RouteDedupe.isSame(a, detour))
        // 平移 100 米
        XCTAssertFalse(RouteDedupe.isSame(a, track(200, lat: 30.001)))
        // 空轨迹
        XCTAssertFalse(RouteDedupe.isSame([], a))
    }

    func testFilterNewSkipsExistingAndBatchDuplicates() {
        let a = track(200), b = track(100, start: 121)
        let r = RouteDedupe.filterNew([ImportedRoute(name: "A", points: a),
                                       ImportedRoute(name: "B", points: b),
                                       ImportedRoute(name: "B again", points: b)],
                                      existing: [a])
        XCTAssertEqual(r.kept.map(\.name), ["B"])
        XCTAssertEqual(r.skipped, 2)
        XCTAssertEqual(RouteDedupe.filterNew([ImportedRoute(name: "A", points: a)], existing: []).skipped, 0)
    }

    @MainActor
    func testHealthWorkoutIDPersistsAndExistingLookup() throws {
        let container = try ModelContainer(for: OutdoorRoute.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let route = OutdoorRoute(name: "X", path: track(200), mode: .oneWay, source: .health)
        XCTAssertNil(route.healthWorkoutID)
        route.healthWorkoutID = "ABC"
        ctx.insert(route)
        try ctx.save()
        let fetched = try ctx.fetch(FetchDescriptor<OutdoorRoute>())
        XCTAssertEqual(fetched.first?.healthWorkoutID, "ABC")
        XCTAssertIdentical(RouteDedupe.existing(track(200), in: fetched), route)
        XCTAssertNil(RouteDedupe.existing(track(200, start: 121), in: fetched))
    }
}
