// Icono de cada temática (los temas están en models/themes.dart).

import 'package:material_ui/material_ui.dart';

IconData themeIcon(String id) => switch (id) {
      'novela' => Icons.menu_book,
      'aventuras' => Icons.explore,
      'misterio' => Icons.search,
      'terror' => Icons.nights_stay,
      'scifi' => Icons.rocket_launch,
      'romance' => Icons.favorite,
      'cuentos' => Icons.auto_stories,
      'infantil' => Icons.child_care,
      'poesia' => Icons.theater_comedy,
      'historia' => Icons.account_balance,
      'religion' => Icons.self_improvement,
      'humor' => Icons.sentiment_very_satisfied,
      _ => Icons.category,
    };
