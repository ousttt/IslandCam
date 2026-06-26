import { display } from '@kit.ArkUI';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'DeviceProfile';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 设备类型枚举
 */
export enum DeviceType {
  PHONE = 'phone',
  PHONE_FOLD = 'phone_fold',
  TABLET = 'tablet',
  TABLET_FOLD = 'tablet_fold'
}

/**
 * 屏幕方向
 */
export enum ScreenOrientation {
  PORTRAIT = 'portrait',
  LANDSCAPE = 'landscape'
}

/**
 * 折叠状态
 */
export enum FoldStatus {
  UNKNOWN = -1,
  FOLDED = 0,
  EXPANDING = 1,
  EXPANDED = 2,
  HALF_FOLDED = 3
}

/**
 * 前置摄像头区域估算结果
 */
interface FrontCameraArea {
  centerX: number;
  bottomY: number;
}

/**
 * 安全区域信息（刘海/打孔/状态栏）
 */
export interface SafeAreaInfo {
  top: number;
  bottom: number;
  left: number;
  right: number;
  hasNotch: boolean;
  hasPunchHole: boolean;
}

/**
 * 设备配置参数
 */
export interface DeviceConfig {
  deviceType: DeviceType;
  isFoldable: boolean;
  foldStatus: FoldStatus;
  screenWidth: number;
  screenHeight: number;
  screenDensity: number;
  orientation: ScreenOrientation;
  safeArea: SafeAreaInfo;
  /** 前置摄像头区域中心 X 坐标（用于灵动岛对齐） */
  frontCameraCenterX: number;
  /** 前置摄像头区域底部 Y 坐标 */
  frontCameraBottomY: number;
  /** 设备名称（用于日志） */
  deviceName: string;
}

/**
 * 变焦能力
 */
export interface ZoomCapability {
  minRatio: number;
  maxRatio: number;
  /** 推荐预设值 */
  presetValues: number[];
}

/**
 * 变焦范围（简洁结构）
 */
export interface ZoomRange {
  min: number;
  max: number;
}

/**
 * 设备档案服务 —— 自动检测设备类型、屏幕参数、安全区域、折叠状态
 *
 * 支持设备：
 * - Pura 系列（Pura 70/Pro/Ultra/Pura X 折叠）
 * - Mate 系列（Mate 60/70/Pro/RS/X 折叠/X5/X6）
 * - nova 系列（nova 12/13/Pro/Ultra/Flip）
 * - 畅享系列
 * - 平板（MatePad Pro/Air/SE 等）
 */
export class DeviceProfile {
  private static instance: DeviceProfile;
  private config: DeviceConfig | null = null;
  private zoomCap: ZoomCapability = { minRatio: 0.5, maxRatio: 6.2, presetValues: [0.5, 1.0, 2.0, 3.0, 5.0] };
  private foldChangeCallback: ((status: FoldStatus) => void) | null = null;

  static getInstance(): DeviceProfile {
    if (!DeviceProfile.instance) {
      DeviceProfile.instance = new DeviceProfile();
    }
    return DeviceProfile.instance;
  }

