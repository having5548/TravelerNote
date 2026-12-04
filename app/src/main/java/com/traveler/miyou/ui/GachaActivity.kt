// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.text.InputType
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.google.android.material.button.MaterialButton
import com.google.android.material.button.MaterialButtonToggleGroup
import com.traveler.miyou.R
import com.traveler.miyou.databinding.ActivityGachaBinding
import com.traveler.miyou.net.GachaApi
import com.traveler.miyou.net.GachaProgress
import com.traveler.miyou.net.GachaRecord
import com.traveler.miyou.store.CookieStore
import com.traveler.miyou.store.FiveVerdict
import com.traveler.miyou.store.GachaPool
import com.traveler.miyou.store.GachaPools
import com.traveler.miyou.store.GachaStore
import com.traveler.miyou.store.PityModel
import com.traveler.miyou.store.PoolFive
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 祈愿分析：抽卡记录的导入与统计。
 *
 * 右下角 + 向上展开三个入口：
 * 1. SToken 增量刷新：换成 authkey 后只翻到本地已有的记录就停，通常几秒；
 * 2. UIGF 导入：选一个 UIGF 文件（v3 / v4）解析；
 * 3. 全量更新：从最新一直翻到最早，补齐历史（慢，但完整）。
 *
 * 统计只认 `rank_type`，物品名缺失也照常显示 —— 新角色/新武器不会让页面崩。
 */
class GachaActivity : AppCompatActivity() {

    /** 左边缘右滑返回上一级（和主界面同一套手感）。 */
    private val edgeBack by lazy {
        EdgeBack(this) { backOrCloseMenu() }
    }

    private lateinit var binding: ActivityGachaBinding
    private lateinit var store: CookieStore
    private var records: MutableList<GachaRecord> = mutableListOf()

    /** 悬浮入口是否展开。 */
    private var menuOpen = false

    /** 正在抓取时禁止重复点击。 */
    private var busy = false

