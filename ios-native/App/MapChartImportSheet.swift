import SwiftUI
import UIKit
import UniformTypeIdentifiers
import LieguojiCore

/// v17.9.0 MapChart 随时接入与分时代补全三步向导（#247 / #248 / #255 / #256）：
/// 严格遵循 `docs/UI_DESIGN_SPEC.md` 宋韵宣纸规范（全站唯一 TW-Kai 字族、暖宣底色、朱砂主印、墨玉辅章）：
/// - 第一步「选源导入」：8 套内置离线 MapChart 模板 + `.txt`/`.json`/`.geojson`/`.svg`/`.png`/`.jpg` 文件导入（自动裁除 `Created with MapChart` 底部水印）+ 剪贴板粘贴；
/// - 第二步「时代与列国校准」：一键切换 10 档历史时代自动补全真实国号、政体、文化、宗教、民族占比、国家大战略、军事学说与都城，并支持逐国改名/战略/荒地微调；
/// - 第三步「开卷入画」：一键直接开局推演、载入自绘地图编辑器微调，或双向导出 MapChart `.txt` / `.lieguoji` 剧本分享包。
struct MapChartImportSheet: View {
    let onStartScenario: (HistoricalScenario) -> Void
    var onEditScenario: ((HistoricalScenario) -> Void)? = nil
    let onDismiss: () -> Void

