import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

// MARK: - 历史记录

/// 轨迹分析入口：历史分析列表，右上角「+」开始新的分析
struct BarPathHomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BarPathSession.date, order: .reverse) private var sessions: [BarPathSession]
    @State private var showNew = false

    var body: some View {
        List {
            if sessions.isEmpty {
                ContentUnavailableView {
                    Label("还没有轨迹分析", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                } description: {
                    Text("拍一段训练视频，自动画出杠铃 / 哑铃 / 壶铃的轨迹，计算每次动作的行程、速度和水平位移；正面拍摄还能分析左右是否平衡。全部在本机完成。\n也可以在 Apple Watch 训练时点「轨迹」，用手表加速度计测量腕部轨迹。")
                } actions: {
                    Button("开始分析") { showNew = true }.buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(sessions) { session in
                NavigationLink {
                    BarPathSessionDetailView(session: session)
                } label: {
                    BarPathSessionRow(session: session)
                }
            }
            .onDelete { offsets in
                for i in offsets {
                    BarPathStorage.delete(sessions[i].videoFilename)
                    context.delete(sessions[i])
                }
            }
        }
        .navigationTitle("轨迹分析")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .tourAnchor("barPath.add")
            }
        }
        .sheet(isPresented: $showNew) { BarPathNewView() }
        .tourScreen("barPathHome")
        .barPathTourDemo()
        .task {
            // 清理未保存的分析留下的视频
            BarPathStorage.removeOrphans(keeping: Set(sessions.map(\.videoFilename)))
        }
    }
}

