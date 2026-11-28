// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.net

import com.traveler.miyou.store.CookieStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONObject

/**
 * 一条祈愿记录。字段与米哈游 `getGachaLog` 返回一一对应（见胡桃 GachaLogItem）。
 */
data class GachaRecord(
    val uid: String,
    val gachaType: Int,
    val itemId: String,
    val count: Int,
    val time: String,
    val name: String,
    val itemType: String,
    val rankType: Int,
    val id: String
)

data class GachaPage(
    val list: List<GachaRecord>,
    val retcode: Int,
    val message: String
) {
    val ok: Boolean get() = retcode == 0
}

data class GachaAuthKey(
    val authkey: String,
    val authkeyVer: String,
    val signType: String
)

/** 抓取进度，给界面实时显示「正在取哪个池、第几页、已取多少条」。 */
data class GachaProgress(
    val poolIndex: Int,
    val poolCount: Int,
    val type: Int,
    val page: Int,
    val poolFetched: Int,
    val totalFetched: Int
) {
    val poolName: String get() = GachaApi.typeName(type)
}

/**
 * 祈愿记录接口（国服）。
 *
 * - authkey 用 SToken 走 `binding/api/genAuthKey`（POST JSON + LK2 盐 + DS1）换取；
 * - 记录本身公开接口 `public-operation-hk4e.mihoyo.com/gacha_info/api/getGachaLog`，
 *   只要 authkey 有效即可翻页，不再需要 cookie。
 * - 每页 20 条，`end_id` 作为游标向前翻，直到返回空列表。
 * - 增量与全量共用同一套翻页：增量只要碰到本地已有的 id 就停（更早的记录必然也已有）。
 */
object GachaApi {

    /** 卡池类型：新手 / 常驻 / 角色活动 / 武器活动 / 角色活动2 / 集录祈愿。 */
    val GACHA_TYPES = intArrayOf(100, 200, 301, 302, 400, 500)

    fun typeName(type: Int): String = when (type) {
        100 -> "新手祈愿"
        200 -> "常驻祈愿"
        301 -> "角色活动祈愿"
        302 -> "武器活动祈愿"
        400 -> "角色活动祈愿-2"
        500 -> "集录祈愿"
        else -> "祈愿 $type"
    }

    fun parseAuthKey(raw: String): GachaAuthKey? = runCatching {
        val json = JSONObject(raw)
        if (json.optInt("retcode", -1) != 0) return null
        val data = json.optJSONObject("data") ?: return null
        val key = data.optString("authkey")
        if (key.isBlank()) return null
        GachaAuthKey(
            authkey = key,
            authkeyVer = data.optString("authkey_ver", "1"),
            signType = data.optString("sign_type", "2")
        )
    }.getOrNull()

