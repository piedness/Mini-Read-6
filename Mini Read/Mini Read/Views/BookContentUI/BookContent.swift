//
//  BookContent.swift
//  swiftUI0907
//
//  Created by Max Piednes on 2025/9/14.
//

import SwiftUI
import SwiftData
internal import UIKit


struct BookContentView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var contentsViewModel: ContentsPanelViewModel

    /// 只为让本视图在设置变化时重新求值；取值仍走 `modelContext.appSettings()` 唯一入口。
    @Query private var settings: [AppSettings]

    /// 这本书的稳定键（`bookExtrSubdir.path`）。
    ///
    /// 在 `init` 就抓成字符串：错误页上的「从书库移除」会先删模型再关闭阅读器，
    /// 退场时再去读已删除对象的属性并不安全。
    private let bookKey: String

    init(book: bookItem, modelContext: ModelContext) {
        self.book = book
        self.bookKey = book.bookExtrSubdir.path
        _contentsViewModel = StateObject(
            wrappedValue: ContentsPanelViewModel(book: book, modelContext: modelContext)
        )
    }
    let book: bookItem
    
    @State private var isShowBackArrow: Bool = false
    @State private var isShowContentPanel: Bool = false
    /// 正文搜索 sheet（P1-5：所有搜索 UI 收进一张 sheet）。
    @State private var isShowSearchSheet: Bool = false
    /// 笔记编辑器的输入。nil = 没有正在编辑的标注。
    @State private var annotationDraft: AnnotationDraft?
    @State private var toolbarHideTask: Task<Void, Never>?
    /// 阅读页出现前的系统 idle timer 状态；关闭阅读器/离开前台时原样恢复。
    @State private var previousIdleTimerDisabled: Bool?
    @State private var sessionStart: Date?
    private let sessionMergeGapSeconds: TimeInterval = 30
    
    
    @Environment(\.horizontalSizeClass) private var hSizeClass
    var isRegular: Bool { hSizeClass == .regular }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 加载态 ↔ 失败页的交叉淡入。
    ///
    /// **只淡隐，不缩放**：缩放整页正文会让读者以为纸面尺寸变了，
    /// 而这里的重点是"内容换了"，位移与缩放都是多余表演。
    /// 曲线沿用工程基线（单曲线 easeOut，进出共用），reduceMotion 再收短。
    ///
    /// 加载 → 阅读器**不走**这条曲线：那条路径由幕布溶解驱动
    /// （见 `veilDissolveAnimation`），起点必须是「第一页已上屏」。
    private var readerRevealAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: 0.22)
    }

    /// 打开幕布溶解的曲线。
    ///
    /// 用 `easeInOut` 而不是 `easeOut`：这里淡出的**是字**（纸面两边同色，
    /// 不参与感知）。`easeOut` 会让书名先掉到半透明再慢慢拖尾，和下面已经
    /// 存在的正文叠在一起的时间更长；`easeInOut` 的中段更短，字退得干净。
    ///
    /// 0.28s 比失败页的 0.22s 略长：这一段要盖住"正文第一帧"的排版抖动，
    /// 太短会把字「贴」上去。reduceMotion 收到 0.12s——保留"内容换了"的
    /// 提示，但不做持续运动。
    private var veilDissolveAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.28)
    }

    /// 目录浮层（iPad）退场动画。
    ///
    /// 比进场（`spring(response: 0.35)`）明显更长：退场多了「模糊 + 微缩 + 淡出」
    /// 三段叠加，时间太短读者只会看到"闪一下"，模糊根本来不及被看见。
    /// reduceMotion 下退回短淡出（转场里的模糊半径同时归零，见 `contentPanelTransition`）。
    private var contentPanelDismissAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .easeInOut(duration: 0.55)
    }

    /// 目录浮层（iPad）的进出转场：进场沿用缩放淡入，退场改为模糊淡出。
    private var contentPanelTransition: AnyTransition {
        .asymmetric(
            insertion: .scale(scale: 0.3, anchor: .center).combined(with: .opacity),
            removal: .tocPanelDismiss(blurRadius: reduceMotion ? 0 : 16)
        )
    }

    /// 目录面板关闭后，到可以呈现下一张 sheet 的等待窗。
    ///
    /// 目录走系统 sheet 时退场约 320ms（iPhone 恒为 sheet；iPad 开启「目录面板
    /// 使用系统组件」后也是 sheet）；iPad 的自绘浮层要等退场动画（0.55s）跑完
    /// 再让搜索 sheet 进场，两段动画不叠在一起。
    private var contentPanelDismissSettleDelay: TimeInterval {
        guard showsTOCOverlay else { return 0.32 }
        return reduceMotion ? 0.16 : 0.3
    }

    /// 目录面板是否以系统 sheet 呈现。
    ///
    /// iPhone 恒为 true（目录本来就是 sheet）；iPad 由「设置 → 个性化 → 强迫症选项 →
    /// 目录面板使用系统组件」决定。两个分支互斥，见 `showsTOCOverlay`。
    private var showsTOCPanelAsSheet: Bool {
        !isRegular || readerSettings.tocPanelUsesSystemSheet
    }

    /// 目录面板是否以 ZStack 自绘浮层呈现（仅 iPad 且未开启「目录面板使用系统组件」）。
    private var showsTOCOverlay: Bool {
        isRegular && !readerSettings.tocPanelUsesSystemSheet
    }

    /// `fullScreenCover` 的 zoom 转场静默窗。
    ///
    /// 为什么不直接在 `canOpenReader` 一变 true 就把阅读器建出来：
    /// 那时 zoom 转场往往还在跑，于是「销毁加载页」与「构造整套 UIKit
    /// 页面层级」（`setupPageVC` + 音量键装配）撞进同一帧，主线程被占住，
    /// 转场动画掉帧。首次打开 EPUB 解析刚好落在这个窗口里，所以只有首次最明显。
    ///
    /// 这个窗是**保守估计**，取系统 zoom 转场的典型时长。
    /// 它不改变"内容何时就绪"，只把"构造层级"这件事推到转场结束后的安静帧里。
    /// reduceMotion 下转场近乎瞬时，窗也相应收短到 0。
    private static let coverTransitionSettleDelay: TimeInterval = 0.45

    /// 转场是否已静默。见 `scheduleTransitionSettle`。
    @State private var hasTransitionSettled = false
    /// 静默窗任务句柄。必须是 `@State`：普通属性在 View 的方法里赋值 `self` 不可变。
    @State private var settleTask: Task<Void, Never>?

    /// 第一页是否**真的上屏**（UIKit 侧 `showPages` 已 `setViewControllers`）。
    ///
    /// 打开幕布的消失只认这个信号，不认 `canOpenReader`：后者只说明解析完成，
    /// 此刻 UIKit 可能还没排版、幕布下面仍是一张空纸。见 `showsOpeningVeil`。
    @State private var hasFirstPageShown = false

    /// 兜底掀幕任务。空章 / 损坏章节永远等不到 `onFirstPageShown`。
    @State private var veilFallbackTask: Task<Void, Never>?

    /// 真正该显示阅读器的条件：数据就绪 **且** 转场已静默。
    ///
    /// 两者缺一不可。早了 → 构造层级撞转场（掉帧）；晚了 → 白白多停一屏
    /// 加载页。而绝大多数小书解析在 100ms 内完成，静默窗几乎总是先满足，
    /// 不会让读者多等。
    private var shouldPresentReader: Bool {
        contentsViewModel.canOpenReader && hasTransitionSettled
    }

    /// 阅读页当前的三种形态。用它作为动画的身份值：
    /// 失败卡片必须在同一帧里替换掉加载指示，而不是等下一次无关刷新。
    private enum ReaderPhase: Equatable {
        case loading
        case failed
        case ready
    }

    private var readerPhase: ReaderPhase {
        if shouldPresentReader { return .ready }
        return contentsViewModel.loadFailure == nil ? .loading : .failed
    }

    /// 打开幕布是否还在层级里。
    ///
    /// 关键区别：幕布的消失**不由** `shouldPresentReader` 决定，而由
    /// `hasFirstPageShown` 决定。阅读器可以提前建好、藏在幕布下面，但幕布
    /// 要等第一页真正摆上屏才溶掉——这样淡出的落点永远是一张有字的纸。
    ///
    /// 失败态不盖幕布：错误卡片自己就是终点，再压一层"正在打开"会自相矛盾。
    private var showsOpeningVeil: Bool {
        switch readerPhase {
        case .loading: return true
        case .failed: return false
        case .ready: return !hasFirstPageShown
        }
    }

    /// 所有可见设置均走 modelContext.appSettings() 唯一入口；@Query 仅用于让视图观察变更。
    private var readerSettings: AppSettings {
        settings.first ?? modelContext.appSettings()
    }

    /// 阅读器外围系统界面的配色方案：随纸面明暗变化。
    /// 映射规则收在 `AppSettings.readerChromeColorScheme`，这里不重复判断。
    private var chromeScheme: ColorScheme {
        readerSettings.readerChromeColorScheme
    }

    /// 阅读页三个浮动按钮的图标颜色：**跟随纸面明暗**。
    ///
    /// 亮纸面（正文用深墨）配黑图标、暗纸面（正文用浅墨）配白图标。
    /// 取值收在 `ReadingTextTone.chromeControlInk`，与正文墨色共用同一套
    /// 亮度判定——不要在视图里另算一次明暗。
    private var readerControlInk: Color {
        readerSettings.readingTextTone.chromeControlInk
    }

    /// 浮动按钮玻璃表面的明暗：与图标墨色**相反**。
    ///
    /// 亮纸面 → 浅玻璃 + 黑图标；暗纸面 → 深玻璃 + 白图标。
    /// 阅读页的 chrome 配色与纸面相反，材质若跟随环境就会解析成同向的深/浅，
    /// 把图标吃掉（见 `ReaderToolbarButton.surfaceTone`），所以这里显式给值。
    private var readerSurfaceTone: GlassSurfaceTone {
        readerSettings.readingTextTone == .dark ? .light : .dark
    }
    
    
    var body: some View {
        ZStack{
            if shouldPresentReader {
                PageViewControllerRepresentable(
                    currentSrc: contentsViewModel.currentSrc,
                    allSrcs: contentsViewModel.allSrcs,
                    epubBaseURL: contentsViewModel.book.resourceBaseURL,
                    bookKey: contentsViewModel.book.bookExtrSubdir.path,
                    // 扉页（封面/书名/作者）数据源。封面指向解压目录内的图片文件，
                    // 读不到时扉页退化为纯文字排版。
                    bookTitle: contentsViewModel.book.bookTitle,
                    bookAuthor: contentsViewModel.book.bookAuthor,
                    coverImageURL: contentsViewModel.book.coverImageURLs.first,
                    titleBySrc: contentsViewModel.titleBySrc,
                    tocJumpRequest: contentsViewModel.tocJumpRequest,
                    derivedVersion: contentsViewModel.derivedVersion,
                    annotations: contentsViewModel.annotationSnapshots,
                    annotationsVersion: contentsViewModel.annotationsVersion,
                    annotationFocusRequest: contentsViewModel.annotationFocusRequest,
                    onChapterChange: { src in
                        contentsViewModel.selectBySrc(src)
                    },
                    onFirstPageShown: {
                        // 第一页上屏 → 转场早已结束、UIKit 层级也已建完，
                        // 此刻才把静默窗内登记的写入一次性提交。
                        contentsViewModel.openWriteGateAndCommit()
                        // 幕布只认这个信号。回调可能落在 UIKit 的布局过程中，
                        // 推到下一个主线程 turn：既避开「视图更新期间修改状态」，
                        // 也让「第一页那一帧」先提交，幕布下面确实有字。
                        Task { @MainActor in revealReader() }
                    },
                    onLocationChange: { location in
                        // UIKit 侧可能在 SwiftUI 的更新事务里回调（目录 / 书签跳转
                        // 会同步走到 showPages），直接改 @Published 会撞上
                        // "在视图更新期间修改状态"。挪到下一个 main actor turn。
                        Task { @MainActor in
                            contentsViewModel.updateCurrentLocation(location)
                            // 「已读」跟着**真正上屏的可锚定页**走，而不是
                            // `currentSrc` 一变就记：目录点到一个文件缺失的章
                            // 时 currentSrc 会先改，加载失败回退后那一章却已经
                            // 被标成已读（下次打开永远显示已读、父章进度偏大）。
                            // 扉页 / 空白页没有锚点（location == nil），等读者
                            // 翻到正文页再记。
                            if let src = location?.src {
                                contentsViewModel.markChapterReadIfNeeded(forSrc: src)
                            }
                        }
                    },
                    onHighlightSelection: { selection, style, color in
                        contentsViewModel.addAnnotation(
                            selection: selection,
                            style: style,
                            color: color
                        )
                    },
                    onNoteSelection: { selection in
                        // 选区已有标注时直接编辑那一条：既保留了原笔记，
                        // 也避免保存时把看不见的旧内容覆盖掉。
                        if let existing = contentsViewModel.annotation(overlapping: selection) {
                            annotationDraft = AnnotationDraft(annotation: existing)
                        } else {
                            annotationDraft = AnnotationDraft(
                                selection: selection,
                                style: AnnotationStyle(rawValue: readerSettings.defaultAnnotationStyle) ?? .highlight,
                                color: AnnotationColor(rawValue: readerSettings.defaultHighlightColor) ?? .yellow
                            )
                        }
                    },
                    onAnnotationActivate: { id in
                        guard let annotation = contentsViewModel.annotation(id: id) else { return }
                        annotationDraft = AnnotationDraft(annotation: annotation)
                    },
                    onDeleteAnnotation: { id in
                        contentsViewModel.removeAnnotation(id: id)
                    },
                    onBackgroundTap: {
                        // 点纸面：切换阅读控件；面板开着时顺手收起面板。
                        // 与改造前 SwiftUI 的 simultaneousGesture 行为一致。
                        toggleReaderChrome()
                        if isShowContentPanel {
                            // 原来没包 withAnimation：点纸面收面板是"瞬消"，
                            // 与其它关闭入口（选章 / 再点目录按钮）的退场不一致。
                            withAnimation(contentPanelDismissAnimation) {
                                setContentPanelVisible(false)
                            }
                        }
                    },
                    onSearchHostReady: { host in
                        // 阅读器建好 / 拆除时把搜索能力交给 VM 的搜索状态机
                        // （见 `ContentsPanelViewModel.attachSearchHost`）。
                        contentsViewModel.attachSearchHost(host)
                    }
                )
                .sheet(item: $annotationDraft) { draft in
                    AnnotationEditorView(
                        draft: draft,
                        onSave: { updated in
                            if updated.isNew {
                                contentsViewModel.addAnnotation(draft: updated)
                            } else {
                                contentsViewModel.updateAnnotation(draft: updated)
                            }
                            annotationDraft = nil
                        }
                    )
                }
                // 阅读器不再自己淡入：它先藏在幕布下面（见 `showsOpeningVeil`），
                // 由幕布溶解把它露出来。
                //
                // `.identity` 是必须的：`if` 分支的默认转场是 `.opacity`，而
                // `readerPhase` 翻转时下面那条 `.animation` 会把默认转场一起
                // 驱动。若放任它淡入，幕布溶解的前半段正文只有六七成不透明，
                // 字会「先淡后实」——多出一次不该有的显影。
                .transition(.identity)
                // 幕布还在时正文对 VoiceOver 不存在：读屏应该停在
                // 「正在打开《…》」，而不是提前念出正文。
                .accessibilityHidden(!hasFirstPageShown)
            } else if let failure = contentsViewModel.loadFailure {
                // 打不开：给出原因、重试与移除出口，而不是无限转圈。
                ReaderOpenFailureView(
                    bookTitle: contentsViewModel.book.bookTitle,
                    failure: failure,
                    onRetry: { contentsViewModel.retryLoading() },
                    onRemove: { removeBookAndClose() },
                    onClose: { closeReader() }
                )
                .transition(.opacity)
            }

            // 打开中的幕布：独立成层，压在阅读器之上。
            //
            // 它不再随 `shouldPresentReader` 一起消失——阅读器可以提前建好
            // 藏在下面，但幕布要等**第一页真的上屏**（`onFirstPageShown`）才
            // 溶解。原先的交叉淡入以「阅读器建好」为起点，首次打开时正文还
            // 没排版，于是淡入的落点是一张空纸，字稍后「啪」地贴上来。
            //
            // 幕布与阅读页共用同一张纸（同一个 `ReadingBackground`、同一套
            // 铺满几何），所以真正被看见的只有书名与墨线弧退场、正文浮现，
            // 纸面不跳变——这也是暗纸面（夜读）最容易露馅的地方。
            if showsOpeningVeil {
                // 不用系统 `ProgressView`：它自带蓝灰配色、没有背景、也没有
                // 书名，落在 zoom 转场上会先露出书库再「啪」地翻成纸色
                // （暗纸面尤其像闪屏）。理由与度量见 `ReaderLoadingView`。
                ReaderLoadingView(
                    title: contentsViewModel.book.bookTitle,
                    author: contentsViewModel.book.bookAuthor,
                    // 与阅读器取同一个解析结论，加载页与第一页纸面逐像素一致。
                    background: readerSettings.readingBackground,
                    fontFamily: readerSettings.fontFamily
                )
                .transition(.opacity)
                .zIndex(1)
                // 溶解期间不再拦截点击：读者的第一下点按应该落到纸面上，
                // 而不是被一张正在消失的幕布吃掉。
                .allowsHitTesting(!hasFirstPageShown)
                .accessibilityHidden(hasFirstPageShown)
            }
            
            // 目录 float panel（iPad 默认；开启「目录面板使用系统组件」后改走下方 sheet）
            if isShowContentPanel, showsTOCOverlay {
                ElegantTOCPanel(viewModel: contentsViewModel, showsAnnotationCount: readerSettings.showNoteCount) {
                    // ✅ 选章节后，带动画关闭面板
                    withAnimation(contentPanelDismissAnimation) {
                        setContentPanelVisible(false)
                    }
                }
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.regularMaterial)
                    )
                    .frame(width: 600,height: 550)
                    .transition(contentPanelTransition)
                    .zIndex(1)
            }
        }
        // 失败态的交叉淡入挂在 **ZStack（共同祖先）** 上，value 取三态身份
        // （加载 / 失败 / 就绪）——它翻转的次数一只手数得清，不会像绑定
        // @Published 那样被每帧的无关 body 求值反复触发。
        //
        // 加载 → 阅读器的揭示**不走这里**：那条路径由幕布的 `hasFirstPageShown`
        // 驱动（见 `revealReader`），起点必须是「第一页已上屏」而不是
        // 「阅读器已建好」。
        .animation(readerRevealAnimation, value: readerPhase)
        .ignoresSafeArea()
        // 键盘弹出不得推动阅读界面：正文走 UIKit 分页，键盘避让会把
        // PageViewController 的 frame 压矮，触发 `viewDidLayoutSubviews`
        // 里的一次整章重排，视觉上就是「键盘一弹，整页文字跳一下 + 掉帧」。
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .preferredColorScheme(chromeScheme)
        // 目录面板的 sheet 呈现：iPhone 恒走这里；iPad 在「个性化 → 强迫症选项 →
        // 目录面板使用系统组件」开启时也走这里（与 iPhone 同一套 NavigationStack 骨架）。
        .sheet(isPresented: Binding(
            get: { isShowContentPanel && showsTOCPanelAsSheet },
            set: { setContentPanelVisible($0) }
        )){
            ElegantTOCPanel(
                viewModel: contentsViewModel,
                showsAnnotationCount: readerSettings.showNoteCount,
                isPresentedAsSheet: true
            ) {
                // ✅ 选章节后，带动画关闭面板
                withAnimation(.spring(response: 0.5, dampingFraction: 1)) {
                    setContentPanelVisible(false)
                }
            }
                .presentationDetents([.medium, .large])   // 支持半屏 / 全屏两档
                .presentationDragIndicator(.visible)       // 显示系统抓手
        }
        // 搜索：全部搜索 UI 收在一张 sheet 里（P1-5）。
        // iPad / iPhone 同一口径；关闭即清理临时高亮与关键词（endSearch）。
        .sheet(isPresented: $isShowSearchSheet, onDismiss: {
            contentsViewModel.endSearch()
            if isShowBackArrow {
                scheduleToolbarAutoHide()
            }
        }) {
            ReaderSearchSheet(viewModel: contentsViewModel)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        // MARK: - 浮动控件
        //
        // 四个按钮（搜索 / 书签 / 目录 / 关闭）的**视觉圆盘**都是 48，
        // 可点击范围由 `ReaderToolbarButton` 内部的 60×60 命中盒提供。
        // 因此这里的每个内边距 / 间距都是「命中盒」口径：
        // 已经扣掉 6pt 的扩张量，圆盘位置与改版前逐像素一致。
        // 搜索按钮固定在**左上方**（P1-5），其余三个仍在右上 / 底部原位。
        .overlay{
            //iPadOS 按钮布局：搜索在左上，书签/目录/关闭在右上角、贴安全区上沿
            if isRegular{
                VStack{
                    // 间距用 `Pad.buttonSpacing`（20 - 12）：命中盒比圆盘宽 12，
                    // 沿用 20 会把圆盘撑开到 32，三个按钮看上去像散开了。
                    HStack(spacing: ReaderChromeMetrics.Pad.buttonSpacing){
                        searchButton
                        Spacer()
                        bookmarkButton
                        TableButton
                        
                        dismissButton
                    }
                    .padding(.horizontal, ReaderChromeMetrics.Pad.buttonEdgeInset)
                    
                    Spacer()
                }
                
            }else{
                //iPhoneOS 按钮布局：按钮贴屏幕边（chrome VStack ignoresSafeArea），
                // 内边距取自 `ReaderChromeMetrics.Phone`：阅读页的页码/标题元素
                // 与这两个按钮「圆盘中心对齐」，两侧共用同一组常量才不会各改各的。
                VStack{
                    // 搜索在左上、关闭在右上：与 dismiss 同一高度与内边距口径。
                    HStack {
                        searchButton
                            .padding(ReaderChromeMetrics.Phone.buttonEdgeInset)
                            .padding(.top, ReaderChromeMetrics.Phone.topButtonTopInset)
                        
                        Spacer()
                        dismissButton
                            .padding(ReaderChromeMetrics.Phone.buttonEdgeInset)
                            .padding(.top, ReaderChromeMetrics.Phone.topButtonTopInset)
                    }

                    
                    Spacer()
                    
                    // 书签按钮在目录按钮左侧：两者同高、同内边距，
                    // 底部页码（`bottomCenterOffset`）才能继续与这一组对齐。
                    HStack(spacing: 14) {
                        bookmarkButton
                        Spacer()
                        TableButton
                    }
                    .padding(ReaderChromeMetrics.Phone.bottomButtonInset)
                }
                .ignoresSafeArea()

            }
            
        }
        .onAppear {
            // 阅读器真的上屏了才算「正在读这本书」。
            //
            // 写在这里而不是各个入口：入口有三条（书卡片 / 书单行 / 搜索），
            // 少写一条就会漏掉一条恢复路径；而所有入口最终都会走到这个视图。
            // 进程若在此后被系统回收，冷启动就靠这个键把阅读器接回来。
            ReaderSessionStore.markOpen(bookKey: bookKey)
            startReadingSessionIfNeeded()
            syncIdleTimerForScenePhase()
            scheduleTransitionSettle()
        }
        // 阅读会话（以及 `lastOpenedAt`）只在**书真的打开之后**才开始。
        //
        // 原先挂在 onAppear：解析失败的书也会被记一次「最近打开」，
        // 读者盯着错误页看的时间还会被算进阅读统计。现在等第一页就绪。
        .onChange(of: shouldPresentReader) { _, ready in
            if ready {
                startReadingSessionIfNeeded()
                // 阅读器已建好，等它把第一页摆上屏。空章 / 损坏章节等不到，
                // 由 `scheduleVeilFallback` 兜底掀幕。
                scheduleVeilFallback()
            }
        }
        // 「已读」的写入点已收敛到阅读器上报的可见页位置（见上方
        // `onLocationChange`）。不能再挂 `currentSrc`：它是"请求到的章"，
        // 在加载完成之前就会改变，失败回退时会把没读到的章也标成已读。
        .onDisappear {
            settleTask?.cancel()
            veilFallbackTask?.cancel()
            cancelToolbarHideTask()
            restoreIdleTimer()
            // 兜底：读者若在"第一页上屏"之前就退出（加载失败、秒退），
            // 静默窗内登记的写入不能跟着 VM 一起消失。
            contentsViewModel.openWriteGateAndCommit()
            // 章切换后 1.5s 内退出：防抖任务会随 VM 释放被取消，
            // 这里补一次同步落盘，别让 lastReadSrc 退回上一章。
            contentsViewModel.flushPendingPersistence()
            flushReadingSession()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                syncIdleTimerForScenePhase()
                startReadingSessionIfNeeded()
            case .inactive, .background:
                // 离开前台时恢复系统原始息屏策略；重新激活时再按设置应用。
                restoreIdleTimerForInactiveScene()
                cancelToolbarHideTask()
                // 进后台同样先开闸：此刻多半是被系统打断，等不到第一页上屏。
                contentsViewModel.openWriteGateAndCommit()
                // 同理：被系统打断时防抖任务可能还没跑，落盘一次再走。
                contentsViewModel.flushPendingPersistence()
                flushReadingSession()
            @unknown default:
                break
            }
        }
        .onChange(of: settings.first?.keepScreenOn ?? false) { _, _ in
            syncIdleTimerForScenePhase()
        }
        .onChange(of: settings.first?.autoHideToolbar ?? true) { _, enabled in
            if enabled {
                scheduleToolbarAutoHide()
            } else {
                cancelToolbarHideTask()
            }
        }
        .onChange(of: settings.first?.toolbarHideDelay ?? 3.0) { _, _ in
            scheduleToolbarAutoHide()
        }

    }
    
    // MARK: - 阅读器控件与辅助设置

    private var keepScreenOnEnabled: Bool {
        readerSettings.keepScreenOn
    }

    /// 单击纸面显示/隐藏阅读控件；延迟从用户当前设置读取。
    private func toggleReaderChrome() {
        setReaderChromeVisible(!isShowBackArrow)
    }

    private func setReaderChromeVisible(_ visible: Bool) {
        isShowBackArrow = visible
        if visible {
            scheduleToolbarAutoHide()
        } else {
            cancelToolbarHideTask()
        }
    }

    private func setContentPanelVisible(_ visible: Bool) {
        isShowContentPanel = visible
        if visible {
            // 目录面板显示期间，保留控件可见但暂停自动隐藏。
            isShowBackArrow = true
            cancelToolbarHideTask()
        } else if isShowBackArrow {
            scheduleToolbarAutoHide()
        }
    }

    private func scheduleToolbarAutoHide() {
        cancelToolbarHideTask()
        guard isShowBackArrow,
              !isShowContentPanel,
              !isShowSearchSheet,
              readerSettings.autoHideToolbar
        else { return }

        let delay = max(1, min(10, readerSettings.toolbarHideDelay))
        toolbarHideTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard !Task.isCancelled, !isShowContentPanel, !isShowSearchSheet,
                  readerSettings.autoHideToolbar
            else { return }
            isShowBackArrow = false
            toolbarHideTask = nil
        }
    }

    private func cancelToolbarHideTask() {
        toolbarHideTask?.cancel()
        toolbarHideTask = nil
    }

    /// 只在阅读页可见且 App 活跃时施加常亮覆盖；保留并恢复进入阅读器前的系统值。
    private func syncIdleTimerForScenePhase() {
        guard scenePhase == .active else {
            restoreIdleTimerForInactiveScene()
            return
        }
        if previousIdleTimerDisabled == nil {
            previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        }
        UIApplication.shared.isIdleTimerDisabled = keepScreenOnEnabled
            ? true
            : (previousIdleTimerDisabled ?? false)
    }

    private func restoreIdleTimerForInactiveScene() {
        guard let previousIdleTimerDisabled else { return }
        UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
    }

    private func restoreIdleTimer() {
        restoreIdleTimerForInactiveScene()
        previousIdleTimerDisabled = nil
    }

    // MARK: - 搜索控件

    /// 正文搜索入口。固定在浮动控件**左上方**（iPad / iPhone 同位，P1-5）。
    ///
    /// 与其余浮动按钮同一可见性策略（点击纸面切换 / 自动隐藏）；
    /// 点击后以 sheet 呈现全部搜索 UI（见 `ReaderSearchSheet`）。
    /// 书还没解析好（搜索宿主未挂上）时禁用而不是隐藏——按钮忽隐忽现
    /// 比暂时不可用更让人困惑（与书签按钮同一口径）。
    @ViewBuilder
    private var searchButton: some View {
        ReaderToolbarButton(
            systemImage: "magnifyingglass",
            action: { presentSearchPanel() },
            isVisible: isShowBackArrow,
            isBold: true,
            isEnabled: contentsViewModel.canOpenReader,
            iconColor: readerControlInk,
            surfaceTone: readerSurfaceTone
        )
        .accessibilityLabel("搜索正文")
        .accessibilityHint("在本书中查找关键词")
    }

    /// 打开 / 收起搜索 sheet。
    ///
    /// 与目录面板互斥：同一时间只呈现一张「找内容」的面板。
    /// iPhone 上目录也是 sheet，两张 sheet 互换必须等第一张退场再呈现
    /// 下一张（约 320ms 转场窗）——否则 SwiftUI 只肯呈现后一张并吞掉
    /// 一次点击。
    private func presentSearchPanel() {
        if isShowSearchSheet {
            // onDismiss 会接手 endSearch() 与自动隐藏的恢复。
            isShowSearchSheet = false
            return
        }
        if isShowContentPanel {
            let settleDelay = contentPanelDismissSettleDelay
            withAnimation(contentPanelDismissAnimation) {
                setContentPanelVisible(false)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(settleDelay))
                guard !Task.isCancelled, !isShowContentPanel, !isShowSearchSheet else { return }
                setSearchSheetPresented(true)
            }
            return
        }
        setSearchSheetPresented(true)
    }

    /// 搜索 sheet 的统一开合入口：显示期间保留控件可见、暂停自动隐藏
    /// （与目录面板 `setContentPanelVisible` 同一口径）。
    private func setSearchSheetPresented(_ presented: Bool) {
        isShowSearchSheet = presented
        if presented {
            isShowBackArrow = true
            cancelToolbarHideTask()
        } else if isShowBackArrow {
            scheduleToolbarAutoHide()
        }
    }

    // MARK: - 目录控件
    @ViewBuilder
    private var TableButton: some View {
        ReaderToolbarButton(
            systemImage: "list.dash",
            action: { presentContentPanel() },
            isVisible: isShowBackArrow,
            isBold: true,
            iconColor: readerControlInk,
            surfaceTone: readerSurfaceTone
        )
        .accessibilityLabel("目录")
    }

    /// 打开 / 收起目录面板。
    private func presentContentPanel() {
        if isShowContentPanel {
            // 退场走更长的「模糊 + 微缩 + 淡出」，与选章 / 点纸面关闭同一口径。
            withAnimation(contentPanelDismissAnimation) {
                setContentPanelVisible(false)
            }
            return
        }
        // 与搜索面板互斥（见 `presentSearchPanel` 的说明）。
        if isShowSearchSheet {
            isShowSearchSheet = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, !isShowContentPanel, !isShowSearchSheet else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    setContentPanelVisible(true)
                }
            }
            return
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            setContentPanelVisible(true)
        }
    }

    // MARK: - 书签控件

    /// 当前页是否已加书签。图标在空心/实心之间切换，本身就是状态提示。
    private var isCurrentPageBookmarked: Bool {
        contentsViewModel.isCurrentPageBookmarked
    }

    /// 「添加书签」。位置固定在目录按钮左侧（见 overlay 两个分支）。
    ///
    /// 不可锚定的页面（扉页、空白页、内容未上屏）禁用而不是隐藏：
    /// 按钮忽隐忽现比暂时不可用更让人困惑，而禁用的原因对读者是显然的——
    /// 这一页本来就没有正文可标记。
    @ViewBuilder
    private var bookmarkButton: some View {
        ReaderToolbarButton(
            systemImage: isCurrentPageBookmarked ? "bookmark.fill" : "bookmark",
            action: { contentsViewModel.toggleBookmarkAtCurrentPage() },
            isVisible: isShowBackArrow,
            isBold: false,
            isEnabled: contentsViewModel.currentLocation != nil,
            iconColor: readerControlInk,
            surfaceTone: readerSurfaceTone
        )
        .accessibilityLabel(isCurrentPageBookmarked ? "移除书签" : "添加书签")
        .accessibilityValue(isCurrentPageBookmarked ? "当前页已加书签" : "")
    }

    @ViewBuilder
    private var dismissButton: some View {
        ReaderToolbarButton(
            systemImage: "xmark",
            action: {
                closeReader()
            },
            isVisible: isShowBackArrow,
            isBold: false,
            iconColor: readerControlInk,
            surfaceTone: readerSurfaceTone
        )
        // 显式标签：SF Symbol `xmark` 本身没有语义，VoiceOver 只会念出
        // "X 标记"。另两个按钮早就带了标签，这里补齐才是一组。
        .accessibilityLabel("关闭阅读器")
    }

    /// 读者主动关闭阅读器。
    ///
    /// 先清「上次读到哪本」的会话标记，再交给系统 dismiss——下次启动
    /// 回到书库，而不是又弹回正文。
    ///
    /// 刻意不挂在 `onDisappear`：那个回调分不清「读者关掉了」和「阅读器
    /// 所在的子树被拆掉了」（尺寸类切换、场景重连、进程退出），后者会把
    /// 冷启动恢复的唯一线索一起抹掉。见 `ReaderSessionStore`。
    private func closeReader() {
        ReaderSessionStore.clear(bookKey: bookKey)
        dismiss()
    }
    
    

    /// 等 fullScreenCover 的 zoom 转场结束，再放行阅读器的构造。
    ///
    /// 这是根因 A 的修复：在转场还在跑的时候就把 `PageViewControllerRepresentable`
    /// 建出来，等于让"构造整套 UIKit 页面层级"和"跑转场动画"抢同一帧的主线程，
    /// 于是掉帧。这里把构造推迟到转场静默之后，落在安静的帧里。
    ///
    /// 用 `Task.sleep` 而不是 `DispatchQueue.main.asyncAfter`：
    /// 前者随视图消失一起取消（见 `onDisappear`），不会在阅读器已关闭后
    /// 仍去改 `@State`。
    private func scheduleTransitionSettle() {
        settleTask?.cancel()
        // reduceMotion 下 zoom 转场近乎瞬时，没有等待的必要。
        let delay = reduceMotion ? 0.0 : Self.coverTransitionSettleDelay
        guard delay > 0 else {
            hasTransitionSettled = true
            return
        }
        settleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            hasTransitionSettled = true
        }
    }

    /// 掀开幕布：第一页真的上屏之后调用（或兜底超时）。
    ///
    /// 用 `withAnimation` 显式驱动，而不是再挂一个 `.animation(value:)`：
    /// 这里只该动幕布一个东西，不能让别的状态变化顺带被动画化。
    private func revealReader() {
        guard !hasFirstPageShown else { return }
        veilFallbackTask?.cancel()
        veilFallbackTask = nil
        withAnimation(veilDissolveAnimation) {
            hasFirstPageShown = true
        }
    }

    /// 兜底掀幕。
    ///
    /// `showPages` 在目标章页面数组为空时（空章 / 缓存损坏）会直接返回
    /// false，`markFirstPageShown` 永远不触发。没有这道兜底，读者会被永远
    /// 关在「正在打开」里——宁可露出一张空纸，也不能把加载页变成死胡同。
    ///
    /// 1.5s 的取值：正常路径（首屏布局后立刻 `showPages`）在几十毫秒内就
    /// 回调，用不到它；只有"当前章要现场排版"才会逼近这个量级。留够一章
    /// 的分页时间，又不至于让损坏的书在加载页上停太久。
    private func scheduleVeilFallback() {
        veilFallbackTask?.cancel()
        veilFallbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            revealReader()
        }
    }

    private func startReadingSessionIfNeeded() {
        // 只有书真的能读时才记会话：失败态下的停留不是阅读，
        // 既不该进「最近打开」，也不该进阅读时长。
        guard contentsViewModel.canOpenReader else { return }
        guard sessionStart == nil else { return }
        sessionStart = .now
        // `lastOpenedAt` 的写入交给 VM 的转场静默窗（见 `markOpenedIfNeeded`）：
        // 此刻 zoom 转场往往还没结束，直接落盘会触发书架重绘。
        contentsViewModel.markOpenedIfNeeded()
    }

    /// 错误页上的「从书库移除」。
    ///
    /// 先掐掉本次阅读会话：`onDisappear` 会调 `flushReadingSession`，
    /// 而它要写 `book.lastOpenedAt`——书已经删了，不能再碰。
    /// 删除本身由 VM 负责（停后台写入 → 删模型 → 清磁盘）。
    private func removeBookAndClose() {
        sessionStart = nil
        contentsViewModel.removeBookFromLibrary()
        // 书已经删了，会话标记不能留：它指向一本查不到的书。
        ReaderSessionStore.clearStale()
        dismiss()
    }

    private func flushReadingSession() {
        guard let start = sessionStart else { return }
        let end = Date()
        let duration = max(0, Int(end.timeIntervalSince(start)))
        sessionStart = nil

        // Ignore accidental blips when quickly opening/closing.
        guard duration >= 5 else { return }

        upsertReadingSession(start: start, end: end, duration: duration)
        book.lastOpenedAt = end
        try? modelContext.save()
    }

    private func upsertReadingSession(start: Date, end: Date, duration: Int) {
        let key = book.bookExtrSubdir.lastPathComponent
        var descriptor = FetchDescriptor<ReadingSession>(
            predicate: #Predicate { $0.bookKey == key }
        )
        descriptor.sortBy = [SortDescriptor(\.endedAt, order: .reverse)]
        descriptor.fetchLimit = 1

        if let latest = try? modelContext.fetch(descriptor).first,
           start.timeIntervalSince(latest.endedAt) <= sessionMergeGapSeconds {
            latest.endedAt = end
            latest.durationSeconds = max(0, Int(latest.endedAt.timeIntervalSince(latest.startedAt)))
            return
        }

        let session = ReadingSession(
            bookKey: key,
            bookTitle: book.bookTitle,
            startedAt: start,
            endedAt: end,
            durationSeconds: duration
        )
        modelContext.insert(session)
    }
}
