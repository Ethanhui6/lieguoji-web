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
    @State private var review: WorkshopReview?
    @State private var checkingPackage = false
    @State private var errorBanner: String? = nil
    // v18.0.0 可大幅展开 + 自由捏合缩放的导入舆图预览态
    @State private var previewImage: UIImage? = nil
    @State private var previewFrameTier: Int = 1 // 0=标准220pt, 1=展幅330pt, 2=巨幅470pt
    @State private var previewScale: CGFloat = 1.0
    @State private var previewLastScale: CGFloat = 1.0
    @State private var previewOffset: CGSize = .zero
    @State private var previewLastOffset: CGSize = .zero
    @State private var showFullPreview: Bool = false
    @State private var targetProvinceCount: Int = 240
    // v18.1.0 PNG 聚类容差（24精细 / 36标准 / 52抗噪）与原图缓存（调节参数免重选文件）
    @State private var colorTolerance: Double = 36.0
    @State private var lastRasterData: Data? = nil
    @State private var lastRasterTitle: String = ""

    private static let quickNationPalette: [String] = [
        "#A83226", "#2B6CB0", "#3F5549", "#C99327", "#7E4B9E",
        "#B85C2A", "#2D8A68", "#5C7BA6", "#8B4A3B", "#4A6B8A"
    ]

    private var previewFrameHeight: CGFloat {
        switch previewFrameTier {
        case 0: return 220
        case 2: return 470
        default: return 330
        }
    }

    private var previewFrameTitle: String {
        switch previewFrameTier {
        case 0: return "展幅"
        case 1: return "巨幅"
        default: return "收窄"
        }
    }

    private var importContentTypes: [UTType] {
        var list: [UTType] = [.plainText, .json, .png, .jpeg, .image]
        if let game = UTType(filenameExtension: "lieguoji") { list.append(game) }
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
                        subtitle: "支持 .lieguoji 剧本、.txt、PNG、GeoJSON 和 SVG",
                        seal: "图"
                    )
                    Spacer(minLength: 0)
                    Button {
                        GameFeel.shared.tap()
                        onDismiss()
                    } label: {
                        InkIcon(glyph: .close, size: 14, weight: 1.8)
                            .foregroundStyle(Theme.ink2)
                            .padding(10)
                            .background(Theme.wash.opacity(0.85), in: Circle())
                            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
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
                                .foregroundStyle(on ? Theme.tealInk : (locked ? Theme.ink2.opacity(0.42) : Theme.ink))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(on ? Theme.mark : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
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
        .workshopReview($review)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: importContentTypes,
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
        .sheet(isPresented: $showFullPreview) {
            if let bp = blueprint {
                ImportedAtlasFullPreviewSheet(
                    title: draft?.title ?? bp.title,
                    subtitle: "\(bp.region.title) · \(bp.regions.count) 势力 · 最高 12× 自由缩放",
                    image: previewImage,
                    nations: draft?.nations ?? []
                )
                .presentationDetents([.fraction(0.89)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
            }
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
                Text("支持 MapChart 导出的 `.txt`/`.json` 配置、带水印 PNG/JPG 分色图（自动去水印并 220×132 高精度矢量化），以及 GeoJSON / SVG 真实多边形疆域导入。")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)

                PaperSwitch(title: "自动裁除 MapChart 底部水印与白边", on: $stripWatermark)
                    .background(Theme.wash.opacity(0.35), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text("分色图 / SVG 对应地理底图区划").font(Theme.caption).foregroundStyle(Theme.ink2)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach([HistoricalRegion.world, .europe, .china, .eastAsiaJapan, .mediterranean, .japanDetail, .custom], id: \.rawValue) { reg in
                                let on = imageRegion == reg
                                Button {
                                    GameFeel.shared.tap()
                                    imageRegion = reg
                                } label: {
                                    Text(reg.badge)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.onAccent : Theme.ink)
                                        .padding(.horizontal, 12)
                                        .frame(height: 34)
                                        .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.8))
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
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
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
                            .foregroundStyle(Theme.onSemanticFill)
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
            // v18.0.0 可自由展幅 + 实时缩放的导入地图预览画幅（彻底解决外部地图预览缺失与画框僵死问题）
            VStack(alignment: .leading, spacing: 10) {
                EditorialSectionHeader(
                    title: "导入舆图高清预览",
                    icon: .region,
                    trailing: bp.ownerGrid.isEmpty ? "\(bp.region.title) · 锚点投影" : "真栅格 \(bp.gridWidth)×\(bp.gridHeight)"
                )
                .padding(.horizontal, Theme.Layout.pageInset)

                VStack(spacing: 0) {
                    ZStack {
                        Theme.seaColor("warmPaper")
                        if let img = previewImage {
                            Image(uiImage: img)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .scaleEffect(previewScale)
                                .offset(previewOffset)
                                .gesture(
                                    MagnificationGesture()
                                        .onChanged { val in
                                            previewScale = max(1.0, min(8.0, previewLastScale * val))
                                        }
                                        .onEnded { _ in
                                            previewLastScale = previewScale
                                            if previewScale <= 1.03 {
                                                withAnimation(Motion.tap) {
                                                    previewScale = 1.0; previewLastScale = 1.0
                                                    previewOffset = .zero; previewLastOffset = .zero
                                                }
                                            }
                                        }
                                )
                                .simultaneousGesture(
                                    DragGesture()
                                        .onChanged { g in
                                            guard previewScale > 1.05 else { return }
                                            previewOffset = CGSize(
                                                width: previewLastOffset.width + g.translation.width,
                                                height: previewLastOffset.height + g.translation.height
                                            )
                                        }
                                        .onEnded { _ in previewLastOffset = previewOffset }
                                )
                                .onTapGesture(count: 2) {
                                    GameFeel.shared.tap()
                                    withAnimation(Motion.panel) {
                                        if previewScale > 1.1 {
                                            previewScale = 1.0; previewLastScale = 1.0
                                            previewOffset = .zero; previewLastOffset = .zero
                                        } else {
                                            previewScale = 2.6; previewLastScale = 2.6
                                        }
                                    }
                                }
                        } else {
                            HStack(spacing: 7) {
                                InkDotMatrixLoader(gridSize: 4, side: 14, tint: Theme.onAccent)
                                Text("铺宣绘制导入版图…").font(Theme.caption).foregroundStyle(Theme.onAccent)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: previewFrameHeight)
                    .clipped()
                    .overlay(
                        Rectangle()
                            .stroke(Theme.goldRim.opacity(0.45), lineWidth: 0.85)
                            .padding(4)
                            .allowsHitTesting(false)
                    )
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 5) {
                            Text(bp.ownerGrid.isEmpty ? "多锚点版图" : "真实国界直投")
                                .font(Theme.caption)
                                .foregroundStyle(Theme.seal)
                            Text("· \(String(format: "%.1f×", previewScale))")
                                .font(Theme.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.paperLight.opacity(0.94), in: Capsule())
                        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.7))
                        .padding(10)
                    }
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 5) {
                            Button {
                                GameFeel.shared.tap()
                                withAnimation(Motion.panel) { previewFrameTier = (previewFrameTier + 1) % 3 }
                            } label: {
                                Text(previewFrameTitle)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Theme.paperLight.opacity(0.94), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())

                            Button {
                                GameFeel.shared.tap()
                                showFullPreview = true
                            } label: {
                                HStack(spacing: 4) {
                                    InkIcon(glyph: .zoomIn, size: 13, weight: 1.75)
                                    Text("全屏").font(Theme.caption)
                                }
                                .foregroundStyle(Theme.onSemanticFill)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Theme.seal.opacity(0.95), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                .frame(minHeight: GiltTokens.Space.minTouch)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                        }
                        .padding(10)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        HStack(spacing: 5) {
                            Button {
                                GameFeel.shared.tap()
                                withAnimation(Motion.tap) {
                                    previewScale = max(1.0, previewScale / 1.5)
                                    previewLastScale = previewScale
                                    if previewScale <= 1.03 { previewOffset = .zero; previewLastOffset = .zero }
                                }
                            } label: {
                                InkIcon(glyph: .minus, size: 13, weight: 1.8)
                                    .foregroundStyle(Theme.ink)
                                    .padding(9)
                                    .background(Theme.paperLight.opacity(0.94), in: Circle())
                                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())

                            Button {
                                GameFeel.shared.tap()
                                withAnimation(Motion.tap) {
                                    previewScale = min(8.0, previewScale * 1.5)
                                    previewLastScale = previewScale
                                }
                            } label: {
                                InkIcon(glyph: .plus, size: 13, weight: 1.8)
                                    .foregroundStyle(Theme.ink)
                                    .padding(9)
                                    .background(Theme.paperLight.opacity(0.94), in: Circle())
                                    .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                        }
                        .padding(10)
                    }

                    HStack(spacing: 8) {
                        Text("双指捏合 / 双击可随时放大审视国界与都城")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.ink2)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(curDraft.nations.filter { !$0.isWasteland }.count) 国 · \(targetProvinceCount) 州")
                            .font(Theme.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.seal)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.paperLight)
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                .padding(.horizontal, Theme.Layout.pageInset)
            }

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
                            .monospacedDigit()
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
                                        var completed = EraAutoCompleter.complete(blueprint: currentBP, era: era)
                                        completed.targetProvinceCount = targetProvinceCount
                                        draft = completed
                                        refreshBlueprintPreview(bp: currentBP, draft: completed)
                                        statusBanner = "已按「\(era.title)」自动补全所有国家国号、政体、文化、民族与战略学说。"
                                    }
                                } label: {
                                    Text(era.title)
                                        .font(Theme.caption)
                                        .foregroundStyle(on ? Theme.onAccent : Theme.ink)
                                        .padding(.horizontal, 11)
                                        .frame(height: 34)
                                        .background(on ? Theme.mark : Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(on ? Theme.goldRim : Theme.hairline, lineWidth: 0.8))
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    EditorialDivider(inset: 0)

                    PaperStepper(title: "州郡细分规模", value: Binding(
                        get: { targetProvinceCount },
                        set: { v in
                            targetProvinceCount = v
                            draft?.targetProvinceCount = v
                        }
                    ), range: 60...360, unit: "州")

                    EditorialDivider(inset: 0)

                    PaperSwitch(title: "套印 1:10m 真实山脉与海拔 DEM", on: Binding(
                        get: { draft?.overlayRealDEM ?? true },
                        set: { val in
                            blueprint?.overlayRealDEM = val
                            draft?.overlayRealDEM = val
                        }
                    ))

                    PaperSwitch(title: "套印真实历史水系与树状支流", on: Binding(
                        get: { draft?.overlayRealRivers ?? true },
                        set: { val in
                            blueprint?.overlayRealRivers = val
                            draft?.overlayRealRivers = val
                        }
                    ))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("区划精细度（目标州郡数）").font(Theme.caption).foregroundStyle(Theme.ink2)
                            Spacer()
                            Text("\(targetProvinceCount) 州").font(Theme.caption).monospacedDigit().foregroundStyle(Theme.seal)
                        }
                        HStack(spacing: 7) {
                            ForEach([160, 240, 320, 420], id: \.self) { cnt in
                                let on = targetProvinceCount == cnt
                                Button {
                                    GameFeel.shared.tap()
                                    targetProvinceCount = cnt
                                    draft?.targetProvinceCount = cnt
                                } label: {
                                    Text("\(cnt)州")
                                        .font(Theme.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(on ? Theme.mark : Theme.wash.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }

                    if lastRasterData != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("图片色块识别容差（抗 JPEG 压缩色偏）").font(Theme.caption).foregroundStyle(Theme.ink2)
                                Spacer()
                                Text("容差 \(Int(colorTolerance))").font(Theme.caption).monospacedDigit().foregroundStyle(Theme.jade)
                            }
                            HStack(spacing: 7) {
                                ForEach([24, 36, 52], id: \.self) { tol in
                                    let on = Int(colorTolerance) == tol
                                    let lbl = tol == 24 ? "精细(24)" : (tol == 36 ? "标准(36)" : "抗噪(52)")
                                    Button {
                                        GameFeel.shared.tap()
                                        colorTolerance = Double(tol)
                                        if let raw = lastRasterData {
                                            importRasterImage(data: raw, title: lastRasterTitle)
                                        }
                                    } label: {
                                        Text(lbl)
                                            .font(Theme.caption)
                                            .foregroundStyle(on ? Theme.onAccent : Theme.ink)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 32)
                                            .background(on ? Theme.jade : Theme.wash.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                    }
                                    .buttonStyle(PressStyle())
                                }
                            }
                        }
                    }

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
                                statusBanner = "已复制 .lieguoji 剧本包，可在另一台设备的导入栏粘贴。"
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
                    Button {
                        GameFeel.shared.tap()
                        let curHex = draft?.nations[index].colorHex.uppercased() ?? ""
                        let pal = Self.quickNationPalette
                        let nextIdx = ((pal.firstIndex(where: { $0.uppercased() == curHex }) ?? -1) + 1) % pal.count
                        draft?.nations[index].colorHex = pal[nextIdx]
                        if let bp = blueprint, let d = draft {
                            refreshBlueprintPreview(bp: bp, draft: d)
                        }
                    } label: {
                        Circle()
                            .fill(Names.color(nation.colorHex))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().stroke(Theme.ink.opacity(0.28), lineWidth: 0.8))
                    }
                    .buttonStyle(PressStyle())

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

                HStack(spacing: 8) {
                    Text("都城").font(Theme.caption).foregroundStyle(Theme.ink2)
                    TextField("都城名", text: Binding(
                        get: { draft?.nations[index].capitalCityName ?? nation.capitalCityName },
                        set: { draft?.nations[index].capitalCityName = $0 }
                    ))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: 96)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Theme.wash.opacity(0.55), in: Capsule(style: .continuous))
                    Text("政体：\(Names.polity[nation.polity] ?? nation.polity)").font(Theme.caption).foregroundStyle(Theme.ink2)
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
        let playable = !checkingPackage && currentDraft.nations.contains { !$0.isWasteland }
        return VStack(spacing: 0) {
            EditorialDivider(inset: 0)
            HStack(spacing: 10) {
                if let onEditScenario {
                    Button {
                        GameFeel.shared.tap()
                        inspect(currentDraft, perform: onEditScenario)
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
                    inspect(currentDraft, perform: onStartScenario)
                } label: {
                    HStack(spacing: 7) {
                        InkIcon(glyph: .views, size: 16, weight: 1.75)
                        Text("开卷入画 · 启幕推演").font(Theme.serif(16)).tracking(1.2)
                    }
                    .foregroundStyle(playable ? Theme.tealInk : Theme.ink2)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(playable ? Theme.mark : Theme.wash, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous)
                        .strokeBorder(playable ? Theme.goldRim : Theme.hairline, lineWidth: 0.85))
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
        var completed = EraAutoCompleter.complete(blueprint: bp, era: selectedEra)
        let autoProvs = max(96, min(320, bp.regions.count * 16))
        targetProvinceCount = autoProvs
        completed.targetProvinceCount = autoProvs
        draft = completed
        previewScale = 1.0
        previewLastScale = 1.0
        previewOffset = .zero
        previewLastOffset = .zero
        refreshBlueprintPreview(bp: bp, draft: completed)
        statusBanner = note
        errorBanner = nil
        withAnimation(Motion.tap) { step = .calibrate }
    }

    private func refreshBlueprintPreview(bp: MapChartImporter.ImportedMapBlueprint, draft: EraAutoCompleter.CompletedScenarioDraft) {
        let img = Self.renderBlueprintPreview(bp: bp, draft: draft)
        previewImage = img
    }

    private static func renderBlueprintPreview(
        bp: MapChartImporter.ImportedMapBlueprint,
        draft: EraAutoCompleter.CompletedScenarioDraft
    ) -> UIImage? {
        let outW = 880
        let outH = 528
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: outW, height: outH), format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // 1. 暖宣青碧海面底色
            cg.setFillColor(UIColor(red: 0.36, green: 0.54, blue: 0.58, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: outW, height: outH))

            // 经纬淡墨细线
            cg.setStrokeColor(UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 0.14).cgColor)
            cg.setLineWidth(1)
            for gx in 1..<8 {
                let x = CGFloat(gx) * CGFloat(outW) / 8.0
                cg.move(to: CGPoint(x: x, y: 0)); cg.addLine(to: CGPoint(x: x, y: CGFloat(outH)))
            }
            for gy in 1..<5 {
                let y = CGFloat(gy) * CGFloat(outH) / 5.0
                cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: CGFloat(outW), y: y))
            }
            cg.strokePath()

            func rgbOfHex(_ hex: String) -> (UInt8, UInt8, UInt8) {
                let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                guard s.count == 6, let v = UInt32(s, radix: 16) else { return (178, 126, 86) }
                return (UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
            }

            if bp.gridWidth >= 8, bp.gridHeight >= 8, bp.ownerGrid.count == bp.gridWidth * bp.gridHeight {
                // 2A. 真实栅格直绘（PNG / GeoJSON / SVG 精确海岸线与国界）
                let gw = bp.gridWidth, gh = bp.gridHeight
                let palette: [(UInt8, UInt8, UInt8)] = draft.nations.map { n in
                    n.isWasteland ? (196, 188, 174) : rgbOfHex(n.colorHex)
                }
                var rgba = [UInt8](repeating: 0, count: gw * gh * 4)
                for y in 0..<gh {
                    for x in 0..<gw {
                        let idx = y * gw + x
                        let own = Int(bp.ownerGrid[idx])
                        let off = idx * 4
                        if own >= 0 && own < palette.count {
                            let isBorder = (x > 0 && Int(bp.ownerGrid[idx - 1]) != own)
                                || (x + 1 < gw && Int(bp.ownerGrid[idx + 1]) != own)
                                || (y > 0 && Int(bp.ownerGrid[idx - gw]) != own)
                                || (y + 1 < gh && Int(bp.ownerGrid[idx + gw]) != own)
                            let c = palette[own]
                            if isBorder {
                                rgba[off] = UInt8(Int(c.0) * 55 / 100)
                                rgba[off + 1] = UInt8(Int(c.1) * 55 / 100)
                                rgba[off + 2] = UInt8(Int(c.2) * 55 / 100)
                                rgba[off + 3] = 255
                            } else {
                                rgba[off] = c.0; rgba[off + 1] = c.1; rgba[off + 2] = c.2; rgba[off + 3] = 248
                            }
                        }
                    }
                }
                if let provider = CGDataProvider(data: Data(rgba) as CFData),
                   let gridCG = CGImage(
                    width: gw, height: gh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: gw * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
                   ) {
                    cg.interpolationQuality = .none
                    cg.draw(gridCG, in: CGRect(x: 0, y: 0, width: outW, height: outH))
                }
            } else {
                // 2B. MapChart .txt 多路径配置：按各国锚点绘制柔润疆域色晕与真实城市节点
                for nation in draft.nations where !nation.isWasteland {
                    let c = rgbOfHex(nation.colorHex)
                    let fill = UIColor(red: CGFloat(c.0)/255, green: CGFloat(c.1)/255, blue: CGFloat(c.2)/255, alpha: 0.78)
                    let stroke = UIColor(red: 0.14, green: 0.11, blue: 0.09, alpha: 0.65)
                    let px = CGFloat(nation.normX) * CGFloat(outW)
                    let py = CGFloat(nation.normY) * CGFloat(outH)
                    let r = max(26, min(72, CGFloat(sqrt(max(1.0, nation.areaWeight))) * 22.0))
                    let rect = CGRect(x: px - r, y: py - r * 0.76, width: r * 2, height: r * 1.52)
                    cg.setFillColor(fill.cgColor)
                    cg.fillEllipse(in: rect)
                    cg.setStrokeColor(stroke.cgColor)
                    cg.setLineWidth(1.4)
                    cg.strokeEllipse(in: rect)
                }
            }

            // 3. 标注各国都城印点与纯正中文城市名
            let font = UIFont(name: "TW-Kai-98_1", size: 15) ?? UIFont.serifFallback(15)
            for nation in draft.nations where !nation.isWasteland {
                let px = CGFloat(nation.normX) * CGFloat(outW)
                let py = CGFloat(nation.normY) * CGFloat(outH)
                let dotRect = CGRect(x: px - 4.5, y: py - 4.5, width: 9, height: 9)
                cg.setFillColor(UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 0.96).cgColor)
                cg.fillEllipse(in: dotRect)
                cg.setStrokeColor(UIColor(red: 0.66, green: 0.20, blue: 0.15, alpha: 1).cgColor)
                cg.setLineWidth(2)
                cg.strokeEllipse(in: dotRect)

                let label = "\(nation.shortName)·\(nation.capitalCityName)" as NSString
                let strokeAttrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 0.95),
                    .strokeColor: UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 0.95),
                    .strokeWidth: 4.5
                ]
                let fillAttrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor(red: 0.14, green: 0.11, blue: 0.09, alpha: 1)
                ]
                let sz = label.size(withAttributes: fillAttrs)
                let tx = max(6, min(CGFloat(outW) - sz.width - 6, px - sz.width * 0.5))
                let ty = max(4, min(CGFloat(outH) - sz.height - 4, py + 7))
                label.draw(at: CGPoint(x: tx, y: ty), withAttributes: strokeAttrs)
                label.draw(at: CGPoint(x: tx, y: ty), withAttributes: fillAttrs)
            }
        }
    }

    private func inspect(_ draft: EraAutoCompleter.CompletedScenarioDraft, perform: @escaping (HistoricalScenario) -> Void) {
        guard !checkingPackage else { return }
        checkingPackage = true
        Task {
            defer { checkingPackage = false }
            let (candidate, result) = await Task.detached(priority: .userInitiated) {
                let sc = EraAutoCompleter.buildExecutableScenario(from: draft)
                return (sc, WorkshopInspection(sc))
            }.value
            guard self.draft == draft else { return }
            if result.details.isEmpty { perform(candidate) }
            else { review = WorkshopReview(result) { perform(candidate) } }
        }
    }

    private func restorePackage(_ text: String) {
        guard let pack = try? JSONDecoder().decode(EraAutoCompleter.CompletedScenarioDraft.self, from: Data(text.utf8)),
              (1...127).contains(pack.nations.count), Set(pack.nations.map(\.id)).count == pack.nations.count,
              pack.nations.allSatisfy({ !$0.id.isEmpty && (0...1).contains($0.normX) && (0...1).contains($0.normY) }),
              pack.targetProvinceCount.map({ (1...250_000).contains($0) }) ?? true,
              (pack.ownerGrid.isEmpty && pack.gridWidth == 0 && pack.gridHeight == 0) ||
                (WorkshopInspection.validShape(pack.gridWidth, pack.gridHeight) &&
                 pack.gridWidth * pack.gridHeight == pack.ownerGrid.count &&
                 pack.ownerGrid.allSatisfy({ $0 >= -2 && Int($0) < pack.nations.count })) else {
            errorBanner = "剧本包缺少资源、国家编号重复或归属栅格异常，请重新导出。"
            return
        }
        let regions = pack.nations.map { n in
            MapChartImporter.ImportedRegion(id: n.id, code: n.sourceCode, label: n.name, colorHex: n.colorHex,
                                             paths: n.sourcePaths ?? [], normX: n.normX, normY: n.normY,
                                             areaWeight: n.areaWeight, isWasteland: n.isWasteland)
        }
        let restored = MapChartImporter.ImportedMapBlueprint(title: pack.title, format: .mapChartJSON,
                                                             mapType: "lieguoji", region: pack.region, regions: regions,
                                                             gridWidth: pack.gridWidth, gridHeight: pack.gridHeight,
                                                             ownerGrid: pack.ownerGrid, overlayRealDEM: pack.overlayRealDEM,
                                                             overlayRealRivers: pack.overlayRealRivers)
        blueprint = restored
        draft = pack
        selectedEra = pack.eraPreset
        targetProvinceCount = pack.targetProvinceCount ?? max(96, min(320, regions.count * 16))
        refreshBlueprintPreview(bp: restored, draft: pack)
        statusBanner = "已恢复「\(pack.title)」的校准设置，确认开局前会检查剧本。"
        errorBanner = nil
        withAnimation(Motion.tap) { step = .calibrate }
    }


    private func parsePastedText() {
        let trimmed = pasteBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed.contains("\"eraPreset\"") && trimmed.contains("\"nations\"") {
            restorePackage(trimmed)
        } else if trimmed.contains("\"features\"") {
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
                if ext == "lieguoji" || (text.contains("\"eraPreset\"") && text.contains("\"nations\"")) {
                    restorePackage(text)
                } else if ext == "svg" || text.lowercased().contains("<svg") {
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
        lastRasterData = data
        lastRasterTitle = title
        guard let img = UIImage(data: data), let cg = img.cgImage else {
            errorBanner = "无法解码所选分色地图图像。"
            return
        }
        let maxDim = 768
        let scale = min(1.0, Double(maxDim) / Double(max(cg.width, cg.height, 1)))
        let w = max(48, Int((Double(cg.width) * scale).rounded()))
        let h = max(32, Int((Double(cg.height) * scale).rounded()))
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: colorSpace, bitmapInfo: bitmapInfo) else {
            errorBanner = "图像像素缓冲区创建失败。"
            return
        }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        switch MapChartImporter.vectorizeRGBAImage(
            rgba: rgba,
            width: w,
            height: h,
            region: imageRegion,
            title: title,
            stripWatermark: stripWatermark,
            targetGridW: 260,
            targetGridH: 156,
            colorTolerance: colorTolerance
        ) {
        case .success(let bp):
            applyBlueprint(bp, note: "已高精去水印并矢量化「\(title)」（\(bp.gridWidth)×\(bp.gridHeight) 栅格，容差 \(Int(colorTolerance))，识别 \(bp.regions.count) 个势力）。")
        case .failure(let e):
            errorBanner = e.localizedDescription
        }
    }
}

