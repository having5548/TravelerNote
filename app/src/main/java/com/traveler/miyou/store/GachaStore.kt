// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.store

import android.content.Context
import com.traveler.miyou.net.GachaRecord
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * 祈愿记录的本地存储（`files/gacha.json`），以及 UIGF 文件导入。
 *
 * 记录按 `id` 去重：同一个账号反复刷新只会补齐新增的条目，不会产生重复。
 * 所有解析都做容错 —— 未知的新角色 / 新字段只影响显示名字，不能让页面崩掉。
 */
object GachaStore {

    private fun file(ctx: Context) = File(ctx.filesDir, "gacha.json")

    fun load(ctx: Context): MutableList<GachaRecord> {
        val f = file(ctx)
        if (!f.exists()) return mutableListOf()
        return runCatching {
            val arr = JSONArray(f.readText())
            val list = mutableListOf<GachaRecord>()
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
            list
        }.getOrElse { mutableListOf() }
    }

    fun save(ctx: Context, records: List<GachaRecord>) {
        runCatching {
            val arr = JSONArray()
            for (r in records) {
                arr.put(
                    JSONObject()
                        .put("uid", r.uid)
                        .put("gacha_type", r.gachaType)
                        .put("item_id", r.itemId)
                        .put("count", r.count)
                        .put("time", r.time)
                        .put("name", r.name)
                        .put("item_type", r.itemType)
                        .put("rank_type", r.rankType)
                        .put("id", r.id)
                )
            }
            file(ctx).writeText(arr.toString())
        }
    }

    /**
     * 去重用的键：优先用官方 `id`；老版本 UIGF（v2 / v3）没有 `id`，
     * 用 uid + 池 + 时间 + 物品拼一个稳定键，保证重复导入不会翻倍、也不会被丢掉。
     */
    private fun keyOf(r: GachaRecord): String =
        r.id.ifBlank { "${r.uid}_${r.gachaType}_${r.time}_${r.itemId}" }

    /** 合并：按 id 去重，新的在前（记录时间倒序）。 */
    fun merge(
        existing: List<GachaRecord>,
        incoming: List<GachaRecord>
    ): MutableList<GachaRecord> {
        val map = LinkedHashMap<String, GachaRecord>()
        for (r in existing) {
            val key = keyOf(r)
            if (key.isNotBlank()) map[key] = r
        }
        for (r in incoming) {
            val key = keyOf(r)
            if (key.isNotBlank() && !map.containsKey(key)) map[key] = r
        }
        return map.values.sortedWith(compareByDescending<GachaRecord> { it.time }.thenBy { it.id })
            .toMutableList()
    }

    data class ImportResult(val records: List<GachaRecord>, val error: String?)

    /**
     * 解析 UIGF 文件，v4 与 v2 / v3 都兼容：
     * - v4：顶层 `hk4e[]`，每项 `uid` + `list[]`；
     * - v2 / v3：顶层 `list[]`，`uid` 与 `gacha_type` 写在每条记录上。
     * 条目字段 `item_id` / `time` / `name` / `gacha_type` / `rank_type` / `id` / `count`，
     * 缺失时给安全默认值，绝不让新角色 / 新字段把导入搞崩。
     */
    fun parseUigf(text: String): ImportResult = runCatching {
        val root = JSONObject(text)
        val out = mutableListOf<GachaRecord>()
        // UIGF v4：{"info":…,"hk4e":[{"uid":…,"list":[…]}]}
        val v4 = root.optJSONArray("hk4e")
        // UIGF v2 / v3：{"info":…,"list":[{"uid":…,"gacha_type":…}, …]}（uid 与池写在每条上）
        val flat = if (v4 == null) root.optJSONArray("list") else null
        if (v4 == null && flat == null) {
            return ImportResult(emptyList(), "不是 UIGF 文件：既没有 hk4e 也没有 list")
        }
        if (flat != null) {
            for (j in 0 until flat.length()) {
                val o = flat.optJSONObject(j) ?: continue
                val type = o.optInt("gacha_type", 0)
                if (type <= 0) continue
                out.add(
                    GachaRecord(
                        uid = o.optString("uid"),
                        gachaType = type,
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
            return ImportResult(
                out, if (out.isEmpty()) "文件里没有可导入的记录" else null
            )
        }
        val arr = v4!!
        for (i in 0 until arr.length()) {
            val pool = arr.optJSONObject(i) ?: continue
            val uid = pool.optString("uid")
            val list = pool.optJSONArray("list") ?: continue
            val fallbackType = pool.optInt("gacha_type", 0)
            for (j in 0 until list.length()) {
                val o = list.optJSONObject(j) ?: continue
                val type = o.optInt("gacha_type", fallbackType)
                if (type <= 0) continue
                out.add(
                    GachaRecord(
                        uid = o.optString("uid", uid),
                        gachaType = type,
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
        ImportResult(out, if (out.isEmpty()) "文件里没有可导入的记录" else null)
    }.getOrElse { ImportResult(emptyList(), "解析失败：${it.message ?: "文件格式不对"}") }

    /**
     * 导出成 UIGF v4.0 文本：{"info":{…},"hk4e":[{"uid":…,"list":[…]}]}。
     * 记录按时间正序写（与官方接口一致），缺 uid 的记录归进空串组。
     */
    fun buildUigf(records: List<GachaRecord>, now: Long): String {
        val byUid = LinkedHashMap<String, MutableList<GachaRecord>>()
        for (r in records.sortedWith(compareBy<GachaRecord> { it.time }.thenBy { it.id })) {
            byUid.getOrPut(r.uid) { mutableListOf() }.add(r)
        }
        val hk4e = JSONArray()
        for ((uid, list) in byUid) {
            val arr = JSONArray()
            for (r in list) {
                arr.put(
                    JSONObject()
                        .put("uid", r.uid.ifBlank { uid })
                        .put("gacha_type", r.gachaType)
                        .put("item_id", r.itemId)
                        .put("count", if (r.count > 0) r.count else 1)
                        .put("time", r.time)
                        .put("name", r.name)
                        .put("lang", "zh-cn")
                        .put("item_type", r.itemType)
                        .put("rank_type", r.rankType)
                        .put("id", r.id)
                )
            }
            hk4e.put(JSONObject().put("uid", uid).put("list", arr))
        }
        return JSONObject()
            .put(
                "info",
                JSONObject()
                    .put("uid", byUid.keys.firstOrNull() ?: "")
                    .put("export_app", "TravelerNote")
                    .put("export_timestamp", now)
                    .put("uigf_version", "v4.0.0")
            )
            .put("hk4e", hk4e)
            .toString(2)
    }

}
