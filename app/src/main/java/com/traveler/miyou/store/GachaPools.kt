// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.store

import com.traveler.miyou.net.GachaRecord
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** 一条五星：记录 + 距上一个五星的抽数 + UP 判定 + 是否吃满硬保底。 */
data class PoolFive(
    val record: GachaRecord,
    val pity: Int,
    val verdict: FiveVerdict,
    val hard: Boolean,
    /** 大保底周期抽数：从上一个「UP 五星」出金起算（歪了不清零，对齐胡桃 TotalCyclePull）。 */
    val upCycle: Int = 0
)

/**
 * 一个卡池 = 一次轮换（不是祈愿类型）。
 *
 * 角色活动祈愿的两张池子（301 / 400）在同一次轮换里同时开、同时关，垫抽也是一起算的，
 * 所以并成一个卡池；武器活动祈愿（302）单独成池；常驻（200）/ 新手（100）不轮换，
 * 整段记录就是一个池子；集录祈愿（500）按 UP 集合变化切。
 *
 * [upFive] 是从记录里**推断**出来的 UP 五星（非常驻五星，按首次出现排序），
 * 游戏本身不提供卡池元数据，所以它只是「这一轮里出过哪些非常驻五星」。
 */
data class GachaPool(
    /** 归组后的类型：400 并进 301。 */
    val groupType: Int,
    /** 时间正序的记录。 */
    val records: List<GachaRecord>,
    /** 推断出来的 UP 五星名字，按首次出现排序。 */
    val upFive: List<String>,
    /** 五星明细，时间倒序（最新在上面）。垫抽按整段历史累计，不随开新一期清零。 */
    val fiveStars: List<PoolFive>,
    /** 段末已垫抽数（距上一个五星）。 */
    val pity: Int,
    /** 段末距上一个四星（含五星）的抽数。 */
    val fourPity: Int,
    /** 是否是该类型最新的一期（只有最新一期的「已垫」对下一个未知五星有意义）。 */
    val latest: Boolean = false
) {

    val total: Int = records.size

    val fourCount: Int get() = records.count { it.rankType == 4 }

    val threeCount: Int get() = records.count { it.rankType in 1..3 }

    /** 五星平均抽数；没有五星时为 null。 */
    val avgPity: Double?
        get() {
            if (fiveStars.isEmpty()) return null
            return fiveStars.map { it.pity }.average()
        }

    /** UP 五星的平均抽数（按大保底周期，歪不清零）；只对活动池有意义。 */
    val upAvg: Double?
        get() {
            val ups = fiveStars.filter { it.verdict == FiveVerdict.UP }
            if (ups.isEmpty()) return null
            return ups.map { it.upCycle }.average()
        }

    val upCount: Int get() = fiveStars.count { it.verdict == FiveVerdict.UP }

    val lostCount: Int get() = fiveStars.count { it.verdict == FiveVerdict.LOST }

    /** 最非（吃抽最多的那次出金）。 */
    val worst: Int? get() = fiveStars.maxOfOrNull { it.pity }

    /** 最欧。 */
    val best: Int? get() = fiveStars.minOfOrNull { it.pity }

    /** 以段末垫抽为前提的「还要多少抽」。 */
    val forecast: ForecastResult get() = PityModel.forecast(groupType, pity)

    /** 记录里最早的一抽（yyyy.MM.dd）。 */
    val startDate: String get() = dateOf(records.firstOrNull()?.time)

    /** 记录里最新的一抽。 */
    val endDate: String get() = dateOf(records.lastOrNull()?.time)

    private fun dateOf(raw: String?): String {
        if (raw == null || raw.length < 10) return "—"
        return raw.substring(0, 10).replace('-', '.')
    }
}

/**
 * 按卡池切分。切分只看记录本身：
 * - 出现一个「不属于当前池 UP 集合」的非常驻五星，且当前池已经凑齐 2 个 UP 五星 → 新一期；
 * - 或者当前池的跨度已经超过 21 天（一期卡池的标准时长）→ 新一期。
 * 常驻 / 新手池不轮换，整段算一个池子。
 */
object GachaPools {

    /** 角色活动祈愿（400 是它的第二张池子）。 */
    const val CHARACTER = 301

    /** 一期卡池的标准时长。 */
    private const val ROTATION_DAYS = 21L

    /** 展示顺序：活动池在前，常驻/新手在后。 */
    private val ORDER = listOf(301, 302, 500, 200, 100)

    private val TIME_FMT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")

    fun groupOf(type: Int): Int = if (type == 400) CHARACTER else type

