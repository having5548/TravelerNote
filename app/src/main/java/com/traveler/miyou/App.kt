// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou

import android.app.Application
import androidx.appcompat.app.AppCompatDelegate
import com.traveler.miyou.store.SettingsStore

/**
 * 应用入口：**只做一件事** —— 在第一个界面创建之前把暗夜模式定下来。
 *
 * 必须放在 Application 而不是 Activity 里，否则页面会先按系统主题画一遍再闪一下。
 */
class App : Application() {

    override fun onCreate() {
        super.onCreate()
        applyNightMode(SettingsStore(this).nightMode)
    }

    companion object {
        /** 0 跟随系统 / 1 浅色 / 2 深色。 */
        fun nightModeValue(mode: Int): Int = when (mode) {
            1 -> AppCompatDelegate.MODE_NIGHT_NO
            2 -> AppCompatDelegate.MODE_NIGHT_YES
            else -> AppCompatDelegate.MODE_NIGHT_FOLLOW_SYSTEM
        }

        fun applyNightMode(mode: Int) {
            runCatching { AppCompatDelegate.setDefaultNightMode(nightModeValue(mode)) }
        }
    }
}
