// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

package com.traveler.miyou.ui

import android.content.Context
import android.widget.ImageView
import com.traveler.miyou.R
import com.traveler.miyou.net.ImageLoader
import org.json.JSONObject

/**
 * 祈愿物品图标：assets/gacha_icons.json 里是「中文名 → 米游社观测枢图鉴图片地址」的映射
 * （国内直连，图片走 [ImageLoader] 的磁盘缓存）。名字对不上时退回通用祈愿图标。
 */
object GachaIcons {

    @Volatile
    private var table: Map<String, String>? = null

    private fun table(context: Context): Map<String, String> {
        table?.let { return it }
        val map = HashMap<String, String>(512)
        runCatching {
            val raw = context.assets.open(ASSET).bufferedReader().use { it.readText() }
            val root = JSONObject(raw)
            for (key in arrayOf("chars", "weapons")) {
                val part = root.optJSONObject(key) ?: continue
                val names = part.keys()
                while (names.hasNext()) {
                    val name = names.next()
                    val url = part.optString(name, "")
                    if (url.isNotBlank()) map[name] = url
                }
            }
        }
        table = map
        return map
    }

    /** 名字对应的图片地址；没有就返回 null。 */
    fun url(context: Context, name: String): String? {
        if (name.isBlank()) return null
        val map = table(context)
        map[name]?.let { return it }
        // 旅行者在记录里可能只写「旅行者」，图鉴里是「旅行者·风」这种带元素的
        if (name == "旅行者") {
            return map.entries.firstOrNull { it.key.startsWith("旅行者") }?.value
        }
        return null
    }

    /** 直接把图标贴到 ImageView 上；没有就贴通用图标。 */
    fun load(context: Context, name: String, view: ImageView) {
        val url = url(context, name)
        if (url == null) {
            view.setImageResource(R.drawable.ic_gacha)
            return
        }
        ImageLoader.load(context, url, view)
    }

    private const val ASSET = "gacha_icons.json"
}
