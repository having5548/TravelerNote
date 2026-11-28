// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.net.Uri
import android.os.Bundle
import android.text.InputType
import android.view.MotionEvent
import android.view.View
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.traveler.miyou.R
import com.traveler.miyou.databinding.ActivityGachaBinding
import com.traveler.miyou.net.GachaApi
import com.traveler.miyou.net.GachaProgress
import com.traveler.miyou.net.GachaRecord
import com.traveler.miyou.store.CookieStore
import com.traveler.miyou.store.FiveVerdict
import com.traveler.miyou.store.GachaStore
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

    private fun render() {
        binding.gachaStats.removeAllViews()
        if (records.isEmpty()) {
            binding.gachaTotal.text = getString(R.string.gacha_empty)
            binding.gachaAvg.text = getString(R.string.gacha_empty_hint)
            return
        }
        val stats = GachaStore.compute(records)
        binding.gachaTotal.text = getString(R.string.gacha_total_fmt, stats.total, stats.fiveStarCount)
        val avg = stats.averagePity
        binding.gachaAvg.text = if (avg == null) "" else getString(R.string.gacha_avg_fmt, avg)

        for (bucket in stats.buckets) {
            val card = com.google.android.material.card.MaterialCardView(
                this, null, com.google.android.material.R.attr.materialCardViewStyle
            ).apply { setContentPadding(0, 0, 0, 0) }
            val params = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
            params.topMargin = dp(10)
            card.layoutParams = params
            val box = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(16), dp(14), dp(16), dp(14))
            }
            box.addView(
                TextView(this).apply {
                    text = getString(
                        R.string.gacha_bucket_fmt,
                        GachaApi.typeName(bucket.type),
                        bucket.total
                    )
                    setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_TitleMedium)
                }
            )
            if (bucket.pity > 0) {
                box.addView(
                    TextView(this).apply {
                        text = getString(R.string.gacha_pity_fmt, bucket.pity)
                        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodySmall)
                        setTextColor(
                            ThemeHelper.role(
                                this@GachaActivity,
                                com.google.android.material.R.attr.colorOnSurfaceVariant
                            )
                        )
                        setPadding(0, dp(2), 0, 0)
                    }
                )
            }
            // 还要多少抽：距硬保底 + 期望 + 10 抽内出金概率
            val f = bucket.forecast
            box.addView(
                TextView(this).apply {
                    text = getString(
                        R.string.gacha_forecast_fmt,
                        f.remaining,
                        f.expected,
                        f.within10 * 100
                    )
                    setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodySmall)
                    setTextColor(
                        ThemeHelper.role(
                            this@GachaActivity,
                            com.google.android.material.R.attr.colorOnSurfaceVariant
                        )
                    )
                    setPadding(0, dp(6), 0, 0)
                }
            )
            // 五星明细：名称缺失时显示「未知物品」+ item_id，绝不因为没数据崩
            for (entry in bucket.fiveStars.takeLast(12).reversed()) {
                val name = entry.record.name.ifBlank {
                    entry.record.itemId.ifBlank { getString(R.string.gacha_unknown_item) }
                }
                val tail = buildString {
                    when (entry.verdict) {
                        FiveVerdict.LOST -> append(" · ").append(getString(R.string.gacha_five_lost))
                        FiveVerdict.UP -> append(" · ").append(getString(R.string.gacha_five_up))
                        FiveVerdict.NONE -> Unit
                    }
                    if (entry.hard) append(" · ").append(getString(R.string.gacha_five_hard))
                }
                box.addView(
                    TextView(this).apply {
                        text = getString(R.string.gacha_five_line, name, entry.pity) + tail
                        setTextAppearance(com.google.android.material.R.style.TextAppearance_Material3_BodySmall)
                        setTextColor(
                            ThemeHelper.role(this@GachaActivity, com.google.android.material.R.attr.colorOnSurfaceVariant)
                        )
                        setPadding(0, dp(4), 0, 0)
                    }
                )
            }
            card.addView(box)
            binding.gachaStats.addView(card)
        }
    }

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
}