  /**
   * 初始化设备检测 —— 在 EntryAbility.onWindowStageCreate 中调用
   */
  async init(windowStage: window.WindowStage): Promise<void> {
    try {
      const win = await windowStage.getMainWindow();
      const disp = display.getDefaultDisplaySync();

      // 基础屏幕信息
      const width = disp.width;
      const height = disp.height;
      const density = disp.densityPixels || disp.densityDPI / 160 || 3.0;

      // 折叠状态检测
      let foldStatus: number = FoldStatus.UNKNOWN;
      let isFoldable = false;
      try {
        // API 12+: 使用 display 模块级方法监听折叠状态
        // 初始状态通过 display.on 获取首次回调
        display.on('foldStatusChange', (status: display.FoldStatus) => {
          if (this.config) {
            this.config.foldStatus = status as number;
            this.config.isFoldable = true;
            hilog.info(LOG_DOMAIN, TAG, `折叠状态变化: ${status}`);
            if (this.foldChangeCallback) {
              this.foldChangeCallback(status as number);
            }
          }
        });
        // 如果能注册成功，说明是折叠设备
        isFoldable = true;
      } catch (_e) {
        // 无折叠状态 = 非折叠设备
      }

      // 备用折叠检测：通过屏幕比例变化（某些设备 foldStatus 不可用）
      const aspectRatio = Math.max(width, height) / Math.min(width, height);
      if (!isFoldable && aspectRatio < 1.4) {
        // 接近正方形可能是折叠态
        isFoldable = this.heuristicFoldableDetect(width, height, density);
      }

      // 设备类型判断
      const minEdge = Math.min(width, height);
      const minEdgeDp = minEdge / density;
      let deviceType: DeviceType;

      if (isFoldable) {
        if (foldStatus === FoldStatus.EXPANDED || aspectRatio > 1.6) {
          deviceType = minEdgeDp > 600 ? DeviceType.TABLET_FOLD : DeviceType.PHONE_FOLD;
        } else {
          deviceType = DeviceType.PHONE_FOLD;
        }
      } else {
        if (minEdgeDp > 600) {
          deviceType = DeviceType.TABLET;
        } else {
          deviceType = DeviceType.PHONE;
        }
      }

      // 方向
      const orientation = width > height ? ScreenOrientation.LANDSCAPE : ScreenOrientation.PORTRAIT;

      // 安全区域
      const safeArea = await this.detectSafeArea(win);

      // 前置摄像头区域估算
      const frontCameraInfo = this.estimateFrontCameraArea(width, height, safeArea, deviceType);

      this.config = {
        deviceType,
        isFoldable,
        foldStatus,
        screenWidth: width,
        screenHeight: height,
        screenDensity: density,
        orientation,
        safeArea,
        frontCameraCenterX: frontCameraInfo.centerX,
        frontCameraBottomY: frontCameraInfo.bottomY,
        deviceName: this.guessDeviceName(width, height, density, isFoldable, deviceType)
      };

      hilog.info(LOG_DOMAIN, TAG, `设备检测: ${this.config.deviceName}, 类型=${deviceType}, ` +
        `分辨率=${width}x${height}, 密度=${density.toFixed(2)}, 折叠=${isFoldable ? foldStatus : 'N/A'}, ` +
        `刘海区top=${safeArea.top}, 前置摄像头X=${frontCameraInfo.centerX}`);

      // 监听折叠状态变化
      if (isFoldable) {
        this.registerFoldListener(disp);
      }

      // 监听窗口大小变化（旋转/分屏）
      win.on('windowSizeChange', () => {
        this.handleWindowSizeChange();
      });

    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `设备检测失败: ${JSON.stringify(err)}`);
      // 降级到默认手机配置
      this.config = this.getDefaultConfig();
    }
  }

  getConfig(): DeviceConfig {
    if (!this.config) {
      return this.getDefaultConfig();
    }
    return this.config;
  }

  getZoomCapability(): ZoomCapability {
    return this.zoomCap;
  }

  /**
   * 设置设备变焦能力（由 CameraService 在 setupCamera 后调用）
   */
  setZoomCapability(minRatio: number, maxRatio: number): void {
    this.zoomCap = {
      minRatio,
      maxRatio,
      presetValues: this.generatePresetValues(minRatio, maxRatio)
    };
    hilog.info(LOG_DOMAIN, TAG, `变焦能力更新: ${minRatio.toFixed(1)}x - ${maxRatio.toFixed(1)}x, ` +
      `预设=[${this.zoomCap.presetValues.join(', ')}]`);
  }

  /**
   * 是否折叠设备且处于展开态
   */
  isFoldExpanded(): boolean {
    if (!this.config) return false;
    return this.config.isFoldable && this.config.foldStatus === FoldStatus.EXPANDED;
  }

  /**
   * 是否平板设备
   */
  isTablet(): boolean {
    if (!this.config) return false;
    return this.config.deviceType === DeviceType.TABLET || this.config.deviceType === DeviceType.TABLET_FOLD;
  }

  /**
   * 是否手机设备
   */
  isPhone(): boolean {
    if (!this.config) return true;
    return this.config.deviceType === DeviceType.PHONE || this.config.deviceType === DeviceType.PHONE_FOLD;
  }

  /**
   * 获取灵动岛收起态的 Y 坐标 —— 对齐前置摄像头/刘海下方
   */
  getIslandCollapsedY(): number {
    if (!this.config) return 50;
    // 在前置摄像头底部下方留 4-8px 间距
    return Math.max(this.config.safeArea.top + 4, this.config.frontCameraBottomY + 6);
  }

  /**
   * 获取取景框大小 —— 根据设备类型自适应
   */
  getViewfinderSize(screenWidth: number, screenHeight: number): number {
    const config = this.getConfig();
    const minEdge = Math.min(screenWidth, screenHeight);

    if (config.deviceType === DeviceType.TABLET || config.deviceType === DeviceType.TABLET_FOLD) {
      // 平板：取景框稍大
      return Math.min(minEdge * 0.35, 220);
    }
    if (config.deviceType === DeviceType.PHONE_FOLD) {
      // 折叠屏
      if (config.foldStatus === FoldStatus.EXPANDED) {
        // 展开态（内屏）：屏幕大，取景框稍小
        return Math.min(minEdge * 0.32, 200);
      } else {
        // 折叠态/半折叠态（外屏）：屏幕窄，取景框要更小以适应窄屏
        return Math.min(minEdge * 0.38, 150);
      }
    }
    // 普通手机
    return Math.min(minEdge * 0.40, 170);
  }

  /**
   * 获取照片墙高度比例
   */
  getPhotoWallHeightRatio(): number {
    const config = this.getConfig();
    if (config.deviceType === DeviceType.TABLET || config.deviceType === DeviceType.TABLET_FOLD) {
      return 0.35;
    }
    if (config.deviceType === DeviceType.PHONE_FOLD) {
      if (config.foldStatus === FoldStatus.EXPANDED) {
        return 0.32;
      } else {
        // 折叠态：照片墙高度比例稍大，因为取景框更小
        return 0.30;
      }
    }
    return 0.28;
  }

  /**
   * 获取照片墙列数
   */
  getPhotoWallColumns(): number {
    const config = this.getConfig();
    if (config.deviceType === DeviceType.TABLET || config.deviceType === DeviceType.TABLET_FOLD) {
      return config.orientation === ScreenOrientation.LANDSCAPE ? 5 : 4;
    }
    if (config.deviceType === DeviceType.PHONE_FOLD) {
      if (config.foldStatus === FoldStatus.EXPANDED) {
        return 4;
      } else {
        // 折叠态：外屏窄，使用 3 列
        return 3;
      }
    }
    return 3;
  }

  /**
   * 设置折叠状态变化回调
   */
  onFoldStatusChange(callback: (status: FoldStatus) => void): void {
    this.foldChangeCallback = callback;
  }

  // ========== 内部方法 ==========

  private async detectSafeArea(win: window.Window): Promise<SafeAreaInfo> {
    const defaultArea: SafeAreaInfo = { top: 44, bottom: 0, left: 0, right: 0, hasNotch: false, hasPunchHole: false };

    try {
      // 获取系统安全区域（状态栏+刘海+导航栏）
      const avoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const notchArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);

      const top = Math.max(avoidArea.topRect?.height || 0, notchArea.topRect?.height || 0);
      const bottom = avoidArea.bottomRect?.height || 0;
      const left = Math.max(avoidArea.leftRect?.width || 0, notchArea.leftRect?.width || 0);
      const right = Math.max(avoidArea.rightRect?.width || 0, notchArea.rightRect?.width || 0);

      // 判断是否有刘海（顶部安全区域 > 普通状态栏高度）
      const hasNotch = top > 40;
      // 打孔屏一般安全区域较小（约30-40px），刘海屏较大（约50-90px）
      const hasPunchHole = top > 25 && top <= 50;

      return { top, bottom, left, right, hasNotch, hasPunchHole };
    } catch (_e) {
      return defaultArea;
    }
  }

  private estimateFrontCameraArea(
    width: number,
    height: number,
    safeArea: SafeAreaInfo,
    deviceType: DeviceType
  ): FrontCameraArea {
    // 默认前置摄像头在屏幕顶部中央
    let centerX = width / 2;
    let bottomY = safeArea.top;

    // Pura 系列：药丸形灵动岛/前置摄像头在顶部中央偏左
    // Mate 系列：三打孔在顶部中央
    // nova 系列：单孔/药丸在顶部中央
    // 畅享系列：水滴/单孔在顶部中央

    // 对于大多数设备，前置摄像头在顶部中央区域
    centerX = width / 2;

    // 如果有刘海，前置摄像头在刘海区域内
    if (safeArea.hasNotch) {
      bottomY = safeArea.top;
    } else if (safeArea.hasPunchHole) {
      bottomY = safeArea.top + 10; // 打孔屏摄像头底部稍低于状态栏
    } else {
      bottomY = safeArea.top + 4; // 普通状态栏下方
    }

    const result: FrontCameraArea = { centerX: centerX, bottomY: bottomY };
    return result;
  }

  private heuristicFoldableDetect(width: number, height: number, density: number): boolean {
    // 启发式检测：通过分辨率和密度判断是否为折叠设备
    const longEdge = Math.max(width, height);
    const shortEdge = Math.min(width, height);
    const longEdgeDp = longEdge / density;
    const shortEdgeDp = shortEdge / density;

    // 折叠屏特征：展开后长边接近正方形，或折叠后短边很窄
    // Mate X5 展开: 约 2496x2224
    // Pura X 展开: 约 2076x2496
    // 典型平板: > 1024dp 长边
    if (longEdgeDp > 900 && shortEdgeDp > 600) return true;
    if (longEdgeDp > 800 && shortEdgeDp > 700) return true;

    return false;
  }

  private guessDeviceName(
    width: number,
    height: number,
    density: number,
    isFoldable: boolean,
    deviceType: DeviceType
  ): string {
    const minEdge = Math.min(width, height) / density;
    const maxEdge = Math.max(width, height) / density;

    if (isFoldable) {
      if (deviceType === DeviceType.TABLET_FOLD) {
        if (maxEdge > 2200) return 'Mate X 系列折叠屏';
        return 'Pura X / 折叠平板';
      }
      if (maxEdge > 1500) return 'Pura X 折叠屏';
      return 'Mate X5/X6 / nova Flip';
    }

    if (deviceType === DeviceType.TABLET) {
      if (minEdge > 800) return 'MatePad Pro';
      if (minEdge > 600) return 'MatePad Air';
      return 'MatePad SE';
    }

    // 手机
    if (minEdge > 400) {
      if (maxEdge > 1300) return 'Pura 70 Ultra / Mate 70 Pro+';
      if (maxEdge > 1200) return 'Pura 70 Pro / Mate 70 Pro';
      return 'Pura 70 / Mate 60';
    }
    if (minEdge > 360) return 'nova 13 / 畅享 70';
    return 'nova / 畅享系列';
  }

  private registerFoldListener(_disp: display.Display): void {
    // 折叠监听已在 init() 中通过 display.on('foldStatusChange') 注册
    // 此方法保留为扩展入口
  }

  private handleWindowSizeChange(): void {
    try {
      const disp = display.getDefaultDisplaySync();
      if (this.config) {
        const oldWidth = this.config.screenWidth;
        const oldHeight = this.config.screenHeight;
        this.config.screenWidth = disp.width;
        this.config.screenHeight = disp.height;
        this.config.orientation = disp.width > disp.height ? ScreenOrientation.LANDSCAPE : ScreenOrientation.PORTRAIT;

        // 重新估算前置摄像头区域
        const frontInfo = this.estimateFrontCameraArea(
          disp.width, disp.height, this.config.safeArea, this.config.deviceType
        );
        this.config.frontCameraCenterX = frontInfo.centerX;
        this.config.frontCameraBottomY = frontInfo.bottomY;

        hilog.info(LOG_DOMAIN, TAG, `窗口大小变化: ${oldWidth}x${oldHeight} -> ${disp.width}x${disp.height}, ` +
          `方向=${this.config.orientation}`);
      }
    } catch (_e) {}
  }

  private generatePresetValues(min: number, max: number): number[] {
    const presets: number[] = [];
    // 超广角
    if (min <= 0.6) presets.push(0.5);
    else if (min <= 0.8) presets.push(0.7);
    // 1x 主摄
    presets.push(1.0);
    // 2x
    if (max >= 2.0) presets.push(2.0);
    // 3x/3.5x 长焦
    if (max >= 3.0) presets.push(3.0);
    if (max >= 3.5 && max < 5.0) presets.push(3.5);
    // 5x/5.5x 潜望
    if (max >= 5.0) presets.push(5.0);
    // 10x
    if (max >= 10.0) presets.push(10.0);
    // 50x/100x 超远摄
    if (max >= 30.0) presets.push(30.0);
    if (max >= 50.0) presets.push(50.0);
    if (max >= 100.0) presets.push(100.0);

    // 确保最大变焦值也在列表中
    if (!presets.includes(max)) {
      presets.push(Math.round(max * 10) / 10);
    }

    return presets;
  }

  private getDefaultConfig(): DeviceConfig {
    return {
      deviceType: DeviceType.PHONE,
      isFoldable: false,
      foldStatus: FoldStatus.UNKNOWN,
      screenWidth: 390,
      screenHeight: 844,
      screenDensity: 3.0,
      orientation: ScreenOrientation.PORTRAIT,
      safeArea: { top: 44, bottom: 0, left: 0, right: 0, hasNotch: false, hasPunchHole: false },
      frontCameraCenterX: 195,
      frontCameraBottomY: 48,
      deviceName: '默认手机'
    };
  }
}
