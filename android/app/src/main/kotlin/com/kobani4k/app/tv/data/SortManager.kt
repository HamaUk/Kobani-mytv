package com.kobani4k.app.tv.data

import com.kobani4k.app.tv.ui.Locales

/**
 * Applies user-saved manual sort orders to groups and channels.
 * Unknown items (new channels added since last sort) are appended at the end — sticky sort.
 */
object SortManager {

    /**
     * Applies saved group order to a raw list of group names.
     * Groups not in the saved order are appended at the end (new groups from server).
     */
    fun sortGroups(groups: List<String>, savedOrder: List<String>): List<String> {
        if (savedOrder.isEmpty()) return groups
        val known = savedOrder.filter { groups.contains(it) }
        val newGroups = groups.filter { !savedOrder.contains(it) }
        return known + newGroups
    }

    /**
     * Applies saved channel URL order to a list of channels for a specific group.
     * Channels not in the saved order are appended at the end.
     */
    fun sortChannels(channels: List<TvChannel>, savedUrlOrder: List<String>): List<TvChannel> {
        if (savedUrlOrder.isEmpty()) return channels
        val urlToChannel = channels.associateBy { it.url }
        val known = savedUrlOrder.mapNotNull { urlToChannel[it] }
        val newChannels = channels.filter { !savedUrlOrder.contains(it.url) }
        return known + newChannels
    }

    /**
     * Sorts a list of channels belonging to a specific group using saved manual order.
     */
    fun sortChannelsForGroup(
        channels: List<TvChannel>,
        groupName: String,
        prefs: AppPreferences,
        appLanguage: String = prefs.appLanguage
    ): List<TvChannel> {
        if (channels.isEmpty()) return emptyList()
        val catGeneral = Locales.getString("cat_general", appLanguage)
        val catFavorites = Locales.getString("cat_favorites", appLanguage)

        val savedOrder = if (groupName == catFavorites) {
            prefs.getChannelSortOrder(catFavorites)
        } else {
            val key = groupName.ifEmpty { catGeneral }
            val order = prefs.getChannelSortOrder(key)
            if (order.isNotEmpty()) order else prefs.getChannelSortOrder(groupName)
        }
        return sortChannels(channels, savedOrder)
    }

    /**
     * Sorts all channels: first by groups (server order + manual group order),
     * and within each group, by manual channel sort order.
     */
    fun sortAllChannels(
        channels: List<TvChannel>,
        allGroups: List<TvChannelGroup>,
        prefs: AppPreferences,
        appLanguage: String = prefs.appLanguage
    ): List<TvChannel> {
        if (channels.isEmpty()) return emptyList()
        val catGeneral = Locales.getString("cat_general", appLanguage)
        val distinctGroups = channels.map { it.group.ifEmpty { catGeneral } }.distinct()

        // 1. Server order
        val serverSorted = if (allGroups.isNotEmpty()) {
            distinctGroups.sortedBy { groupName ->
                allGroups.indexOfFirst { it.name == groupName }.takeIf { it >= 0 } ?: Int.MAX_VALUE
            }
        } else {
            distinctGroups.sorted()
        }

        // 2. User group order
        val orderedGroups = sortGroups(serverSorted, prefs.groupSortOrder)

        // 3. Channels per group sorted by user channel order
        val result = mutableListOf<TvChannel>()
        for (groupName in orderedGroups) {
            val groupRaw = channels.filter { it.group.ifEmpty { catGeneral } == groupName }
            val sortedGroupChannels = sortChannelsForGroup(groupRaw, groupName, prefs, appLanguage)
            result.addAll(sortedGroupChannels)
        }

        // Append any remaining channels that didn't match
        val includedUrls = result.map { it.url }.toSet()
        val remaining = channels.filter { !includedUrls.contains(it.url) }
        result.addAll(remaining)

        return result
    }
}