    /** 全部卡池，最新的在前。 */
    fun pools(records: List<GachaRecord>): List<GachaPool> {
        val groups = LinkedHashMap<Int, MutableList<GachaRecord>>()
        for (r in records) {
            if (r.gachaType <= 0) continue
            groups.getOrPut(groupOf(r.gachaType)) { mutableListOf() }.add(r)
        }
        val keys = ORDER.filter { groups.containsKey(it) } + groups.keys.filter { it !in ORDER }.sorted()
        val out = mutableListOf<GachaPool>()
        for (key in keys) {
            val list = groups.getValue(key)
                .sortedWith(compareBy<GachaRecord> { it.time }.thenBy { it.id })
            val counters = counters(list, key)
            val segments = when (key) {
                // 角色活动祈愿整段历史并成一张卡（对齐胡桃：总抽数 + 全部五星一起看）
                301 -> listOf(list)
                302, 500 -> rotations(list, key)
                else -> listOf(list)
            }
            // 最新一期在前；只有它的段末垫抽对「下一个未知五星」有意义
            segments.asReversed().forEachIndexed { i, segment ->
                out.add(build(key, segment, counters, latest = i == 0))
            }
        }
        return out
    }

    /**
     * 整段历史的连续计数：每条五星的 pity、每条记录之后的垫抽与四星间隔，
     * 以及每条五星的大保底周期（从上一个 UP 出金起算，歪不清零，跨卡池段连续）。
     */
    private class Counters {
        val fiveAt = HashMap<String, Int>()
        val tailFive = HashMap<String, Int>()
        val tailFour = HashMap<String, Int>()
        val upCycleAt = HashMap<String, Int>()
    }

    private fun counters(list: List<GachaRecord>, type: Int): Counters {
        val c = Counters()
        var five = 0
        var four = 0
        var sinceUp = 0
        for (r in list) {
            five++
            four++
            sinceUp++
            if (r.rankType == 5) {
                c.fiveAt[r.id] = five
                five = 0
                if (StandardFive.verdict(type, r.name) == FiveVerdict.UP) {
                    // 胡桃口径：只有出 UP 才重置大保底周期，歪了继续累计
                    c.upCycleAt[r.id] = sinceUp
                    sinceUp = 0
                }
            }
            if (r.rankType >= 4) four = 0
            c.tailFive[r.id] = five
            c.tailFour[r.id] = four
        }
        return c
    }

    private fun build(
        type: Int,
        segment: List<GachaRecord>,
        counters: Counters,
        latest: Boolean
    ): GachaPool {
        val hard = PityModel.hardPity(type)
        val fives = ArrayList<PoolFive>()
        for (r in segment) {
            if (r.rankType != 5) continue
            val pity = counters.fiveAt[r.id] ?: 1
            val verdict = StandardFive.verdict(type, r.name)
            fives.add(PoolFive(r, pity, verdict, pity >= hard, counters.upCycleAt[r.id] ?: pity))
        }
        val last = segment.lastOrNull()?.id
        return GachaPool(
            type,
            segment,
            upFiveOf(segment, type),
            fives.asReversed(),
            if (last == null) 0 else counters.tailFive[last] ?: 0,
            if (last == null) 0 else counters.tailFour[last] ?: 0,
            latest
        )
    }

    private fun rotations(list: List<GachaRecord>, type: Int): List<List<GachaRecord>> {
        val standard = StandardFive.standardNames(type)
        val maxUp = if (type == 500) 8 else 2
        val out = mutableListOf<List<GachaRecord>>()
        var current = mutableListOf<GachaRecord>()
        var ups = LinkedHashSet<String>()
        var start: LocalDateTime? = null
        var last: LocalDateTime? = null

        fun flush() {
            if (current.isNotEmpty()) out.add(current.toList())
            current = mutableListOf()
            ups = LinkedHashSet()
            start = null
            last = null
        }

        for (r in list) {
            val time = parseTime(r.time)
            val isUp = r.rankType == 5 && r.name.isNotBlank() && r.name !in standard
            // 断档超过一期时长：中间跳过的那几期不该和前后并进同一段
            val idle = last != null && time != null &&
                ChronoUnit.DAYS.between(last, time) > ROTATION_DAYS
            if (idle) flush()
            if (isUp && r.name !in ups) {
                val full = ups.size >= maxUp
                val stale = start != null && time != null &&
                    ChronoUnit.DAYS.between(start, time) > ROTATION_DAYS
                if (full || stale) flush()
            }
            if (current.isEmpty()) start = time
            current.add(r)
            if (isUp) ups.add(r.name)
            last = time
        }
        if (current.isNotEmpty()) out.add(current.toList())
        return out
    }

    private fun upFiveOf(list: List<GachaRecord>, type: Int): List<String> {
        val standard = StandardFive.standardNames(type)
        val ups = LinkedHashSet<String>()
        for (r in list) {
            if (r.rankType == 5 && r.name.isNotBlank() && r.name !in standard) ups.add(r.name)
        }
        return ups.toList()
    }

    private fun parseTime(raw: String): LocalDateTime? =
        runCatching { LocalDateTime.parse(raw, TIME_FMT) }.getOrNull()
}