    enum WizardStep: Int, CaseIterable, Identifiable {
        case source = 0
        case calibrate = 1
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .source: return "一 · 选源导入"
            case .calibrate: return "二 · 时代与列国校准"
            }
        }
    }

    @State private var step: WizardStep = .source
    @State private var blueprint: MapChartImporter.ImportedMapBlueprint? = nil
    @State private var draft: EraAutoCompleter.CompletedScenarioDraft? = nil
    @State private var selectedEra: EraAutoCompleter.TargetEraPreset = .ww2
    @State private var imageRegion: HistoricalRegion = .world
    @State private var stripWatermark: Bool = true
    @State private var pasteBuffer: String = ""
    @State private var showFileImporter: Bool = false
    @State private var statusBanner: String? = nil
    @State private var errorBanner: String? = nil

    private var importContentTypes: [UTType] {
        var list: [UTType] = [.plainText, .json, .png, .jpeg, .image]
        if let svg = UTType(filenameExtension: "svg") { list.append(svg) }
        if let geojson = UTType(filenameExtension: "geojson") { list.append(geojson) }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部页头与两段式宣纸向导切换
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    SheetHeader(
                        title: "MapChart 舆图接入工坊",
                        subtitle: "支持 .txt / PNG 去水印矢量化 / GeoJSON / SVG 与分时代自动补全",
                        seal: "图"
                    )
                    Spacer(minLength: 0)
                    Button {
                        GameFeel.shared.tap()
                        onDismiss()
                    } label: {
                        InkIcon(glyph: .close, size: 14, weight: 1.8)
                            .foregroundStyle(Theme.ink2)
                            .frame(width: 34, height: 34)
                            .background(Theme.wash.opacity(0.85), in: Circle())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.trailing, Theme.Layout.pageInset)
                    .padding(.top, 4)
                }

                HStack(spacing: 8) {
                    ForEach(WizardStep.allCases) { st in
                        let on = step == st
                        let locked = (st == .calibrate && draft == nil)
                        Button {
                            guard !locked else { return }
                            GameFeel.shared.tap()
                            withAnimation(Motion.tap) { step = st }
                        } label: {
                            Text(st.title)
                                .font(Theme.sans(13, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? Theme.paperLight : (locked ? Theme.ink2.opacity(0.42) : Theme.ink))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(on ? Theme.seal : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                                        .stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(PressStyle())
                        .disabled(locked)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background(Theme.paper.opacity(0.96))

            EditorialDivider(inset: 0)

            if let err = errorBanner {
                HStack(spacing: 8) {
                    InkIcon(glyph: .fire, size: 14, weight: 1.7).foregroundStyle(Theme.seal)
                    Text(err).font(Theme.caption).foregroundStyle(Theme.seal).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.vertical, 8)
                .background(Theme.seal.opacity(0.08))
            } else if let msg = statusBanner {
                HStack(spacing: 8) {
                    InkIcon(glyph: .edict, size: 14, weight: 1.7).foregroundStyle(Theme.jade)
                    Text(msg).font(Theme.caption).foregroundStyle(Theme.jade).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, Theme.Layout.pageInset)
                .padding(.vertical, 8)
                .background(Theme.jade.opacity(0.08))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Layout.stackGap) {
                    if step == .source {
                        sourceSelectionBody
                    } else {
                        calibrationBody
                    }
                }
                .padding(.vertical, 14)
            }
            .scrollIndicators(.hidden)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let currentDraft = draft {
                bottomActionDock(draft: currentDraft)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: importContentTypes,
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
    }

    // MARK: - 第一步：选源导入（8 套离线模板 + 文件导入 + 粘贴配置）

    @ViewBuilder
    private var sourceSelectionBody: some View {
        // 1. 外部文件与分色图去水印导入卡
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "从 MapChart 或外部文件导入", icon: .importSave, trailing: "支持 5 种格式")
                .padding(.horizontal, Theme.Layout.pageInset)

            VStack(alignment: .leading, spacing: 11) {
                Text("支持 MapChart App / 网页导出的 `.txt` / `.json` 配置文件、带 `Created with MapChart` 水印的 PNG/JPG 分色成图（自动裁除底部水印并颜色聚类矢量化），以及通用 GeoJSON / SVG 矢量政区图。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle(isOn: $stripWatermark) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动裁除 MapChart 底部水印与白边").font(Theme.body).foregroundStyle(Theme.ink)
                        Text("导图时智能剥离底部 7.5% 水印横幅并执行 3×3 抗锯齿自愈").font(Theme.caption).foregroundStyle(Theme.ink2)
                    }
                }
                .tint(Theme.seal)

                VStack(alignment: .leading, spacing: 6) {
                    Text("分色图 / SVG 对应地理底图区划").font(Theme.caption).foregroundStyle(Theme.ink2)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([HistoricalRegion.world, .europe, .china, .eastAsiaJapan, .mediterranean, .japanDetail], id: \.rawValue) { reg in
                                let on = imageRegion == reg
                                Button {
                                    GameFeel.shared.tap()
                                    imageRegion = reg
                                } label: {
                                    Text(reg.badge)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.paperLight : Theme.ink)
                                        .padding(.horizontal, 11)
                                        .frame(height: 30)
                                        .background(on ? Theme.seal : Theme.wash.opacity(0.68), in: Capsule())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                }

                Button {
                    GameFeel.shared.tap()
                    showFileImporter = true
                } label: {
                    HStack(spacing: 8) {
                        InkIcon(glyph: .importSave, size: 16, weight: 1.75)
                        Text("选择本地文件（.txt / .json / PNG / GeoJSON / SVG）")
                            .font(Theme.serif(15))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Theme.paperLight)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.seal, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
            .padding(Theme.Layout.cardPadding)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // 2. 8 套内置离线精选 MapChart 矢量模板（零联网一键套用）
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "内置 8 套 MapChart 精选模板", icon: .region, trailing: "离线即用")
                .padding(.horizontal, Theme.Layout.pageInset)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                ForEach(MapChartImporter.offlineTemplates) { tpl in
                    Button {
                        GameFeel.shared.tap()
                        if let bp = MapChartImporter.loadOfflineTemplate(id: tpl.id) {
                            applyBlueprint(bp, note: "已载入离线模板「\(tpl.title)」，识别 \(bp.regions.count) 个政区")
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(tpl.badge)
                                    .font(Theme.sans(10.5, weight: .semibold))
                                    .foregroundStyle(Theme.seal)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.seal.opacity(0.10), in: Capsule())
                                Spacer()
                                Text(tpl.region.badge)
                                    .font(Theme.sans(10.5))
                                    .foregroundStyle(Theme.ink2)
                            }
                            Text(tpl.title)
                                .font(Theme.serif(13.8))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(tpl.subtitle)
                                .font(Theme.sans(11))
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }

        // 3. 粘贴 MapChart .txt 配置直通车
        VStack(alignment: .leading, spacing: 10) {
            EditorialSectionHeader(title: "粘贴 MapChart 配置文本", icon: .edict, trailing: "JSON / .txt")
                .padding(.horizontal, Theme.Layout.pageInset)

            VStack(alignment: .leading, spacing: 9) {
                TextEditor(text: $pasteBuffer)
                    .font(Theme.sans(12))
                    .foregroundStyle(Theme.ink)
                    .scrollContentBackground(.hidden)
                    .frame(height: 88)
                    .padding(8)
                    .background(Theme.wash.opacity(0.45), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))

                HStack(spacing: 8) {
                    Button {
                        GameFeel.shared.tap()
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            pasteBuffer = clip
                            statusBanner = "已从剪贴板读入 \(clip.count) 字符，点击右侧即可解析。"
                            errorBanner = nil
                        }
                    } label: {
                        Text("粘贴剪贴板")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Theme.wash.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    }
                    .buttonStyle(PressStyle())

                    Button {
                        GameFeel.shared.tap()
                        parsePastedText()
                    } label: {
                        Text("解析并进入时代补全")
                            .font(Theme.serif(14))
                            .foregroundStyle(Theme.paperLight)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(Theme.jade, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(pasteBuffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(pasteBuffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                }
            }
            .padding(Theme.Layout.cardPadding)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }

    // MARK: - 第二步：分时代智能补全与色块-列国校准（#242–#248 / #255）

    @ViewBuilder
    private var calibrationBody: some View {
        if let bp = blueprint, let curDraft = draft {
            // 蓝图概要与真实山川水系套印选项
            VStack(alignment: .leading, spacing: 10) {
                EditorialSectionHeader(title: "目标时代与真实地貌套印", icon: .calendar, trailing: curDraft.eraPreset.eraTag)
                    .padding(.horizontal, Theme.Layout.pageInset)

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(curDraft.title)
                            .font(Theme.serif(15.5))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer()
                        Text("校验 \(curDraft.checksum.prefix(8))")
                            .font(Theme.numeral(11))
                            .foregroundStyle(Theme.ink2)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Theme.wash.opacity(0.7), in: Capsule())
                    }

                    // 10 档目标时代横滑选择（切时代瞬间重算真实国号、政体、宗教、战略与都城）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(EraAutoCompleter.TargetEraPreset.allCases) { era in
                                let on = selectedEra == era
                                Button {
                                    GameFeel.shared.tap()
                                    selectedEra = era
                                    if let currentBP = blueprint {
                                        draft = EraAutoCompleter.complete(blueprint: currentBP, era: era)
                                        statusBanner = "已按「\(era.title)」自动补全所有国家国号、政体、文化、民族与战略学说。"
                                    }
                                } label: {
                                    Text(era.title)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.paperLight : Theme.ink)
                                        .padding(.horizontal, 11)
                                        .frame(height: 32)
                                        .background(on ? Theme.seal : Theme.wash.opacity(0.68), in: Capsule())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    EditorialDivider(inset: 0)

                    Toggle(isOn: Binding(
                        get: { draft?.overlayRealDEM ?? true },
                        set: { val in
                            blueprint?.overlayRealDEM = val
                            draft?.overlayRealDEM = val
                        }
                    )) {
                        Text("套印 1:10m 真实山脉与海拔 DEM").font(Theme.body).foregroundStyle(Theme.ink)
                    }
                    .tint(Theme.seal)

                    Toggle(isOn: Binding(
                        get: { draft?.overlayRealRivers ?? true },
                        set: { val in
                            blueprint?.overlayRealRivers = val
                            draft?.overlayRealRivers = val
                        }
                    )) {
                        Text("套印真实历史水系与树状支流").font(Theme.body).foregroundStyle(Theme.ink)
                    }
                    .tint(Theme.seal)

                    HStack(spacing: 8) {
                        Button {
                            GameFeel.shared.tap()
                            UIPasteboard.general.string = MapChartImporter.exportMapChartConfig(bp)
                            statusBanner = "已复制标准 MapChart `.txt` 配置文件至剪贴板。"
                        } label: {
                            HStack(spacing: 5) {
                                InkIcon(glyph: .export, size: 13, weight: 1.7)
                                Text("复制 MapChart .txt").font(Theme.caption)
                            }
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(Theme.wash.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        }
                        .buttonStyle(PressStyle())

                        Button {
                            GameFeel.shared.tap()
                            if let data = EraAutoCompleter.exportLieguojiScenarioPack(curDraft),
                               let json = String(data: data, encoding: .utf8) {
                                UIPasteboard.general.string = json
                                statusBanner = "已复制 `.lieguoji` 剧本分享包（含哈希校验）至剪贴板。"
                            }
                        } label: {
                            HStack(spacing: 5) {
                                InkIcon(glyph: .archive, size: 13, weight: 1.7)
                                Text("复制 .lieguoji 剧本包").font(Theme.caption)
                            }
                            .foregroundStyle(Theme.jade)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(Theme.jade.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(Theme.Layout.cardPadding)
                .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                .padding(.horizontal, Theme.Layout.pageInset)
            }

            // 色块 → 国家交互校准清单（#248）
            VStack(alignment: .leading, spacing: 10) {
                let activeCount = curDraft.nations.filter { !$0.isWasteland }.count
                EditorialSectionHeader(title: "色块与列国信息校准", icon: .nation, trailing: "\(activeCount) 个执政国")
                    .padding(.horizontal, Theme.Layout.pageInset)

                VStack(spacing: 9) {
                    ForEach(curDraft.nations.indices, id: \.self) { idx in
                        nationCalibrationRow(index: idx)
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
    }

    @ViewBuilder
    private func nationCalibrationRow(index: Int) -> some View {
        if let list = draft?.nations, list.indices.contains(index) {
            let nation = list[index]
            let strategyObj = HistoricalDepthV176.GrandStrategy(rawValue: nation.grandStrategy) ?? .continental
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Names.color(nation.colorHex))
                        .frame(width: 18, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.ink.opacity(0.25), lineWidth: 0.7))

                    TextField("国家名称", text: Binding(
                        get: { draft?.nations[index].name ?? nation.name },
                        set: { draft?.nations[index].name = $0 }
                    ))
                    .font(Theme.serif(14.5))
                    .foregroundStyle(nation.isWasteland ? Theme.ink2.opacity(0.55) : Theme.ink)

                    Button {
                        GameFeel.shared.tap()
                        let all = HistoricalDepthV176.GrandStrategy.allCases
                        if let pos = all.firstIndex(of: strategyObj) {
                            let next = all[(pos + 1) % all.count]
                            draft?.nations[index].grandStrategy = next.rawValue
                        }
                    } label: {
                        Text(strategyObj.title)
                            .font(Theme.sans(11, weight: .medium))
                            .foregroundStyle(Theme.jade)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Theme.jade.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(PressStyle())

                    Button {
                        GameFeel.shared.tap()
                        draft?.nations[index].isWasteland.toggle()
                    } label: {
                        Text(nation.isWasteland ? "荒地" : "建国")
                            .font(Theme.sans(11))
                            .foregroundStyle(nation.isWasteland ? Theme.ink2 : Theme.seal)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background((nation.isWasteland ? Theme.wash : Theme.seal.opacity(0.10)), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }

                HStack(spacing: 10) {
                    Text("都城：\(nation.capitalCityName)").font(Theme.caption).foregroundStyle(Theme.ink2)
                    Text("政体：\(nation.polity)").font(Theme.caption).foregroundStyle(Theme.ink2)
                    Spacer()
                    Text(nation.ethnicSummary).font(Theme.sans(10.5)).foregroundStyle(Theme.ink2.opacity(0.85)).lineLimit(1)
                }
            }
            .padding(11)
            .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
            .opacity(nation.isWasteland ? 0.62 : 1.0)
        }
    }

    // MARK: - 底部操作坞（入画微调 + 开卷推演）

    private func bottomActionDock(draft currentDraft: EraAutoCompleter.CompletedScenarioDraft) -> some View {
        let playable = currentDraft.nations.contains { !$0.isWasteland }
        return VStack(spacing: 0) {
            EditorialDivider(inset: 0)
            HStack(spacing: 10) {
                if let onEditScenario {
                    Button {
                        GameFeel.shared.tap()
                        let sc = EraAutoCompleter.buildExecutableScenario(from: currentDraft)
                        onEditScenario(sc)
                    } label: {
                        HStack(spacing: 6) {
                            InkIcon(glyph: .brush, size: 15, weight: 1.7)
                            Text("入画微调").font(Theme.serif(15))
                        }
                        .foregroundStyle(Theme.ink)
                        .frame(height: 46)
                        .padding(.horizontal, 14)
                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.85))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(!playable)
                }

                Button {
                    GameFeel.shared.scrollOpen()
                    let sc = EraAutoCompleter.buildExecutableScenario(from: currentDraft)
                    onStartScenario(sc)
                } label: {
                    HStack(spacing: 7) {
                        InkIcon(glyph: .views, size: 16, weight: 1.75)
                        Text("开卷入画 · 启幕推演").font(Theme.serif(16)).tracking(1.2)
                    }
                    .foregroundStyle(Theme.paperLight)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(playable ? Theme.seal : Theme.ink2.opacity(0.4), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(!playable)
            }
            .padding(.horizontal, Theme.Layout.pageInset)
            .padding(.vertical, 10)
            .background(Theme.paper.opacity(0.97))
        }
    }

    // MARK: - 导入解析实现（.txt/.json/GeoJSON/SVG/PNG-RGBA 去水印矢量化）

    private func applyBlueprint(_ bp: MapChartImporter.ImportedMapBlueprint, note: String) {
        blueprint = bp
        draft = EraAutoCompleter.complete(blueprint: bp, era: selectedEra)
        statusBanner = note
        errorBanner = nil
        withAnimation(Motion.tap) { step = .calibrate }
    }

    private func parsePastedText() {
        let trimmed = pasteBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.contains("\"features\"") {
            switch MapChartImporter.parseGeoJSON(trimmed) {
            case .success(let bp):
                applyBlueprint(bp, note: "成功解析 GeoJSON，共识别 \(bp.regions.count) 个政区。")
            case .failure(let e):
                errorBanner = e.localizedDescription
            }
        } else if trimmed.lowercased().contains("<svg") || trimmed.lowercased().contains("<path") {
            switch MapChartImporter.parseSVGPaths(trimmed, region: imageRegion) {
            case .success(let bp):
                applyBlueprint(bp, note: "成功解析 SVG 矢量路径，共识别 \(bp.regions.count) 个政区。")
            case .failure(let e):
                errorBanner = e.localizedDescription
            }
        } else {
            switch MapChartImporter.parseMapChartConfig(trimmed) {
            case .success(let bp):
                applyBlueprint(bp, note: "成功解析 MapChart 配置，共识别 \(bp.regions.count) 个势力组。")
            case .failure(let e):
                errorBanner = e.localizedDescription
            }
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            errorBanner = "文件读取失败：\(err.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            let baseTitle = url.deletingPathExtension().lastPathComponent
            guard let data = try? Data(contentsOf: url) else {
                errorBanner = "无法读取所选文件内容。"
                return
            }
            if ["png", "jpg", "jpeg", "webp", "heic"].contains(ext) {
                importRasterImage(data: data, title: baseTitle)
            } else if let text = String(data: data, encoding: .utf8) {
                if ext == "svg" || text.lowercased().contains("<svg") {
                    switch MapChartImporter.parseSVGPaths(text, title: baseTitle, region: imageRegion) {
                    case .success(let bp): applyBlueprint(bp, note: "已从 SVG 导入「\(baseTitle)」，共 \(bp.regions.count) 个政区。")
                    case .failure(let e): errorBanner = e.localizedDescription
                    }
                } else if ext == "geojson" || text.contains("\"features\"") {
                    switch MapChartImporter.parseGeoJSON(text, title: baseTitle) {
                    case .success(let bp): applyBlueprint(bp, note: "已从 GeoJSON 导入「\(baseTitle)」，共 \(bp.regions.count) 个政区。")
                    case .failure(let e): errorBanner = e.localizedDescription
                    }
                } else {
                    switch MapChartImporter.parseMapChartConfig(text, preferredTitle: baseTitle) {
                    case .success(let bp): applyBlueprint(bp, note: "已导入 MapChart 配置「\(baseTitle)」，共 \(bp.regions.count) 个势力。")
                    case .failure(let e): errorBanner = e.localizedDescription
                    }
                }
            } else {
                errorBanner = "不支持的文件编码格式（.\(ext)）。"
            }
        }
    }

    private func importRasterImage(data: Data, title: String) {
        guard let img = UIImage(data: data), let cg = img.cgImage else {
            errorBanner = "无法解码所选分色地图图像。"
            return
        }
        let maxDim = 320
        let scale = min(1.0, Double(maxDim) / Double(max(cg.width, cg.height, 1)))
        let w = max(32, Int((Double(cg.width) * scale).rounded()))
        let h = max(24, Int((Double(cg.height) * scale).rounded()))
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: colorSpace, bitmapInfo: bitmapInfo) else {
            errorBanner = "图像像素缓冲区创建失败。"
            return
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        switch MapChartImporter.vectorizeRGBAImage(
            rgba: rgba,
            width: w,
            height: h,
            region: imageRegion,
            title: title,
            stripWatermark: stripWatermark
        ) {
        case .success(let bp):
            applyBlueprint(bp, note: "已自动去水印并矢量化「\(title)」，识别 \(bp.regions.count) 个独立色块政区。")
        case .failure(let e):
            errorBanner = e.localizedDescription
        }
    }
}
