/**
 * IslandCam 设备风格常量
 */
export class Constants {
  // ====== 灵动岛收起态 ======
  static readonly ISLAND_WIDTH_COLLAPSED: number = 160;
  static readonly ISLAND_HEIGHT_COLLAPSED: number = 40;
  static readonly ISLAND_RADIUS: number = 20;
  static readonly ISLAND_TOP_MARGIN: number = 2;
  static readonly ISLAND_Y: number = 50;

  // ====== 拖动 ======
  static readonly DRAG_THRESHOLD: number = 80;
  static readonly DRAG_MAX: number = 300;

  // ====== 展开卡片 ======
  static readonly CARD_WIDTH_PCT: number = 0.92;
  static readonly CARD_RADIUS: number = 24;
  static readonly CARD_MAX_HEIGHT_RATIO: number = 0.35;

  // ====== 收起 ======
  static readonly SWIPE_UP_THRESHOLD: number = 40;

  // ====== 拍立得动画 ======
  static readonly POLAROID_BORDER: number = 10;
  static readonly POLAROID_BOTTOM_PADDING: number = 28;
  static readonly POLAROID_SHOW_DURATION: number = 3000;
  static readonly POLAROID_WIDTH_PCT: string = '70%';

  // ====== 动画 ======
  static readonly ANIM_DURATION_FAST: number = 350;
  static readonly ANIM_DURATION_NORMAL: number = 400;
  static readonly ANIM_DURATION_SLOW: number = 480;

  // ====== 相机 ======
  static readonly FLASH_DURATION: number = 150;

  // ====== IslandCam 设备配色 ======
  static readonly PICO_BODY: string = '#E53935';
  static readonly PICO_BODY_DARK: string = '#C62828';
  static readonly PICO_BODY_LIGHT: string = '#EF5350';
  static readonly PICO_BUMPER: string = '#1A1A1A';
  static readonly PICO_LED_ON: string = '#4CAF50';
  static readonly PICO_BTN_GREEN: string = '#4CAF50';
  static readonly PICO_BTN_ORANGE_OUTER: string = '#FF9800';
  static readonly PICO_BTN_ORANGE_INNER: string = '#F57C00';
  static readonly PICO_BTN_GRAY: string = '#9E9E9E';
  static readonly PICO_TEXT: string = '#FFFFFF';

  // ====== 复古配色（背景/画廊） ======
  static readonly COLOR_BG: string = '#F2E6D0';
  static readonly COLOR_SURFACE: string = '#FAF3E8';
  static readonly COLOR_CARD: string = '#FFFDF7';
  static readonly COLOR_ACCENT: string = '#D4A574';
  static readonly COLOR_ACCENT_DARK: string = '#8B6914';
  static readonly COLOR_TEXT: string = '#5C3D2E';
  static readonly COLOR_TEXT_LIGHT: string = '#8B7355';
  static readonly COLOR_SHUTTER_OUTER: string = '#D4A574';
  static readonly COLOR_SHUTTER_INNER: string = '#C0392B';
  static readonly COLOR_BORDER: string = 'rgba(92, 61, 46, 0.15)';
  static readonly COLOR_WHITE: string = '#FFFDF7';
  static readonly COLOR_BLACK: string = '#2C1810';
}

export enum FlashMode {
  OFF = 0,
  ON = 1,
  AUTO = 2
}

export enum IslandState {
  COLLAPSED = 0,
  DRAGGING = 1,
  EXPANDED = 2,
  POLAROID = 3
}
