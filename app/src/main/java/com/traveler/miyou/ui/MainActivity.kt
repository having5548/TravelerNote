// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import androidx.recyclerview.widget.LinearLayoutManager
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.traveler.miyou.R
import com.traveler.miyou.databinding.ActivityMainBinding
import com.traveler.miyou.databinding.ItemCharacterBinding
import com.traveler.miyou.net.ApiConst
import com.traveler.miyou.net.BackgroundEngine
import com.traveler.miyou.net.CaptchaSolver
import com.traveler.miyou.net.Http
import com.traveler.miyou.net.ImageLoader
import com.traveler.miyou.net.MiyouApi
import com.traveler.miyou.store.CookieStore
import com.traveler.miyou.store.SettingsStore
import com.traveler.miyou.watch.WatchSyncService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine

/** 前台恢复时自动签到的最小间隔，避免频繁切换前后台反复请求。 */
private const val AUTO_REFRESH_INTERVAL_MS = 60_000L

/**
 * 角色卡的最小宽度（dp）：低于它就换更少的列。固定 3 列时手机上的卡片文字列只有 70–100dp，
 * 「梦见月瑞希」「Lv.90 · 水」会被省略号截断，所以按这个阈值反算列数（1–5 列）。
 */
private const val MIN_CARD_WIDTH_DP = 112

/** 「游戏资讯」自动刷新的节流间隔（手动点刷新不受限制）。 */
private const val NEWS_INTERVAL_MS = 10 * 60_000L

/** 公告每个分组默认展示的条数：再多也不丢，只是折叠成「展开剩余 N 条」。 */
private const val NOTICE_PREVIEW = 5

/**
 * 在页面脚本执行前注入：屏蔽「打开 App / 下载客户端」这类入口。
 * 真正的兜底在 WebViewClient 与 DownloadListener（非 http(s)、apk 一律拦掉）。
 */
private const val BLOCK_JS = """
    (function () {
      if (window._hbk_n) return;
      window._hbk_n = true;
      window.open = function () { return null; };
      document.addEventListener('click', function (e) {
        var el = e.target;
        while (el && el.tagName !== 'A') { el = el.parentElement; }
        if (!el) return;
        var h = el.getAttribute('href') || el.getAttribute('data-href') || '';
        if (/^(bilibili|xiaoheihe|heybox|market|intent|snssdk|weixin|taobao|openapp):/i.test(h) ||
            /\.apk(\?|$)/i.test(h)) {
          e.preventDefault();
          e.stopPropagation();
        }
      }, true);
    })();
"""

class MainActivity : AppCompatActivity() {

    companion object {
        /** 从通知/设置页跳进来时指定落在哪一页（目前只有手表同步）。 */
        const val EXTRA_PAGE = "extra_page"
        const val PAGE_WATCH = "watch"

        /** 重建（切暗夜/浅色、改字号、旋转…）时把当前页面栈存下来，回来还停在原页。 */
        private const val STATE_PAGE = "state_page"
        private const val STATE_PAGE_STACK = "state_page_stack"

        /**
         * 洞天宝钱的**初始**上限。接口的 `max_home_coin` 只会报这个值（300），
         * 而真实上限随洞天仙力升级变高（600/900/1200/…），所以拿它当上限会误报"已满"。
         * 只有接口报出 >此值的上限时才认为它给了真实上限。
         */
        private const val HOME_COIN_BASE_CAP = 300
    }

    private lateinit var binding: ActivityMainBinding
    private lateinit var store: CookieStore
    private lateinit var settings: SettingsStore
    private lateinit var adapter: NoteAdapter

    /** 资讯分类胶囊：0 游戏公告 / 1 游戏进行活动 / 2 当前进行卡池 / 3 千星奇域活动 / 4 其他。 */
    private var newsFilter = 0

    /** 代码里改底部选中项时把监听器挡掉，否则会被当成用户点页签而重复切页。 */
    private var navSyncing = false

    /** 最近一次拉到的活动 / 卡池 / 公告，切换胶囊时直接重排，不再重新请求。 */
    private var lastActs: List<com.traveler.miyou.net.NewsAct> = emptyList()
    private var lastPools: List<com.traveler.miyou.net.NewsCardPool> = emptyList()
    private var lastActsError: String? = null
    private var lastPoolsError: String? = null

    /**
     * 页面栈：一级页 = 底部四个页签（首页 / 我的角色 / 游戏资讯 / 更多），
     * 二级页 = 从「更多」里点进去的旅行工具、手表同步、祈愿分析。
     * 返回键 / 右滑统一走 [goBack]：二级页退栈，一级页回首页，首页再退就退出应用。
     */
    private enum class Page { HOME, CHARACTERS, NEWS, MORE, TOOLS, WATCH }

    private var currentPage = Page.HOME
    private val pageStack = java.util.ArrayDeque<Page>()

    /** 边缘右滑返回：只认从左边缘起手的横向滑动，避免和列表/网页的横滑打架。 */
    private var swipeDownX = 0f
    private var swipeDownY = 0f
    private var swipeTracking = false
    private var swipeFired = false
    private val swipeThreshold by lazy {
        (resources.displayMetrics.density * 64).toInt()
    }
    private val swipeEdge by lazy {
        (resources.displayMetrics.density * 28).toInt()
    }

    /** 公告详情打开时的返回键回调（详情是同一页里的覆盖层，不是新 Activity）。 */
    private var noticeBackCallback: androidx.activity.OnBackPressedCallback? = null

    /** 公告详情覆盖层：**第一次点开时才创建**（见 ensureNoticeOverlay）。 */
    private var noticeOverlay: android.widget.LinearLayout? = null
    private var noticeToolbar: com.google.android.material.appbar.MaterialToolbar? = null
    private var noticeProgress: android.widget.ProgressBar? = null
    private var noticeWeb: android.webkit.WebView? = null

    private var captchaContinuation: kotlin.coroutines.Continuation<String?>? = null

    /** 上次刷新时间，用于前台恢复时的自动刷新节流。 */
    private var lastRefreshAt = 0L

    /** 上次成功刷新「游戏资讯」的时间。 */
    private var lastNewsAt = 0L

    /** 公告分组展开状态（key = type_id）与最近一次公告结果（展开/收起时重绘用）。 */
    private val noticeExpanded = mutableSetOf<Int>()
    private var lastAnnouncement: com.traveler.miyou.net.AnnouncementResult? = null

    /** 最近一次补签信息与角色（点「补签」时用来确认消耗、重试与刷新）。 */
    private var lastResignInfo: com.traveler.miyou.net.LunaResignInfo? = null
    private var lastRole: com.traveler.miyou.net.GameRole? = null

    /** 最近一次渲染的角色列表与详情提示：旋转 / 分屏不重建 Activity，列数变了要按新宽度重排。 */
    private var lastCharacters: List<com.traveler.miyou.net.OfficialCharacter> = emptyList()
    private var lastCharacterNote: String? = null

    private val captchaLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            val validate = result.data?.getStringExtra("validate")
            captchaContinuation?.resume(validate)
            captchaContinuation = null
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CrashLog.install(this)
        Http.diagDir = java.io.File(getExternalFilesDir(null), "diag")
        ThemeHelper.apply(this)
        binding = ActivityMainBinding.inflate(layoutInflater)
        setContentView(binding.root)

