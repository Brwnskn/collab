import 'package:flutter/material.dart';

import 'ai.dart';
import 'l10n/app_localizations.dart';
import 'models.dart';
import 'ui.dart';
import 'workspace.dart';

/// 160 colors: 16 families of 10 shades, from light to dark. Settings save a color by its place here, so never change the order.
const palette = [
  0xFFFFEFED, 0xFFFFD9D4, 0xFFFFBCB5, 0xFFFF9B92, 0xFFFF7269, 0xFFFB373A, 0xFFDD001E, 0xFFB10117, 0xFF83010E, 0xFF580006, // Red
  0xFFFEF0EC, 0xFFFEDACF, 0xFFFFBDAB, 0xFFFF9D83, 0xFFF57D5D, 0xFFDB6546, 0xFFBF4C2D, 0xFF9F3516, 0xFF782208, 0xFF501404, // Coral
  0xFFFEF0E9, 0xFFFEDBC6, 0xFFFFBF9A, 0xFFFEA065, 0xFFF97D14, 0xFFD96A00, 0xFFB55804, 0xFF924501, 0xFF6C3100, 0xFF481E00, // Orange
  0xFFFEF1E6, 0xFFF6DECA, 0xFFEBC8AA, 0xFFDCB18C, 0xFFC79A74, 0xFFAF845E, 0xFF966C46, 0xFF7A5431, 0xFF5B3C20, 0xFF3B2612, // Brown
  0xFFFFF2DB, 0xFFFCDFAA, 0xFFF4C876, 0xFFE8B03C, 0xFFD29A02, 0xFFB58404, 0xFF986E02, 0xFF795701, 0xFF593F00, 0xFF3A2800, // Gold
  0xFFFBF5CC, 0xFFF0E59F, 0xFFE3D260, 0xFFD2BC00, 0xFFB9A601, 0xFFA08F03, 0xFF857700, 0xFF6A5F03, 0xFF4D4401, 0xFF322C00, // Yellow
  0xFFF3F6E0, 0xFFE3E7C3, 0xFFD0D59F, 0xFFBCC17C, 0xFFA6AB63, 0xFF8F934C, 0xFF777B34, 0xFF5F621D, 0xFF45470F, 0xFF2C2E07, // Olive
  0xFFE7FDCD, 0xFFCEF1A2, 0xFFB0E365, 0xFF94D109, 0xFF82B901, 0xFF6F9F03, 0xFF5C8500, 0xFF496A01, 0xFF344D01, 0xFF203200, // Lime
  0xFFD9FFE0, 0xFFB6F5C2, 0xFF86E99D, 0xFF50DA79, 0xFF20C45F, 0xFF08AA4F, 0xFF008E40, 0xFF007131, 0xFF005322, 0xFF003614, // Green
  0xFFDAFCF6, 0xFFB6F1E8, 0xFF87E3D7, 0xFF52D2C4, 0xFF26BDAE, 0xFF0CA397, 0xFF09887D, 0xFF026D64, 0xFF004F48, 0xFF00332F, // Teal
  0xFFE6F7FE, 0xFFC0EBFF, 0xFF8DDCFE, 0xFF46CBFD, 0xFF03B4E9, 0xFF009BC9, 0xFF0182A8, 0xFF026787, 0xFF024B63, 0xFF013041, // Sky
  0xFFEDF4FF, 0xFFD4E4FE, 0xFFB5D1FF, 0xFF93BCFE, 0xFF6EA4FE, 0xFF4189FF, 0xFF106BF4, 0xFF0053CA, 0xFF003C96, 0xFF002566, // Blue
  0xFFF4F1FF, 0xFFE6DDFF, 0xFFD4C5FE, 0xFFC3AAFE, 0xFFB18BFF, 0xFF9F66FF, 0xFF8A42EE, 0xFF7027CA, 0xFF53149A, 0xFF360A68, // Purple
  0xFFFFEDFE, 0xFFFED2FC, 0xFFFEB0FB, 0xFFFF83FC, 0xFFF84EF7, 0xFFDD2EDE, 0xFFBF00C0, 0xFF99019A, 0xFF710072, 0xFF4B004C, // Magenta
  0xFFFFEEF4, 0xFFFED7E4, 0xFFFFB8D1, 0xFFFF94BD, 0xFFF471A8, 0xFFDA5991, 0xFFBE4079, 0xFF9E2860, 0xFF771746, 0xFF4F0C2D, // Pink
  0xFFF5F5F6, 0xFFE0E1E2, 0xFFC6C7C9, 0xFFACAEB0, 0xFF919295, 0xFF76777A, 0xFF5C5E60, 0xFF414244, 0xFF28292A, 0xFF070708, // Gray
];

