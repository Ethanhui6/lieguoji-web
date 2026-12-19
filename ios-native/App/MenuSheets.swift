import SwiftUI
import CoreText
import UniformTypeIdentifiers
import LieguojiCore

struct MenuSheet: View {
    @MainActor static var tourWarRules = false

    let model: GameModel
    let controller: MapController
    var openEdicts: () -> Void = {}
    var openEditor: () -> Void = {}
    var wallpaper: () -> Void = {}
    var say: (String) -> Void = { _ in }
    let close: () -> Void
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum ActiveModal: Identifiable {
        case creating, archive, workshopOpen, routeSheetOpen, calendar, notes, authOpen, hubOpen
        case exported(URL)

        var id: String {
            switch self {
            case .creating: return "creating"
            case .archive: return "archive"
            case .workshopOpen: return "workshopOpen"
            case .routeSheetOpen: return "routeSheetOpen"
            case .calendar: return "calendar"
            case .notes: return "notes"
            case .authOpen: return "authOpen"
            case .hubOpen: return "hubOpen"
            case .exported(let url): return url.absoluteString
            }
        }
    }
    @State private var activeModal: ActiveModal?
    @State private var importing = false
    /// 菜单的游戏、画面、推演与战争四个分组。
    @State private var page = MenuSheet.tourWarRules ? "war" : "game"
    @State private var eraText = ""
    @State private var yearText = ""
    @State private var uploadingCloud = false
    @State private var saveRequest: UUID?

    private func saveProgress() {
        guard saveRequest == nil else { return }
        let ticket = UUID(), epoch = model.worldEpoch
        saveRequest = ticket
        Task { @MainActor in
            let ok = await model.saveNow()
            // A save may complete after a swipe dismissal, a new page, or a new world.
            guard saveRequest == ticket else { return }
            saveRequest = nil
            guard epoch == model.worldEpoch else { return }
            GameFeel.shared.notify(ok ? .success : .error)
            say(ok ? "已保存" : "保存失败，上一份存档已保留")
            if ok { close() }
        }
    }

