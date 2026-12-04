// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.view.MotionEvent
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.google.android.material.color.DynamicColors
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.traveler.miyou.R
import com.traveler.miyou.databinding.ActivitySettingsBinding
import com.traveler.miyou.net.BackgroundEngine
import com.traveler.miyou.store.AccountRefresher
import com.traveler.miyou.store.AccountStore
import com.traveler.miyou.store.CookieStore
import com.traveler.miyou.store.SettingsStore
import kotlinx.coroutines.launch

class SettingsActivity : AppCompatActivity() {

    /** 左边缘右滑返回上一级（和主界面同一套手感）。 */
    private val edgeBack by lazy {
        EdgeBack(this) { onBackPressedDispatcher.onBackPressed() }
    }

    private lateinit var binding: ActivitySettingsBinding
    private lateinit var settings: SettingsStore
    private lateinit var accounts: AccountStore

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (edgeBack.onTouch(ev)) return true
        return super.dispatchTouchEvent(ev)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ThemeHelper.apply(this)
        binding = ActivitySettingsBinding.inflate(layoutInflater)
        setContentView(binding.root)


        WindowCompat.setDecorFitsSystemWindows(window, false)
        ViewCompat.setOnApplyWindowInsetsListener(binding.root) { v, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
            v.setPadding(v.paddingLeft, bars.top, v.paddingRight, bars.bottom)
            insets
        }

        settings = SettingsStore(this)
        accounts = AccountStore(this)

        setupAccounts()
        buildThemeRow()
        setupNightMode()
        setupBackground()
        setupBackgroundEffect()
        // 手表同步入口已从设置页删除（同步开关在「手表同步」页签里）
        // 设置页也应用同一份背景与材质，避免只有主界面"全屏"、进来就断掉；
        // 背景就绪后按它的明暗给工具栏（返回箭头/标题）选对比色
        BackgroundEngine.apply(this) { ThemeHelper.applyToolbarContent(this) }
        ThemeHelper.applyToolbarContent(this)

        binding.toolbar.setNavigationOnClickListener { finish() }

        binding.seamlessSwitch.isChecked = settings.seamlessCaptcha
        binding.apiInput.setText(settings.captchaApi)
        binding.userkeyInput.setText(settings.captchaUserkey)
        updateCaptchaFieldsVisibility()

        binding.seamlessSwitch.setOnCheckedChangeListener { _, checked ->
            settings.seamlessCaptcha = checked
            updateCaptchaFieldsVisibility()
            // 开启后立刻校验配置，避免"开关打开但实际什么都没配"
            if (checked) validateCaptchaConfig() else clearCaptchaErrors()
        }
        binding.apiInput.setOnFocusChangeListener { _, hasFocus ->
            if (!hasFocus) persistCaptchaApi()
        }
        binding.userkeyInput.setOnFocusChangeListener { _, hasFocus ->
            if (!hasFocus) settings.captchaUserkey = binding.userkeyInput.text?.toString()?.trim() ?: ""
        }

        // 版本号运行时读取，避免字符串资源忘记跟着版本走
        binding.versionValue.text = runCatching {
            packageManager.getPackageInfo(packageName, 0).versionName ?: ""
        }.getOrDefault("")

        binding.disclaimerRow.setOnClickListener {
            startActivity(Intent(this, OnboardingActivity::class.java).putExtra(OnboardingActivity.EXTRA_REVIEW, true))
        }

        binding.githubRow.setOnClickListener {
            runCatching {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/having5548")))
            }
        }

