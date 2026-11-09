import 'package:flutter/material.dart';

import '../core/data/explore_data.dart';
import '../ui/art.dart';
import '../ui/look.dart';

/// A channel's logo with its country's flag on the bottom-right corner, out
/// of the name's way. No flag when the country is not known or has none.
class FlagLogo extends StatelessWidget {
  const FlagLogo(this.logo, this.country, {super.key, this.flag = 20});

  /// For a channel known only by its id, as a game's feeds.
  FlagLogo.of(BuildContext context, this.logo, String id, {super.key, this.flag = 20}) : country = context.storeOnce.countryOfItem(id);

  final Widget logo;
  final Country? country;

  /// The flag's width; its height follows.
  final double flag;

  @override
  Widget build(BuildContext context) {
    final url = country?.flagUrl;
    if (url == null) return logo;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        logo,
        Positioned(
          right: -5,
          bottom: -3,
          child: Container(
            width: flag,
            height: flag * 0.7,
            decoration: BoxDecoration(color: Ink0.raised, borderRadius: BorderRadius.circular(3), border: Border.all(color: Ink0.bg, width: 1.5)),
            clipBehavior: Clip.antiAlias,
            child: Art(url, cache: 60, fit: BoxFit.cover, fallback: const SizedBox()),
          ),
        ),
      ],
    );
  }
}