        WindowCompat.setDecorFitsSystemWindows(window, false)
        ViewCompat.setOnApplyWindowInsetsListener(binding.root) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            // 顶部内容避让状态栏；底部让 BottomNavigationView 自己延伸到屏幕底
            v.setPadding(0, bars.top, 0, 0)
            binding.bottomNav.setPadding(0, 0, 0, bars.bottom)
            insets
        }

        store = CookieStore(this)
        settings = SettingsStore(this)
        // 设置只保留「更多」页入口，顶栏不再放齿轮图标
        ThemeHelper.applyToolbarContent(this)
        // 保活自愈：应用每次被打开时，只要开关是开的而服务没跑，就补起来
        restoreWatchSync()

        adapter = NoteAdapter(
            onRefresh = { refreshHome() },
            onCommunitySign = { signCommunity() },
            onResign = { resignLunaReward() }
        )
        binding.recycler.layoutManager = LinearLayoutManager(this)
        binding.recycler.adapter = adapter
        adapter.submit(listOf(HomeItem.Header, HomeItem.Footer))

        // 角色数据失败时（风控 / 人机验证）用户能手动再试一次
        binding.charRefresh.setOnClickListener { loadCharacters() }
        // manifest 声明了 configChanges，旋转 / 分屏不重建 Activity：宽度变了就按新列数重排角色卡
        binding.charList.addOnLayoutChangeListener { _, left, _, right, _, oldLeft, _, oldRight, _ ->
            if (right - left != oldRight - oldLeft && lastCharacters.isNotEmpty()) {
                binding.charList.post { renderCharacterGrid(lastCharacters) }
            }
        }
        // 游戏资讯手动刷新
        binding.newsRefresh.setOnClickListener { loadNews(force = true) }

        // 资讯分类胶囊（游戏公告 / 游戏进行活动 / 当前进行卡池 / 千星奇域活动 / 其他）
        binding.chipNotice.setOnClickListener { selectNewsFilter(0) }
        binding.chipAct.setOnClickListener { selectNewsFilter(1) }
        binding.chipPool.setOnClickListener { selectNewsFilter(2) }
        binding.chipQiandeng.setOnClickListener { selectNewsFilter(3) }
        binding.chipOther.setOnClickListener { selectNewsFilter(4) }

        buildMorePage()

        // 返回键：二级页退栈 → 一级页回首页 → 首页再返回就交出应用（系统默认行为）
        onBackPressedDispatcher.addCallback(
            this,
            object : androidx.activity.OnBackPressedCallback(true) {
                override fun handleOnBackPressed() {
                    if (!goBack()) finish()
                }
            }
        )

        // 多账号：到期就统一刷新一次所有账号的凭证，避免长期不用导致 cookie 失效
        com.traveler.miyou.store.AccountRefresher.refreshIfDue(this, lifecycleScope)

        // 底部页签的选中项**只由 showPage 驱动**：默认它自己会把选中项存进状态并在重建后恢复，
        // 于是出现"内容是首页、底栏亮着更多"的错配。关掉它自己的状态保存。
        binding.bottomNav.isSaveEnabled = false
        binding.bottomNav.setOnItemSelectedListener { item ->
            if (navSyncing) return@setOnItemSelectedListener true
            when (item.itemId) {
                R.id.tab_characters -> {
                    navigateTo(Page.CHARACTERS)
                    true
                }
                R.id.tab_news -> {
                    navigateTo(Page.NEWS)
                    true
                }
                R.id.tab_more -> {
                    navigateTo(Page.MORE)
                    true
                }
                else -> {
                    navigateTo(Page.HOME)
                    true
                }
            }
        }
        // 已经在「更多」时再点一次：滚回顶部（页签重复点击的常见预期）
        binding.bottomNav.setOnItemReselectedListener { item ->
            if (item.itemId == R.id.tab_more) binding.morePage.smoothScrollTo(0, 0)
        }

        // 首次进入先走引导页（免责声明 + 隐私政策，需手动输入同意语）
        if (!settings.onboardingDone) {
            startActivity(Intent(this, OnboardingActivity::class.java))
            finish()
            return
        }

        if (!store.hasAnyCredential()) {
            startActivity(Intent(this, LoginActivity::class.java))
            finish()
            return
        }

        // 重建（切暗夜/浅色、改字号、旋转…）后回到原来那一页，不要一律回首页
        val restoredPage = savedInstanceState?.getString(STATE_PAGE)?.let { name ->
            runCatching { Page.valueOf(name) }.getOrNull()
        }
        savedInstanceState?.getStringArray(STATE_PAGE_STACK)?.forEach { name ->
            runCatching { Page.valueOf(name) }.getOrNull()?.let { pageStack.addLast(it) }
        }

        // 通知栏点进来可能直接落在手表同步页
        if (intent?.getStringExtra(EXTRA_PAGE) == PAGE_WATCH) {
            navigateTo(Page.MORE)
            pushPage(Page.WATCH)
        } else {
            val page = restoredPage ?: Page.HOME
            showPage(page)
            if (page == Page.HOME) refreshHome()
        }
        showLastCrash()
    }
    /**
     * 手表同步自愈入口：开关开着而服务没运行时把它补起来（此时应用在前台，启动前台服务不会被系统拒绝），
     * 同时重排一次看门狗闹钟，避免"闹钟丢了 + 服务被杀"两个问题叠加后再也起不来。
     */
    private fun restoreWatchSync() {
        if (!settings.watchSyncEnabled) return
        WatchSyncService.scheduleWatchdog(this, settings.watchRefreshMinutes)
        if (WatchSyncService.running) return
        runCatching { WatchSyncService.start(this) }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(STATE_PAGE, currentPage.name)
        outState.putStringArray(STATE_PAGE_STACK, pageStack.map { it.name }.toTypedArray())
    }

    override fun onResume() {
        super.onResume()
        // 背景与磨砂/亚克力效果实时生效：是否重绘由 BackgroundEngine 内部按签名判断。
        // 背景真正就绪后再按它的明暗调整顶栏图标/标题的对比色（浅色壁纸下原来图标看不见）
        BackgroundEngine.apply(this) { ThemeHelper.applyToolbarContent(this) }
        // 自动签到做节流，避免频繁切换前后台时反复请求；手动刷新按钮不受此限制
        val now = System.currentTimeMillis()
        if (store.hasAnyCredential() && now - lastRefreshAt > AUTO_REFRESH_INTERVAL_MS) {
            refreshHome()
        }
    }

    /**
     * 旅行工具的网页要**连状态栏一起覆盖**，所以工具页签下把根布局顶部内边距设为 0；
     * 其他页签恢复为状态栏高度，避免内容被状态栏压住。
     */
    private fun applyRootTopInset(fullscreen: Boolean) {
        val bars = ViewCompat.getRootWindowInsets(binding.root)
            ?.getInsets(WindowInsetsCompat.Type.systemBars())
        val top = if (fullscreen) 0 else (bars?.top ?: 0)
        binding.root.setPadding(0, top, 0, 0)
    }

    // ---------------- 页面切换与返回 ----------------

    /** 一级页（底部页签）：切换时清空二级页栈。 */
    private fun navigateTo(page: Page) {
        pageStack.clear()
        showPage(page)
    }

    /** 二级页（从「更多」点进去）：把当前页压栈，返回时退回来。 */
    private fun pushPage(page: Page) {
        pageStack.push(currentPage)
        showPage(page)
    }

    private fun showPage(page: Page) {
        currentPage = page
        when (page) {
            Page.HOME -> showHomePage()
            Page.CHARACTERS -> showCharactersPage()
            Page.NEWS -> showNewsPage()
            Page.MORE -> showMorePage()
            Page.TOOLS -> showToolsPage()
            Page.WATCH -> showWatchPage()
        }
        // 二级页时底部页签仍停在「更多」上，返回时视觉连贯
        val tabId = when (page) {
            Page.HOME -> R.id.tab_home
            Page.CHARACTERS -> R.id.tab_characters
            Page.NEWS -> R.id.tab_news
            Page.MORE, Page.TOOLS, Page.WATCH -> R.id.tab_more
        }
        if (binding.bottomNav.selectedItemId != tabId) {
            navSyncing = true
            binding.bottomNav.selectedItemId = tabId
            navSyncing = false
        }
    }

    /**
     * 返回上一级：公告详情覆盖层 → 二级页退栈 → 一级页回首页 → 返回 false 表示已在首页。
     */
    private fun goBack(): Boolean {
        if (noticeOverlay?.visibility == View.VISIBLE) {
            closeNotice()
            return true
        }
        if (pageStack.isNotEmpty()) {
            showPage(pageStack.pop())
            return true
        }
        if (currentPage != Page.HOME) {
            showPage(Page.HOME)
            return true
        }
        return false
    }

    /** 所有页面容器先全部藏起来，之后由具体页打开自己那一块。 */
    private fun hideAllPages() {
        binding.recycler.visibility = View.GONE
        binding.charactersScroll.visibility = View.GONE
        binding.newsPage.visibility = View.GONE
        binding.morePage.visibility = View.GONE
        binding.toolsWebContainer.visibility = View.GONE
        binding.watchPage.visibility = View.GONE
    }

    private fun showHomePage() {
        hideNoticeOverlay()
        hideAllPages()
        binding.recycler.visibility = View.VISIBLE
        binding.toolbar.visibility = View.VISIBLE
        ThemeHelper.applyToolbarContent(this)
        binding.toolbar.title = getString(R.string.app_name)
        applyRootTopInset(false)
    }

    private fun showCharactersPage() {
        hideNoticeOverlay()
        hideAllPages()
        binding.charactersScroll.visibility = View.VISIBLE
        binding.toolbar.visibility = View.VISIBLE
        ThemeHelper.applyToolbarContent(this)
        binding.toolbar.title = getString(R.string.tab_characters)
        loadCharacters()
        applyRootTopInset(false)
    }

    /** 游戏资讯：顶部胶囊切换分类（公告 / 活动 / 卡池 / 千星奇域 / 其他）。 */
    private fun showNewsPage() {
        hideNoticeOverlay()
        hideAllPages()
        binding.newsPage.visibility = View.VISIBLE
        binding.toolbar.visibility = View.VISIBLE
        ThemeHelper.applyToolbarContent(this)
        binding.toolbar.title = getString(R.string.tab_news)
        applyRootTopInset(false)
        renderNewsChips()
        renderNewsSections()
        loadNews(force = false)
    }

    /** 更多：工具 / 其他两组的入口列表。 */
    private fun showMorePage() {
        hideNoticeOverlay()
        hideAllPages()
        binding.morePage.visibility = View.VISIBLE
        binding.toolbar.visibility = View.VISIBLE
        ThemeHelper.applyToolbarContent(this)
        binding.toolbar.title = getString(R.string.tab_more)
        applyRootTopInset(false)
        binding.moreVersion.text = getString(
            R.string.more_version_fmt,
            appVersionName(),
            appVersionCode()
        )
    }

    /** 当前版本名（读 PackageManager，避免依赖 BuildConfig 的生成开关）。 */
    private fun appVersionName(): String = runCatching {
        packageManager.getPackageInfo(packageName, 0).versionName ?: ""
    }.getOrDefault("")

    /** 当前 versionCode。 */
    private fun appVersionCode(): Int = runCatching {
        val info = packageManager.getPackageInfo(packageName, 0)
        @Suppress("DEPRECATION")
        info.versionCode
    }.getOrDefault(0)

    /** 往「更多」里塞一行入口。 */
    private fun addMoreEntry(
        container: android.widget.LinearLayout,
        icon: Int,
        title: String,
        desc: String,
        onClick: () -> Unit
    ) {
        val item = com.traveler.miyou.databinding.ItemMoreEntryBinding
            .inflate(layoutInflater, container, false)
        item.entryIcon.setImageResource(icon)
        item.entryTitle.text = title
        item.entryDesc.text = desc
        item.root.setOnClickListener { onClick() }
        container.addView(item.root)
    }

    private fun buildMorePage() {
        val tools = binding.moreTools
        val other = binding.moreOther
        tools.removeAllViews()
        other.removeAllViews()

        addMoreEntry(
            tools, R.drawable.ic_tools, getString(R.string.tab_tools),
            getString(R.string.more_tools_desc)
        ) { pushPage(Page.TOOLS) }

        addMoreEntry(
            tools, R.drawable.ic_gacha, getString(R.string.gacha_title),
            getString(R.string.more_gacha_desc)
        ) { startActivity(android.content.Intent(this, GachaActivity::class.java)) }

        addMoreEntry(
            other, R.drawable.ic_watch, getString(R.string.watch_title),
            getString(R.string.more_watch_desc)
        ) { pushPage(Page.WATCH) }

        addMoreEntry(
            other, R.drawable.ic_settings, getString(R.string.settings_title),
            getString(R.string.more_settings_desc)
        ) { startActivity(android.content.Intent(this, SettingsActivity::class.java)) }

        addMoreEntry(
            other, R.drawable.ic_github, "GitHub", getString(R.string.more_github_desc)
        ) { openSiteInApp("GitHub", "https://github.com/having5548/TravelerNote") }
    }

    /** 资讯分类：M3 Filter Chip 的选中态由组件自己画（secondaryContainer 底 + onSecondaryContainer 字）。 */
    private fun renderNewsChips() {
        val chips = arrayOf(
            binding.chipNotice, binding.chipAct, binding.chipPool,
            binding.chipQiandeng, binding.chipOther
        )
        chips.forEachIndexed { index, chip -> chip.isChecked = index == newsFilter }
    }

    private fun selectNewsFilter(index: Int) {
        if (newsFilter == index) return
        newsFilter = index
        renderNewsChips()
        renderNewsSections()
    }

    /** 按当前胶囊把三个列表摆出来：只显示一类，其余藏起来。 */
    private fun renderNewsSections() {
        val filter = newsFilter
        binding.newsSectionActs.visibility = if (filter == 1) View.VISIBLE else View.GONE
        binding.newsSectionPools.visibility = if (filter == 2) View.VISIBLE else View.GONE
        binding.newsSectionNotices.visibility =
            if (filter == 0 || filter == 3 || filter == 4) View.VISIBLE else View.GONE
        binding.newsActs.visibility = if (filter == 1) View.VISIBLE else View.GONE
        binding.newsPools.visibility = if (filter == 2) View.VISIBLE else View.GONE
        binding.newsNotices.visibility =
            if (filter == 0 || filter == 3 || filter == 4) View.VISIBLE else View.GONE
        binding.newsEmptyHint.visibility = View.GONE

        when (filter) {
            1 -> {
                binding.newsActs.removeAllViews()
                if (lastActs.isEmpty()) {
                    binding.newsActs.addView(
                        statusView(lastActsError ?: getString(R.string.news_no_act))
                    )
                } else {
                    renderActs(lastActs)
                }
            }
            2 -> {
                binding.newsPools.removeAllViews()
                if (lastPools.isEmpty()) {
                    binding.newsPools.addView(
                        statusView(lastPoolsError ?: getString(R.string.news_no_pool))
                    )
                } else {
                    renderPools(lastPools)
                }
            }
            3 -> renderFilteredNotices(onlyQiandeng = true)
            4 -> renderFilteredNotices(onlyQiandeng = false)
            else -> {
                binding.newsNotices.removeAllViews()
                val ann = lastAnnouncement
                if (ann == null) {
                    binding.newsNotices.addView(statusView(getString(R.string.news_no_notice)))
                } else {
                    renderNotices(ann)
                }
            }
        }
    }

    /** 公告里的日期展示用同一个判断：type == 1 且有起止时间才算「活动公告」。 */
    private fun isActivityNotice(n: com.traveler.miyou.net.NewsNotice): Boolean =
        n.type == 1 && n.startMs > 0 && n.endMs > 0

    /**
     * 千星奇域 / 其他：公告没有独立的分类字段，只能按内容归组。
     * 千星奇域是原神内置的 UGC 玩法（千星沙箱 / 颂愿 / 纪游 / 奇匠），按关键词捞。
     */
    private fun renderFilteredNotices(onlyQiandeng: Boolean) {
        binding.newsNotices.removeAllViews()
        val ann = lastAnnouncement
        if (ann == null || !ann.ok) {
            binding.newsNotices.addView(statusView(getString(R.string.news_no_notice)))
            return
        }
        val keywords = arrayOf("千星奇域", "奇域", "奇匠", "沙箱", "颂愿", "纪游")
        val matched = ann.groups.flatMap { it.notices }.filter { n ->
            val text = n.title + " " + n.subtitle + " " + n.typeLabel
            val hit = keywords.any { text.contains(it) }
            if (onlyQiandeng) hit else !hit && !isActivityNotice(n)
        }
        if (matched.isEmpty()) {
            binding.newsNotices.addView(
                statusView(
                    getString(
                        if (onlyQiandeng) R.string.news_qiandeng_empty else R.string.news_other_empty
                    )
                )
            )
            return
        }
        for (n in matched) {
            val item = com.traveler.miyou.databinding.ItemNewsNoticeBinding
                .inflate(layoutInflater, binding.newsNotices, false)
            item.title.text = n.title
            item.tag.text = n.typeLabel.ifBlank { "公告" }
            item.meta.text = n.subtitle
            item.card.setOnClickListener { openNotice(n) }
            binding.newsNotices.addView(item.root)
        }
    }

    /** 读取主题里的颜色（`?android:attr/textColorXxx`），拿不到就用兜底值。 */
    private fun themedColor(attr: Int, fallback: Int): Int {
        val value = android.util.TypedValue()
        if (!theme.resolveAttribute(attr, value, true)) return fallback
        return if (value.resourceId != 0) getColor(value.resourceId) else value.data
    }

    /**
     * 旅行工具：把米游社官方工具页内嵌在本页里，**隐藏工具栏并连状态栏一起覆盖**；
     * 每次点进来都会重新加载入口页（见 ToolsWeb.show）；
     * 返回键 / 侧滑返回由 ToolsWeb 注册的回调接管（网页后退 → 退到底回「更多」）。
     */
    private fun showToolsPage() {
        hideNoticeOverlay()
        hideAllPages()
        binding.toolsWebContainer.visibility = View.VISIBLE
        binding.toolbar.visibility = View.GONE
        applyRootTopInset(true)
        ToolsWeb(this, binding, store).show()
    }

    /** 手表同步页：**页内内容**，从「更多」或通知进来。 */
    private fun showWatchPage() {
        hideNoticeOverlay()
        hideAllPages()
        binding.watchPage.visibility = View.VISIBLE
        binding.toolbar.visibility = View.VISIBLE
        ThemeHelper.applyToolbarContent(this)
        binding.toolbar.title = getString(R.string.watch_title)
        applyRootTopInset(false)
        animatePageIn(binding.watchPage)
        // 让页内 Fragment 刷新一次连接状态（替代原来 Activity 的 onResume）。
        // 用 post：如果是通知直接进入本页，Fragment 的视图可能还没 attach 完。
        binding.watchPage.post {
            (supportFragmentManager.findFragmentById(R.id.watchPage) as? WatchSyncFragment)
                ?.onPageShown()
        }
    }

    /** 页内切换的平滑过渡：淡入 + 轻微上移。 */
    private fun animatePageIn(page: View) {
        page.animate().cancel()
        page.alpha = 0f
        page.translationY = dp(10).toFloat()
        page.animate().alpha(1f).translationY(0f).setDuration(180L).start()
    }

    /**
     * 边缘右滑返回：只认从左边缘起手的横向滑动（28dp 内起手、横向 64dp 以上），
     * 避免和列表纵向滚动、旅行工具网页里的横滑打架。首页再右滑就退出应用。
     */
    override fun dispatchTouchEvent(ev: android.view.MotionEvent): Boolean {
        when (ev.actionMasked) {
            android.view.MotionEvent.ACTION_DOWN -> {
                swipeDownX = ev.x
                swipeDownY = ev.y
                swipeTracking = ev.x <= swipeEdge
                swipeFired = false
            }
            android.view.MotionEvent.ACTION_MOVE -> {
                if (swipeTracking && !swipeFired) {
                    val dx = ev.x - swipeDownX
                    val dy = kotlin.math.abs(ev.y - swipeDownY)
                    if (dx > swipeThreshold && dy < dx) {
                        swipeFired = true
                        swipeTracking = false
                        if (!goBack()) finish()
                        return true
                    }
                }
            }
            android.view.MotionEvent.ACTION_UP,
            android.view.MotionEvent.ACTION_CANCEL -> swipeTracking = false
        }
        return super.dispatchTouchEvent(ev)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getStringExtra(EXTRA_PAGE) == PAGE_WATCH) {
            navigateTo(Page.MORE)
            pushPage(Page.WATCH)
        }
    }

    override fun onDestroy() {
        // 内嵌的 WebView 常驻在布局里，Activity 销毁时要主动释放
        if (::binding.isInitialized) {
            binding.toolsWeb.destroy()
        }
        noticeWeb?.let { web ->
            runCatching { noticeOverlay?.removeView(web) }
            runCatching { web.destroy() }
        }
        noticeWeb = null
        noticeOverlay = null
        noticeToolbar = null
        noticeProgress = null
        super.onDestroy()
    }

    // ---------------- 首页：自动签到 ----------------

    private fun refreshHome() {
        // 记录刷新时刻，供前台恢复时的节流判断
        lastRefreshAt = System.currentTimeMillis()
        adapter.setSignStatus(getString(R.string.sign_waiting))
        lifecycleScope.launch {
            try {
                withContext(Dispatchers.IO) {
                    try {
                        store.normalize()
                    } catch (_: Exception) {
                    }
                }
                val deviceId = store.deviceId()
                val deviceFp = store.deviceFp()
                val fullCookie = store.fullCookie()

                // 国服取角色的官方通道是 stoken（cookie_token 通道会回 -100「登录状态失效」），
                // 所以先走 stoken，失败再退回 cookie 通道。见 MiyouApi.fetchRolesByStokenResult。
                val roleStokenCookie = store.stokenCookieStr()
                var roleErr = ""
                var roles: List<com.traveler.miyou.net.GameRole> = emptyList()
                if (roleStokenCookie.isNotBlank()) {
                    val byStoken = withContext(Dispatchers.IO) {
                        MiyouApi.fetchRolesByStokenResult(roleStokenCookie, deviceId, deviceFp)
                    }
                    roles = byStoken.roles
                    roleErr = describeRolesError(byStoken)
                }
                if (roles.isEmpty()) {
                    val byCookie = withContext(Dispatchers.IO) {
                        MiyouApi.fetchRolesResult(fullCookie, deviceId)
                    }
                    roles = byCookie.roles
                    if (byCookie.retcode != 0 || roleErr.isBlank()) roleErr = describeRolesError(byCookie)
                }
                if (roles.isEmpty()) {
                    // 登录态可能过期，刷新 cookie 后重试一次（同样先 stoken 后 cookie）
                    withContext(Dispatchers.IO) {
                        try {
                            store.normalize()
                        } catch (_: Exception) {
                        }
                    }
                    val retryStoken = store.stokenCookieStr()
                    val byStokenRetry = if (retryStoken.isNotBlank()) {
                        withContext(Dispatchers.IO) {
                            MiyouApi.fetchRolesByStokenResult(retryStoken, deviceId, deviceFp)
                        }
                    } else {
                        null
                    }
                    if (byStokenRetry != null && byStokenRetry.roles.isNotEmpty()) {
                        roles = byStokenRetry.roles
                    } else {
                        val byCookieRetry = withContext(Dispatchers.IO) {
                            MiyouApi.fetchRolesResult(store.fullCookie(), deviceId)
                        }
                        roles = byCookieRetry.roles
                        if (byCookieRetry.retcode != 0) roleErr = describeRolesError(byCookieRetry)
                    }
                }
                val role = roles.firstOrNull()

                // 签到接口的登录态口径和社区接口不同：先探出能用的那份 Cookie（变体名会长驻缓存）
                val lunaCookie = if (role == null) "" else withContext(Dispatchers.IO) { lunaCookieFor(role.uid, role.region) }

                // 旅行日历要用到的本月签到进度
                var signedDays = 0
                var signedToday = false

                var lunaText: String
                if (role == null) {
                    lunaText = if (roleErr.isBlank()) {
                        "未获取到原神角色，请重新登录"
                    } else {
                        "未获取到原神角色（$roleErr）"
                    }
                } else {
                    store.saveRole(role.uid, role.region, role.nickname)

                    var info = withContext(Dispatchers.IO) {
                        MiyouApi.fetchLunaInfo(lunaCookie, deviceId, role.uid, role.region)
                    }
                    if (info.message.isBlank()) {
                        signedDays = info.totalSignDay
                        signedToday = info.isSign
                    }
                    if (info.message.isNotBlank()) {
                        lunaText = "状态查询失败：" + info.message
                    } else if (info.isSign) {
                        lunaText = "今日已签到（连续 ${info.totalSignDay} 天）"
                    } else if (info.firstBind) {
                        lunaText = "需先在游戏内手动签到一次"
                    } else {
                        var r = withContext(Dispatchers.IO) {
                            MiyouApi.signLuna(lunaCookie, deviceId, role.uid, role.region)
                        }
                        if (r.needCaptcha) {
                            // 先试「无感验证」：设置里开启且配置了 https 打码接口时自动识别
                            val solved = withContext(Dispatchers.IO) {
                                CaptchaSolver.solve(settings, r.gt, r.challenge)
                            }
                            if (solved != null) {
                                r = withContext(Dispatchers.IO) {
                                    MiyouApi.signLuna(
                                        lunaCookie, deviceId, role.uid, role.region,
                                        solved.challenge, solved.validate, "${solved.validate}|jordan"
                                    )
                                }
                            }
                            // 无感验证不可用或未通过，回退到网页手动验证
                            if (r.needCaptcha) {
                                val raw = showCaptchaWeb(r.gt, r.challenge, null, null)
                                val cap = raw?.let { extractCaptcha(it, r.challenge) }
                                if (cap != null) {
                                    r = withContext(Dispatchers.IO) {
                                        MiyouApi.signLuna(lunaCookie, deviceId, role.uid, role.region, cap.challenge, cap.validate, cap.seccode)
                                    }
                                }
                            }
                        }
                        // 10002：角色信息不被认可，重拉角色后重试一次
                        if (!r.ok && !r.already && r.message.contains("10002") && roles.size > 1) {
                            val other = roles[1]
                            store.saveRole(other.uid, other.region, other.nickname)
                            r = withContext(Dispatchers.IO) {
                                MiyouApi.signLuna(lunaCookie, deviceId, other.uid, other.region)
                            }
                        }
                        lunaText = when {
                            r.ok && !r.already -> "签到成功，奖励将通过游戏内邮件发放"
                            r.already -> "今日已签到"
                            else -> "签到失败：" + r.message + "（uid=${role.uid} region=${role.region}）"
                        }
                    }
                }

                // 旅行日历：本月每天的签到奖励（按"第几天"顺序）
                val lunaHome = withContext(Dispatchers.IO) {
                    MiyouApi.fetchLunaHome(lunaCookie, deviceId)
                }

                // 实时数据（widget v2 / stoken 通道）：树脂+洞天宝钱+派遣+委托
                val stokenCookie = store.stokenCookieStr()
                val resp = withContext(Dispatchers.IO) {
                    MiyouApi.fetchWidgetResin(stokenCookie, deviceId, deviceFp)
                }

                val items = mutableListOf<HomeItem>()
                items.add(HomeItem.Header)
                val note = resp.note
                if (note != null) {
                    items.add(
                        HomeItem.Note(
                            R.drawable.ic_off_resin,
                            getString(R.string.resin),
                            "${note.currentResin} / ${note.maxResin}",
                            resinFullText(note.resinRecoveryTime),
                            getColor(R.color.resin),
                            official = true
                        )
                    )
                    // 洞天宝钱：接口的 max_home_coin 只给**初始**上限 300，升级洞天仙力后真实上限
                    // 更高（300/600/900/1200/…）。而且宝钱没满时接口也可能把
                    // home_coin_recovery_time 回 0 —— 旧写法直接把它当「已回满」，于是
                    // 「上限 900、实际 200 多」也会显示已回满。现在只认算术：
                    // 当前 >= 上限才算满；没满就显示约几点回满，时间缺失就留空。
                    val coinCapKnown = note.maxHomeCoin > HOME_COIN_BASE_CAP
                    val coinFull = coinCapKnown && note.currentHomeCoin >= note.maxHomeCoin
                    items.add(
                        HomeItem.Note(
                            R.drawable.ic_off_home_coin,
                            getString(R.string.home_coin),
                            if (coinCapKnown) "${note.currentHomeCoin} / ${note.maxHomeCoin}"
                            else "${note.currentHomeCoin}",
                            when {
                                !coinCapKnown -> ""
                                coinFull -> getString(R.string.resin_full)
                                note.homeCoinRecoveryTime > 0 -> resinFullText(note.homeCoinRecoveryTime)
                                else -> ""
                            },
                            getColor(R.color.coin),
                            official = true
                        )
                    )
                    items.add(
                        HomeItem.Note(
                            R.drawable.ic_expedition,
                            getString(R.string.expedition),
                            "${note.currentExpeditionNum} / ${note.maxExpeditionNum}",
                            if (note.currentExpeditionNum <= 0) getString(R.string.expedition_done) else "进行中",
                            getColor(R.color.expedition)
                        )
                    )
                    items.add(
                        HomeItem.Note(
                            R.drawable.ic_task,
                            getString(R.string.daily_task),
                            "${note.finishedTaskNum} / ${note.totalTaskNum}",
                            "",
                            getColor(R.color.task)
                        )
                    )
                } else {
                    items.add(
                        HomeItem.Note(
                            R.drawable.ic_off_resin,
                            getString(R.string.resin),
                            "--",
                            resp.message.ifBlank { getString(R.string.resin_fail) },
                            getColor(R.color.resin),
                            official = true
                        )
                    )
                }
                // 旅行日历：本月签到每天能领什么
                val awards = lunaHome.awards
                val todayAward = awards.getOrNull(if (signedToday) signedDays - 1 else signedDays)
                val emptyText = if (lunaHome.message.isBlank()) {
                    getString(R.string.calendar_empty)
                } else {
                    getString(R.string.calendar_empty_reason, lunaHome.message)
                }
                val calendarSummary = when {
                    todayAward == null -> emptyText
                    signedToday -> getString(R.string.calendar_summary_signed, signedDays, todayAward.name, todayAward.cnt)
                    else -> getString(R.string.calendar_summary_unsigned, signedDays, todayAward.name, todayAward.cnt)
                }
                // 补签信息：本月漏签天数、每次消耗多少米游币（只读，不发补签）
                val resignInfo = if (role == null) {
                    null
                } else {
                    withContext(Dispatchers.IO) {
                        MiyouApi.fetchLunaResignInfo(lunaCookie, deviceId, role.uid, role.region)
                    }
                }
                lastResignInfo = resignInfo
                lastRole = role
                val calendarResignHint = when {
                    resignInfo == null || resignInfo.message.isNotBlank() -> getString(R.string.resign_hint_unknown)
                    resignInfo.missedDays <= 0 -> getString(R.string.resign_hint_no_missed)
                    resignInfo.coinCost <= 0 -> getString(R.string.resign_hint_free, resignInfo.missedDays)
                    else -> getString(R.string.resign_hint, resignInfo.missedDays, resignInfo.coinCost)
                }
                items.add(
                    HomeItem.Calendar(
                        awards, signedDays, signedToday, calendarSummary,
                        missedDays = resignInfo?.missedDays ?: -1,
                        resignHint = if (role == null) "" else calendarResignHint,
                        resignEnabled = role != null && resignInfo != null && resignInfo.canResign
                    )
                )
                items.add(HomeItem.Footer)
                adapter.submit(items)
                adapter.setSignStatus(lunaText)

                // 社区签到这里只查状态，绝不自动签（社区签到必须手动点按钮）；
                // 同一个回包顺带给出米游币余额（total_points）与今日收支，显示在社区签到下方
                // 社区接口的登录态口径（cookie_token / ltoken / stoken 都试一遍，成功的那份缓存下来）
                val bbs = withContext(Dispatchers.IO) { MiyouApi.fetchBbsMissions(bbsCookieFor(), deviceId) }
                adapter.setCommunityStatus(
                    when (bbs?.signedToday) {
                        true -> getString(R.string.community_sign_done)
                        false -> getString(R.string.community_sign_todo)
                        null -> getString(R.string.community_sign_unknown)
                    }
                )
                if (bbs != null) {
                    // 米游币优先用社区任务口径；查不到时退回补签信息里的余额
                    val coin = if (bbs.totalPoints > 0) bbs.totalPoints else (resignInfo?.coinCount ?: 0)
                    val coinExtra = if (bbs.todayCanGet <= 0) {
                        getString(R.string.miyou_coin_done)
                    } else {
                        getString(R.string.miyou_coin_today, bbs.todayGot, bbs.todayCanGet)
                    }
                    adapter.setCommunityCoin(coin.toString(), coinExtra)
                } else {
                    val fallback = resignInfo?.coinCount ?: 0
                    adapter.setCommunityCoin(
                        fallback.toString(),
                        if (fallback > 0) getString(R.string.miyou_coin_done) else getString(R.string.miyou_coin_unknown)
                    )
                }
            } catch (e: Exception) {
                adapter.setSignStatus(getString(R.string.network_error))
            }
        }
    }

    /** 根据树脂恢复剩余秒数计算回满的具体时间。 */
    private fun resinFullText(seconds: Int): String {
        if (seconds <= 0) return getString(R.string.resin_full)
        val full = System.currentTimeMillis() + seconds * 1000L
        val fmt = java.text.SimpleDateFormat("HH:mm", java.util.Locale.getDefault()).format(java.util.Date(full))
        val h = seconds / 3600
        val m = (seconds % 3600) / 60
        val human = if (h > 0) "${h}小时${m}分" else "${m}分钟"
        return "${getString(R.string.resin_full_at)} $fmt（约${human}后）"
    }

    /** 把「拿不到角色」的真实原因拼成一句给用户看的话（服务端 retcode + message）。 */
    /**
     * 签到接口该用哪份 Cookie。
     *
     * 扫码 / 短信登录只拿到 stoken 体系，而签到接口更认 account_id+cookie_token、其次 ltoken。
     * 先试上次探明的那份，不行就按 [CookieStore.cookieCandidates] 顺序各只读查一次，
     * 把成功的变体名缓存下来，后续直接命中。
     */
    private fun lunaCookieFor(uid: String, region: String): String {
        val deviceId = store.deviceId()
        val saved = store.cookieByKind(store.lunaCookieKind())
        if (saved.isNotBlank()) {
            val probe = runCatching { MiyouApi.fetchLunaInfo(saved, deviceId, uid, region) }.getOrNull()
            if (probe != null && probe.message.isBlank()) return saved
        }
        val picked = runCatching { MiyouApi.pickLunaCookie(store.cookieCandidates(), deviceId, uid, region) }.getOrNull()
        if (picked != null) {
            store.saveLunaCookieKind(picked.first)
            return picked.second
        }
        return store.cookieTokenCookieStr().ifBlank { store.stokenCookieStr() }
    }

    /** 社区（米游币）接口该用哪份 Cookie，逻辑同上。 */
    private fun bbsCookieFor(): String {
        val deviceId = store.deviceId()
        val saved = store.cookieByKind(store.bbsCookieKind())
        if (saved.isNotBlank()) {
            val probe = runCatching { MiyouApi.fetchBbsMissions(saved, deviceId) }.getOrNull()
            if (probe != null) return saved
        }
        val picked = runCatching { MiyouApi.pickBbsCookie(store.cookieCandidates(), deviceId) }.getOrNull()
        if (picked != null) {
            store.saveBbsCookieKind(picked.first)
            return picked.second
        }
        return store.stokenCookieStr().ifBlank { store.fullCookie() }
    }

    private fun describeRolesError(r: com.traveler.miyou.net.RolesResult): String = when {
        r.retcode == 0 -> ""
        r.message.isNotBlank() -> "错误码 ${r.retcode}：${r.message}"
        else -> "错误码 ${r.retcode}"
    }

    private fun extractCaptcha(raw: String, fallbackChallenge: String): CaptchaTriple? {
        return try {
            val j = org.json.JSONObject(raw)
            val challenge = j.optString("geetest_challenge")
                .ifBlank { j.optString("challenge", fallbackChallenge) }
            val validate = j.optString("geetest_validate")
                .ifBlank { j.optString("validate", "") }
            if (validate.isBlank()) return null
            val seccode = j.optString("geetest_seccode")
                .ifBlank { j.optString("seccode", "$validate|jordan") }
            CaptchaTriple(challenge, validate, seccode)
        } catch (e: Exception) {
            // 兼容极个别返回纯 validate 字符串的情况
            if (raw.isNotBlank() && !raw.trimStart().startsWith("{")) {
                CaptchaTriple(fallbackChallenge, raw, "$raw|jordan")
            } else null
        }
    }

    data class CaptchaTriple(val challenge: String, val validate: String, val seccode: String)

    private suspend fun showCaptchaWeb(gt: String, challenge: String, riskType: String?, sessionId: String?): String? =
        suspendCoroutine { cont ->
            captchaContinuation = cont
            val intent = Intent(this, CaptchaActivity::class.java).apply {
                putExtra("gt", gt)
                putExtra("challenge", challenge)
                putExtra("risk_type", riskType ?: "")
                putExtra("session_id", sessionId ?: "")
            }
            captchaLauncher.launch(intent)
        }

    // ---------------- 社区（论坛）签到：只手动触发 ----------------

    /**
     * 手动执行米游社社区签到。游戏签到是自动的，社区签到只有用户点按钮才会跑，
     * 流程中按钮会被禁用，天然防重复点击。
     */
    private fun signCommunity() {
        adapter.setCommunityStatus(getString(R.string.community_sign_doing), enabled = false)
        lifecycleScope.launch {
            val result = try {
                signCommunityOnce()
            } catch (e: Exception) {
                CommunityResult(false, getString(R.string.network_error))
            }
            adapter.setCommunityStatus(
                if (result.done) getString(R.string.community_sign_done) else getString(R.string.community_sign_todo),
                enabled = true
            )
            MaterialAlertDialogBuilder(this@MainActivity)
                .setTitle(R.string.community_sign)
                .setMessage(result.message)
                .setPositiveButton(R.string.close, null)
                .show()
        }
    }

    private data class CommunityResult(val done: Boolean, val message: String)

    // ---------------- 原神签到补签（消耗米游币） ----------------

    /**
     * 点「补签」：先用 resign_info 的结果算清楚要花多少米游币，让用户确认，
     * 再调 /event/luna/resign；成功后**自动刷新**签到状态、日历与米游币。
     * 出错时用原来的极验回退流程（无感打码 → 网页手验）重试一次。
     */
    private fun resignLunaReward() {
        val role = lastRole
        val info = lastResignInfo
        if (role == null || info == null) {
            toast(getString(R.string.resign_hint_unknown))
            return
        }
        if (!info.canResign) {
            toast(
                when {
                    info.missedDays <= 0 -> getString(R.string.resign_hint_no_missed)
                    else -> getString(R.string.resign_hint_limit)
                }
            )
            return
        }
        if (info.coinCost > 0 && info.coinCount > 0 && info.coinCount < info.coinCost) {
            toast(getString(R.string.resign_coin_not_enough, info.coinCost, info.coinCount))
            return
        }
        val message = if (info.coinCost > 0) {
            getString(R.string.resign_confirm_msg, info.missedDays, info.coinCost, info.coinCount)
        } else {
            getString(R.string.resign_confirm_msg_free, info.missedDays)
        }
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.resign_confirm_title)
            .setMessage(message)
            .setNegativeButton(R.string.cancel, null)
            .setPositiveButton(R.string.resign_action) { _, _ -> doResignLuna(role) }
            .show()
    }

    private fun doResignLuna(role: com.traveler.miyou.net.GameRole) {
        toast(getString(R.string.resign_doing))
        lifecycleScope.launch {
            var result: com.traveler.miyou.net.LunaSignResult? = null
            try {
                val resignCookie = withContext(Dispatchers.IO) { lunaCookieFor(role.uid, role.region) }
                var r = withContext(Dispatchers.IO) {
                    MiyouApi.resignLuna(resignCookie, store.deviceId(), role.uid, role.region)
                }
                if (r.needCaptcha) {
                    // 无感打码优先（在 IO 线程）
                    val solved = withContext(Dispatchers.IO) {
                        CaptchaSolver.solve(settings, r.gt, r.challenge)
                    }
                    if (solved != null) {
                        r = withContext(Dispatchers.IO) {
                            MiyouApi.resignLuna(
                                resignCookie, store.deviceId(), role.uid, role.region,
                                solved.challenge, solved.validate, "${solved.validate}|jordan"
                            )
                        }
                    }
                    // 还不行就回退网页手验（必须在主线程拉起验证页）
                    if (r.needCaptcha) {
                        val raw = showCaptchaWeb(r.gt, r.challenge, null, null)
                        val cap = raw?.let { extractCaptcha(it, r.challenge) }
                        if (cap != null) {
                            r = withContext(Dispatchers.IO) {
                                MiyouApi.resignLuna(
                                    resignCookie, store.deviceId(), role.uid, role.region,
                                    cap.challenge, cap.validate, cap.seccode
                                )
                            }
                        }
                    }
                }
                result = r
            } catch (e: Throwable) {
                result = null
            }
            MaterialAlertDialogBuilder(this@MainActivity)
                .setTitle(R.string.resign_confirm_title)
                .setMessage(
                    when {
                        result == null -> getString(R.string.network_error)
                        result.ok && result.already -> getString(R.string.resign_already)
                        result.ok -> getString(R.string.resign_success)
                        else -> getString(R.string.resign_failed, result.message)
                    }
                )
                .setPositiveButton(R.string.close, null)
                .show()
            // 不管成功与否都刷新一次：成功要更新漏签天数/日历/米游币，失败也要拿最新状态
            refreshHome()
        }
    }

    /** 轻量提示（补签流程里用得多）。 */
    private fun toast(text: String) {
        android.widget.Toast.makeText(this, text, android.widget.Toast.LENGTH_SHORT).show()
    }

    private suspend fun signCommunityOnce(): CommunityResult {
        val deviceId = store.deviceId()
        val deviceFp = store.deviceFp()
        val cookie = store.fullCookie()

        var r = withContext(Dispatchers.IO) { MiyouApi.signIn(cookie, deviceId, deviceFp) }
        if (r.needCaptcha) {
            val challenge = resolveCommunityCaptcha(cookie, deviceId, deviceFp)
            if (challenge != null) {
                r = withContext(Dispatchers.IO) {
                    MiyouApi.signInWithChallenge(cookie, deviceId, deviceFp, challenge)
                }
            }
        }
        val message = when {
            r.ok && r.alreadySigned -> getString(R.string.community_sign_already)
            r.ok -> getString(R.string.community_sign_success)
            else -> getString(R.string.community_sign_failed) + "：" + r.message
        }
        return CommunityResult(r.ok, message)
    }

    /**
     * 社区签到遇 1034 时的极验流程：无感验证优先，其次网页手验；
     * 再把极验结果交给 verifyVerification 换回真正要放进 x-rpc-challenge 的 challenge
     * （换不到就退回使用极验本身的 challenge）。
     */
    private suspend fun resolveCommunityCaptcha(cookie: String, deviceId: String, deviceFp: String): String? {
        val gc = withContext(Dispatchers.IO) {
            MiyouApi.createVerification(cookie, deviceId, deviceFp)
        } ?: return null

        val triple = solveCaptcha(gc.gt, gc.challenge) ?: return null

        val pass = withContext(Dispatchers.IO) {
            MiyouApi.verifyVerification(cookie, deviceId, deviceFp, triple.challenge, triple.validate, triple.seccode)
        }
        return pass?.challenge?.takeIf { it.isNotBlank() } ?: triple.challenge
    }

    /**
     * 极验统一入口：先试无感（用户自行配置的打码服务），拿不到再弹网页手动验证。
     */
    private suspend fun solveCaptcha(gt: String, challenge: String): CaptchaTriple? {
        val solved = withContext(Dispatchers.IO) {
            CaptchaSolver.solve(settings, gt, challenge)
        }
        if (solved != null) {
            return CaptchaTriple(solved.challenge, solved.validate, "${solved.validate}|jordan")
        }
        val raw = showCaptchaWeb(gt, challenge, null, null) ?: return null
        return extractCaptcha(raw, challenge)
    }

    // ---------------- 我的角色（米游社官方战绩接口） ----------------

    private fun loadCharacters() {
        val uid = store.roleUid()
        val region = store.roleRegion()
        if (uid.isNullOrBlank() || region.isNullOrBlank()) {
            binding.charRoleName.text = getString(R.string.characters_need_login)
            binding.charRoleUid.text = ""
            lastCharacters = emptyList()
            lastCharacterNote = null
            binding.charList.removeAllViews()
            return
        }
        binding.charRoleName.text = store.roleNickname() ?: ""
        binding.charRoleUid.text = "UID $uid"
        binding.charList.removeAllViews()
        binding.charList.addView(statusView(getString(R.string.characters_loading)))
        loadOfficialCharacters(uid, region)
    }

    private fun loadOfficialCharacters(uid: String, region: String) {
        lifecycleScope.launch {
            try {
                val cookie = store.recordCookieStr()
                val deviceId = store.deviceId()
                // 从未注册过的随机指纹极易被风控（5003 / 1034），先用官方接口注册一个再请求
                val deviceFp = withContext(Dispatchers.IO) {
                    com.traveler.miyou.net.DeviceFp.ensure(store)
                }
                var challenge: String? = null
                var result = withContext(Dispatchers.IO) {
                    com.traveler.miyou.net.fetchCharacterList(cookie, deviceId, deviceFp, uid, region)
                }
                // 1034：先过战绩接口的人机验证，再带 x-rpc-challenge 重放一次
                if (result.needVerification) {
                    challenge = resolveRecordCaptcha(cookie, deviceId, deviceFp)
                    if (challenge != null) {
                        result = withContext(Dispatchers.IO) {
                            com.traveler.miyou.net.fetchCharacterList(
                                cookie, deviceId, deviceFp, uid, region, challenge
                            )
                        }
                    }
                }
                if (!result.ok) {
                    lastCharacters = emptyList()
                    lastCharacterNote = null
                    binding.charList.removeAllViews()
                    binding.charList.addView(statusView(characterErrorText(result)))
                    return@launch
                }
                if (result.characters.isEmpty()) {
                    lastCharacters = emptyList()
                    lastCharacterNote = null
                    binding.charList.removeAllViews()
                    binding.charList.addView(statusView(getString(R.string.characters_empty)))
                    return@launch
                }

                // 列表只有等级 / 命座 / 武器，面板属性与圣遗物要再请求一次 character/detail
                var detailNote: String? = null
                val ids = result.characters.map { it.id }
                var detail = withContext(Dispatchers.IO) {
                    com.traveler.miyou.net.fetchCharacterDetail(
                        cookie, deviceId, deviceFp, uid, region, ids, challenge
                    )
                }
                if (detail.needVerification) {
                    val again = resolveRecordCaptcha(cookie, deviceId, deviceFp)
                    if (again != null) {
                        detail = withContext(Dispatchers.IO) {
                            com.traveler.miyou.net.fetchCharacterDetail(
                                cookie, deviceId, deviceFp, uid, region, ids, again
                            )
                        }
                    }
                }
                val characters = if (detail.ok) {
                    com.traveler.miyou.net.mergeCharacterDetails(result.characters, detail.details)
                } else {
                    detailNote = getString(R.string.characters_detail_failed) +
                        "（" + detail.retcode +
                        (if (detail.message.isNotBlank()) " " + detail.message else "") + "）"
                    result.characters
                }

                lastCharacterNote = detailNote
                renderCharacterGrid(characters.sortedWith(
                    compareByDescending<com.traveler.miyou.net.OfficialCharacter> { it.rarity }
                        .thenByDescending { it.level }
                ))
            } catch (e: Exception) {
                lastCharacters = emptyList()
                lastCharacterNote = null
                binding.charList.removeAllViews()
                binding.charList.addView(statusView(getString(R.string.characters_fail)))
            }
        }
    }

    /**
     * 战绩接口的人机验证：card createVerification → 极验 → card verifyVerification，
     * 换回可直接放进 x-rpc-challenge 的 challenge（对齐胡桃工具箱 GeetestService）。
     */
    private suspend fun resolveRecordCaptcha(cookie: String, deviceId: String, deviceFp: String): String? {
        val gc = withContext(Dispatchers.IO) {
            com.traveler.miyou.net.CardVerification.create(cookie, deviceId, deviceFp)
        } ?: return null
        val triple = solveCaptcha(gc.gt, gc.challenge) ?: return null
        val pass = withContext(Dispatchers.IO) {
            com.traveler.miyou.net.CardVerification.verify(
                cookie, deviceId, deviceFp, triple.challenge, triple.validate, triple.seccode
            )
        }
        return pass?.challenge?.takeIf { it.isNotBlank() } ?: triple.challenge
    }

    /**
     * 把服务端的真实原因显示出来：release 包做了混淆且日志被裁剪，
     * 界面上不写 retcode 就没法判断到底是风控、人机验证还是登录失效。
     */
    private fun characterErrorText(r: com.traveler.miyou.net.CharacterListResult): String = when {
        r.retcode == 5003 -> getString(R.string.characters_risk)
        r.retcode == 1034 -> getString(R.string.characters_need_captcha)
        r.retcode == -100 || r.retcode == 10001 -> getString(R.string.characters_need_login)
        else -> buildString {
            append(getString(R.string.characters_fail))
            append("（").append(r.retcode)
            if (r.message.isNotBlank()) append(' ').append(r.message)
            append('）')
        }
    }

    /**
     * 哪些是百分比词条。**必须逐项枚举**：像 `(type in 20..30)` 这种区间写法会把
     * 28（元素精通）也当成百分比 —— 元素精通是整数点数，不是百分比。
     * 列表对齐胡桃工具箱 `FightPropertyExtension.PercentProps`。
     */
    private fun percentLike(type: Int): Boolean = when (type) {
        3, 6, 9, 11, 20, 21, 22, 23, 24, 25, 26, 27, 29, 30, 80, 81 -> true
        in 40..47 -> true
        in 50..56 -> true
        else -> false
    }

    private fun trimNum(v: Float): String {
        val rounded = Math.round(v * 10f) / 10f
        return if (rounded == Math.floor(rounded.toDouble()).toFloat()) {
            rounded.toInt().toString()
        } else {
            rounded.toString()
        }
    }

    private fun fmtPanel(value: String, type: Int): String {
        val v = value.toFloatOrNull() ?: return value.ifBlank { "-" }
        if (!percentLike(type)) return trimNum(v)
        return trimNum(if (v <= 1f) v * 100f else v) + "%"
    }

    /** 圣遗物词条自带 '%'（如 46.6%），只对没带 '%' 的分数做一次换算。 */
    private fun fmtRelicValue(p: com.traveler.miyou.net.RelicProperty): String {
        if (p.value.contains('%')) return p.value
        val v = p.value.toFloatOrNull() ?: return p.value
        if (!percentLike(p.type)) return trimNum(v)
        return trimNum(if (v <= 1f) v * 100f else v) + "%"
    }

    /**
     * 角色卡网格：列数按**实际可用宽度**算（每卡至少 [MIN_CARD_WIDTH_DP]），手机落 2 列、
     * 限宽 760dp 后落 5 列。固定 3 列时卡片文字列只有 70–100dp，5 字名（梦见月瑞希 / 玛薇卡）
     * 和「Lv.90 · 水」必然被省略号吃掉。卡片里只放扫读需要的三项，武器 / 面板 / 圣遗物仍在详情弹窗里。
     */
    private fun renderCharacterGrid(
        characters: List<com.traveler.miyou.net.OfficialCharacter>
    ) {
        lastCharacters = characters
        val gap = dp(8)
        // 页面宽度：charList 已布局就取它，否则用屏幕宽减去内容列 20dp×2 页边距
        val avail = if (binding.charList.width > 0) {
            binding.charList.width
        } else {
            resources.displayMetrics.widthPixels - dp(40)
        }
        val cols = ((avail + gap) / (dp(MIN_CARD_WIDTH_DP) + gap)).coerceIn(1, 5)
        binding.charList.removeAllViews()
        lastCharacterNote?.let { binding.charList.addView(statusView(it)) }
        characters.chunked(cols).forEach { row ->
            val rowView = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = gap }
            }
            row.forEachIndexed { index, c ->
                rowView.addView(characterCard(c).apply {
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                        .apply { if (index < cols - 1) marginEnd = gap }
                })
            }
            // 末行不足一整行时补空位，保证卡片宽度与上一行一致
            repeat(cols - row.size) {
                rowView.addView(View(this).apply {
                    layoutParams = LinearLayout.LayoutParams(0, dp(1), 1f)
                })
            }
            binding.charList.addView(rowView)
        }
    }

    private fun characterCard(c: com.traveler.miyou.net.OfficialCharacter): View {
        val item = ItemCharacterBinding.inflate(layoutInflater, binding.charList, false)
        // 名字 / 等级行在窄卡里自动缩字号，先保证「完整可读」再考虑省略号
        androidx.core.widget.TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
            item.name, 12, 16, 1, android.util.TypedValue.COMPLEX_UNIT_SP
        )
        androidx.core.widget.TextViewCompat.setAutoSizeTextTypeUniformWithConfiguration(
            item.lvWeapon, 11, 14, 1, android.util.TypedValue.COMPLEX_UNIT_SP
        )
        item.name.text = c.name
        val element = com.traveler.miyou.net.elementName(c.element)
        item.lvWeapon.text = buildString {
            append("Lv.").append(c.level)
            if (element.isNotBlank()) append(" · ").append(element)
        }
        item.constellation.text = if (c.constellation > 0) c.constellation.toString() + "命" else " "
        if (c.image.isNotBlank()) {
            ImageLoader.load(this, c.image, item.avatar)
        }
        item.root.setOnClickListener { showCharPanel(c) }
        return item.root
    }

    /** 角色详情弹窗：数据全部来自米游社官方战绩接口。 */
    private fun showCharPanel(c: com.traveler.miyou.net.OfficialCharacter) {
        val element = com.traveler.miyou.net.elementName(c.element)
        val detail = buildString {
            append(getString(R.string.characters_lv)).append("：").append(c.level)
            if (c.rarity > 0) {
                append("\n").append(getString(R.string.characters_rarity)).append("：")
                    .append("（").append(c.rarity).append("★）")
            }
            if (element.isNotBlank()) {
                append("\n").append(getString(R.string.characters_element)).append("：").append(element)
            }
            append("\n").append(getString(R.string.characters_constellation)).append("：").append(c.constellation)
            if (c.fetter > 0) {
                append("\n").append(getString(R.string.characters_fetter)).append("：").append(c.fetter)
            }
            if (c.weaponName.isNotBlank()) {
                append("\n\n").append(getString(R.string.characters_weapon)).append("：").append(c.weaponName)
                append(" Lv.").append(c.weaponLevel)
                if (c.weaponRarity > 0) append("  ").append("（").append(c.weaponRarity).append("★）")
                if (c.weaponAffix > 1) append("  ").append(c.weaponAffix).append("精")
            }
            if (c.skills.isNotEmpty()) {
                append("\n\n").append(getString(R.string.characters_talents)).append("：")
                c.skills.forEach { append("\n· ").append(it.name).append(" Lv.").append(it.level) }
            }
            // 面板属性：总值（基础+加成），对齐胡桃工具箱的角色属性页
            if (c.properties.isNotEmpty()) {
                append("\n\n").append(getString(R.string.characters_panel)).append("：")
                c.properties.forEach { p ->
                    append("\n· ").append(p.name).append(' ').append(fmtPanel(p.total, p.type))
                    val add = p.add.toFloatOrNull() ?: 0f
                    if (add > 0f) {
                        append("（").append(fmtPanel(p.base, p.type))
                            .append('+').append(fmtPanel(p.add, p.type)).append('）')
                    }
                }
            }
            append("\n\n").append(getString(R.string.characters_artifacts)).append("：")
            if (c.relics.isEmpty()) {
                if (c.reliquaryNames.isEmpty()) {
                    append(getString(R.string.characters_no_artifacts))
                } else {
                    c.reliquaryNames.distinct().forEach { append("\n· ").append(it) }
                }
            } else {
                c.relics.forEach { r ->
                    // 一行头：部位 · 套装（5★） +20
                    append("\n· ").append(r.posName.ifBlank { "圣遗物" })
                    if (r.setName.isNotBlank()) {
                        append("  ").append(r.setName)
                        if (r.rarity > 0) append("（").append(r.rarity).append("★）")
                    } else if (r.rarity > 0) {
                        append("（").append(r.rarity).append("★）")
                    }
                    if (r.level > 0) append("  +").append(r.level)
                    // 主词条单独一行，数值对齐好读
                    r.main?.let {
                        append("\n      ").append(it.name).append("  ").append(fmtRelicValue(it))
                    }
                    if (r.subs.isNotEmpty()) {
                        // 一个词条一行，竖着排，扫读更清楚
                        r.subs.forEach { s ->
                            append("\n      ").append(s.name).append("  ").append(fmtRelicValue(s))
                        }
                    }
                }
            }
        }
        val text = TextView(this).apply {
            this.text = detail
            setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyMedium)
            setTextIsSelectable(true)
            setPadding(dp(24), dp(8), dp(24), 0)
        }
        MaterialAlertDialogBuilder(this)
            .setTitle("${c.name} · Lv.${c.level}")
            .setView(text)
            .setPositiveButton(R.string.close, null)
            .show()
    }

    // ---------------- 游戏资讯：活动 / UP 池 / 公告 / 官方 B 站动态 ----------------

    private suspend fun loadActCalendarWithCaptcha(): com.traveler.miyou.net.ActCalendarResult? {
        val uid = store.roleUid() ?: return null
        val region = store.roleRegion() ?: return null
        val cookie = store.recordCookieStr()
        val deviceId = store.deviceId()
        val deviceFp = withContext(Dispatchers.IO) {
            com.traveler.miyou.net.DeviceFp.ensure(store)
        }
        var r = withContext(Dispatchers.IO) {
            com.traveler.miyou.net.fetchActCalendar(cookie, deviceId, deviceFp, uid, region)
        }
        if (r.needVerification) {
            val challenge = resolveRecordCaptcha(cookie, deviceId, deviceFp)
            if (challenge != null) {
                r = withContext(Dispatchers.IO) {
                    com.traveler.miyou.net.fetchActCalendar(
                        cookie, deviceId, deviceFp, uid, region, challenge
                    )
                }
            }
        }
        return r
    }

    private fun loadNews(force: Boolean) {
        if (!force && System.currentTimeMillis() - lastNewsAt < NEWS_INTERVAL_MS) return
        binding.newsUpdated.text = getString(R.string.news_loading)
        binding.newsNotices.removeAllViews()
        binding.newsNotices.addView(statusView(getString(R.string.news_loading)))

        lifecycleScope.launch {
            // 1) 活动日历 + UP 池（需要登录态与角色 uid）
            var acts: List<com.traveler.miyou.net.NewsAct> = emptyList()
            var pools: List<com.traveler.miyou.net.NewsCardPool> = emptyList()
            var actError: String? = null
            try {
                val r = loadActCalendarWithCaptcha()
                when {
                    r == null -> actError = getString(R.string.news_need_login)
                    !r.ok -> actError = newsErrorText(r.retcode, r.message)
                    else -> {
                        acts = r.acts
                        pools = r.pools
                    }
                }
            } catch (e: Exception) {
                actError = getString(R.string.news_fail)
            }
            lastActs = acts
            lastPools = pools
            lastActsError = actError
            lastPoolsError = actError

            // 2) 游戏公告（与米哈游启动器同源，无需登录）
            try {
                lastAnnouncement = withContext(Dispatchers.IO) {
                    com.traveler.miyou.net.fetchAnnouncements(store.roleRegion() ?: "cn_gf01")
                }
            } catch (e: Exception) {
                lastAnnouncement = null
            }

            if (isFinishing || isDestroyed) return@launch
            lastNewsAt = System.currentTimeMillis()
            binding.newsUpdated.text = getString(R.string.news_updated, fmtDateTime(lastNewsAt))
            // 三个列表都存下来了，按当前胶囊重排一次即可（切胶囊不再重新请求）
            renderNewsSections()
        }
    }


    private fun newsErrorText(retcode: Int, message: String): String = when {
        retcode == 5003 -> getString(R.string.characters_risk)
        retcode == 1034 -> getString(R.string.characters_need_captcha)
        retcode == -100 || retcode == 10001 -> getString(R.string.characters_need_login)
        else -> buildString {
            append(getString(R.string.news_fail))
            append("（").append(retcode)
            if (message.isNotBlank()) append(' ').append(message)
            append('）')
        }
    }

    /** 活动/卡池的三种状态：1 即将开始 / 2 进行中 / 0 已结束。 */
    private fun phaseOf(startMs: Long, endMs: Long): Int {
        val now = System.currentTimeMillis()
        return when {
            endMs in 1..now -> 0
            startMs > now -> 1
            else -> 2
        }
    }

    private fun phaseText(phase: Int): String = when (phase) {
        0 -> getString(R.string.news_status_finished)
        1 -> getString(R.string.news_status_upcoming)
        else -> getString(R.string.news_status_ongoing)
    }

    private fun fxCountdown(startMs: Long, endMs: Long): String {
        val now = System.currentTimeMillis()
        if (endMs in 1..now) return getString(R.string.news_status_finished)
        val target = if (startMs > now) startMs else endMs
        val prefix = startMs > now
        val diff = target - now
        val days = (diff / 86_400_000L).toInt()
        val hours = (diff / 3_600_000L).toInt()
        return when {
            days >= 1 -> getString(
                if (prefix) R.string.news_start_in_days else R.string.news_left_days, days
            )
            else -> getString(
                if (prefix) R.string.news_start_in_hours else R.string.news_left_hours,
                hours.coerceAtLeast(1)
            )
        }
    }

    /** 服务端直接给了剩余秒数（countdown_seconds）时用它，比按接口时间戳本地算准。 */
    private fun fxCountdownSeconds(seconds: Int, upcoming: Boolean): String {
        if (seconds <= 0) return getString(R.string.news_status_finished)
        val days = seconds / 86_400
        val hours = seconds / 3_600
        return when {
            days >= 1 -> getString(
                if (upcoming) R.string.news_start_in_days else R.string.news_left_days, days
            )
            else -> getString(
                if (upcoming) R.string.news_start_in_hours else R.string.news_left_hours,
                hours.coerceAtLeast(1)
            )
        }
    }

    private val newsDateFormat = java.text.SimpleDateFormat("MM-dd HH:mm", java.util.Locale.CHINA)
    private val newsDateFullFormat = java.text.SimpleDateFormat("yyyy-MM-dd HH:mm", java.util.Locale.CHINA)

    private fun fmtDateTime(ms: Long): String = if (ms <= 0L) "" else newsDateFullFormat.format(java.util.Date(ms))

    /** 同年只显示 月-日 时:分，跨年带上年份。 */
    private fun fmtShortTime(ms: Long): String {
        if (ms <= 0L) return "-"
        val year = java.util.Calendar.getInstance().get(java.util.Calendar.YEAR)
        val cal = java.util.Calendar.getInstance().apply { timeInMillis = ms }
        return if (cal.get(java.util.Calendar.YEAR) == year) {
            newsDateFormat.format(java.util.Date(ms))
        } else {
            newsDateFullFormat.format(java.util.Date(ms))
        }
    }

    private fun renderActs(acts: List<com.traveler.miyou.net.NewsAct>) {
        val now = System.currentTimeMillis()
        // 只显示**当前正在开启**的活动：官方会提前把活动挂到服务器上，
        // 那些还没到开始时间的（以及已结束的）都不列出来，避免"活动还没开就显示出来"。
        val list = acts
            .filter { a ->
                val notEnded = a.endMs == 0L || a.endMs > now
                val started = a.startMs == 0L || a.startMs <= now
                notEnded && started
            }
            .sortedBy { if (it.endMs == 0L) Long.MAX_VALUE else it.endMs }
        if (list.isEmpty()) {
            binding.newsActs.addView(statusView(getString(R.string.news_empty)))
            return
        }
        list.forEach { a ->
            val item = com.traveler.miyou.databinding.ItemNewsActBinding
                .inflate(layoutInflater, binding.newsActs, false)
            item.name.text = a.name
            item.status.text = phaseText(phaseOf(a.startMs, a.endMs))
            item.time.text = getString(
                R.string.news_time_range, fmtShortTime(a.startMs), fmtShortTime(a.endMs)
            )
            item.countdown.text = fxCountdown(a.startMs, a.endMs)
            if (a.rewards.isEmpty()) {
                item.rewards.visibility = View.GONE
            } else {
                item.rewards.text = a.rewards.joinToString("、")
            }
            binding.newsActs.addView(item.root)
        }
    }

    private fun renderPools(pools: List<com.traveler.miyou.net.NewsCardPool>) {
        val now = System.currentTimeMillis()
        // 只显示**当前正在开启**的池子。优先用服务端 pool_status（1 未开始 / 2 进行中）：
        // 集录祈愿的 start_timestamp 常是整期区间起点，按本地时间算容易误判成"没开始"；
        // 接口没给状态时才退回时间戳判断。
        val list = pools
            .filter { p ->
                p.serverOngoing ?: ((p.endMs == 0L || p.endMs > now) && (p.startMs == 0L || p.startMs <= now))
            }
            .sortedBy { if (it.endMs == 0L) Long.MAX_VALUE else it.endMs }
        if (list.isEmpty()) {
            binding.newsPools.addView(statusView(getString(R.string.news_empty)))
            return
        }
        list.forEach { p ->
            val item = com.traveler.miyou.databinding.ItemNewsPoolBinding
                .inflate(layoutInflater, binding.newsPools, false)
            item.type.text = com.traveler.miyou.net.cardPoolTypeName(p.poolType)
            item.name.text = p.poolName
            item.status.text = when (p.poolStatus) {
                1 -> phaseText(1)
                2 -> phaseText(2)
                else -> phaseText(phaseOf(p.startMs, p.endMs))
            }
            item.time.text = getString(
                R.string.news_time_range, fmtShortTime(p.startMs), fmtShortTime(p.endMs)
            )
            val upcoming = p.startMs > now
            item.countdown.text = if (p.countdownSeconds > 0) {
                fxCountdownSeconds(p.countdownSeconds, upcoming)
            } else {
                fxCountdown(p.startMs, p.endMs)
            }
            // 集录祈愿是角色 + 武器的混合池，官方一次挂十几二十项，前 6 个根本看不全，
            // 所以它的物品全部列出来（每行 6 个自动换行）并在下面补一行统计；
            // 普通角色/武器池仍然只列前 6 个，避免卡片过高。
            val mixed = p.poolType == 3
            val shown = if (mixed) p.items else p.items.take(6)
            val boxes = shown.map { poolIconBox(it) }
            if (boxes.size <= 6) {
                boxes.forEach { item.icons.addView(it) }
            } else {
                val column = android.widget.LinearLayout(this).apply {
                    orientation = android.widget.LinearLayout.VERTICAL
                    layoutParams = android.widget.LinearLayout.LayoutParams(
                        android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                        android.view.ViewGroup.LayoutParams.WRAP_CONTENT
                    )
                }
                boxes.chunked(6).forEach { row ->
                    val line = android.widget.LinearLayout(this).apply {
                        orientation = android.widget.LinearLayout.HORIZONTAL
                        gravity = android.view.Gravity.CENTER_VERTICAL
                        layoutParams = android.widget.LinearLayout.LayoutParams(
                            android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                            android.view.ViewGroup.LayoutParams.WRAP_CONTENT
                        )
                    }
                    row.forEach { line.addView(it) }
                    for (k in row.size until 6) {
                        line.addView(android.view.View(this).apply {
                            layoutParams = android.widget.LinearLayout.LayoutParams(0, 1, 1f)
                        })
                    }
                    column.addView(line)
                }
                item.icons.addView(column)
            }
            if (mixed && p.items.isNotEmpty()) {
                item.summary.visibility = android.view.View.VISIBLE
                item.summary.text = getString(
                    R.string.news_pool_mixed_summary, p.items.size, p.items.count { it.rarity == 5 }
                )
            } else {
                item.summary.visibility = android.view.View.GONE
            }
            binding.newsPools.addView(item.root)
        }
    }

    /** 卡池里的一个物品（头像 + 名字），宽度均分。 */
    private fun poolIconBox(poolItem: com.traveler.miyou.net.PoolItem): android.view.View {
        val box = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            gravity = android.view.Gravity.CENTER_HORIZONTAL
            layoutParams = android.widget.LinearLayout.LayoutParams(
                0, android.view.ViewGroup.LayoutParams.WRAP_CONTENT, 1f
            )
        }
        val iv = android.widget.ImageView(this).apply {
            layoutParams = android.widget.LinearLayout.LayoutParams(dp(48), dp(48))
            scaleType = android.widget.ImageView.ScaleType.CENTER_CROP
            contentDescription = null
        }
        val tv = TextView(this).apply {
            text = poolItem.name
            setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_LabelSmall)
            gravity = android.view.Gravity.CENTER
            maxLines = 2
            setTextColor(ThemeHelper.role(this@MainActivity, com.google.android.material.R.attr.colorOnSurfaceVariant))
        }
        box.addView(iv)
        box.addView(tv)
        if (poolItem.icon.isNotBlank()) ImageLoader.load(this, poolItem.icon, iv)
        return box
    }

    private fun renderNotices(ann: com.traveler.miyou.net.AnnouncementResult) {
        lastAnnouncement = ann
        if (!ann.ok || ann.total == 0) {
            binding.newsNotices.addView(
                statusView(
                    if (ann.ok) getString(R.string.news_empty)
                    else newsErrorText(ann.retcode, ann.message)
                )
            )
            return
        }
        // 每个分组默认只展示前 NOTICE_PREVIEW 条（避免首页过长），多出来的给"展开剩余 N 条"，
        // 这样任何分组都不会被整体丢掉 —— 以前的全局 12 条上限会让后面的分组直接消失。
        for (g in ann.groups) {
            val expanded = noticeExpanded.contains(g.typeId)
            if (g.typeLabel.isNotBlank()) {
                binding.newsNotices.addView(sectionLabel("${g.typeLabel} · ${g.notices.size}"))
            }
            val shownItems = if (expanded) g.notices else g.notices.take(NOTICE_PREVIEW)
            for (n in shownItems) {
                val item = com.traveler.miyou.databinding.ItemNewsNoticeBinding
                    .inflate(layoutInflater, binding.newsNotices, false)
                item.title.text = n.title
                val hasTime = n.type == 1 && n.startMs > 0 && n.endMs > 0
                item.tag.text = when {
                    n.tagLabel.isNotBlank() -> n.tagLabel
                    hasTime -> phaseText(phaseOf(n.startMs, n.endMs))
                    n.typeLabel.isNotBlank() -> n.typeLabel
                    else -> "公告"
                }
                if (item.tag.text.isNullOrBlank()) item.tag.visibility = View.GONE
                item.meta.text = if (hasTime) {
                    getString(R.string.news_time_range, fmtShortTime(n.startMs), fmtShortTime(n.endMs))
                } else {
                    n.subtitle
                }
                item.card.setOnClickListener { openNotice(n) }
                binding.newsNotices.addView(item.root)
            }
            val rest = g.notices.size - shownItems.size
            if (rest > 0) {
                binding.newsNotices.addView(
                    noticeMoreLabel(getString(R.string.news_expand_more, rest)) {
                        noticeExpanded.add(g.typeId)
                        binding.newsNotices.removeAllViews()
                        renderNotices(ann)
                    }
                )
            } else if (expanded && g.notices.size > NOTICE_PREVIEW) {
                binding.newsNotices.addView(
                    noticeMoreLabel(getString(R.string.news_collapse)) {
                        noticeExpanded.remove(g.typeId)
                        binding.newsNotices.removeAllViews()
                        renderNotices(ann)
                    }
                )
            }
        }
    }



    private fun sectionLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_TitleSmall)
        setTextColor(ThemeHelper.role(this@MainActivity, com.google.android.material.R.attr.colorOnSurfaceVariant))
        setPadding(0, dp(8), 0, dp(6))
    }

    /** 「展开剩余 N 条 / 收起」：默认每个分组只展示前几条，避免首页过长，但绝不静默丢条目。 */
    private fun noticeMoreLabel(text: String, onClick: () -> Unit): TextView = TextView(this).apply {
        this.text = text
        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_LabelLarge)
        setTextColor(getColor(R.color.expedition))
        setPadding(0, dp(6), 0, dp(8))
        isClickable = true
        setOnClickListener { onClick() }
    }

    // ---------------- 游戏公告详情（应用内同一页打开，不新开 Activity） ----------------

    /**
     * 应用内网页覆盖层**第一次点开时才创建**（不写进 activity_main.xml）：
     * 冷启动路径与 1.1.5 完全一致，详情相关的东西一件都不参与启动。
     * 公告正文、B站条目、小黑盒条目都用它。
     */
    private fun ensureWebOverlay(): android.widget.LinearLayout {
        noticeOverlay?.let { return it }

        val tv = android.util.TypedValue()
        theme.resolveAttribute(android.R.attr.actionBarSize, tv, true)
        val barHeight = android.util.TypedValue
            .complexToDimensionPixelSize(tv.data, resources.displayMetrics)

        val night = NoticeHtml.isNight(this)
        val bg = if (night) android.graphics.Color.parseColor("#121212") else android.graphics.Color.WHITE

        val toolbar = com.google.android.material.appbar.MaterialToolbar(this).apply {
            layoutParams = android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, barHeight
            )
            setNavigationIcon(R.drawable.ic_back)
            setNavigationOnClickListener { closeNotice() }
        }

        val progress = android.widget.ProgressBar(
            this, null, android.R.attr.progressBarStyleHorizontal
        ).apply {
            isIndeterminate = true
            layoutParams = android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, dp(3)
            )
            visibility = View.GONE
        }

        val web = android.webkit.WebView(this).apply {
            layoutParams = android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f
            )
            // 详情正文本身是静态 HTML，但 B站 / 小黑盒 的页面需要 JS
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.loadWithOverviewMode = true
            settings.useWideViewPort = true
            settings.setSupportMultipleWindows(false)
            settings.javaScriptCanOpenWindowsAutomatically = false
            // 明确底色：透明底 + 深色字在某些主题组合下会看起来"一片空白"
            setBackgroundColor(bg)
            webViewClient = object : android.webkit.WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: android.webkit.WebView?,
                    request: android.webkit.WebResourceRequest?
                ): Boolean {
                    val url = request?.url?.toString() ?: return false
                    // 应用内打开：http(s) 一律留在本 WebView 里继续加载；
                    // 唤起客户端 / 应用市场 / 下安装包的跳转全部拦掉
                    if (isBlockedNavigation(url)) {
                        notifyWebBlocked()
                        return true
                    }
                    return false
                }

                override fun onPageStarted(
                    view: android.webkit.WebView?,
                    url: String?,
                    favicon: android.graphics.Bitmap?
                ) {
                    // 页面脚本执行前注入：屏蔽「打开 App / 下载客户端」入口
                    view?.evaluateJavascript(BLOCK_JS, null)
                }

                override fun onPageFinished(view: android.webkit.WebView?, url: String?) {
                    noticeProgress?.visibility = View.GONE
                    view?.evaluateJavascript(BLOCK_JS, null)
                }
            }
            // B站手机网页会偷偷下一份客户端 apk，这里一律拒绝
            setDownloadListener { _, _, _, _, _ -> notifyWebBlocked() }
        }

        val overlay = android.widget.LinearLayout(this).apply {
            orientation = android.widget.LinearLayout.VERTICAL
            visibility = View.GONE
            setBackgroundColor(bg)
        }
        overlay.addView(toolbar)
        overlay.addView(progress)
        overlay.addView(web)

        val parent = (binding.recycler.parent as? android.view.ViewGroup) ?: binding.root
        val lp: android.view.ViewGroup.LayoutParams =
            if (parent is android.widget.FrameLayout) {
                android.widget.FrameLayout.LayoutParams(
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT
                )
            } else {
                android.widget.LinearLayout.LayoutParams(
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT
                )
            }
        parent.addView(overlay, lp)

        val callback = object : androidx.activity.OnBackPressedCallback(false) {
            override fun handleOnBackPressed() = closeNotice()
        }
        onBackPressedDispatcher.addCallback(this, callback)
        noticeBackCallback = callback

        noticeOverlay = overlay
        noticeToolbar = toolbar
        noticeProgress = progress
        noticeWeb = web
        return overlay
    }

    /**
     * 打开公告详情：**立刻**在当前页显示（标题 / 横幅 / "正在加载正文"），
     * 正文随后在后台拉取并替换；渲染失败退回纯文本，任何一步都不允许把应用搞崩。
     */
    private fun openNotice(n: com.traveler.miyou.net.NewsNotice) {
        val overlay = try {
            ensureWebOverlay()
        } catch (e: Throwable) {
            null
        }
        if (overlay == null) {
            android.widget.Toast.makeText(
                this, getString(R.string.news_notice_open_failed), android.widget.Toast.LENGTH_SHORT
            ).show()
            return
        }

        noticeToolbar?.title = n.title
        overlay.visibility = View.VISIBLE
        overlay.bringToFront()
        binding.toolbar.visibility = View.GONE
        noticeProgress?.visibility = View.VISIBLE
        noticeBackCallback?.isEnabled = true
        loadNoticeHtml(NoticeHtml.build(this, n.title, n.subtitle, n.banner, "<p>正在加载正文…</p>"))

        lifecycleScope.launch {
            val html = withContext(Dispatchers.IO) {
                try {
                    com.traveler.miyou.net.cleanNoticeHtml(
                        com.traveler.miyou.net.fetchAnnouncementContents(
                            store.roleRegion() ?: "cn_gf01"
                        )[n.annId].orEmpty()
                    )
                } catch (e: Exception) {
                    ""
                }
            }
            if (isFinishing || isDestroyed) return@launch
            if (noticeOverlay?.visibility != View.VISIBLE) return@launch
            noticeProgress?.visibility = View.GONE
            val body = html.ifBlank { "<p>正文加载失败，请检查网络后重试。</p>" }
            loadNoticeHtml(NoticeHtml.build(this@MainActivity, n.title, n.subtitle, n.banner, body))
        }
    }

    /** WebView 渲染失败就退回纯文本。 */
    private fun loadNoticeHtml(html: String) {
        val web = noticeWeb ?: return
        try {
            web.loadDataWithBaseURL(
                "https://webstatic.mihoyo.com/", html, "text/html", "utf-8", null
            )
        } catch (e: Throwable) {
            runCatching {
                web.loadDataWithBaseURL(null, NoticeHtml.plainHtml(html), "text/html", "utf-8", null)
            }
        }
    }

    // ---------------- 应用内网页覆盖层（公告正文 / B站条目共用，见 ensureWebOverlay） ----------------

    private fun closeNotice() = hideNoticeOverlay(restoreToolbar = true)

    /** 切页签 / 点返回时收起公告详情覆盖层（还没创建过就是空操作）。 */
    private fun hideNoticeOverlay(restoreToolbar: Boolean = false) {
        noticeOverlay?.visibility = View.GONE
        noticeProgress?.visibility = View.GONE
        noticeBackCallback?.isEnabled = false
        if (restoreToolbar && binding.newsPage.visibility == View.VISIBLE) {
            binding.toolbar.visibility = View.VISIBLE
        }
    }

    /**
     * 应用内打开网页（不唤起客户端、不跳浏览器）。
     * http(s) 会在覆盖层里继续加载；唤起 App / 应用市场 / apk 的跳转会被拦掉。
     */
    private fun openSiteInApp(title: String, url: String) {
        if (url.isBlank()) return
        val overlay = try {
            ensureWebOverlay()
        } catch (e: Throwable) {
            null
        }
        if (overlay == null) {
            android.widget.Toast.makeText(
                this, getString(R.string.news_notice_open_failed), android.widget.Toast.LENGTH_SHORT
            ).show()
            return
        }
        noticeToolbar?.title = title
        overlay.visibility = View.VISIBLE
        overlay.bringToFront()
        binding.toolbar.visibility = View.GONE
        noticeProgress?.visibility = View.VISIBLE
        noticeBackCallback?.isEnabled = true
        loadWebUrl(url)
    }

    private fun loadWebUrl(url: String) {
        val web = noticeWeb ?: return
        try {
            web.loadUrl(url)
        } catch (e: Throwable) {
            runCatching {
                web.loadDataWithBaseURL(null, NoticeHtml.plainHtml(url), "text/html", "utf-8", null)
            }
        }
    }

    /** 需要拦掉的跳转：唤起客户端 / 应用市场 / 安装包下载等非 http(s) 目标。 */
    private fun isBlockedNavigation(url: String): Boolean {
        val lower = url.lowercase()
        if (lower.contains(".apk")) return true
        val scheme = lower.substringBefore(':', "")
        return scheme !in setOf("http", "https", "about", "data", "javascript", "file", "content", "blob")
    }

    private fun notifyWebBlocked() {
        android.widget.Toast
            .makeText(this, getString(R.string.news_web_blocked), android.widget.Toast.LENGTH_SHORT)
            .show()
    }

    /** 上一次闪退的堆栈（CrashLog 写的），弹出来方便反馈。 */
    private fun showLastCrash() {
        val file = java.io.File(cacheDir, CrashLog.FILE_NAME)
        if (!file.exists()) return
        val text = try {
            file.readText()
        } catch (e: Exception) {
            ""
        }
        runCatching { file.delete() }
        if (text.isBlank()) return
        val view = TextView(this).apply {
            this.text = text
            setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_LabelSmall)
            setTextIsSelectable(true)
            setPadding(dp(16), dp(8), dp(16), 0)
        }
        val scroll = android.widget.ScrollView(this).apply { addView(view) }
        MaterialAlertDialogBuilder(this)
            .setTitle(getString(R.string.crash_title))
            .setView(scroll)
            .setPositiveButton(R.string.close, null)
            .show()
    }

    private fun statusView(text: String): TextView {
        return TextView(this).apply {
            this.text = text
            setTextColor(ThemeHelper.role(this@MainActivity, com.google.android.material.R.attr.colorOnSurfaceVariant))
            setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodyMedium)
            setPadding(0, dp(10), 0, dp(6))
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
}