        setupClearCache()
    }

    // ---------------- 清除缓存 ----------------

    /** 缓存目录：图片缓存 cacheDir/img + 崩溃快照 last_crash.txt。 */
    private fun cacheDirs(): List<java.io.File> = listOf(
        java.io.File(cacheDir, "img"),
        java.io.File(cacheDir, "last_crash.txt")
    )

    private fun cacheSize(): Long = cacheDirs().sumOf { it.walkTopDown().filter { f -> f.isFile }.sumOf { f -> f.length() } }

    private fun setupClearCache() {
        renderCacheSize()
        binding.clearCacheRow.setOnClickListener {
            MaterialAlertDialogBuilder(this)
                .setTitle(R.string.settings_clear_cache)
                .setMessage(getString(R.string.settings_clear_cache))
                .setPositiveButton(android.R.string.ok) { _, _ ->
                    lifecycleScope.launch {
                        val freed = cacheSize()
                        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                            cacheDirs().forEach { dir ->
                                if (dir.isDirectory) dir.deleteRecursively() else dir.delete()
                            }
                        }
                        renderCacheSize()
                        android.widget.Toast.makeText(
                            this@SettingsActivity,
                            if (freed > 0) getString(R.string.cache_cleared_fmt, humanSize(freed))
                            else getString(R.string.cache_empty),
                            android.widget.Toast.LENGTH_SHORT
                        ).show()
                    }
                }
                .setNegativeButton(android.R.string.cancel, null)
                .show()
        }
    }

    private fun renderCacheSize() {
        binding.clearCacheSize.text = runCatching { humanSize(cacheSize()) }.getOrDefault("")
    }

    private fun humanSize(bytes: Long): String = when {
        bytes >= 1 shl 20 -> "%.1f MB".format(bytes / 1048576.0)
        bytes >= 1 shl 10 -> "%.1f KB".format(bytes / 1024.0)
        else -> "$bytes B"
    }

    // ---------------- 账户（多账号） ----------------

    private fun setupAccounts() {
        renderAccounts()

        binding.accountRefreshBtn.setOnClickListener {
            binding.accountRefreshBtn.isEnabled = false
            lifecycleScope.launch {
                val count = AccountRefresher.refreshAll(this@SettingsActivity)
                binding.accountRefreshBtn.isEnabled = true
                renderAccounts()
                MaterialAlertDialogBuilder(this@SettingsActivity)
                    .setTitle(R.string.account_refresh)
                    .setMessage(getString(R.string.account_refresh_done, count))
                    .setPositiveButton(R.string.close, null)
                    .show()
            }
        }

        binding.accountAddBtn.setOnClickListener {
            startActivity(
                Intent(this, LoginActivity::class.java)
                    .putExtra(LoginActivity.EXTRA_ADD_ACCOUNT, true)
            )
        }

        binding.logoutBtn.setOnClickListener { confirmLogout() }
    }

    private fun renderAccounts() {
        val active = accounts.activeId()
        binding.accountActive.text =
            if (active.isNullOrBlank()) getString(R.string.account_none) else accounts.label(active)

        binding.accountList.removeAllViews()
        accounts.ids().forEach { id ->
            val row = layoutInflater.inflate(R.layout.item_account, binding.accountList, false)
            row.findViewById<TextView>(R.id.accountLabel).text = accounts.label(id)
            row.findViewById<TextView>(R.id.accountState).text = when {
                !accounts.hasCredential(id) -> getString(R.string.account_no_credential)
                id == active -> getString(R.string.account_active)
                else -> ""
            }
            row.setOnClickListener {
                if (id != active) {
                    accounts.setActive(id)
                    // 账号变了，所有页面都要重新读凭证：重启应用最稳妥
                    restartApp()
                }
            }
            row.findViewById<TextView>(R.id.accountDelete).setOnClickListener {
                MaterialAlertDialogBuilder(this)
                    .setTitle(R.string.account_delete)
                    .setMessage(getString(R.string.account_delete_confirm, accounts.label(id)))
                    .setPositiveButton(R.string.confirm) { _, _ ->
                        val wasActive = id == active
                        accounts.remove(id)
                        if (wasActive && accounts.activeId().isNullOrBlank()) {
                            startActivity(Intent(this, LoginActivity::class.java))
                            finishAffinity()
                        } else {
                            renderAccounts()
                        }
                    }
                    .setNegativeButton(R.string.cancel, null)
                    .show()
            }
            binding.accountList.addView(row)
        }
    }

    private fun confirmLogout() {
        val active = accounts.activeId()
        if (active.isNullOrBlank()) return
        MaterialAlertDialogBuilder(this)
            .setTitle(R.string.logout_active)
            .setMessage(getString(R.string.logout_confirm, accounts.label(active)))
            .setPositiveButton(R.string.confirm) { _, _ ->
                CookieStore(applicationContext, active).clear()
                accounts.remove(active)
                val next = accounts.ids().firstOrNull { accounts.hasCredential(it) }
                if (next == null) {
                    startActivity(Intent(this, LoginActivity::class.java))
                    finishAffinity()
                } else {
                    accounts.setActive(next)
                    restartApp()
                }
            }
            .setNegativeButton(R.string.cancel, null)
            .show()
    }

    // ---------------- 背景 ----------------

    private fun setupBackground() {
        val radios = intArrayOf(
            binding.bg0.id, binding.bg1.id, binding.bg2.id
        )
        binding.bgGroup.check(radios.getOrElse(settings.backgroundSource) { radios[0] })
        binding.bgGroup.setOnCheckedChangeListener { _, checkedId ->
            val index = radios.indexOfFirst { it == checkedId }
            if (index >= 0 && settings.backgroundSource != index) {
                settings.backgroundSource = index
                // 作废该来源旧缓存，返回主界面时立即拉新图（实时生效）
                BackgroundEngine.invalidate(this, index)
                // 当前这一页也立刻跟着变，不用退出去才看到效果
                BackgroundEngine.apply(this) { ThemeHelper.applyToolbarContent(this) }
            }
        }
    }

    /**
     * 背景材质：磨砂 / 亚克力二选一，且两种材质各有自己的程度滑杆
     * （互不影响，切回另一种时保留上次调好的程度）。
     */
    private fun setupBackgroundEffect() {
        val radios = intArrayOf(binding.effect0.id, binding.effect1.id, binding.effect2.id)
        val max = BackgroundEngine.MAX_LEVEL.toFloat()

        binding.effectGroup.check(radios.getOrElse(settings.bgEffect) { radios[0] })
        binding.frostSlider.valueTo = max
        binding.acrylicSlider.valueTo = max
        binding.frostSlider.value = settings.frostLevel.toFloat().coerceIn(0f, max)
        binding.acrylicSlider.value = settings.acrylicLevel.toFloat().coerceIn(0f, max)
        updateEffectVisibility()

        binding.effectGroup.setOnCheckedChangeListener { _, checkedId ->
            val index = radios.indexOfFirst { it == checkedId }
            if (index >= 0 && settings.bgEffect != index) {
                val hadGlass = settings.bgEffect > 0
                settings.bgEffect = index
                updateEffectVisibility()
                // 材质开关会切换 surface 是否半透明，而主题叠加只能加不能撤 ——
                // 跨过"无材质 ↔ 有材质"这条线时重建一次，省得用户以为没生效
                if (hadGlass != (index > 0)) restartApp()
            }
        }
        binding.frostSlider.addOnChangeListener { _, value, fromUser ->
            if (fromUser) settings.frostLevel = value.toInt()
        }
        binding.acrylicSlider.addOnChangeListener { _, value, fromUser ->
            if (fromUser) settings.acrylicLevel = value.toInt()
        }
    }

    private fun updateEffectVisibility() {
        binding.frostSlider.visibility = if (settings.bgEffect == 1) View.VISIBLE else View.GONE
        binding.acrylicSlider.visibility = if (settings.bgEffect == 2) View.VISIBLE else View.GONE
    }

    private fun updateCaptchaFieldsVisibility() {
        val visible = if (settings.seamlessCaptcha) View.VISIBLE else View.GONE
        binding.apiLayout.visibility = visible
        binding.userkeyLayout.visibility = visible
    }


    /** 暗夜模式：跟随系统 / 浅色 / 深色。切换后由 AppCompatDelegate 重建界面，立即生效。 */
    private fun setupNightMode() {
        val radios = intArrayOf(R.id.night0, R.id.night1, R.id.night2)
        binding.nightGroup.check(radios.getOrElse(settings.nightMode) { radios[0] })
        binding.nightGroup.setOnCheckedChangeListener { _, checkedId ->
            val index = radios.indexOfFirst { it == checkedId }
            if (index < 0 || settings.nightMode == index) return@setOnCheckedChangeListener
            settings.nightMode = index
            com.traveler.miyou.App.applyNightMode(index)
        }
    }

    /** 强调色：6 套 M3 色板 + 「跟随壁纸」（仅在系统支持动态取色时出现）。 */
    private fun buildThemeRow() {
        val selected = settings.themeAccent
        if (DynamicColors.isDynamicColorAvailable()) {
            addAccentDot(ThemeHelper.ACCENT_AUTO, selected)
        }
        repeat(SettingsStore.ACCENT_COUNT) { index -> addAccentDot(index, selected) }
    }

    private fun addAccentDot(index: Int, selected: Int) {
        val size = dp(32)
        val dot = FrameLayout(this)
        dot.layoutParams = android.widget.LinearLayout.LayoutParams(size, size).apply {
            marginEnd = dp(8)
        }
        dot.background = if (index == ThemeHelper.ACCENT_AUTO) {
            AccentWheelDrawable(ThemeHelper.accentSwatchColors.map { getColor(it) }.toIntArray())
        } else {
            GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(getColor(ThemeHelper.accentSwatchColors[index]))
            }
        }
        if (index == selected) {
            dot.addView(TextView(this).apply {
                text = "✓"
                setTextColor(Color.WHITE)
                setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 16f)
                gravity = Gravity.CENTER
            }, FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            ))
        }
        dot.contentDescription = if (index == ThemeHelper.ACCENT_AUTO) {
            getString(R.string.settings_accent_auto)
        } else {
            getString(R.string.settings_accent_fmt, index + 1)
        }
        dot.setOnClickListener {
            if (settings.themeAccent != index) {
                settings.themeAccent = index
                restartApp()
            }
        }
        binding.themeRow.addView(dot)
    }

    /** 「跟随壁纸」色点：把 6 套色板拼成的圆形色轮，表示颜色由系统壁纸决定。 */
    private class AccentWheelDrawable(private val colors: IntArray) : android.graphics.drawable.Drawable() {
        private val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        override fun draw(canvas: android.graphics.Canvas) {
            val r = bounds.width() / 2f
            paint.shader = android.graphics.SweepGradient(
                bounds.centerX().toFloat(), bounds.centerY().toFloat(),
                colors + colors[0], null
            )
            canvas.drawCircle(bounds.centerX().toFloat(), bounds.centerY().toFloat(), r, paint)
        }
        override fun setAlpha(alpha: Int) { paint.alpha = alpha }
        override fun setColorFilter(cf: android.graphics.ColorFilter?) { paint.colorFilter = cf }
        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = android.graphics.PixelFormat.TRANSLUCENT
    }

    /** 切换主题/账号后强制重启应用以完整刷新。 */
    private fun restartApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        )
        finishAffinity()
        startActivity(intent)
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    override fun onPause() {
        super.onPause()
        persistCaptchaApi()
        settings.captchaUserkey = binding.userkeyInput.text?.toString()?.trim() ?: ""
    }

    /** 保存打码接口地址：只接受空值或 https 地址（明文流量已被 Manifest 全局禁用）。 */
    private fun persistCaptchaApi() {
        if (!validateCaptchaConfig()) return
        settings.captchaApi = binding.apiInput.text?.toString()?.trim() ?: ""
    }

    /** 校验打码配置；开关打开时要求两项都填写。返回配置是否可用。 */
    private fun validateCaptchaConfig(): Boolean {
        val api = binding.apiInput.text?.toString()?.trim() ?: ""
        val userkey = binding.userkeyInput.text?.toString()?.trim() ?: ""
        val requireAll = settings.seamlessCaptcha
        val apiError = when {
            api.isNotEmpty() && !api.startsWith("https://", ignoreCase = true) ->
                getString(R.string.captcha_api_https_required)
            requireAll && api.isEmpty() -> getString(R.string.captcha_api_required)
            else -> null
        }
        binding.apiLayout.error = apiError
        binding.userkeyLayout.error =
            if (requireAll && userkey.isEmpty()) getString(R.string.captcha_userkey_required) else null
        return apiError == null
    }

    private fun clearCaptchaErrors() {
        binding.apiLayout.error = null
        binding.userkeyLayout.error = null
    }
}