    var body: some View {
        ScrollView {
        LazyVStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: "菜单", subtitle: AppVersion.text, seal: "典")
            AtlasSegmentBar(
                items: [
                    AtlasSegmentItem(value: "game", title: "游戏", glyph: .menu),
                    AtlasSegmentItem(value: "map", title: "画面", glyph: .views),
                    AtlasSegmentItem(value: "play", title: "推演", glyph: .command),
                    AtlasSegmentItem(value: "war", title: "战争", glyph: .war),
                ],
                selection: $page
            )
            .padding(.horizontal, Theme.Layout.pageInset)
            Group {
            switch page {
            case "war":
                WarRuleSettings(model: model)
                Group2 {
                    Button { openEdicts() } label: { MenuRow(symbol: "scroll.fill", title: "外交、同盟、战争期限与停战") }
                        .buttonStyle(.giltRow)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            case "map":
                MapDisplaySettings(controller: controller)
                SectionLabel("性能与帧率")
                Group2 {
                    FrameSettings(controller: controller)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            case "play":
                MenuPlayTabView(
                    model: model,
                    controller: controller,
                    say: say,
                    onExport: { activeModal = .exported($0) }
                )
            default:
                // Keep the first two actions in the same position as the account and
                // secondary tools arrive. Never initialize the online card on the way in.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10)], spacing: 10) {
                    menuTile(title: "返回地图", note: "回到当前视野", symbol: "map", tint: Theme.tealInk, action: close)
                    menuTile(title: saveRequest == nil ? "保存进度" : "正在保存", note: "立存此世卷宗",
                             symbol: "bookmark.fill", tint: Theme.tealInk, action: saveProgress)
                    menuTile(title: "世界卷宗", note: "切换或管理存档", symbol: "books.vertical", tint: Theme.ink) { activeModal = .archive }
                    menuTile(title: "世界编辑", note: "改绘山河与列国", symbol: "paintbrush.pointed.fill", tint: Theme.tealInk) { openEditor() }
                }
                .padding(.horizontal, Theme.Layout.pageInset)

                if StatisticsRead.OpeningBudget.shouldMountDeferredSection(
                    settled: drawerSettled, reducedMotion: reduceMotion) {
                    MenuCloudAccountCard { loggedIn in
                        activeModal = loggedIn ? .hubOpen : .authOpen
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    SectionLabel("世局工具")
                    Group2 {
                        Button { activeModal = .creating } label: {
                            MenuRow(symbol: "globe.asia.australia", title: "开辟新世界")
                        }.buttonStyle(.giltRow)
                        Divider2()
                        Button {
                            GameFeel.shared.tap()
                            if let saved = model.saveCurrentWorldAsCustomScenario() {
                                GameFeel.shared.notify(.success)
                                say("已收录为自建副本「\(saved.title)」并生成高清地图封面")
                            } else {
                                say("当前尚未加载世界地图")
                            }
                        } label: { MenuRow(symbol: "photo.on.rectangle", title: "收录当前世界为自建副本") }.buttonStyle(.giltRow)
                        Divider2()
                        Button { GameFeel.shared.tap(); activeModal = .workshopOpen } label: { MenuRow(symbol: "wand.and.stars", title: "天命工坊") }.buttonStyle(.giltRow)
                        Divider2()
                        Button {
                            GameFeel.shared.tap()
                            activeModal = .routeSheetOpen
                            Task { await model.probeAllRoutes() }
                        } label: { MenuRow(symbol: "antenna.radiowaves.left.and.right", title: "算力引擎与云服线路") }.buttonStyle(.giltRow)
                        Divider2()
                        Button { openEdicts() } label: { MenuRow(symbol: "scroll.fill", title: "天下诏令与规则") }.buttonStyle(.giltRow)
                        Divider2()
                        Button {
                            eraText = model.state?.era ?? ""
                            yearText = "\(model.state?.displayYear ?? 1)"
                            activeModal = .calendar
                        } label: { MenuRow(symbol: "calendar", title: "纪年与日期") }.buttonStyle(.giltRow)
                        Divider2()
                        Button { wallpaper() } label: { MenuRow(symbol: "photo.on.rectangle", title: "壁纸观景模式") }.buttonStyle(.giltRow)
                        Divider2()
                        Button {
                            guard !uploadingCloud else { return }
                            uploadingCloud = true
                            Task {
                                defer { uploadingCloud = false }
                                let res = await model.uploadCurrentToCloud()
                                switch res {
                                case .success(let card):
                                    GameFeel.shared.notify(.success)
                                    say("已上传云端存档「\(card.title)」（\(card.sizeText)）")
                                case .failure(let err):
                                    GameFeel.shared.notify(.error)
                                    say(err.localizedDescription)
                                }
                            }
                        } label: {
                            MenuRow(symbol: "icloud.and.arrow.up", title: uploadingCloud ? "正在上传云端存档…" : "上传当前世界至云端存档")
                        }
                        .buttonStyle(.giltRow)
                        .disabled(uploadingCloud)
                        .opacity(uploadingCloud ? 0.6 : 1)
                        Divider2()
                        Button { Task { if let url = await model.exportCopy() { activeModal = .exported(url) } } } label: { MenuRow(symbol: "square.and.arrow.up", title: "导出存档备份") }.buttonStyle(.giltRow)
                        Divider2()
                        Button { importing = true } label: { MenuRow(symbol: "tray.and.arrow.down", title: "导入外部存档") }.buttonStyle(.giltRow)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)

                    Group2 {
                        Button { activeModal = .notes } label: { MenuRow(symbol: "sparkles", title: "本版新增与更新内容") }.buttonStyle(.giltRow)
                        Divider2()
                        Button { close(); model.backToTitle() } label: { MenuRow(symbol: "house", title: "返回标题画面") }.buttonStyle(.giltRow)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
            }
            .atlasTabTransition(id: page)
        }
        .padding(.bottom, 24)
        }
        .disabled(saveRequest != nil)
        .onDisappear { saveRequest = nil }
        .modifier(SheetAppearance())
        .sheet(item: $activeModal) { modal in modalContent(modal) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { result in
            if case .success(let url) = result { close(); Task { await model.importSave(from: url) } }
        }
    }

    @ViewBuilder private func modalContent(_ modal: ActiveModal) -> some View {
        switch modal {
        case .creating:
            NewWorldSheet(
                start: { options in activeModal = nil; close(); model.launchNewWorld(options) },
                draw: { options in activeModal = nil; close(); model.openEditor(options) },
                startScenario: { scenario, focusNationID in
                    activeModal = nil; close()
                    model.launchHistoricalScenario(scenario, focusNationID: focusNationID)
                },
                drawScenario: { scenario in
                    activeModal = nil; close()
                    model.openEditor(NewWorldSheet.editorOptions(for: scenario))
                },
                inputs: model.previewInputs,
                previewRevision: model.previewInputsRevision,
                onTierChanged: { model.refreshPreviewInputsForActiveTier() },
                onPacksApplied: { await model.applyCloud() }
            )
            .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .archive:
            WorldArchiveSheet(model: model, open: { world in activeModal = nil; close(); Task { await model.openArchived(world) } }, onCloudOpened: { activeModal = nil; close() })
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .workshopOpen:
            SandboxModWorkshopSheet(model: model, controller: controller, say: say, close: { activeModal = nil })
                .presentationDetents([.medium, .fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .routeSheetOpen:
            ComputeRouteSheet(model: model, say: say, onClose: { activeModal = nil })
                .presentationDetents([.medium, .fraction(0.82)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .calendar:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SheetHeader(title: "纪年与日期", subtitle: model.state?.dateText ?? "", seal: "历")
                    HStack { Text("年号").font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 70, alignment: .leading); TextField("公元", text: $eraText).paperField() }.padding(.horizontal, 22)
                    HStack { Text("今年为").font(Theme.body).foregroundStyle(Theme.ink2).frame(width: 70, alignment: .leading); TextField("\(model.state?.displayYear ?? 1)", text: $yearText).keyboardType(.numbersAndPunctuation).paperField(); Text("年").font(Theme.body).foregroundStyle(Theme.ink2) }.padding(.horizontal, 22)
                    Text("只改纪年的显示（年号与年份），推演的时间不变；留空年号即用「公元」。").font(Theme.caption).foregroundStyle(Theme.ink2).padding(.horizontal, 22)
                    let trimmedYear = yearText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let yearValid = trimmedYear.isEmpty || Int(trimmedYear) != nil
                    SealButton(title: yearValid ? "颁行" : "请输入有效整数年份", disabled: !yearValid) {
                        activeModal = nil
                        Task { if let e = await model.setCalendar(era: eraText, year: Int(trimmedYear)) { say(e) } else { say("纪年已改") } }
                    }
                    .padding(.horizontal, 22)
                }
                .padding(.bottom, 24)
            }
            .presentationDetents([.medium, .fraction(0.72)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .notes:
            ReleaseNotesSheet().presentationDetents([.fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).background(MemorialPaper().ignoresSafeArea()).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .authOpen:
            AuthPortalSheet(platform: OnlinePlatform.shared, onAuthenticated: { activeModal = .hubOpen })
                .presentationDetents([.fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .hubOpen:
            OnlineHubSheet(platform: OnlinePlatform.shared, model: model, initialTab: "profile", onOpenArchive: {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    activeModal = .archive
                }
            }, onResume: { _ in
                activeModal = nil
                close()
            })
            .presentationDetents([.fraction(0.89)]).presentationCornerRadius(Theme.Control.cornerSheet).presentationBackground { MemorialPaper() }.presentationDragIndicator(.hidden)
        case .exported(let url):
            ShareSheet(items: [url])
        }
    }

    private func menuTile(title: String, note: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        return Button {
            GameFeel.shared.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    InkIcon(glyph: GameActionLabel.glyph(for: symbol) ?? .settings, size: 18, weight: 1.7)
                        .foregroundStyle(tint)
                    Spacer()
                    PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light).foregroundStyle(Theme.teal.opacity(0.75))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Theme.serif(15.5)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    Text(note).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// 隔离云端账号观察：仅此卡片订阅 `OnlinePlatform.shared`，避免菜单根视图反复重绘。
private struct MenuCloudAccountCard: View {
    @ObservedObject private var platform = OnlinePlatform.shared
    let onTap: (Bool) -> Void

    var body: some View {
        Group2 {
            Button {
                GameFeel.shared.tap()
                onTap(platform.isLoggedIn)
            } label: {
                HStack(spacing: 12) {
                    if let u = platform.user, platform.isLoggedIn {
                        PlayerSealBadge(char: u.sealChar, style: u.sealStyle, size: 38, filled: false)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(u.nickname).font(Theme.serif(16)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.78)
                                Text(u.isAdminAccount ? "司礼监" : "\(u.rank.grade)·\(u.rank.title)")
                                    .font(Theme.caption).foregroundStyle(Theme.goldDeep).lineLimit(1).fixedSize()
                            }
                            Text(u.checkedInToday ? "史官行宫 · 热更新 / 史榜 / 驿报" : "今日尚未签到 · 点此落印领功勋")
                                .font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                        }
                    } else {
                        FrontispieceShieldEmblem(width: 28, height: 38, mini: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("登临云端行宫").font(Theme.serif(16)).foregroundStyle(Theme.ink)
                            Text("登录账号 · 云存档同步与游戏内热更新").font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if platform.hasPendingBadge {
                        Circle().fill(Theme.teal).frame(width: 6, height: 6)
                    }
                    PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light).foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 4).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
        }
    }
}

/// 隔离推演页对 `MapController` 的观察：打开默认「游戏」页签时零地图控制器订阅开销。
private struct MenuPlayTabView: View {
    let model: GameModel
    @ObservedObject var controller: MapController
    let say: (String) -> Void
    let onExport: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("战场与推演")
            Group2 {
                PaperSwitch(title: "战场刀兵与攻城动画（刀刃交叉、烽火、海战）", on: Binding(
                    get: { !(controller.display.reducedMapFX ?? false) && (controller.display.battleAnimations ?? true) },
                    set: { on in
                        controller.display.battleAnimations = on
                        if on { controller.display.reducedMapFX = false }
                    }
                ))
                Divider2()
                PaperSwitch(title: "显示战争箭头", on: $controller.play.warArrows)
                Divider2()
                PaperSwitch(title: "战况伤亡飘字", on: $controller.play.showBattleFloats)
                Divider2()
                PaperSwitch(title: "自动合编同州小军团", on: Binding(
                    get: { UserDefaults.standard.object(forKey: "world.autoConsolidate") as? Bool ?? true },
                    set: { on in
                        UserDefaults.standard.set(on, forKey: "world.autoConsolidate")
                        Task { _ = await model.setWorldRule("autoConsolidate", on ? 100 : 0) }
                    }
                ))
                Divider2()
                PaperSwitch(title: "海面动态波浪", on: $controller.play.seaWaves)
                Divider2()
                PaperSwitch(title: "观战巡弋导演镜头", on: $controller.play.directorCruise)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            SectionLabel("节律与存档")
            Group2 {
                PaperSwitch(title: "打开面板时自动暂停", on: $controller.play.pauseOnSheet)
                Divider2()
                PaperSwitch(title: "大事自动暂停（宣战、起义、亡国）", on: $controller.play.pauseOnNews)
                Divider2()
                PaperSwitch(title: "入场镜头缓动", on: $controller.play.introCamera)
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    Text("自动存档间隔").font(Theme.body).foregroundStyle(Theme.ink)
                    ChipPicker(items: [(60, "1分钟"), (120, "2分钟"), (300, "5分钟"), (0, "关闭")], selection: $controller.play.autosave)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            SectionLabel("声音与触感")
            FeelSettings()

            SectionLabel("远程计算与云端存档")
            RemoteSettings(model: model)

            SectionLabel("调试与复位")
            Group2 {
                PaperSwitch(title: "显示帧率与推演耗时", on: $controller.showMetrics)
                Divider2()
                Button {
                    if !PerfLog.isEmpty, let url = PerfLog.export() { onExport(url) } else { say("还没有记录：先打开「显示帧率与推演耗时」玩一会儿") }
                } label: { MenuRow(symbol: "waveform.path.ecg", title: "导出性能日志") }
                .buttonStyle(PressStyle())
                Divider2()
                ResetSettingsRow(controller: controller, say: say)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}

/// 地图画面与显示设置（v38.9.8 扩容：一键视觉预设 + 双轨顶部事件 + 4 大折叠分节，每项均实装联动着色器与特效层）。
struct MapDisplaySettings: View {
    @ObservedObject var controller: MapController
    @AppStorage("hud.autoHide") private var hudAutoHide = false

    private var activeVisualPreset: String {
        DisplaySettings.detectVisualPreset(display: controller.display, play: controller.play)
    }

    private var oceanSummary: String {
        switch controller.display.ocean {
        case "qinglv": return "青绿山水"
        case "parchment": return "羊皮古卷"
        case "inkSea": return "松烟墨海"
        case "original": return "原作蔚蓝"
        default: return "宋韵暖海"
        }
    }

    private var heraldModeBinding: Binding<String> {
        Binding(
            get: { controller.play.showHeralds ? controller.play.heraldStyle : "off" },
            set: { next in
                if next == "off" {
                    controller.play.showHeralds = false
                    controller.play.heraldStyle = "off"
                } else {
                    controller.play.showHeralds = true
                    controller.play.heraldStyle = next
                }
            }
        )
    }

    var body: some View {
        let reduced = controller.display.reducedMapFX ?? false
        let hillDepth = Int(((controller.display.hillshadeDepth ?? 1.0) * 100).rounded())
        let densityPct = Int((controller.display.colorDensity * 100).rounded())
        let fxSummary = reduced ? "精简省电" : ((controller.display.ambientMapFX ?? true) ? "战场与天象全开" : "仅战场动效")
        let armySummary = controller.play.showArmies ? String(format: "%.1f× 军标", controller.play.iconScale) : "已隐藏"

        VStack(alignment: .leading, spacing: 14) {
            AppearanceModeSection()
            SectionLabel("一键画面预设")
            Group2 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("舆图风格方案").font(Theme.body).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(activeVisualPreset == "custom" ? "已自定微调" : "一键套用").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    ChipPicker(items: [
                        ("minimal", "极简赏图"),
                        ("balanced", "均衡典雅"),
                        ("epic", "史诗全开"),
                        ("saver", "省电高帧"),
                    ] + (activeVisualPreset == "custom" ? [("custom", "自定")] : []), selection: Binding(
                        get: { activeVisualPreset },
                        set: { key in
                            guard key != "custom" else { return }
                            DisplaySettings.applyVisualPreset(key, to: &controller.display, play: &controller.play)
                        }
                    ))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            SectionLabel("近景沙盘")
            Group2 {
                PaperSwitch(title: "放大时倾斜，双指旋转", on: Binding(
                    get: { controller.display.tabletop ?? true },
                    set: { enabled in
                        controller.display.tabletop = enabled
                        controller.face(0)
                    }
                ))
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            SectionLabel("界面与顶部事件")
            Group2 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("界面显隐模式").font(Theme.body).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(hudAutoHide ? "静置自动淡隐" : "默认常驻").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    ChipPicker(items: [(false, "常驻 · 右上角净图"), (true, "静置自动隐去")], selection: $hudAutoHide)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Divider2()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("顶部事件传报").font(Theme.body).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(heraldModeBinding.wrappedValue == "dual" ? "简报 + 大事御卷" : "").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    ChipPicker(items: [
                        ("dual", "双轨推荐"),
                        ("ticker", "仅简报"),
                        ("major", "仅大事卷"),
                        ("off", "关闭"),
                    ], selection: heraldModeBinding)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .padding(.horizontal, Theme.Layout.pageInset)

            FoldSection("地形与海图", expanded: true, summary: "\(oceanSummary) · 浮雕 \(hillDepth)%") {
                Group2 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("政区底图").font(Theme.body).foregroundStyle(Theme.ink)
                        ChipPicker(items: [(false, "彩色势力"), (true, "青绿山水")], selection: Binding(
                            get: { controller.display.landscapeBase ?? false },
                            set: { controller.display.landscapeBase = $0 }
                        ), style: .pill)
                        Text("保留军团、疆界和当前视角。专题图仍按数据着色。")
                            .font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("海面色调").font(Theme.body).foregroundStyle(Theme.ink)
                        ChipPicker(items: [
                            ("warm", "宋韵暖海"),
                            ("qinglv", "青绿山水"),
                            ("parchment", "羊皮古卷"),
                            ("inkSea", "松烟墨海"),
                            ("original", "原作蔚蓝"),
                        ], selection: $controller.display.ocean)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSlider(title: "山体浮雕深度", value: Binding(
                        get: { controller.display.hillshadeDepth ?? 1.0 },
                        set: { controller.display.hillshadeDepth = $0 }
                    ), range: 0.0...1.6, step: 0.1) { "\(Int(($0 * 100).rounded()))%" }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSwitch(title: "海图五道等深线", on: Binding(
                        get: { controller.display.bathymetryLines ?? true },
                        set: { controller.display.bathymetryLines = $0 }
                    ))
                    Divider2()
                    PaperSwitch(title: "流云投影", on: Binding(
                        get: { controller.display.cloudShadows ?? true },
                        set: { controller.display.cloudShadows = $0 }
                    ))
                    Divider2()
                    PaperSwitch(title: "光影氛围", on: Binding(get: { controller.display.lighting ?? true }, set: { controller.display.lighting = $0 }))
                    Divider2()
                    PaperSwitch(title: "羊皮纸底纹", on: $controller.display.parchment)
                    Divider2()
                    PaperSwitch(title: "舆图卷轴", on: Binding(
                        get: { controller.display.scrollMount ?? controller.display.darkEdges },
                        set: { controller.display.scrollMount = $0; controller.display.darkEdges = $0 }
                    ))
                    Divider2()
                    PaperSwitch(title: "地貌与植被", on: $controller.display.vegetation)
                    Divider2()
                    PaperSwitch(title: "舆图细节（海纹、罗盘与驿道）", on: Binding(get: { controller.display.mapDetail ?? true }, set: { controller.display.mapDetail = $0 }))
                    Divider2()
                    PaperSwitch(title: "海上航线", on: $controller.display.seaRoutes)
                    Divider2()
                    PaperSwitch(title: "经纬线", on: Binding(get: { controller.display.gridLines == true }, set: { controller.display.gridLines = $0 }))
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            FoldSection("疆界与标识", expanded: true, summary: "国色 \(densityPct)%") {
                Group2 {
                    PaperSlider(title: "国色浓度", value: $controller.display.colorDensity, range: 0.2...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSwitch(title: "国界线", on: $controller.display.borders)
                    Divider2()
                    PaperSlider(title: "国界线粗细", value: Binding(
                        get: { controller.display.borderWidthScale ?? 1.0 },
                        set: { controller.display.borderWidthScale = $0 }
                    ), range: 0.6...1.6, step: 0.1) { String(format: "%.1f×", $0) }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSlider(title: "国界内晕强度", value: Binding(
                        get: { controller.display.borderHaloStrength ?? 1.0 },
                        set: { controller.display.borderHaloStrength = $0 }
                    ), range: 0.0...1.6, step: 0.1) { "\(Int(($0 * 100).rounded()))%" }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSwitch(title: "行省边界", on: $controller.display.provinceLines)
                    Divider2()
                    PaperSwitch(title: "城池名称", on: $controller.display.cityNames)
                    Divider2()
                    PaperSwitch(title: "城池图标", on: $controller.display.cityIcons)
                    Divider2()
                    PaperSwitch(title: "显示完整国名", on: $controller.display.fullNationNames)
                    Divider2()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("国名排布方式").font(Theme.body).foregroundStyle(Theme.ink)
                        ChipPicker(items: [
                            ("curved", "领土弯曲"),
                            ("horizontal", "水平腹地"),
                            ("dual_line", "直线双行"),
                            ("arch", "腹地弧形"),
                        ], selection: Binding(
                            get: { controller.display.nationLabelLayout ?? "curved" },
                            set: { controller.display.nationLabelLayout = $0 }
                        ))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSlider(title: "国名字号", value: $controller.display.nationNameScale, range: 0.5...2, step: 0.05) { String(format: "%.2f", $0) }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("舆图图例密度").font(Theme.body).foregroundStyle(Theme.ink)
                        ChipPicker(items: [
                            ("minimal", "极简赏图"),
                            ("standard", "标准舆图"),
                            ("detailed", "详尽战略"),
                        ], selection: Binding(
                            get: { controller.display.legendDensity ?? "standard" },
                            set: { controller.display.legendDensity = $0 }
                        ))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            FoldSection("如何读图", expanded: false, summary: "城池 · 地标 · 行军") {
                MapReadingKey().padding(.horizontal, Theme.Layout.pageInset)
            }

            FoldSection("战场与天象特效", expanded: false, summary: fxSummary) {
                Group2 {
                    PaperSwitch(title: "精简地图动效（高帧省电）", on: Binding(get: { controller.display.reducedMapFX ?? false }, set: { controller.display.reducedMapFX = $0 }))
                    Divider2()
                    PaperSwitch(title: "战争墨晕", on: Binding(get: { controller.display.battleGround ?? true }, set: { controller.display.battleGround = $0 }))
                    Divider2()
                    PaperSlider(title: "墨晕显色强度", value: Binding(
                        get: { controller.display.inkWashIntensity ?? 1.0 },
                        set: { controller.display.inkWashIntensity = $0 }
                    ), range: 0.3...1.4, step: 0.1) { "\(Int(($0 * 100).rounded()))%" }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSwitch(title: "战场刀兵与攻城总开关", on: Binding(
                        get: { !reduced && (controller.display.battleAnimations ?? true) },
                        set: { on in
                            controller.display.battleAnimations = on
                            if on { controller.display.reducedMapFX = false }
                        }
                    ))
                    Divider2()
                    PaperSwitch(title: "战火与硝烟", on: Binding(
                        get: { controller.display.showWarSmoke ?? true },
                        set: { controller.display.showWarSmoke = $0 }
                    ))
                    Divider2()
                    PaperSwitch(title: "攻城与烧城动效", on: Binding(
                        get: { controller.display.showSiegeBurn ?? true },
                        set: { controller.display.showSiegeBurn = $0 }
                    ))
                    Divider2()
                    PaperSwitch(title: "港口封锁与占港动效", on: Binding(
                        get: { controller.display.showPortBlockadeFX ?? true },
                        set: { controller.display.showPortBlockadeFX = $0 }
                    ))
                    Divider2()
                    PaperSwitch(title: "军团阵亡与沉船动效", on: Binding(
                        get: { controller.display.showDeathFX ?? true },
                        set: { controller.display.showDeathFX = $0 }
                    ))
                    Divider2()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("战力代差提示").font(Theme.body).foregroundStyle(Theme.ink)
                        ChipPicker(items: [
                            ("chevron", "仅微标"),
                            ("zoom", "近景数值"),
                            ("off", "关闭"),
                        ], selection: Binding(
                            get: { controller.display.gapBadgeStyle ?? "zoom" },
                            set: { controller.display.gapBadgeStyle = $0 }
                        ))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("空军航线与航程圈").font(Theme.body).foregroundStyle(Theme.ink)
                        ChipPicker(items: [
                            ("off", "关闭"),
                            ("contrail", "仅尾迹"),
                            ("full", "完整航圈"),
                        ], selection: Binding(
                            get: { controller.display.airRouteMode ?? "contrail" },
                            set: { controller.display.airRouteMode = $0 }
                        ))
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    Divider2()
                    PaperSwitch(title: "海浪与四季天象总开关", on: Binding(
                        get: { !reduced && (controller.display.ambientMapFX ?? true) },
                        set: { on in
                            controller.display.ambientMapFX = on
                            if on { controller.display.reducedMapFX = false }
                        }
                    ))
                    Divider2()
                    PaperSwitch(title: "雨雪炎热天象粒子", on: Binding(
                        get: { controller.display.showRainSnowHeat ?? true },
                        set: { controller.display.showRainSnowHeat = $0 }
                    ))
                    Divider2()
                    PaperSlider(title: "天象视觉强度", value: Binding(
                        get: { controller.display.weatherIntensity ?? 1.0 },
                        set: { controller.display.weatherIntensity = $0 }
                    ), range: 0.2...1.5, step: 0.1) { "\(Int(($0 * 100).rounded()))%" }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            FoldSection("军队与舰队", expanded: false, summary: armySummary) {
                Group2 {
                    PaperSwitch(title: "显示军队与舰队", on: $controller.play.showArmies)
                    Divider2()
                    PaperSwitch(title: "放大时显示军队血条", on: $controller.play.showTroopBars)
                    Divider2()
                    PaperSwitch(title: "AI 战术调试视图（状态与目标连线）", on: Binding(
                        get: { controller.display.aiDebugOverlay == true },
                        set: { controller.display.aiDebugOverlay = $0 }
                    ))
                    Divider2()
                    Text("远景保留每支军队的军标。点按密集处可逐一查看军团与舰队。")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 16).padding(.bottom, 10)
                    Divider2()
                    PaperSlider(title: "图标大小", value: $controller.play.iconScale, range: 0.7...1.5, step: 0.1) { String(format: "%.1f×", $0) }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }
}

struct ExportFile: Identifiable { let url: URL; var id: String { url.absoluteString } }

/// UIActivityViewController for exporting a save file.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct MenuRow: View {
    let symbol: String; let title: String
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let g = GameActionLabel.glyph(for: symbol) {
                    InkIcon(glyph: g, size: 17, weight: 1.7)
                } else {
                    Glyph.icon(title, size: 15, fallback: .edict)
                }
            }
            .frame(width: 24).foregroundStyle(Theme.ink)
            Text(title).font(Theme.body).foregroundStyle(Theme.ink)
            Spacer()
            PhosphorIcon(glyph: .chevronRight, size: 13, weight: .light)
                .foregroundStyle(Theme.ink2.opacity(0.68))
        }
        .padding(.horizontal, 4).padding(.vertical, 13).contentShape(Rectangle())
    }
}

/// 全站统一物理弹簧按压反馈（代理至 Stringers 动效库 `GiltSpringButtonStyle`，按下即刻触发轻触觉，松手弹性回正）。
struct PressStyle: ButtonStyle {
    var variant: GiltSpringButtonStyle.Variant = .standard
    func makeBody(configuration: Configuration) -> some View {
        GiltSpringButtonStyle(variant: variant).makeBody(configuration: configuration)
    }
}

/// 恢复默认设置（激活 GiltHoldConfirmButton 长按蓄力防误触）。
struct ResetSettingsRow: View {
    @ObservedObject var controller: MapController
    let say: (String) -> Void
    var body: some View {
        GiltHoldConfirmButton(
            title: "恢复默认设置",
            detail: "重置地图显示与画面参数（世界与存档不受影响）",
            holdSeconds: 0.72,
            destructive: true
        ) {
            controller.play = PlaySettings()
            controller.display = DisplaySettings()
            say("已恢复默认设置")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// 画面性能档位：默认只展示清晰的一键档位与智能降温，将 5 项高阶帧率滑档收纳进折叠栏，界面告别杂乱。
struct FrameSettings: View {
    @ObservedObject var controller: MapController
    @State private var showAdvanced = false
    private func row<T: Hashable>(_ title: String, _ note: String, _ items: [(T, String)], _ value: Binding<T>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(Theme.body).foregroundStyle(Theme.ink)
                Spacer()
                Text(note).font(Theme.caption).foregroundStyle(Theme.ink2)
            }
            ChipPicker(items: items, selection: value)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }
    var body: some View {
        let play = controller.play
        VStack(spacing: 0) {
            row("性能档位", play.preset == "custom" ? "已自定微调" : "一键平衡流畅与续航", PlaySettings.presets.map { ($0.key, $0.name) } + (play.preset == "custom" ? [("custom", "自定")] : []), $controller.play.preset)
            Divider2()
            PaperSwitch(title: "发热时自动降档", on: $controller.play.autoCool)
            Divider2()
            Button {
                GameFeel.shared.tap()
                withAnimation(Motion.panel) { showAdvanced.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("高级帧率与负载微调").font(Theme.body).foregroundStyle(Theme.ink2)
                    Spacer()
                    let scaleLabel = play.renderScale >= 2.9 ? "原生超清" : "\(Int((play.renderScale * 50).rounded()))%清晰"
                    Text("\(play.mapFPS)帧 · \(scaleLabel)").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                    InkIcon(glyph: .chevronDown, size: 14, weight: 1.7).foregroundStyle(Theme.ink2).rotationEffect(.degrees(showAdvanced ? 180 : 0))
                }
                .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            if showAdvanced {
                Divider2()
                row("拖动地图帧率", "拖拽缩放时", [(30, "30"), (60, "60"), (120, "120")], $controller.play.mapFPS)
                Divider2()
                row("行军帧率", "军队移动时", [(30, "30"), (60, "60"), (80, "80"), (120, "120")], $controller.play.marchFPS)
                Divider2()
                row("动画帧率", "海浪与战场特效", [(15, "15"), (30, "30"), (60, "60")], $controller.play.effectFPS)
                Divider2()
                row("地图清晰度", "越高越耗电", [(1.0, "低"), (1.5, "中"), (2.0, "高"), (3.0, "原生")], $controller.play.renderScale)
                Divider2()
                row("推演算力占比", "越高越快越热", [(40, "40%"), (55, "55%"), (75, "75%"), (100, "全速")], $controller.play.simLoad)
            }
            Divider2()
            DiagnosticsSettingsRow()
        }
    }
}

/// 三套配色均由同一窗口切换，不重建地图或当前世界。
struct AppearanceModeSection: View {
    @AppStorage(AppAppearanceMode.storageKey) private var modeRaw: String = AppAppearanceMode.obsidian.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var source = AppearanceAnchor()
    private var current: AppAppearanceMode { AppAppearanceMode(rawValue: modeRaw) ?? .obsidian }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("界面外观")
            Group2 {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(current.title).font(Theme.body).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(current.subtitle).font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                    HStack(spacing: 5) {
                        let cardShape = RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        ForEach([AppAppearanceMode.obsidian, .vellum, .atlas]) { item in
                            let selected = (current == item)
                            Button {
                                select(item)
                            } label: {
                                VStack(spacing: 5) {
                                    HStack(spacing: 0) {
                                        ForEach(0..<3, id: \.self) { i in
                                            Rectangle().fill(item.swatches[i])
                                        }
                                    }
                                    .frame(height: 11)
                                    .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
                                    Text(item.title).font(Theme.label).lineLimit(1).minimumScaleFactor(0.78)
                                    HStack(spacing: 3) {
                                        if selected {
                                            PhosphorIcon(glyph: .check, size: 9, weight: .fill)
                                            Capsule().frame(width: 14, height: 2.5)
                                        } else {
                                            Color.clear.frame(width: 14, height: 2.5)
                                        }
                                    }
                                    .frame(height: 10)
                                    .foregroundStyle(GiltTokens.Palette.tealInk)
                                }
                                .foregroundStyle(selected ? GiltTokens.Palette.tealInk : Theme.ink)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, minHeight: 60)
                                .background(selected ? GiltTokens.Palette.mark : Theme.wash, in: cardShape)
                                .overlay(cardShape.strokeBorder(selected ? GiltTokens.Palette.tealInk : Theme.hairline, lineWidth: selected ? 1.4 : 0.75))
                                .background(AppearanceButtonBridge(anchor: source, key: item.rawValue))
                            }
                            .buttonStyle(.giltStandard)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    Toggle("跟随系统昼夜", isOn: Binding(
                        get: { current == .system },
                        set: { select($0 ? .system : .obsidian, trigger: .system) }
                    )).font(Theme.label).tint(Theme.jade)
                      .background(AppearanceButtonBridge(anchor: source, key: AppAppearanceMode.system.rawValue))
                    Text("只切换界面外观，地图配色和推演进度保持不变。")
                        .font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    private func select(_ choice: AppAppearanceMode, trigger: AppAppearanceMode? = nil) {
        guard choice != current else { return }
        GiltHaptics.shared.detent()
        source.reveal(choice, trigger: trigger, reduced: reduceMotion) { modeRaw = choice.rawValue }
    }
}

private struct MapReadingKey: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            key(.compass, "城池", "双环金针标出都城，带芯圆环是州治，较小的墨点是郡县。")
            key(.fortress, "城旁地标", "左上长明灯表示圣地，右上城垣是要塞。水边的锚标记港口。")
            key(.frontier, "边界与驿道", "带阵营色的边线为国界，细线为省界。棕色短虚线示意城际驿道，不决定部队能否通行。")
            key(.march, "军团", "箭头表示行军方向。缩远时仍逐队显示。轻点密集处可按所属与军令选取一支。")
        }
        .padding(GiltTokens.Space.cardPadding)
        .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous))
    }

    private func key(_ icon: InkGlyph, _ title: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            InkIcon(glyph: icon, size: 18, weight: 1.7)
                .foregroundStyle(Theme.goldDeep).frame(width: Theme.Layout.iconGutter)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.body).foregroundStyle(Theme.ink)
                Text(note).font(Theme.kai(14)).foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
