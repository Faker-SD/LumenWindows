part of 'watch_settings.dart';

// Movies & Shows settings: where downloads go and how they come. A PC only.
// ADR 0019.

class _Downloads extends StatelessWidget {
  const _Downloads();

  @override
  Widget build(BuildContext context) {
    final s = context.store;
    final dl = Downloader.of(s);
    final chosen = (s.watchPref(downloadFolderPref) ?? '').trim().isNotEmpty;
    final quality = switch (s.watchPref(downloadQualityPref)) {
      final q? when q == '2160' || q == '1080' || q == '720' => q,
      _ => 'smart',
    };
    return ListView(
      padding: const EdgeInsets.only(bottom: 48),
      children: [
        Text('Downloads', style: wt(28, w: FontWeight.w800, spacing: -0.6)),
        const SizedBox(height: 18),
        _Row(
          'Download folder',
          about: 'Movies and Series folders go in here, named the way Plex and Jellyfin read them',
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(dl.root, style: wt(14, c: W0.text2)),
              ),
              WPill(
                'Change',
                icon: Icons.drive_folder_upload_rounded,
                onTap: () async {
                  final picked = await pickFolder();
                  if (picked != null) s.setWatchPref(downloadFolderPref, picked);
                },
              ),
              WPill('Open', icon: Icons.folder_open_rounded, onTap: () => openFolder(dl.root)),
              if (chosen) WPill('Back to Videos', onTap: () => s.setWatchPref(downloadFolderPref, '')),
            ],
          ),
        ),
        _Row(
          'Download quality',
          about: 'When you don\'t pick the stream yourself. Smart takes a great picture at a sensible size: 1080p in its leanest proper file, and 720p only when that would be over 4 GB an episode or 10 GB a film',
          child: _Choices<String>(items: const {'smart': 'Smart', '2160': 'Best', '1080': '1080p', '720': '720p'}, value: quality, onPick: (v) => s.setWatchPref(downloadQualityPref, v == 'smart' ? '' : v)),
        ),
        _Row(
          'At once',
          about: 'How many download at the same time. The rest wait their turn',
          child: _Choices<int>(items: const {1: '1', 2: '2', 3: '3'}, value: dl.most, onPick: (v) => s.setWatchPref(downloadMostPref, '$v')),
        ),
        _Row(
          'Make room as you watch',
          about: 'When you finish a downloaded episode, it is deleted and the next one downloads',
          child: _Switch(label: 'Make room as you watch', on: s.watchPref(downloadSwapPref) == '1', onChanged: (v) => s.setWatchPref(downloadSwapPref, v ? '1' : '0')),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Files already downloaded stay where they are when the folder changes, and still play.', style: wt(13, c: W0.text3)),
        ),
      ],
    );
  }
}
