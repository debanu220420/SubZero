import 'package:flutter/widgets.dart';

abstract final class FluxIcons {
  static const add = IconData(0xe145, fontFamily: 'Material Symbols Outlined');
  static const addCircleOutline = IconData(
    0xe990,
    fontFamily: 'Material Symbols Outlined',
  );
  static const altRoute = IconData(
    0xf184,
    fontFamily: 'Material Symbols Outlined',
  );
  static const arrowOutward = IconData(
    0xf8ce,
    fontFamily: 'Material Symbols Outlined',
  );
  static const arrowUpwardRounded = IconData(
    0xe5d8,
    fontFamily: 'Material Symbols Outlined',
  );
  static const attachFile = IconData(
    0xe226,
    fontFamily: 'Material Symbols Outlined',
  );
  static const check = IconData(
    0xe668,
    fontFamily: 'Material Symbols Outlined',
  );
  static const checkCircle = IconData(
    0xf0be,
    fontFamily: 'Material Symbols Outlined',
  );
  static const close = IconData(
    0xe5cd,
    fontFamily: 'Material Symbols Outlined',
  );
  static const cloudOutlined = IconData(
    0xf15c,
    fontFamily: 'Material Symbols Outlined',
  );
  static const code = IconData(0xe86f, fontFamily: 'Material Symbols Outlined');
  static const copyOutlined = IconData(
    0xe14d,
    fontFamily: 'Material Symbols Outlined',
  );
  static const darkModeOutlined = IconData(
    0xe51c,
    fontFamily: 'Material Symbols Outlined',
  );
  static const deleteOutline = IconData(
    0xe92e,
    fontFamily: 'Material Symbols Outlined',
  );
  static const dnsOutlined = IconData(
    0xe875,
    fontFamily: 'Material Symbols Outlined',
  );
  static const editNote = IconData(
    0xe745,
    fontFamily: 'Material Symbols Outlined',
  );
  static const editOutlined = IconData(
    0xf097,
    fontFamily: 'Material Symbols Outlined',
  );
  static const editSquare = IconData(
    0xf88d,
    fontFamily: 'Material Symbols Outlined',
  );
  static const flagOutlined = IconData(
    0xf0c6,
    fontFamily: 'Material Symbols Outlined',
  );
  static const graphicEq = IconData(
    0xe1b8,
    fontFamily: 'Material Symbols Outlined',
  );
  static const infoOutline = IconData(
    0xe88e,
    fontFamily: 'Material Symbols Outlined',
  );
  static const key = IconData(0xe73c, fontFamily: 'Material Symbols Outlined');
  static const keyOutlined = IconData(
    0xe73c,
    fontFamily: 'Material Symbols Outlined',
  );
  static const keyboardArrowDown = IconData(
    0xe313,
    fontFamily: 'Material Symbols Outlined',
  );
  static const lightModeOutlined = IconData(
    0xe518,
    fontFamily: 'Material Symbols Outlined',
  );
  static const lightbulbOutline = IconData(
    0xe90f,
    fontFamily: 'Material Symbols Outlined',
  );
  static const lockOutline = IconData(
    0xe899,
    fontFamily: 'Material Symbols Outlined',
  );
  static const memory = IconData(
    0xe322,
    fontFamily: 'Material Symbols Outlined',
  );
  static const menu = IconData(0xe5d2, fontFamily: 'Material Symbols Outlined');
  static const mic = IconData(0xe31d, fontFamily: 'Material Symbols Outlined');
  static const micNone = IconData(
    0xe31d,
    fontFamily: 'Material Symbols Outlined',
  );
  static const micOff = IconData(
    0xe02b,
    fontFamily: 'Material Symbols Outlined',
  );
  static const multitrackAudio = IconData(
    0xe1b8,
    fontFamily: 'Material Symbols Outlined',
  );
  static const psychologyOutlined = IconData(
    0xea4a,
    fontFamily: 'Material Symbols Outlined',
  );
  static const refresh = IconData(
    0xe5d5,
    fontFamily: 'Material Symbols Outlined',
  );
  static const settingsOutlined = IconData(
    0xe8b8,
    fontFamily: 'Material Symbols Outlined',
  );
  static const settingsSuggestOutlined = IconData(
    0xf05e,
    fontFamily: 'Material Symbols Outlined',
  );
  static const settingsVoice = IconData(
    0xe8c8,
    fontFamily: 'Material Symbols Outlined',
  );
  static const shieldOutlined = IconData(
    0xe9e0,
    fontFamily: 'Material Symbols Outlined',
  );
  static const stop = IconData(0xe047, fontFamily: 'Material Symbols Outlined');
  static const stopRounded = IconData(
    0xe047,
    fontFamily: 'Material Symbols Outlined',
  );
  static const timerOutlined = IconData(
    0xe425,
    fontFamily: 'Material Symbols Outlined',
  );
  static const tune = IconData(0xe429, fontFamily: 'Material Symbols Outlined');
  static const visibilityOff = IconData(
    0xe8f5,
    fontFamily: 'Material Symbols Outlined',
  );
  static const visibilityOffOutlined = IconData(
    0xe8f5,
    fontFamily: 'Material Symbols Outlined',
  );
  static const volumeUpOutlined = IconData(
    0xe050,
    fontFamily: 'Material Symbols Outlined',
  );
}

String optionTitle(String value) => value
    .split(RegExp(r'[_ ]+'))
    .where((word) => word.isNotEmpty)
    .map((word) => word[0].toUpperCase() + word.substring(1))
    .join(' ');