private extension UIFont {
    static func serifFallback(_ size: CGFloat) -> UIFont {
        if let desc = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body).withDesign(.serif) {
            return UIFont(descriptor: desc, size: size)
        }
        return UIFont(name: "PingFangSC-Regular", size: size) ?? UIFont.preferredFont(forTextStyle: .body)
    }
}

/// v18.0.0 导入舆图全屏捏合详览页（1×–12× 自由缩放审视边界与都城）。
private struct ImportedAtlasFullPreviewSheet: View {
    let title: String
    let subtitle: String
    let image: UIImage?
    let nations: [EraAutoCompleter.CompletedNation]
    @Environment(\.dismiss) private var dismiss

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                SheetHeader(title: title, subtitle: subtitle, seal: "舆")
                Spacer(minLength: 0)
                Button {
                    GameFeel.shared.tap()
                    dismiss()
                } label: {
                    InkIcon(glyph: .close, size: 14, weight: 1.8)
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .padding(.trailing, 12)
            }
            .padding(.top, 10)

            EditorialDivider(inset: 0)

            ZStack {
                Color(red: 0.32, green: 0.49, blue: 0.53)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { val in scale = max(1.0, min(12.0, lastScale * val)) }
                                .onEnded { _ in
                                    lastScale = scale
                                    if scale <= 1.03 {
                                        withAnimation(Motion.tap) { scale = 1.0; lastScale = 1.0; offset = .zero; lastOffset = .zero }
                                    }
                                }
                        )
                        .simultaneousGesture(
                            DragGesture()
                                .onChanged { g in
                                    guard scale > 1.05 else { return }
                                    offset = CGSize(width: lastOffset.width + g.translation.width, height: lastOffset.height + g.translation.height)
                                }
                                .onEnded { _ in lastOffset = offset }
                        )
                        .onTapGesture(count: 2) {
                            GameFeel.shared.tap()
                            withAnimation(Motion.panel) {
                                if scale > 1.1 {
                                    scale = 1.0; lastScale = 1.0; offset = .zero; lastOffset = .zero
                                } else {
                                    scale = 3.0; lastScale = 3.0
                                }
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 8) {
                    Text(String(format: "%.1f×", scale))
                        .font(Theme.caption).monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10).frame(height: 36)
                        .background(Theme.paperLight.opacity(0.94), in: Capsule())

                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) {
                            scale = max(1.0, scale / 1.6); lastScale = scale
                            if scale <= 1.03 { offset = .zero; lastOffset = .zero }
                        }
                    } label: {
                        InkIcon(glyph: .minus, size: 14, weight: 1.8)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 40, height: 40)
                            .background(Theme.paperLight.opacity(0.95), in: Circle())
                    }
                    .buttonStyle(PressStyle())

                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) {
                            scale = min(12.0, scale * 1.6); lastScale = scale
                        }
                    } label: {
                        InkIcon(glyph: .plus, size: 14, weight: 1.8)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 40, height: 40)
                            .background(Theme.paperLight.opacity(0.95), in: Circle())
                    }
                    .buttonStyle(PressStyle())

                    Button {
                        GameFeel.shared.tap()
                        withAnimation(Motion.panel) {
                            scale = 1.0; lastScale = 1.0; offset = .zero; lastOffset = .zero
                        }
                    } label: {
                        Text("复原").font(Theme.caption).foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 12).frame(height: 38)
                            .background(Theme.commandSurface, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
                .padding(14)
            }
        }
    }
}
