import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';
import '../../../providers/local_sort_provider.dart';
import '../../../services/playlist_service.dart';
import '../../../l10n/app_strings.dart';
import '../settings_kit.dart';

class ManualSortSettingsPage extends ConsumerStatefulWidget {
  const ManualSortSettingsPage({super.key});

  @override
  ConsumerState<ManualSortSettingsPage> createState() => _ManualSortSettingsPageState();
}

class _ManualSortSettingsPageState extends ConsumerState<ManualSortSettingsPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String? _selectedGroup;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _onReorderGroups(int oldIndex, int newIndex, List<ChannelGroup> groups) {
    if (oldIndex < newIndex) newIndex -= 1;
    final item = groups.removeAt(oldIndex);
    groups.insert(newIndex, item);
    ref.read(localSortProvider.notifier).saveGroupOrder(groups);
  }

  void _onReorderChannels(int oldIndex, int newIndex, List<Channel> channelsInGroup) {
    if (oldIndex < newIndex) newIndex -= 1;
    final item = channelsInGroup.removeAt(oldIndex);
    channelsInGroup.insert(newIndex, item);
    ref.read(localSortProvider.notifier).saveChannelOrder(channelsInGroup);
  }

  @override
  Widget build(BuildContext context) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);

    final groupsAsync = ref.watch(sortedGroupsProvider);
    final channelsAsync = ref.watch(sortedChannelsProvider);

    return Scaffold(
      backgroundColor: AppTheme.backgroundBlack,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(112),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: AppBar(
              backgroundColor: Colors.black.withValues(alpha: 0.55),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              titleSpacing: 0,
              leading: Center(
                child: Material(
                  color: Colors.white.withValues(alpha: 0.06),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.maybePop(context),
                    child: const SizedBox(
                      width: 38,
                      height: 38,
                      child: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 19),
                    ),
                  ),
                ),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.manualSortTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                      letterSpacing: 0.4,
                      color: Colors.white,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      s.manualSortSub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SettingsStyle.caption,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: TextButton(
                    onPressed: () {
                      ref.read(localSortProvider.notifier).resetAll();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            s.manualSortResetMessage,
                            style: AppTheme.withRabarIfKurdish(uiLocale, const TextStyle()),
                          ),
                        ),
                      );
                    },
                    child: Text(
                      s.manualSortReset,
                      style: AppTheme.withRabarIfKurdish(
                        uiLocale,
                        const TextStyle(color: Color(0xFFFF453A), fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                  ),
                ),
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TabBar(
                        controller: _tabController,
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicator: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: accent.withValues(alpha: 0.16),
                          border: Border.all(color: accent.withValues(alpha: 0.34)),
                        ),
                        dividerColor: Colors.transparent,
                        labelColor: accent,
                        unselectedLabelColor: Colors.white.withValues(alpha: 0.5),
                        labelStyle: AppTheme.withRabarIfKurdish(
                          uiLocale,
                          const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        unselectedLabelStyle: AppTheme.withRabarIfKurdish(
                          uiLocale,
                          const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        tabs: [
                          Tab(height: 36, text: s.manualSortGroupsTab),
                          Tab(height: 36, text: s.manualSortChannelsTab),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          gradient: AppTheme.settingsBackdropGradient(uiSettings.gradientPreset),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -110,
              right: -90,
              child: SettingsGlow(color: accent, size: 320, strength: 0.13),
            ),
            SafeArea(
              bottom: false,
              child: TabBarView(
                controller: _tabController,
                children: [
                  // GROUPS TAB
                  groupsAsync.when(
                    data: (groups) {
                      if (groups.isEmpty) {
                        return Center(
                          child: Text(
                            s.manualSortNoGroups,
                            style: AppTheme.withRabarIfKurdish(
                              uiLocale,
                              const TextStyle(color: SettingsStyle.subtitle),
                            ),
                          ),
                        );
                      }
                      // Use a local copy to allow immediate drag-drop visual update before provider rebuilds
                      final localGroups = List<ChannelGroup>.from(groups);
                      return ReorderableListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        itemCount: localGroups.length,
                        onReorder: (oldIdx, newIdx) => _onReorderGroups(oldIdx, newIdx, localGroups),
                        proxyDecorator: (child, index, animation) => Material(
                          color: Colors.transparent,
                          elevation: 0,
                          child: child,
                        ),
                        itemBuilder: (context, index) {
                          final g = localGroups[index];
                          return Padding(
                            key: ValueKey(g.name),
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
                            child: SettingsCard(
                              accent: accent,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              child: Row(
                                children: [
                                  SettingsIconChip(
                                    icon: Icons.folder_rounded,
                                    color: accent,
                                    size: 36,
                                  ),
                                  const SizedBox(width: 13),
                                  Expanded(
                                    child: Text(
                                      g.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: SettingsStyle.title,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.drag_indicator_rounded,
                                    color: Colors.white.withValues(alpha: 0.35),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                    loading: () => Center(child: CircularProgressIndicator(color: accent)),
                    error: (_, __) => const Center(child: Text('Error loading groups')),
                  ),

                  // CHANNELS TAB
                  channelsAsync.when(
                    data: (channels) {
                      if (channels.isEmpty) {
                        return Center(
                          child: Text(
                            s.noChannels,
                            style: AppTheme.withRabarIfKurdish(
                              uiLocale,
                              const TextStyle(color: SettingsStyle.subtitle),
                            ),
                          ),
                        );
                      }

                      final groupNames = channels.map((c) => c.group).toSet().toList();
                      groupNames.sort();

                      if (_selectedGroup == null && groupNames.isNotEmpty) {
                        _selectedGroup = groupNames.first;
                      }

                      final groupChannels = channels.where((c) => c.group == _selectedGroup).toList();

                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                            child: SettingsCard(
                              accent: accent,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                              child: Row(
                                children: [
                                  SettingsIconChip(
                                    icon: Icons.filter_list_rounded,
                                    color: accent,
                                    size: 34,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: DropdownButtonHideUnderline(
                                      child: DropdownButton<String>(
                                        value: _selectedGroup,
                                        isExpanded: true,
                                        dropdownColor: AppTheme.surfaceElevated,
                                        iconEnabledColor: Colors.white.withValues(alpha: 0.4),
                                        style: AppTheme.withRabarIfKurdish(
                                          uiLocale,
                                          const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        items: groupNames
                                            .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                                            .toList(),
                                        onChanged: (val) => setState(() => _selectedGroup = val),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: ReorderableListView.builder(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              itemCount: groupChannels.length,
                              onReorder: (oldIdx, newIdx) =>
                                  _onReorderChannels(oldIdx, newIdx, groupChannels),
                              proxyDecorator: (child, index, animation) => Material(
                                color: Colors.transparent,
                                elevation: 0,
                                child: child,
                              ),
                              itemBuilder: (context, index) {
                                final c = groupChannels[index];
                                final key = c.url.isNotEmpty ? c.url : c.name;
                                return Padding(
                                  key: ValueKey(key),
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
                                  child: SettingsCard(
                                    accent: accent,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    child: Row(
                                      children: [
                                        SettingsIconChip(
                                          icon: Icons.live_tv_rounded,
                                          color: const Color(0xFF64D2FF),
                                          size: 36,
                                        ),
                                        const SizedBox(width: 13),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                c.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: SettingsStyle.title,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14.5,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                c.type.toUpperCase(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: accent.withValues(alpha: 0.85),
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 0.6,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Icon(
                                          Icons.drag_indicator_rounded,
                                          color: Colors.white.withValues(alpha: 0.35),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                    loading: () => Center(child: CircularProgressIndicator(color: accent)),
                    error: (_, __) => const Center(child: Text('Error loading channels')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
