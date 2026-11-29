// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.store

import com.traveler.miyou.net.GachaRecord

/**
 * 出金概率与保底模型（社区通行数值，与游戏一致）：
 * - 角色池（100 / 200 / 301 / 400 / 500）：基础 0.6%，第 74 抽起每抽 +6%，第 90 抽必出；
 * - 武器池（302）：基础 0.7%，第 63 抽起每抽 +7%，第 80 抽必出。
 * 概率只用来回答「还要等多久」，不参与任何记录筛选。
 */
object PityModel {

    fun hardPity(type: Int): Int = if (type == 302) 80 else 90

    private fun baseRate(type: Int): Double = if (type == 302) 0.007 else 0.006

    private fun softStart(type: Int): Int = if (type == 302) 63 else 74

    private fun step(type: Int): Double = if (type == 302) 0.07 else 0.06

    /** 第 n 抽出金的概率（n 从 1 数起，包含已经垫掉的抽数）。 */
    fun rateAt(type: Int, n: Int): Double {
        if (n >= hardPity(type)) return 1.0
        val base = baseRate(type)
        val soft = softStart(type)
        if (n < soft) return base
        return (base + step(type) * (n - soft + 1)).coerceAtMost(1.0)
    }

    /** 以当前垫抽为前提，算「还要多少抽」的分布。 */
    fun forecast(type: Int, pity: Int): ForecastResult {
        val own = pity.coerceAtLeast(0)
        val remaining = (hardPity(type) - own).coerceAtLeast(0)
        var survival = 1.0
        var expected = 0.0
        var within10 = 0.0
        for (t in 1..remaining) {
            val hit = survival * rateAt(type, own + t)
            expected += hit * t
            if (t <= 10) within10 += hit
            survival -= hit
            if (survival <= 1e-9) break
        }
        return ForecastResult(remaining, expected, within10)
    }
}

data class ForecastResult(
    /** 距离硬保底还剩多少抽。 */
    val remaining: Int,
    /** 期望还要多少抽才出金。 */
    val expected: Double,
    /** 接下来 10 抽内出金的概率（0..1）。 */
    val within10: Double
)

/** 五星是活动 UP，还是歪到了常驻。判定不了（常驻 / 集录 / 新手池、名字缺失）就是 NONE。 */
enum class FiveVerdict { UP, LOST, NONE }

object StandardFive {

    /** 常驻祈愿里的五星角色。 */
    private val CHARACTERS = setOf(
        "迪卢克", "琴", "莫娜", "七七", "刻晴", "提纳里", "迪希雅", "梦见月瑞希"
    )

    /** 常驻祈愿里的五星武器。 */
    private val WEAPONS = setOf(
        "天空之刃", "天空之傲", "天空之卷", "天空之翼", "天空之脊",
        "阿莫斯之弓", "狼的末路", "风鹰剑", "四风原典", "和璞鸢"
    )

    /** 某个池子的常驻五星名单：判「歪」和推断 UP 五星都要用。 */
    fun standardNames(type: Int): Set<String> = when (type) {
        301, 400 -> CHARACTERS
        302 -> WEAPONS
        else -> CHARACTERS + WEAPONS
    }

    /**
     * 只有活动池才有 UP 概念：角色活动祈愿里出现常驻五星＝歪，武器活动祈愿里出现常驻五星武器＝歪。
     * 常驻祈愿 / 集录祈愿 / 新手祈愿不标（集录走的是命定值，没有「歪」这回事）。
     */
    fun verdict(type: Int, name: String): FiveVerdict {
        if (name.isBlank()) return FiveVerdict.NONE
        return when (type) {
            301, 400 -> if (name in CHARACTERS) FiveVerdict.LOST else FiveVerdict.UP
            302 -> if (name in WEAPONS) FiveVerdict.LOST else FiveVerdict.UP
            else -> FiveVerdict.NONE
        }
    }
}
