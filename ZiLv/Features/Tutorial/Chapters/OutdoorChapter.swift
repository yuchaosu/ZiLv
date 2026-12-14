import SwiftUI

extension TourChapter {
    /// 户外模式：示例路线详情（地图、走法、运动、距离爬升用时、海拔、天气、离线地图、开始）→ 导入示例路线 → 规划路线
    static func outdoor(_ c: Context) -> TourChapter? {
        let home = "outdoorHome", detail = TourDemo.routeDetailScreen, importing = "routeImport"
        let inDetail: [TourEvent: String] = [.close(detail): "demo"]
        let inImport: [TourEvent: String] = [.close(importing): "import"]
        return TourChapter(id: "outdoor", title: "户外模式", symbol: "mountain.2", steps: [
            TourStep(TourChapter.toolsStep, tab: 3, anchor: "training.tools", "点「训练工具」", "户外在这里面",
                     .go(.open(TourChapter.toolsScreen)), onEnter: "training.showRecords"),
            TourStep("entry", anchor: "training.outdoor", "点「户外」", "路线、海拔、天气都在这",
                     .go(.open(home))),
            TourStep("demo", "先看一条示例路线", "示例数据，不会保存"),
            TourStep("map", anchor: "route.map", "这是路线地图", "右上角可换地图样式",
                     onEnter: TourDemo.openRoute, retreat: inDetail),
            TourStep("mode", anchor: "route.mode", "选走法", "单程、往返或环线", retreat: inDetail),
            TourStep("activity", anchor: "route.activity", "选运动类型", "用时按它的速度估算", retreat: inDetail),
            TourStep("stats", anchor: "route.distance", "距离、爬升、预计用时", "随走法、运动自动换算",
                     retreat: inDetail),
            TourStep("elevation", anchor: "route.elevation", "海拔剖面", "哪段在爬坡一看便知",
                     onEnter: "route.scroll.elevation", retreat: inDetail),
            TourStep("weather", anchor: "route.weather", "这里看沿途天气", "引导中不联网获取",
                     onEnter: "route.scroll.weather", retreat: inDetail),
            TourStep("download", anchor: "route.download", "可下载离线地图", "没信号也能看地形图",
                     onEnter: "route.scroll.download", retreat: inDetail),
            TourStep("start", anchor: "route.start", "这里开始户外记录", "引导中先不开始", .blocked,
                     retreat: inDetail),
            TourStep("back", anchor: .navBack, "点这里返回", "示例路线不会留下", .go(.close(detail))),
            TourStep("import", anchor: "outdoor.import", "导入别的 App 的路线", "先用一条示例路线",
                     .tap(TourDemo.openImport)),
            TourStep("importCheck", anchor: "routeImport.activity", "核对运动和走法", "按轨迹速度自动预选",
                     retreat: inImport),
            TourStep("importSave", anchor: "routeImport.save", "这里保存路线", "引导中先不保存", .blocked,
                     retreat: inImport),
            TourStep("importCancel", anchor: "outdoor.importCancel", "点「取消」退出", nil, .go(.close(importing))),
            TourStep("plan", anchor: "outdoor.plan", "也可以自己规划", "在地图上点途经点"),
            TourStep("exit", anchor: .navBack, "点这里返回", "回到训练工具", .go(.close(home))),
        ])
        // 第一次打开这个功能时提示，从当前页面开始
        .triggered(by: .open(home), startingAt: "demo")
    }
}

// MARK: - 示例数据

extension TourDemo {
    static let routeDetailScreen = "routeDetail"
    static let openRoute: TourAction = "outdoor.openDemo"
    static let openImport: TourAction = "outdoor.openImportDemo"

    /// 合成的山路：先爬升后下降，一趟约 5 公里。带海拔（不用联网补）
    private static func trail(points n: Int = 120, start: Date? = nil) -> [GeoPoint] {
        (0...n).map { i in
            let t = Double(i) / Double(n)
            let wobble = 0.0009 * sin(9 * .pi * t)
            var p = GeoPoint(lat: 39.990 + 0.022 * t + wobble, lon: 116.170 + 0.020 * sin(.pi * t * 0.9) - wobble,
                             ele: 180 + 380 * pow(sin(.pi * t * 0.55), 2) + 6 * sin(15 * t))
            // 带时间（约 4 公里/时）：导入预览据此预选「徒步登山」
            if let start { p.time = start.addingTimeInterval(t * 75 * 60) }
            return p
        }
    }

    /// 示例路线：从不插入数据库（页面上改走法、运动只改这个临时对象）
    static func route() -> OutdoorRoute {
        OutdoorRoute(name: "示例山路（往返）", path: trail(), mode: .outAndBack, source: .planned)
    }

    /// 示例的导入文件（一条带时间的徒步轨迹）
    static var importedRoute: ImportedRoute {
        ImportedRoute(name: "示例徒步轨迹", points: trail(start: Date(timeIntervalSince1970: 1_750_000_000)))
    }
}

// MARK: - 页面接入（只在引导里出现）

extension View {
    /// 户外首页：引导打开示例路线
    func outdoorTourDemo(profile: UserProfile) -> some View { modifier(OutdoorTourDemoHost(profile: profile)) }
}

private struct OutdoorTourDemoHost: ViewModifier {
    let profile: UserProfile
    @State private var showDemo = false

    func body(content: Content) -> some View {
        content
            .onTourRequest(TourDemo.openRoute) { showDemo = true }
            .navigationDestination(isPresented: $showDemo) { OutdoorTourDemoRoute(profile: profile) }
    }
}

/// 示例路线：真实的路线详情页，路线是不入库的临时对象
private struct OutdoorTourDemoRoute: View {
    let profile: UserProfile
    @State private var route = TourDemo.route()

    var body: some View {
        RouteDetailView(route: route, profile: profile)
            .tourScreen(TourDemo.routeDetailScreen)
    }
}
