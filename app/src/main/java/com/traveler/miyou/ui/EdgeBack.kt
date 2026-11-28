// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.app.Activity
import android.view.MotionEvent
import kotlin.math.abs

/**
 * 从左边缘起手的右滑 = 返回上一级。
 *
 * 只认屏幕左边缘 [EDGE_DP] 以内起手、横向位移超过 [THRESHOLD_DP] 且以横向为主的滑动，
 * 这样不会和列表纵向滚动、滑块、网页横滑打架。
 * 主界面有自己的一整套页面栈，所以只在独立的二级 Activity（设置、祈愿分析）里用它。
 */
class EdgeBack(
    private val activity: Activity,
    private val onBack: () -> Unit
) {

    private val density: Float = activity.resources.displayMetrics.density

    private var downX = 0f
    private var downY = 0f
    private var tracking = false
    private var fired = false

    /** 处理一次触摸事件；返回 true 表示这次手势已被消费（调用方不要再往下发）。 */
    fun onTouch(ev: MotionEvent): Boolean {
        when (ev.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = ev.x
                downY = ev.y
                tracking = ev.x <= EDGE_DP * density
                fired = false
            }

            MotionEvent.ACTION_MOVE -> {
                if (tracking && !fired) {
                    val dx = ev.x - downX
                    val dy = abs(ev.y - downY)
                    if (dx > THRESHOLD_DP * density && dy < dx) {
                        fired = true
                        tracking = false
                        onBack()
                        return true
                    }
                }
            }

            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> tracking = false
        }
        return false
    }

    private companion object {
        const val EDGE_DP = 28f
        const val THRESHOLD_DP = 64f
    }
}