    fun parsePage(raw: String): GachaPage = runCatching {
        val json = JSONObject(raw)
        val retcode = json.optInt("retcode", -1)
        val message = json.optString("message")
        val data = json.optJSONObject("data")
        val arr = data?.optJSONArray("list")
        val list = ArrayList<GachaRecord>()
        if (arr != null) {
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                list.add(
                    GachaRecord(
                        uid = o.optString("uid"),
                        gachaType = o.optInt("gacha_type"),
                        itemId = o.optString("item_id"),
                        count = o.optInt("count", 1),
                        time = o.optString("time"),
                        name = o.optString("name"),
                        itemType = o.optString("item_type"),
                        rankType = o.optInt("rank_type"),
                        id = o.optString("id")
                    )
                )
            }
        }
        GachaPage(list, retcode, message)
    }.getOrElse { GachaPage(emptyList(), -1, it.message ?: "解析失败") }

    /**
     * 用 SToken（Cookie 串）换 authkey。国服才支持（`game_biz` 固定 hk4e_cn）。
     * 失败返回 null，由调用方提示用户换一种导入方式。
     */
    suspend fun requestAuthKey(
        stokenCookie: String,
        deviceId: String,
        deviceFp: String,
        uid: String,
        region: String
    ): GachaAuthKey? = withContext(Dispatchers.IO) {
        runCatching {
            if (stokenCookie.isBlank()) return@runCatching null
            val body = JSONObject()
                .put("auth_appid", ApiConst.GACHA_AUTH_APPID)
                .put("game_biz", "hk4e_cn")
                .put("game_uid", uid.toLongOrNull() ?: 0L)
                .put("region", region)
                .toString()
            val headers = mutableMapOf(
                "User-Agent" to ApiConst.UA_DESKTOP_CURRENT,
                "Accept" to "application/json",
                "x-rpc-app_version" to ApiConst.BBS_VERSION_CURRENT,
                "x-rpc-client_type" to "2",
                "x-rpc-device_id" to deviceId,
                "x-rpc-device_fp" to deviceFp,
                "Referer" to ApiConst.APP_REFERER,
                "Cookie" to stokenCookie,
                "DS" to DS.gen1(ApiConst.LK2_SALT_CURRENT)
            )
            val r = Http.post(ApiConst.GACHA_AUTH_KEY_URL, body, headers)
            if (r.code !in 200..299) return@runCatching null
            parseAuthKey(r.body)
        }.getOrNull()
    }

    suspend fun requestAuthKey(
        store: CookieStore,
        deviceId: String,
        deviceFp: String,
        uid: String,
        region: String
    ): GachaAuthKey? = requestAuthKey(store.stokenCookieStr(), deviceId, deviceFp, uid, region)

    fun buildLogUrl(key: GachaAuthKey, gachaType: Int, endId: String): String = buildString {
        append(ApiConst.GACHA_LOG_URL)
        append("?lang=zh-cn")
        append("&auth_appid=").append(ApiConst.GACHA_AUTH_APPID)
        append("&authkey=").append(java.net.URLEncoder.encode(key.authkey, "UTF-8"))
        append("&authkey_ver=").append(key.authkeyVer)
        append("&sign_type=").append(key.signType)
        append("&gacha_type=").append(gachaType)
        append("&size=").append(PAGE_SIZE)
        if (endId.isNotBlank()) append("&end_id=").append(endId)
    }

    /** 被风控时返回的哨兵错误，交给界面翻译成人话。 */
    const val RATE_LIMITED = "rate_limited"

    /** authkey 过期 / Cookie 失效（-101 / -100 / 10001）。 */
    const val AUTH_EXPIRED = "auth_expired"

    /** 单页条数（接口上限就是 20）。 */
    private const val PAGE_SIZE = 20

    /** 单个池最多翻多少页（防御死循环）。 */
    private const val MAX_PAGE = 400

    /** 页与页之间的最小间隔；被风控时另按指数退避追加等待。 */
    private const val PAGE_GAP_MS = 200L

    /** 卡池与卡池之间的间隔。 */
    private const val POOL_GAP_MS = 600L

    private const val READ_TRY = 3
    private const val FIRST_BACKOFF_MS = 1200L

    /** -101 authkey 超时 / -100 token 无效 / 10001 需要登录。 */
    private fun isAuthExpired(page: GachaPage): Boolean =
        page.retcode == -101 || page.retcode == -100 || page.retcode == 10001

    /** -110 / visit too frequently。 */
    private fun isTooFrequent(page: GachaPage): Boolean =
        page.retcode == -110 ||
            page.message.contains("frequent", true) ||
            page.message.contains("频繁")

    /** 读一页；被风控就按 1.2s / 2.4s / 3.6s 退避重试。 */
    private suspend fun readPage(key: GachaAuthKey, gachaType: Int, endId: String): GachaPage {
        var page = parsePage(Http.get(buildLogUrl(key, gachaType, endId), emptyMap()).body)
        var tries = 0
        while (isTooFrequent(page) && tries < READ_TRY) {
            delay(FIRST_BACKOFF_MS * (tries + 1))
            tries++
            page = parsePage(Http.get(buildLogUrl(key, gachaType, endId), emptyMap()).body)
        }
        return page
    }

    /**
     * 翻一个卡池。[incremental] 为真时碰到本地已有的 id 立即停 —— 快照是「由新到旧」，
     * 一旦撞上旧记录，更早的必然是本地已有的。
     */
    private suspend fun fetchPool(
        key: GachaAuthKey,
        gachaType: Int,
        incremental: Boolean,
        known: Set<String>,
        onPage: (page: Int, got: Int) -> Unit
    ): GachaPage {
        val all = ArrayList<GachaRecord>()
        var endId = "0"
        var page = 0
        while (page < MAX_PAGE) {
            val r = readPage(key, gachaType, endId)
            if (!r.ok) return GachaPage(all, r.retcode, r.message)
            if (r.list.isEmpty()) break
            page++
            all.addAll(r.list)
            onPage(page, all.size)
            // 不满一页说明已经到底（省掉最后一次空请求）
            if (r.list.size < PAGE_SIZE) break
            if (incremental && r.list.any { it.id in known }) break
            endId = r.list.last().id
            if (endId.isBlank()) break
            delay(PAGE_GAP_MS)
        }
        return GachaPage(all, 0, "")
    }

    /**
     * 拉记录。[incremental] 真 = 只取本地还没有的（秒级）；假 = 从最新翻到最早（全量更新）。
     * 即使中途失败，已读到的记录也会带回来。
     */
    suspend fun fetch(
        key: GachaAuthKey,
        incremental: Boolean,
        knownIds: Set<String>,
        onProgress: (GachaProgress) -> Unit = {}
    ): Pair<List<GachaRecord>, String?> = withContext(Dispatchers.IO) {
        val all = ArrayList<GachaRecord>()
        var error: String? = null
        val count = GACHA_TYPES.size
        for ((index, type) in GACHA_TYPES.withIndex()) {
            val before = all.size
            val page = fetchPool(key, type, incremental, knownIds) { p, got ->
                onProgress(
                    GachaProgress(
                        poolIndex = index + 1,
                        poolCount = count,
                        type = type,
                        page = p,
                        poolFetched = got,
                        totalFetched = before + got
                    )
                )
            }
            all.addAll(page.list)
            if (!page.ok) {
                error = when {
                    isAuthExpired(page) -> AUTH_EXPIRED
                    isTooFrequent(page) -> RATE_LIMITED
                    else -> "读取${typeName(type)}失败：${page.message}（${page.retcode}）"
                }
                break
            }
            if (index < count - 1) delay(POOL_GAP_MS)
        }
        all to error
    }
}