    private val pickUigf =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
            if (uri == null) return@registerForActivityResult
            importUigf(uri)
        }

    private val createUigf =
        registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri: Uri? ->
            if (uri == null) return@registerForActivityResult
            exportUigf(uri)
        }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (edgeBack.onTouch(ev)) return true
        return super.dispatchTouchEvent(ev)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ThemeHelper.apply(this)
        binding = ActivityGachaBinding.inflate(layoutInflater)
        setContentView(binding.root)
        // 和其他页面一样做 edge-to-edge：否则状态栏/导航栏那两条显示的是窗口底色，
        // 展开菜单时 fabScrim 只压暗内容区，上下两条依旧亮着。
        WindowCompat.setDecorFitsSystemWindows(window, false)
        ViewCompat.setOnApplyWindowInsetsListener(binding.root) { _, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            binding.content.setPadding(0, bars.top, 0, bars.bottom)
            (binding.fabMain.layoutParams as FrameLayout.LayoutParams).bottomMargin =
                dp(16) + bars.bottom
            (binding.fabMenu.layoutParams as FrameLayout.LayoutParams).bottomMargin =
                dp(84) + bars.bottom
            insets
        }

        store = CookieStore(this)
        binding.toolbar.setNavigationOnClickListener { backOrCloseMenu() }

        records = GachaStore.load(this)
        render()

        binding.fabMain.setOnClickListener { toggleMenu() }
        binding.fabScrim.setOnClickListener { closeMenu() }
        equalizeMenuWidth()
        binding.fabStoken.setOnClickListener {
            closeMenu()
            refresh(incremental = true)
        }
        binding.fabUigf.setOnClickListener {
            closeMenu()
            runCatching { pickUigf.launch(arrayOf("application/json", "text/plain", "*/*")) }
        }
        binding.fabExport.setOnClickListener {
            closeMenu()
            if (records.isEmpty()) {
                status(getString(R.string.gacha_export_empty))
                return@setOnClickListener
            }
            runCatching {
                val uid = records.firstOrNull()?.uid.orEmpty().ifBlank { "unknown" }
                createUigf.launch("UIGF_" + uid + ".json")
            }
        }
        binding.fabFull.setOnClickListener {
            closeMenu()
            refresh(incremental = false)
        }
        binding.gachaClear.setOnClickListener {
            records.clear()
            GachaStore.save(this, records)
            render()
            status(getString(R.string.gacha_cleared))
        }
    }

    // ---------------- 悬浮入口 ----------------

    private fun backOrCloseMenu() {
        if (menuOpen) {
            closeMenu()
            return
        }
        onBackPressedDispatcher.onBackPressed()
    }

    /**
     * 三个入口按最宽的那个对齐：菜单收着（GONE）时也能量到宽度，
     * 所以直接按 UNSPECIFIED 量一次，取最大值写回 layoutParams。
     */
    private fun equalizeMenuWidth() {
        val items = listOf(binding.fabStoken, binding.fabUigf, binding.fabFull)
        val spec = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        items.forEach { it.measure(spec, spec) }
        val width = items.maxOf { it.measuredWidth }
        if (width <= 0) return
        items.forEach { item ->
            (item.layoutParams as? LinearLayout.LayoutParams)?.let { lp ->
                lp.width = width
                item.layoutParams = lp
            }
        }
    }

    private fun toggleMenu() {
        if (menuOpen) closeMenu() else openMenu()
    }

    private fun openMenu() {
        if (busy) return
        menuOpen = true
        val scrim = binding.fabScrim
        scrim.animate().cancel()
        scrim.visibility = View.VISIBLE
        scrim.alpha = 0f
        scrim.animate().alpha(1f).setDuration(160).start()
        val menu = binding.fabMenu
        menu.visibility = View.VISIBLE
        menu.alpha = 0f
        menu.translationY = dp(18).toFloat()
        menu.animate().alpha(1f).translationY(0f).setDuration(160).start()
        binding.fabMain.animate().rotation(45f).setDuration(160).start()
    }

    private fun closeMenu() {
        if (!menuOpen) return
        menuOpen = false
        val scrim = binding.fabScrim
        scrim.animate().cancel()
        scrim.animate().alpha(0f).setDuration(120)
            .withEndAction { scrim.visibility = View.GONE }
            .start()
        val menu = binding.fabMenu
        menu.animate().alpha(0f).translationY(dp(18).toFloat()).setDuration(120)
            .withEndAction { menu.visibility = View.GONE }
            .start()
        binding.fabMain.animate().rotation(0f).setDuration(120).start()
    }

    private fun status(text: String) {
        binding.gachaStatus.visibility = View.VISIBLE
        binding.gachaStatus.text = text
    }

    // ---------------- 渲染 ----------------

    private val sHeadlineMedium = com.google.android.material.R.style.TextAppearance_Material3_HeadlineMedium
    private val sTitleMedium = com.google.android.material.R.style.TextAppearance_Material3_TitleMedium
    private val sTitleSmall = com.google.android.material.R.style.TextAppearance_Material3_TitleSmall
    private val sBodyLarge = com.google.android.material.R.style.TextAppearance_Material3_BodyLarge
    private val sBodyMedium = com.google.android.material.R.style.TextAppearance_Material3_BodyMedium
    private val sLabelMedium = com.google.android.material.R.style.TextAppearance_Material3_LabelMedium
    private val sLabelSmall = com.google.android.material.R.style.TextAppearance_Material3_LabelSmall
    private val aOnSurface = com.google.android.material.R.attr.colorOnSurface
    private val aOnSurfaceVariant = com.google.android.material.R.attr.colorOnSurfaceVariant
    private val aSurfaceContainerHigh = com.google.android.material.R.attr.colorSurfaceContainerHigh
    private val aSurfaceContainerHighest = com.google.android.material.R.attr.colorSurfaceContainerHighest

    private fun render() {
        binding.gachaStats.removeAllViews()
        if (records.isEmpty()) {
            binding.gachaTotal.text = getString(R.string.gacha_empty)
            binding.gachaAvg.text = getString(R.string.gacha_empty_hint)
            return
        }
        val pools = GachaPools.pools(records)
        val fiveTotal = pools.sumOf { it.fiveStars.size }
        binding.gachaTotal.text = getString(R.string.gacha_total_fmt, records.size, fiveTotal)
        val gaps = pools.flatMap { pool -> pool.fiveStars.map { it.pity } }
        binding.gachaAvg.text = if (gaps.isEmpty()) "" else getString(R.string.gacha_avg_fmt, gaps.average())
        for (pool in pools) binding.gachaStats.addView(poolCard(pool))
    }

    /** 一个卡池一张卡：标题 + 大抽数 + 距上个五星/四星 + 日期区间 + 统计/比例/预测。 */
    private fun poolCard(pool: GachaPool): View {
        val card = com.google.android.material.card.MaterialCardView(
            this, null, com.google.android.material.R.attr.materialCardViewStyle
        ).apply { setContentPadding(0, 0, 0, 0) }
        card.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(12) }

        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(16))
        }
        box.layoutParams = fill()
        box.addView(poolHeader(pool))
        box.addView(poolCount(pool))
        box.addView(
            txt(
                getString(R.string.gacha_pool_date_fmt, pool.startDate, pool.endDate),
                sLabelMedium, aOnSurfaceVariant
            ), lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, top = 8)
        )

        val statsBody = statsPane(pool)
        val ratioBody = ratioPane(pool).apply { visibility = View.GONE }
        val forecastBody = forecastPane(pool).apply { visibility = View.GONE }
        val tabs = MaterialButtonToggleGroup(this).apply {
            isSingleSelection = true
            isSelectionRequired = true
        }
        val bStats = tabButton(R.string.gacha_tab_stats)
        val bRatio = tabButton(R.string.gacha_tab_ratio)
        val bForecast = tabButton(R.string.gacha_tab_forecast)
        tabs.addView(bStats)
        tabs.addView(bRatio)
        tabs.addView(bForecast)
        tabs.addOnButtonCheckedListener { _, checkedId, isChecked ->
            if (!isChecked) return@addOnButtonCheckedListener
            statsBody.visibility = if (checkedId == bStats.id) View.VISIBLE else View.GONE
            ratioBody.visibility = if (checkedId == bRatio.id) View.VISIBLE else View.GONE
            forecastBody.visibility = if (checkedId == bForecast.id) View.VISIBLE else View.GONE
        }
        bStats.isChecked = true
        box.addView(
            tabs, lp(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT, top = 14)
        )
        box.addView(statsBody)
        box.addView(ratioBody)
        box.addView(forecastBody)
        card.addView(box)
        return card
    }

    private fun poolHeader(pool: GachaPool): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        row.layoutParams = fill()
        row.addView(
            bold(txt(GachaApi.typeName(pool.groupType), sTitleMedium, aOnSurface)),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        // 推断出来的 UP 五星头像：一眼看出这是哪一期
        for (name in pool.upFive.take(3)) {
            val icon = ImageView(this)
            icon.contentDescription = name
            GachaIcons.load(this, name, icon)
            row.addView(icon, lp(dp(30), dp(30), start = 6))
        }
        return row
    }

    private fun poolCount(pool: GachaPool): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.BOTTOM
        }
        row.layoutParams = fill(12)
        row.addView(bold(txt(pool.total.toString(), sHeadlineMedium, aOnSurface)))
        row.addView(
            txt(getString(R.string.gacha_unit_pull), sBodyMedium, aOnSurfaceVariant).apply {
                setPadding(dp(6), 0, 0, dp(3))
            }
        )
        row.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        // 「已垫」只对最新一期有意义：它的下一个未知五星才是这个数字的服务对象
        if (pool.latest) {
            row.addView(pill(getString(R.string.gacha_pill_five_fmt, pool.pity)))
            row.addView(
                pill(getString(R.string.gacha_pill_four_fmt, pool.fourPity)),
                lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, start = 6)
            )
        }
        return row
    }

    private fun statsPane(pool: GachaPool): LinearLayout {
        val pane = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        pane.layoutParams = fill(14)

        val first = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        first.layoutParams = fill()
        first.addView(
            statCell(
                getString(R.string.gacha_stat_avg_five),
                pool.avgPity?.let { getString(R.string.gacha_pull_dec_fmt, it) } ?: "—"
            ), LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        first.addView(
            statCell(
                getString(R.string.gacha_stat_avg_up),
                pool.upAvg?.let { getString(R.string.gacha_pull_dec_fmt, it) } ?: "—"
            ),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(8) }
        )
        pane.addView(first)

        val second = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        second.layoutParams = fill(8)
        second.addView(
            statCell(
                getString(R.string.gacha_stat_worst),
                pool.worst?.let { getString(R.string.gacha_pull_int_fmt, it) } ?: "—"
            ), LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        second.addView(
            statCell(
                getString(R.string.gacha_stat_best),
                pool.best?.let { getString(R.string.gacha_pull_int_fmt, it) } ?: "—"
            ),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(8) }
        )
        pane.addView(second)

        if (pool.fiveStars.isNotEmpty()) {
            pane.addView(
                txt(getString(R.string.gacha_five_title, pool.fiveStars.size), sLabelMedium, aOnSurfaceVariant),
                lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, top = 14)
            )
            for (five in pool.fiveStars.take(60)) pane.addView(fiveRow(five))
        }
        return pane
    }

    private fun forecastPane(pool: GachaPool): LinearLayout {
        val f = pool.forecast
        val pane = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        pane.layoutParams = fill(14)

        val first = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        first.layoutParams = fill()
        first.addView(
            statCell(getString(R.string.gacha_stat_remaining), getString(R.string.gacha_pull_int_fmt, f.remaining)),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        first.addView(
            statCell(getString(R.string.gacha_stat_expected), getString(R.string.gacha_pull_dec_fmt, f.expected)),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(8) }
        )
        pane.addView(first)

        val second = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        second.layoutParams = fill(8)
        second.addView(
            statCell(
                getString(R.string.gacha_stat_within10),
                String.format(java.util.Locale.US, "%.1f%%", f.within10 * 100)
            ),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        second.addView(
            View(this), LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        pane.addView(second)

        val rate = PityModel.rateAt(pool.groupType, pool.pity + 1) * 100
        pane.addView(
            txt(getString(R.string.gacha_pity_note_fmt, pool.pity, rate), sLabelSmall, aOnSurfaceVariant),
            lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, top = 12)
        )
        return pane
    }

    private fun ratioPane(pool: GachaPool): LinearLayout {
        val pane = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        pane.layoutParams = fill(14)
        pane.addView(
            ratioRow(
                getString(R.string.gacha_ratio_five), pool.fiveStars.size, pool.total,
                ContextCompat.getColor(this, R.color.gacha_up)
            )
        )
        pane.addView(
            ratioRow(
                getString(R.string.gacha_ratio_four), pool.fourCount, pool.total,
                ThemeHelper.role(this, com.google.android.material.R.attr.colorPrimary)
            )
        )
        pane.addView(
            ratioRow(
                getString(R.string.gacha_ratio_three), pool.threeCount, pool.total,
                ThemeHelper.role(this, com.google.android.material.R.attr.colorOutlineVariant)
            )
        )
        if (pool.groupType == GachaPools.CHARACTER || pool.groupType == 302) {
            pane.addView(
                ratioRow(
                    getString(R.string.gacha_ratio_up), pool.upCount, pool.fiveStars.size,
                    ContextCompat.getColor(this, R.color.gacha_up)
                )
            )
            pane.addView(
                ratioRow(
                    getString(R.string.gacha_ratio_lost), pool.lostCount, pool.fiveStars.size,
                    ContextCompat.getColor(this, R.color.gacha_lost)
                )
            )
        }
        return pane
    }

    private fun ratioRow(title: String, count: Int, total: Int, color: Int): View {
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        box.layoutParams = fill(10)
        val head = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        head.layoutParams = fill()
        head.addView(
            txt(title, sBodyMedium, aOnSurface),
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        val pct = if (total <= 0) 0.0 else count * 100.0 / total
        head.addView(txt(String.format(java.util.Locale.US, "%d · %.1f%%", count, pct), sLabelMedium, aOnSurfaceVariant))
        box.addView(head)

        // 比例条：两段 weight，前面填色，后面留空轨道
        val bar = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        bar.layoutParams = lp(LinearLayout.LayoutParams.MATCH_PARENT, dp(6), top = 6)
        bar.background = rounded(ThemeHelper.role(this, aSurfaceContainerHighest), 3)
        if (count > 0 && total > 0) {
            bar.addView(View(this).apply { setBackgroundColor(color) }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, count.toFloat()))
            bar.addView(View(this), LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, (total - count).toFloat()))
        }
        box.addView(bar)
        return box
    }

    private fun fiveRow(five: PoolFive): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(8), dp(8), dp(8))
            if (five.hard) background = rounded(ThemeHelper.role(this@GachaActivity, aSurfaceContainerHigh), 14)
        }
        row.layoutParams = fill(4)
        val icon = ImageView(this)
        GachaIcons.load(this, five.record.name, icon)
        row.addView(icon, lp(dp(36), dp(36)))
        val name = five.record.name.ifBlank {
            five.record.itemId.ifBlank { getString(R.string.gacha_unknown_item) }
        }
        row.addView(
            txt(name, sBodyLarge, aOnSurface).apply {
                ellipsize = TextUtils.TruncateAt.END
                maxLines = 1
            },
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) }
        )
        when (five.verdict) {
            FiveVerdict.UP -> row.addView(badge(getString(R.string.gacha_five_up), R.color.gacha_up))
            FiveVerdict.LOST -> row.addView(badge(getString(R.string.gacha_five_lost), R.color.gacha_lost))
            FiveVerdict.NONE -> Unit
        }
        if (five.hard) row.addView(badge(getString(R.string.gacha_five_hard), R.color.gacha_hard))
        row.addView(
            bold(txt(getString(R.string.gacha_pull_int_fmt, five.pity), sTitleSmall, aOnSurface)),
            lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, start = 8)
        )
        return row
    }

    private fun tabButton(textRes: Int): MaterialButton = MaterialButton(
        this, null, com.google.android.material.R.attr.materialButtonOutlinedStyle
    ).apply {
        text = getString(textRes)
        setTextAppearance(sLabelMedium)
        isAllCaps = false
        insetTop = 0
        insetBottom = 0
        minWidth = 0
        layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
    }

    private fun statCell(title: String, value: String): View {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = rounded(ThemeHelper.role(this@GachaActivity, aSurfaceContainerHighest), 14)
        }
        box.addView(txt(title, sLabelSmall, aOnSurfaceVariant))
        box.addView(
            bold(txt(value, sTitleMedium, aOnSurface)).apply { setPadding(0, dp(3), 0, 0) }
        )
        return box
    }

    private fun pill(text: CharSequence): TextView = TextView(this).apply {
        this.text = text
        setTextAppearance(sLabelSmall)
        setTextColor(ThemeHelper.role(this@GachaActivity, aOnSurfaceVariant))
        setPadding(dp(10), dp(4), dp(10), dp(4))
        background = rounded(ThemeHelper.role(this@GachaActivity, aSurfaceContainerHighest), 100)
    }

    private fun badge(text: String, colorRes: Int): TextView {
        val color = ContextCompat.getColor(this, colorRes)
        return TextView(this).apply {
            this.text = text
            setTextAppearance(sLabelSmall)
            setTextColor(color)
            setPadding(dp(6), dp(2), dp(6), dp(2))
            background = rounded((color and 0x00FFFFFF) or (0x2E shl 24), 100)
            layoutParams = lp(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT, start = 6)
        }
    }

    private fun txt(text: CharSequence, style: Int, attr: Int): TextView = TextView(this).apply {
        this.text = text
        setTextAppearance(style)
        setTextColor(ThemeHelper.role(this@GachaActivity, attr))
    }

    private fun bold(view: TextView): TextView = view.apply { setTypeface(typeface, Typeface.BOLD) }

    private fun rounded(color: Int, radiusDp: Int): GradientDrawable = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = dp(radiusDp).toFloat()
        setColor(color)
    }

    private fun lp(width: Int, height: Int, top: Int = 0, start: Int = 0): LinearLayout.LayoutParams =
        LinearLayout.LayoutParams(width, height).apply {
            topMargin = dp(top)
            marginStart = dp(start)
        }

    /** 占满父容器宽度：表格/记录行必须显式撑满，否则 weight 分不到宽度、内容会挤成一列。 */
    private fun fill(top: Int = 0): LinearLayout.LayoutParams =
        LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(top) }

    private fun dp(v: Int): Int = (resources.displayMetrics.density * v).toInt()

    // ---------------- 导入：SToken（增量 / 全量） ----------------

    private fun refresh(incremental: Boolean) {
        if (busy) return
        val uid = store.roleUid()
        val region = store.roleRegion()
        if (uid.isNullOrBlank() || region.isNullOrBlank()) {
            status(getString(R.string.gacha_import_fail, "还没取到角色信息，请先回首页刷新一次"))
            return
        }
        val cookie = store.stokenCookieStr()
        if (cookie.isBlank()) {
            askStoken { raw ->
                val cookie = buildCookie(raw, uid)
                if (cookie == null) {
                    status(getString(R.string.gacha_stoken_paste_fail))
                } else {
                    refreshWithCookie(cookie, uid, region, incremental)
                }
            }
            return
        }
        refreshWithCookie(cookie, uid, region, incremental)
    }

    /** App 里没有登录态时，让用户贴一段 SToken Cookie。 */
    private fun askStoken(onDone: (String) -> Unit) {
        val input = EditText(this).apply {
            hint = getString(R.string.gacha_stoken_paste_hint)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
            setSingleLine(false)
            minLines = 2
        }
        val wrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(8), dp(24), 0)
            addView(input)
        }
        AlertDialog.Builder(this)
            .setTitle(R.string.gacha_stoken_paste_title)
            .setView(wrap)
            .setPositiveButton(android.R.string.ok) { _, _ ->
                onDone(input.text?.toString().orEmpty().trim())
            }
            .setNegativeButton(android.R.string.cancel, null)
            .show()
    }

    /**
     * 把粘贴内容整理成 `stoken=..; stuid=..; mid=..`。
     * 支持整段 Cookie（胡桃同款：stuid 退化 ltuid_v2 / account_id_v2，mid 退化 ltmid_v2 / account_mid_v2）、
     * `stoken=xxx` 单段，以及裸 token。
     */
    private fun buildCookie(raw: String, uid: String): String? {
        if (raw.isBlank()) return null
        val pairs = HashMap<String, String>()
        for (part in raw.split(';', '\n', '\r')) {
            val seg = part.trim()
            val eq = seg.indexOf('=')
            if (eq > 0) pairs[seg.substring(0, eq).trim()] = seg.substring(eq + 1).trim()
        }
        val bare = raw.trim().takeIf { !it.contains('=') && !it.contains(';') }
        val token = pairs["stoken"] ?: bare ?: return null
        if (token.isBlank()) return null
        val stuid = pairs["stuid"] ?: pairs["ltuid_v2"] ?: pairs["account_id_v2"] ?: uid
        val mid = pairs["mid"] ?: pairs["ltmid_v2"] ?: pairs["account_mid_v2"] ?: stuid
        return "stoken=$token; stuid=$stuid; mid=$mid"
    }

    private fun refreshWithCookie(cookie: String, uid: String, region: String, incremental: Boolean) {
        busy = true
        binding.fabMain.isEnabled = false
        status(
            getString(
                if (incremental) R.string.gacha_incr_start else R.string.gacha_full_start
            )
        )
        val known = if (incremental) records.map { it.id }.toSet() else emptySet()
        lifecycleScope.launch {
            val key = GachaApi.requestAuthKey(cookie, store.deviceId(), store.deviceFp(), uid, region)
            if (key == null) {
                finishBusy()
                status(getString(R.string.gacha_import_fail, "换取 authkey 失败（SToken 失效或该账号不支持）"))
                return@launch
            }
            val (list, error) = GachaApi.fetch(key, incremental, known) { p: GachaProgress ->
                runOnUiThread {
                    status(getString(R.string.gacha_progress_fmt, p.poolName, p.page, p.totalFetched))
                }
            }
            finishBusy()
            val reason = when (error) {
                GachaApi.RATE_LIMITED -> getString(R.string.gacha_too_frequent)
                GachaApi.AUTH_EXPIRED -> getString(R.string.gacha_auth_expired)
                else -> error
            }
            if (list.isEmpty() && reason != null) {
                status(getString(R.string.gacha_import_fail, reason))
                return@launch
            }
            records = GachaStore.merge(records, list)
            GachaStore.save(this@GachaActivity, records)
            render()
            status(getString(R.string.gacha_imported, list.size) + (reason?.let { " · $it" } ?: ""))
        }
    }

    private fun finishBusy() {
        busy = false
        binding.fabMain.isEnabled = true
    }

    // ---------------- 导入：UIGF ----------------

    private fun importUigf(uri: Uri) {
        lifecycleScope.launch {
            val text = withContext(Dispatchers.IO) {
                runCatching {
                    contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
                }.getOrNull()
            }
            if (text.isNullOrBlank()) {
                status(getString(R.string.gacha_import_fail, "读不到文件内容"))
                return@launch
            }
            val parsed = withContext(Dispatchers.IO) { GachaStore.parseUigf(text) }
            if (parsed.error != null && parsed.records.isEmpty()) {
                status(getString(R.string.gacha_import_fail, parsed.error))
                return@launch
            }
            records = GachaStore.merge(records, parsed.records)
            GachaStore.save(this@GachaActivity, records)
            render()
            status(
                getString(R.string.gacha_imported, parsed.records.size) +
                    (parsed.error?.let { " · $it" } ?: "")
            )
        }
    }

    // ---------------- 导出：UIGF ----------------

    private fun exportUigf(uri: Uri) {
        lifecycleScope.launch {
            val snapshot = records.toList()
            val written: Int = withContext(Dispatchers.IO) {
                runCatching {
                    val text = GachaStore.buildUigf(snapshot, System.currentTimeMillis() / 1000)
                    val bytes = text.toByteArray(Charsets.UTF_8)
                    contentResolver.openOutputStream(uri, "wt")?.use { os ->
                        os.write(bytes)
                        bytes.size
                    } ?: -1
                }.getOrElse { -1 }
            }
            status(
                if (written >= 0) getString(R.string.gacha_exported, snapshot.size)
                else getString(R.string.gacha_export_fail, "写不进选中的位置")
            )
        }
    }
}