/// The color each AI starts with. No two are the same. Places count from 0, so Green 6 is the green row plus 5.
const aiColors = {
  'chatgpt': 85, // Green 6
  'claude': 24, // Orange 5
  'gemini': 115, // Blue 6
  'perplexity': 50, // Yellow 1, cream
  'gpt-oss': 87, // Green 8
  'gemini-flash': 113, // Blue 4
  'mistral-small': 6, // Red 7
  'eurollm': 138, // Magenta 9
  'apertus': 17, // Coral 8
  'sea-lion': 107, // Sky 8
  'copilot': 95, // Teal 6
  'grok': 153, // Gray 4, silver
  'meta-ai': 126, // Purple 7
  'pi': 43, // Gold 4
  'cohere': 14, // Coral 5
  'lumo': 122, // Purple 3, lavender
  'alice': 52, // Yellow 3
  'deepseek': 119, // Blue 10, navy
  'qwen': 135, // Magenta 6
  'kimi': 159, // Gray 10, black
  'doubao': 103, // Sky 4
  'ernie': 8, // Red 9, maroon
  'hyperclova': 72, // Lime 3
  'rakuten': 143, // Pink 4
  'sarvam': 38, // Brown 9
  'ollama': 64, // Olive 5
};

/// The user's own choice comes first. An AI without a color is gray.
int colorPlace(String ai, Map<String, int> chosen) {
  final own = chosen[ai];
  return own != null && own >= 0 && own < palette.length ? own : aiColors[ai] ?? 156;
}

Color aiColor(String ai, Map<String, int> chosen) => Color(palette[colorPlace(ai, chosen)]);

/// Black words on a color, or white ones when the color is too dark for black.
Color onColor(Color color) => color.computeLuminance() >= .175 ? Colors.black : Colors.white;

/// The color a message was written in. It stays, even after the user picks another color for that AI.
Color messageColor(Message m) => Color(palette[m.color ?? aiColors[m.who] ?? 156]);

/// Buttons inside a colored box use the box's word color.
Widget inked(BuildContext context, Color ink, Widget child) {
  final theme = Theme.of(context);
  return Theme(
    data: theme.copyWith(textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: ink).merge(theme.textButtonTheme.style))),
    child: child,
  );
}

/// Lets the user give an AI any of the colors, even one another AI has.
Future<void> showColors(BuildContext context, Workspace w, String ai) => showPanel(
      context,
      '${AppLocalizations.of(context).color} · ${aiById(ai).name}',
      width: 560,
      (_) => ListenableBuilder(
        listenable: w,
        builder: (context, _) {
          final word = AppLocalizations.of(context).color;
          final now = colorPlace(ai, w.settings.colors);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            for (var row = 0; row < palette.length; row += 10)
              Row(children: [
                for (var i = row; i < row + 10; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(1.5),
                      child: Semantics(
                        button: true,
                        selected: i == now,
                        label: '$word ${i + 1}',
                        child: Material(
                          color: Color(palette[i]),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                            side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: Key('shade-$i'),
                            onTap: () {
                              w.settings.colors[ai] = i;
                              w.changed();
                            },
                            child: SizedBox(
                              height: 40,
                              child: i == now ? Icon(Icons.check, size: 18, color: onColor(Color(palette[i]))) : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
          ]);
        },
      ),
    );