private struct BarPathSessionRow: View {
    let session: BarPathSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if session.isWrist {
                    Image(systemName: "applewatch").foregroundStyle(.secondary).accessibilityLabel("手表测量")
                }
                Text(session.exerciseName).font(.headline)
                if session.weightKg > 0 {
                    Text(WeightUnit.forExercise(session.exerciseName).text(session.weightKg)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(session.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if !session.isWrist, session.implementKind != .barbell || session.angle == .front {
                    Text("\(session.implementKind.title) · \(session.angle.title)")
                }
                Text("\(session.repCount) 次")
                if session.isCalibrated, session.repCount > 0 {
                    Text("均速 \(session.meanVelocity, specifier: "%.2f") m/s")
                }
                if session.repCount >= 2 {
                    Text("速度损失 \(session.velocityLossPercent, specifier: "%.0f")%")
                }
                if BarPathVideoCompression.shared.isCompressing(session.videoFilename) {
                    Label("压缩视频中", systemImage: "arrow.down.right.and.arrow.up.left")
                        .labelStyle(.titleAndIcon)
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 新的分析

/// 选器械、拍摄角度和视频 → 标记器械并标定尺寸 → 逐帧跟踪 → 结果
struct BarPathNewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]

    @State private var implement = BarPathImplement.barbell
    @State private var viewAngle = BarPathViewAngle.side
    @State private var lift = BarPathImplement.barbell.lifts[0]
    @State private var customName = ""
    /// 不预填建议值：从训练进入时带当次重量，否则空着
    @State private var weightKg: Double = 0
    /// 从训练模式进入时关联的训练
    private var workoutSessionUID = ""
    /// 从训练里的哪个动作进入（结果挂在这个动作下）；nil = 不是从训练动作进入
    private var workoutExerciseName: String?

    init() {}

    /// 训练模式中针对某个动作发起分析：预填器械、动作名与重量（不自动打开相机）
    /// - implement: 训练里按动作器械判断出的器械；nil 时按名字猜
    init(exerciseName: String, weightKg: Double, workoutSessionUID: String, implement: BarPathImplement? = nil) {
        let implement = implement ?? BarPathImplement.guess(from: exerciseName)
        _implement = State(initialValue: implement)
        _plateCm = State(initialValue: implement.defaultDiameterCm)
        if implement.lifts.contains(exerciseName) {
            _lift = State(initialValue: exerciseName)
        } else {
            _lift = State(initialValue: "其他")
            _customName = State(initialValue: exerciseName)
        }
        _weightKg = State(initialValue: max(weightKg, 0))
        self.workoutSessionUID = workoutSessionUID
        if !workoutSessionUID.isEmpty { workoutExerciseName = exerciseName }
    }

    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var loadingVideo = false
    @State private var video: LoadedVideo?

    /// 圆圈中心（归一化显示坐标）与半径（相对画面宽度）
    @State private var center = CGPoint(x: 0.5, y: 0.5)
    @State private var radius: Double = 0.08
    @State private var scaleMode = BarPathScaleMode.size
    @State private var plateCm: Double = 45
    /// 第一帧自动识别杠铃片的状态
    @State private var detection = Detection.idle

    enum Detection { case idle, running, found, notFound }

    @State private var progress: Double?
    @State private var trackTask: Task<Void, Never>?
    @State private var recording: BarPathRecording?
    @State private var showResult = false
    @State private var error: String?

    struct LoadedVideo {
        var filename: String
        var info: BarPathVideoInfo
        var frame: CGImage
        /// 在 App 内录像时手机的平均横滚（度）；相册导入为 nil
        var roll: Double?
        var url: URL { BarPathStorage.url(for: filename) }
    }

    /// 重量单位：按动作 → 所选器械 → 训练单位
    private var weightUnit: WeightUnit {
        WeightUnit.forExercise(name: ExerciseLibrary.canonicalName(exerciseName), equipment: implement.rawValue)
    }
    private var exerciseName: String {
        lift == "其他" ? (customName.trimmingCharacters(in: .whitespaces).isEmpty ? "其他" : customName) : lift
    }

    private var heightCm: Double { profiles.first?.heightCm ?? 0 }

    /// 自动识别只用于从侧面拍的杠铃片（正面看杠铃片是一条竖边，哑铃 / 壶铃形状各异）
    private var autoDetect: Bool { implement == .barbell && viewAngle == .side }

    /// 按直径标定的比例；按身高标定要等跟踪完拿到逐帧姿态再算
    private var sizePixelsPerMetre: Double {
        guard scaleMode == .size, let video else { return 0 }
        return BarPathScale.pixelsPerMetre(radius: radius, videoWidth: video.info.size.width, diameterCm: plateCm)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("动作") {
                    Picker("器械", selection: $implement) {
                        ForEach(BarPathImplement.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .tourAnchor("barPath.implement")
                    Picker("动作", selection: $lift) {
                        ForEach(implement.lifts, id: \.self) { Text($0) }
                    }
                    if lift == "其他" { TextField("动作名称", text: $customName) }
                    HStack {
                        Text(implement == .dumbbell ? "重量（单只）" : "重量")
                        TextField(weightUnit.symbol, value: $weightKg.inWeightUnit(weightUnit).emptyWhenZero, format: .number)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        Text(weightUnit.symbol).foregroundStyle(.secondary)
                    }
                }
                angleSection
                videoSection
                if let video { markSection(video) }
                if video != nil { analyzeSection }
            }
            .navigationTitle("新的轨迹分析")
            .keyboardDoneButton()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        trackTask?.cancel()
                        if let video { BarPathStorage.delete(video.filename) }
                        dismiss()
                    }
                    .tourAnchor("barPath.cancel")
                }
            }
            .navigationDestination(isPresented: $showResult) {
                if let binding = Binding($recording) { BarPathResultView(recording: binding, onSave: save) }
            }
            .interactiveDismissDisabled(video != nil)
            .fullScreenCover(isPresented: $showCamera) {
                // 自定义相机：固定 1080p · 60 帧（不支持时回退并提示）；带水平仪
                BarPathCameraView(viewAngle: viewAngle) { url, roll in
                    showCamera = false
                    if let url { Task { await load(roll: roll) { try BarPathStorage.importVideo(from: url) } } }
                }
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    await load(roll: nil) {
                        guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                            throw BarPathError.readFailed("无法从相册读取视频")
                        }
                        return movie.filename
                    }
                    pickerItem = nil
                }
            }
            .onChange(of: implement) { _, new in
                if !new.lifts.contains(lift) { lift = new.lifts[0] }
                plateCm = new.defaultDiameterCm
                recording = nil
                if autoDetect { detectPlate() } else { detection = .idle }
            }
            .onChange(of: viewAngle) { _, new in
                // 正面看不到杠铃片的圆面，默认按身高标定
                scaleMode = new == .front && heightCm > 0 ? .height : .size
                recording = nil
                if autoDetect { detectPlate() } else { detection = .idle }
            }
            .errorAlert($error)
            .barPathTourCamera(viewAngle: viewAngle)
        }
        .tourScreen("barPathNew")
    }

    // MARK: 拍摄角度

    private var angleSection: some View {
        Section {
            Picker("拍摄角度", selection: $viewAngle) {
                ForEach(BarPathViewAngle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .tourAnchor("barPath.angle")
        } header: {
            Text("拍摄角度")
        } footer: {
            Text(viewAngle == .side
                 ? "侧面：分析\(implement.title)的前后轨迹、速度、脚掌中部与重心、躯干前倾。"
                 : "正面：分析整个动作中左右是否平衡——肩线 / 髋线倾斜、\(implement == .barbell ? "杠铃倾斜" : "两手高度差")、重心左右偏移、膝内扣。手机要水平、正对身体（录像界面有水平仪）。")
        }
    }

    // MARK: 视频

    private var videoSection: some View {
        Section {
            HStack {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("拍摄", systemImage: "video") }
                        .buttonStyle(.bordered)
                }
                PhotosPicker(selection: $pickerItem, matching: .videos, preferredItemEncoding: .current) {
                    Label("相册", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.bordered)
                Spacer()
                if loadingVideo { ProgressView() }
            }
            .disabled(progress != nil)
            .tourAnchor("barPath.video")
            if let info = video?.info {
                Text(String(format: "%.0f×%.0f · %.0f fps · %.1f 秒", info.size.width, info.size.height, info.fps, info.duration)
                     + (video?.roll.map { String(format: " · 手机倾斜 %+.1f°", $0) } ?? ""))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        } header: {
            Text("视频")
        } footer: {
            Text(viewAngle == .side
                 ? "拍摄建议：从侧面拍摄，手机与\(implement.title)同高，全身（含双脚）入镜——用于自动识别、估计重心和脚掌中部；手机固定（三脚架或靠稳），不要跟随移动；\(implement.markTarget)全程在画面内、不被遮挡；尽量用慢动作（120/240 fps），速度更准。"
                 : "拍摄建议：站在训练者正前方，手机竖直、水平（看录像界面的水平仪），镜头大约在腰的高度、对准身体中线，全身（含双脚）入镜；手机固定，不要跟随移动。从相册导入的视频没有手机倾斜数据，倾斜角会受手机是否放正影响。")
        }
    }

    private func load(roll: Double?, _ importer: @escaping () async throws -> String) async {
        loadingVideo = true
        defer { loadingVideo = false }
        do {
            let filename = try await importer()
            let url = BarPathStorage.url(for: filename)
            do {
                let info = try await BarPathTracker.info(for: url)
                let frame = try await BarPathTracker.firstFrame(of: url)
                if let old = video { BarPathStorage.delete(old.filename) }
                video = LoadedVideo(filename: filename, info: info, frame: frame, roll: roll)
                recording = nil
                center = CGPoint(x: 0.5, y: 0.5)
                radius = 0.08
                if autoDetect { detectPlate() } else { detection = .idle }
            } catch {
                BarPathStorage.delete(filename)
                throw error
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: 标记与标定

    /// 第一帧自动找杠铃片：轮廓椭圆检测，人体姿态估计的杠铃位置（深蹲取肩、其他取手腕）作为提示。找到后预填圆圈
    private func detectPlate() {
        guard let video else { return }
        let frame = video.frame, name = exerciseName
        detection = .running
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> (center: CGPoint, radius: Double)? in
                let hint = BarPathPoseDetector.detect(image: frame).flatMap { BodyCOM.barEstimate($0, exerciseName: name) }
                return PlateDetector.detect(in: frame, hint: hint)
            }.value
            guard self.video?.filename == video.filename, autoDetect else { return }
            if let found {
                center = found.center
                radius = min(max(found.radius, 0.02), 0.35)
                detection = .found
            } else {
                detection = .notFound
            }
        }
    }

    private func markSection(_ video: LoadedVideo) -> some View {
        let target = implement.markTarget
        return Section {
            BarPathMarker(image: video.frame, videoSize: video.info.size, center: $center, radius: $radius)
                .listRowInsets(EdgeInsets())
            HStack {
                switch detection {
                case .running:
                    ProgressView().controlSize(.small)
                    Text("正在自动识别杠铃片…")
                case .found:
                    Image(systemName: "checkmark.circle").foregroundStyle(.green)
                    Text("已自动识别杠铃片，请确认位置，不准时拖动调整")
                case .notFound:
                    Image(systemName: "questionmark.circle").foregroundStyle(.orange)
                    Text("没有识别到杠铃片，请手动标记")
                case .idle:
                    Image(systemName: "hand.tap").foregroundStyle(.secondary)
                    Text("点按或拖动，把圆圈放到\(target)上")
                }
                Spacer()
                if autoDetect, detection != .running {
                    Button("重新识别") { detectPlate() }.font(.caption).buttonStyle(.borderless)
                }
            }
            .font(.caption)
            HStack {
                Image(systemName: "circle").font(.caption)
                Slider(value: $radius, in: 0.02...0.35)
                Image(systemName: "circle").font(.title3)
            }
            Picker("尺寸标定", selection: $scaleMode) {
                ForEach(BarPathScaleMode.allCases) { Text($0.title).tag($0) }
            }
            if scaleMode == .size {
                HStack {
                    Text("\(target)直径")
                    TextField("cm", value: $plateCm.emptyWhenZero, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    Text("cm").foregroundStyle(.secondary)
                }
            } else if scaleMode == .height {
                LabeledContent("身高（个人资料）", value: heightCm > 0 ? String(format: "%.0f cm", heightCm) : "未填写")
            }
        } header: {
            Text("标记\(target)")
        } footer: {
            Text(markFooter)
        }
    }

    private var markFooter: String {
        let target = implement.markTarget
        var s = "点按或拖动，把圆圈中心放到\(target)中心"
        switch scaleMode {
        case .size:
            s += "；用滑块让圆圈与\(target)外缘重合。"
            switch implement {
            case .barbell: s += "标准大片直径 45 cm，小片请按实际填写。"
            case .dumbbell: s += "默认 20 cm（常见圆头哑铃 10–30 kg 约 15–24 cm），请用尺量一下哑铃头的直径。"
            case .kettlebell: s += "默认 21 cm（竞技壶铃统一尺寸），普通铸铁壶铃请量球体最宽处。"
            }
            s += "器械直径与跟踪对象在同一平面，是最准的标定方式。"
        case .height:
            s += "，圆圈大致框住\(target)。按身高标定：由人体姿态估计肩到脚踝的长度（约为身高的 78%），需要全身入镜、身体与器械离镜头距离相近，误差约 5–10%。"
        case .none:
            s += "，圆圈大致框住\(target)。不标定时距离以像素显示，不计算 m/s 速度。"
        }
        return s
    }

    // MARK: 分析

    private var analyzeSection: some View {
        Section {
            if let progress {
                VStack(alignment: .leading) {
                    ProgressView(value: progress) { Text("正在逐帧跟踪… \(Int(progress * 100))%") }
                    Button("停止", role: .destructive) { trackTask?.cancel() }.font(.footnote)
                }
            } else {
                Button { startTracking() } label: {
                    Label(recording == nil ? "开始分析" : "重新分析", systemImage: "waveform.path.ecg")
                        .frame(maxWidth: .infinity)
                }
                if recording != nil {
                    Button("查看结果") { showResult = true }.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func startTracking() {
        guard !TutorialCenter.isActive, let video else { return }
        let size = video.info.size
        // 跟踪框：圆圈的外接正方形（换算到归一化坐标）
        let w = 2 * radius, h = 2 * radius * size.width / max(size.height, 1)
        let box = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
        let url = video.url, fps = video.info.fps, name = exerciseName, barKg = weightKg
        let implement = implement, angle = viewAngle, mode = scaleMode, height = heightCm, sizePPM = sizePixelsPerMetre
        progress = 0
        trackTask = Task {
            defer { progress = nil }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await BarPathTracker.track(url: url, initialBox: box, exerciseName: name, implement: implement) { p in
                        Task { @MainActor in if progress != nil { progress = p } }
                    }
                }.value
                let profile = profiles.first
                var ppm = sizePPM
                if mode == .height {
                    ppm = BarPathScale.pixelsPerMetre(poses: result.poses, heightCm: height, videoSize: size)
                    if ppm <= 0 { error = "没能由人体姿态按身高标定（需要全身入镜、个人资料里填写身高），先按未标定显示。" }
                }
                recording = BarPathRecording(videoURL: url, points: result.points, videoSize: size,
                                             fps: fps, pixelsPerMetre: ppm, exerciseName: name, poses: result.poses,
                                             bodyWeightKg: profile?.weightKg ?? 0, barWeightKg: barKg,
                                             female: profile?.sex == .female,
                                             implement: implement, viewAngle: angle, deviceRoll: video.roll)
                showResult = true
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func save() {
        guard !TutorialCenter.isActive, let video, let recording else { return }
        let session = BarPathSession(exerciseName: exerciseName, weightKg: weightKg, videoFilename: video.filename,
                                     fps: recording.fps, videoWidth: recording.videoSize.width,
                                     videoHeight: recording.videoSize.height,
                                     plateDiameterCm: recording.pixelsPerMetre > 0 && scaleMode == .size ? plateCm : 0,
                                     pixelsPerMetre: recording.pixelsPerMetre, points: recording.rawPoints)
        session.workoutSessionUID = workoutSessionUID
        session.workoutExerciseName = workoutExerciseName
        session.implement = implement.rawValue
        session.viewAngle = viewAngle.rawValue
        if let roll = video.roll {
            session.deviceRollDeg = roll
            session.hasDeviceRoll = true
        }
        session.poseData = PoseFrame.encode(recording.poses)
        session.adjustmentsData = BarPathAdjustments.encode(recording.adjustments)
        session.bodyWeightKg = recording.bodyWeightKg
        session.updateSummary()
        context.insert(session)
        // 按设置在后台压缩视频（或删除视频只留数据）；轨迹点和指标始终按原始精度保存
        BarPathVideoCompression.shared.handleSaved(videoFilename: video.filename)
        dismiss()
    }
}

// MARK: - 标记器械（第一帧 + 可拖动圆圈）

struct BarPathMarker: View {
    let image: CGImage
    let videoSize: CGSize
    @Binding var center: CGPoint
    @Binding var radius: Double

    var body: some View {
        let aspect = videoSize.height > 0 ? videoSize.width / videoSize.height : 1
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
                let r = radius * size.width
                let c = CGPoint(x: center.x * size.width, y: center.y * size.height)
                Circle().stroke(Color.yellow, lineWidth: 2)
                    .background(Circle().fill(Color.yellow.opacity(0.12)))
                    .frame(width: 2 * r, height: 2 * r)
                    .position(c)
                Image(systemName: "plus").font(.caption.bold()).foregroundStyle(.yellow).position(c)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                center = CGPoint(x: min(max(g.location.x / size.width, 0), 1),
                                 y: min(max(g.location.y / size.height, 0), 1))
            })
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxHeight: 420)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

// MARK: - 视频来源

/// 从相册导入的视频：在回调里立即复制到 App 目录
struct PickedMovie: Transferable {
    let filename: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            PickedMovie(filename: try BarPathStorage.importVideo(from: received.file))
        }
    }
}

/// 用系统相机录制视频（≈1080p · 30 帧）；仅在自定义相机无法配置时作为退路
struct BarPathVideoRecorder: UIViewControllerRepresentable {
    var onFinish: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video
        picker.videoQuality = .typeHigh
        picker.videoMaximumDuration = 180
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (URL?) -> Void
        init(onFinish: @escaping (URL?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.mediaURL] as? URL)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}

#if DEBUG
#Preview("轨迹分析") {
    let container = try! ModelContainer(for: BarPathSession.self,
                                        configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let points = (0..<300).map { i -> BarPathPoint in
        let t = Double(i) / 30
        return BarPathPoint(t: t, x: 0.5 + 0.01 * sin(t * 3), y: 0.5 + 0.15 * (1 - cos(t * .pi * 2 / 3)) / 2)
    }
    container.mainContext.insert(BarPathSession(exerciseName: "深蹲", weightKg: 100, videoFilename: "demo.mov",
                                                fps: 30, videoWidth: 1080, videoHeight: 1920, plateDiameterCm: 45,
                                                pixelsPerMetre: 600, points: points))
    return NavigationStack { BarPathHomeView() }.modelContainer(container)
}
#endif
