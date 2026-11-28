// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.content.pm.ActivityInfo
import android.graphics.Color
import androidx.appcompat.app.AppCompatActivity
import com.traveler.miyou.R
import com.traveler.miyou.net.BackgroundEngine
import com.google.android.material.color.DynamicColors
import com.traveler.miyou.store.SettingsStore

object ThemeHelper {

    /** themeAccent 的「跟随壁纸」档：Android 12+ 用动态取色，更低版本回落 Blue 色板。 */
    const val ACCENT_AUTO = SettingsStore.ACCENT_AUTO

    /** 设置页色点用的 6 套预览色（= 各色板的 M3 primary，深浅色自动切换）。 */
    val accentSwatchColors = intArrayOf(
        R.color.m3_blue_primary,
        R.color.m3_teal_primary,
        R.color.m3_purple_primary,
        R.color.m3_rose_primary,
        R.color.m3_orange_primary,
        R.color.m3_green_primary
    )

    /** 取当前主题的 M3 角色色：代码里动态着色一律走这里，别再直引固定色值。 */
    fun role(activity: AppCompatActivity, attr: Int): Int =
        com.google.android.material.color.MaterialColors.getColor(activity.window.decorView, attr)

    val accentOverlays = intArrayOf(
        R.style.ThemeOverlay_TravelerNote_Blue,
        R.style.ThemeOverlay_TravelerNote_Teal,
        R.style.ThemeOverlay_TravelerNote_Purple,
        R.style.ThemeOverlay_TravelerNote_Rose,
        R.style.ThemeOverlay_TravelerNote_Orange,
        R.style.ThemeOverlay_TravelerNote_Green
    )

    /**
     * 套强调色（必须早于 setContentView）：
     *
     * 「跟随壁纸」档走 Material You 动态取色，取不到（Android 11 及以下、或厂商裁剪）就回落 Blue；
     * 其余 6 档用生成好的全角色 ThemeOverlay（见 res/values/themes_accents.xml）。
     * 材质（磨砂/亚克力）由下面的 Glass overlay 把承载面换成半透明，卡片是 M3 容器色，
     * 只换角色不改组件，组件自身的不透明度与新角色无缝接上。
     */
    fun apply(activity: AppCompatActivity) {
        val settings = SettingsStore(activity)
        val index = settings.themeAccent
        if (index == ACCENT_AUTO) {
            if (DynamicColors.isDynamicColorAvailable()) {
                DynamicColors.applyToActivityIfAvailable(activity)
            } else {
                activity.theme.applyStyle(accentOverlays[0], true)
            }
        } else {
            activity.theme.applyStyle(accentOverlays.getOrElse(index) { accentOverlays[0] }, true)
        }

        // 背景材质：把 surface 系角色换成半透明，壁纸才透得出来（主题叠加只能加不能撤，
        // 所以从「无材质」切到「有材质」需要重建 Activity，见 SettingsActivity 的 restartApp）。
        if (settings.bgEffect > 0) {
            activity.theme.applyStyle(R.style.ThemeOverlay_TravelerNote_Glass, true)
        }

        // 非手机设备（平板等）固定竖屏，避免横屏平铺
        if (activity.resources.getBoolean(R.bool.is_tablet)) {
            activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }

    /**
     * 顶栏自适应（需要 setContentView 之后调用）：
     *
     * 按**顶栏那一条背后的实际明暗**决定标题/图标用深色还是浅色，并配上同向的渐变遮罩。
     * 以前右上角设置图标是矢量里写死的白色、标题跟主题走，于是"浅色壁纸 + 浅色主题"下
     * 图标完全看不见；现在浅背景给深色图标 + 白雾遮罩，深背景给白色图标 + 黑雾遮罩。
     *
     * 无背景图时按主题明暗兜底（此时底色是主题色纯色，不会再有纯白/黑底问题）。
     */
    fun applyToolbarContent(activity: AppCompatActivity) {
        val settings = SettingsStore(activity)
        // 只有**这个窗口上真的贴了图片背景**才按壁纸明暗选色。
        // 设置页之类可能还没（或不会）贴壁纸，只看设置项会得到"深色页面 + 白雾顶栏"的错配。
        val hasImage = settings.backgroundSource > 0 &&
            activity.window?.decorView?.background is android.graphics.drawable.BitmapDrawable
        val onDark = if (hasImage) {
            BackgroundEngine.toolbarOnDark ?: BackgroundEngine.isNight(activity)
        } else {
            BackgroundEngine.isNight(activity)
        }
        val content = if (onDark) Color.WHITE
        else role(activity, com.google.android.material.R.attr.colorOnSurface)

        // 状态栏/导航栏图标也跟着换向：深色壁纸 + 浅色主题时，深色图标压在黑雾上同样看不见
        runCatching {
            val controller = androidx.core.view.WindowCompat.getInsetsController(
                activity.window, activity.window.decorView
            )
            controller.isAppearanceLightStatusBars = !onDark
            controller.isAppearanceLightNavigationBars = !onDark
        }

        val toolbar = activity.findViewById<androidx.appcompat.widget.Toolbar>(R.id.toolbar)
        if (toolbar != null) {
            toolbar.setTitleTextColor(content)
            toolbar.navigationIcon?.mutate()?.setTint(content)
            for (i in 0 until toolbar.menu.size()) {
                toolbar.menu.getItem(i).icon?.mutate()?.setTint(content)
            }
            if (hasImage) {
                toolbar.setBackgroundResource(
                    if (onDark) R.drawable.toolbar_scrim_dark else R.drawable.toolbar_scrim
                )
                activity.window.statusBarColor =
                    activity.getColor(if (onDark) R.color.scrim_status_bar_dark else R.color.scrim_status_bar)
            } else {
                toolbar.background = null
                activity.window.statusBarColor = Color.TRANSPARENT
            }
        }
    }
}
