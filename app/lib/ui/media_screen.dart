import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/store.dart';
import '../voice/voice.dart';
import 'chat_screen.dart' show FileView, openLink;
import 'pictures.dart';
import 'video_view.dart';
import 'voice_view.dart';
import '../words/tr.dart';

/// All that a chat holds besides words: pictures and videos, files, links.
class MediaScreen extends StatelessWidget {
  const MediaScreen({super.key, required this.client, required this.person});
  final ChatClient client;
  final Contact person;

  static final _link = RegExp(r'https?://[^\s<>"]*[^\s<>".,;:!?)\]}\x27]');

  @override
  Widget build(BuildContext context) {
    final messages = client.store.withFiles(person.address);
    // Newest first, and those of one message in their order.
    final urls = [for (final m in messages) ...m.urls];
    final seen = [for (final u in urls) if (isPicture(u) || isVideo(u)) u];
    final pictures = [for (final u in seen) if (isPicture(u)) u];
    final files = [for (final u in urls) if (!isPicture(u) && !isVideo(u)) u];
    final links = {
      for (final f in client.store.search('http', {person.address}, most: 500))
        for (final m in _link.allMatches(f.message.body))
          if (!f.message.urls.contains(m[0])) m[0]!: f.message.at,
    };
    final ink = Theme.of(context).colorScheme.onSurface;
    Widget none(String what) => Center(child: Text(what));
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(person.title),
          bottom: TabBar(tabs: [Tab(text: tr('Media')), Tab(text: tr('Files')), Tab(text: tr('Links'))]),
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              seen.isEmpty
                  ? none(tr('No pictures or videos on this device.'))
                  : GridView.builder(
                      padding: const EdgeInsets.all(4),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 160, mainAxisSpacing: 4, crossAxisSpacing: 4),
                      itemCount: seen.length,
                      itemBuilder: (context, i) => isVideo(seen[i])
                          ? FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: VideoTile(seen[i]))
                          : Semantics(
                              button: true,
                              label: tr('Picture'),
                              excludeSemantics: true,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  PictureView(seen[i], fit: BoxFit.cover, width: 400),
                                  Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(onTap: () => showPictures(context, pictures, pictures.indexOf(seen[i]))),
                                  ),
                                ],
                              ),
                            ),
                    ),
              files.isEmpty
                  ? none(tr('No files or voice messages on this device.'))
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (final u in files)
                          Align(alignment: Alignment.centerLeft, child: isSound(u) ? VoiceView(u, color: ink) : FileView(u)),
                      ],
                    ),
              links.isEmpty
                  ? none(tr('No links on this device.'))
                  : ListView(
                      children: [
                        for (final MapEntry(key: url, value: at) in links.entries)
                          ListTile(
                            leading: const Icon(Icons.link),
                            title: Text(url, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(MaterialLocalizations.of(context).formatCompactDate(at.toLocal())),
                            onTap: () => openLink(url),
                          ),
                      ],
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
